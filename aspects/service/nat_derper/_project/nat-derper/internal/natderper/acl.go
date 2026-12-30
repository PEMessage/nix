package natderper

import (
	"context"
	"errors"
	"fmt"
)

const ProvisionalRegionID = 900

// Node is the DERP node entry stored in state.json and synced into the ACL.
type Node struct {
	Name     string `json:"Name"`
	RegionID int    `json:"RegionID"`
	HostName string `json:"HostName"`
	IPv4     string `json:"IPv4"`
	IPv6     string `json:"IPv6"`
	STUNPort int    `json:"STUNPort"`
	DERPPort int    `json:"DERPPort"`
	CertName string `json:"CertName"`
}

type SyncResult struct {
	Status  string // "ok" | "skipped" | "error"
	Message string
	Updated bool
}

// BuildNode creates the node entry for the current endpoint. The name is the
// unique ACL node/region identity; hostname is the TLS SNI / certificate name
// (shared between self-signed nodes, which are distinguished by CertName).
func BuildNode(name, hostname string, port int, publicIP, certPin string, regionID int) Node {
	return Node{
		Name:     name,
		RegionID: regionID,
		HostName: hostname,
		IPv4:     publicIP,
		IPv6:     "none",
		STUNPort: port,
		DERPPort: port,
		CertName: certPin,
	}
}

// DesiredNode keeps the stable Name from the existing node while taking the
// volatile endpoint fields from the current state.
func DesiredNode(node Node, nodeName, hostname string) Node {
	name := node.Name
	if name == "" {
		name = nodeName
	}
	host := node.HostName
	if host == "" {
		host = hostname
	}
	ipv6 := node.IPv6
	if ipv6 == "" {
		ipv6 = "none"
	}
	return Node{
		Name:     name,
		HostName: host,
		IPv4:     node.IPv4,
		IPv6:     ipv6,
		STUNPort: node.STUNPort,
		DERPPort: node.DERPPort,
		CertName: node.CertName,
	}
}

type Synchronizer struct {
	auth *Auth
	name string
}

func NewSynchronizer(auth *Auth, name string) *Synchronizer {
	return &Synchronizer{auth: auth, name: name}
}

func (s *Synchronizer) SyncOnce(ctx context.Context, node Node) (SyncResult, Node) {
	client, err := s.auth.Client(false)
	if err != nil {
		var skipped *AuthSkipped
		if errors.As(err, &skipped) {
			return SyncResult{Status: "skipped", Message: skipped.Error()}, node
		}
		return SyncResult{Status: "error", Message: fmt.Sprintf("authentication failed: %v", err)}, node
	}

	raw, err := client.PolicyFile().Raw(ctx)
	if err != nil {
		if isUnauthorized(err) {
			refreshed, refreshErr := s.auth.Client(true)
			if refreshErr == nil {
				client = refreshed
				raw, err = client.PolicyFile().Raw(ctx)
			} else {
				err = refreshErr
			}
			if err != nil {
				return SyncResult{Status: "error", Message: fmt.Sprintf("GET ACL failed: HTTP 401 and refresh failed: %v", err)}, node
			}
		} else {
			return SyncResult{Status: "error", Message: fmt.Sprintf("GET ACL failed: %v", err)}, node
		}
	}

	desired := DesiredNode(node, s.name, tlsServerName)
	patched, rid, changed, err := UpdateDerpNode(raw.HuJSON, desired)
	if err != nil {
		return SyncResult{Status: "error", Message: fmt.Sprintf("cannot merge derpMap into ACL policy: %v", err)}, node
	}
	node.RegionID = rid

	if !changed {
		return SyncResult{
			Status:  "ok",
			Message: fmt.Sprintf("ACL already up to date (%s:%d)", node.IPv4, node.DERPPort),
		}, node
	}

	if err := client.PolicyFile().Set(ctx, patched, raw.ETag); err != nil {
		return SyncResult{Status: "error", Message: fmt.Sprintf("POST ACL failed: %v", err)}, node
	}

	return SyncResult{
		Status:  "ok",
		Message: fmt.Sprintf("updated ACL derpMap region %d node %s -> %s:%d", node.RegionID, node.Name, node.IPv4, node.DERPPort),
		Updated: true,
	}, node
}
