// Small bridge to the official github.com/tailscale/hujson library.
//
// Reads {policy, node} as JSON on stdin, updates the tailnet ACL derpMap
// entry (identified by node.HostName), and writes {changed, region_id, policy}
// as JSON on stdout. Comments and layout in untouched parts of the HuJSON
// policy are preserved via hujson.Patch.
package main

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"strconv"
	"strings"

	"github.com/tailscale/hujson"
)

type Node struct {
	Name     string `json:"Name"`
	HostName string `json:"HostName"`
	IPv4     string `json:"IPv4"`
	IPv6     string `json:"IPv6"`
	STUNPort int    `json:"STUNPort"`
	DERPPort int    `json:"DERPPort"`
	CertName string `json:"CertName"`
}

type Input struct {
	Policy string `json:"policy"`
	Node   Node   `json:"node"`
}

type Output struct {
	Changed  bool   `json:"changed"`
	RegionID int    `json:"region_id"`
	Policy   string `json:"policy"`
}

type NodeJSON struct {
	Name     string `json:"Name"`
	RegionID int    `json:"RegionID"`
	HostName string `json:"HostName"`
	IPv4     string `json:"IPv4"`
	IPv6     string `json:"IPv6"`
	STUNPort int    `json:"STUNPort"`
	DERPPort int    `json:"DERPPort"`
	CertName string `json:"CertName"`
}

type RegionJSON struct {
	RegionID   int        `json:"RegionID"`
	RegionCode string     `json:"RegionCode"`
	RegionName string     `json:"RegionName"`
	Nodes      []NodeJSON `json:"Nodes"`
}

const (
	minRegionID = 900
	maxRegionID = 999
)

func fail(err error) {
	fmt.Fprintln(os.Stderr, err)
	os.Exit(1)
}

func main() {
	data, err := io.ReadAll(os.Stdin)
	if err != nil {
		fail(err)
	}
	var in Input
	if err := json.Unmarshal(data, &in); err != nil {
		fail(fmt.Errorf("invalid input JSON: %w", err))
	}
	if in.Node.HostName == "" {
		fail(fmt.Errorf("node.HostName is empty"))
	}
	out, err := patchPolicy(in.Policy, in.Node)
	if err != nil {
		fail(err)
	}
	enc := json.NewEncoder(os.Stdout)
	if err := enc.Encode(out); err != nil {
		fail(err)
	}
}

func patchPolicy(policy string, desired Node) (*Output, error) {
	root, err := hujson.Parse([]byte(policy))
	if err != nil {
		return nil, fmt.Errorf("cannot parse HuJSON ACL policy: %w", err)
	}

	ops := []map[string]any{}

	derpMapVal := root.Find("/derpMap")
	var derpMapObj *hujson.Object
	if derpMapVal != nil && !isNull(derpMapVal) {
		var ok bool
		derpMapObj, ok = asObject(derpMapVal)
		if !ok {
			return nil, fmt.Errorf("policy derpMap is not an object")
		}
	}

	var regions *hujson.Object
	if derpMapObj != nil {
		regVal := member(derpMapObj, "Regions")
		if regVal != nil && !isNull(regVal) {
			var ok bool
			regions, ok = asObject(regVal)
			if !ok {
				return nil, fmt.Errorf("policy derpMap.Regions is not an object")
			}
		}
	}

	if regions != nil {
		if regionKey, region, regionID, nodeIndex, nodeObj, ok := findNode(regions, desired.HostName); ok {
			regionPath := "/derpMap/Regions/" + escapePointer(regionKey)
			setField(region, regionPath, "RegionID", regionID, &ops)
			setField(region, regionPath, "RegionCode", desired.Name, &ops)
			setField(region, regionPath, "RegionName", desired.Name, &ops)
			nodePath := fmt.Sprintf("%s/Nodes/%d", regionPath, nodeIndex)
			setNodeFields(nodeObj, nodePath, desired, regionID, &ops)
			if len(ops) == 0 {
				return &Output{Changed: false, RegionID: regionID, Policy: policy}, nil
			}
			return applyPatch(root, ops, regionID)
		}
	}

	rid, err := chooseRegionID(regions)
	if err != nil {
		return nil, err
	}
	nj := NodeJSON{
		Name:     desired.Name,
		RegionID: rid,
		HostName: desired.HostName,
		IPv4:     desired.IPv4,
		IPv6:     desired.IPv6,
		STUNPort: desired.STUNPort,
		DERPPort: desired.DERPPort,
		CertName: desired.CertName,
	}
	rj := RegionJSON{
		RegionID:   rid,
		RegionCode: desired.Name,
		RegionName: desired.Name,
		Nodes:      []NodeJSON{nj},
	}
	regionsMap := map[string]RegionJSON{strconv.Itoa(rid): rj}

	switch {
	case derpMapObj == nil:
		ops = append(ops, map[string]any{
			"op":    "add",
			"path":  "/derpMap",
			"value": map[string]any{"Regions": regionsMap},
		})
	case regions == nil:
		ops = append(ops, map[string]any{
			"op":    "add",
			"path":  "/derpMap/Regions",
			"value": regionsMap,
		})
	default:
		ops = append(ops, map[string]any{
			"op":    "add",
			"path":  "/derpMap/Regions/" + strconv.Itoa(rid),
			"value": rj,
		})
	}
	return applyPatch(root, ops, rid)
}

func applyPatch(root hujson.Value, ops []map[string]any, regionID int) (*Output, error) {
	patch, err := json.Marshal(ops)
	if err != nil {
		return nil, err
	}
	if err := root.Patch(patch); err != nil {
		return nil, fmt.Errorf("cannot patch HuJSON ACL policy: %w", err)
	}
	root.Format()
	return &Output{
		Changed:  true,
		RegionID: regionID,
		Policy:   string(root.Pack()),
	}, nil
}

func setNodeFields(node *hujson.Object, base string, desired Node, regionID int, ops *[]map[string]any) {
	setField(node, base, "Name", desired.Name, ops)
	setField(node, base, "RegionID", regionID, ops)
	setField(node, base, "HostName", desired.HostName, ops)
	setField(node, base, "IPv4", desired.IPv4, ops)
	setField(node, base, "IPv6", desired.IPv6, ops)
	setField(node, base, "STUNPort", desired.STUNPort, ops)
	setField(node, base, "DERPPort", desired.DERPPort, ops)
	setField(node, base, "CertName", desired.CertName, ops)
}

func setField(obj *hujson.Object, base, name string, desired any, ops *[]map[string]any) {
	existing := member(obj, name)
	if existing != nil && valueEquals(existing, desired) {
		return
	}
	op := "add"
	if existing != nil {
		op = "replace"
	}
	*ops = append(*ops, map[string]any{
		"op":    op,
		"path":  base + "/" + escapePointer(name),
		"value": desired,
	})
}

func findNode(regions *hujson.Object, hostName string) (string, *hujson.Object, int, int, *hujson.Object, bool) {
	for i := range regions.Members {
		regionKey := literalString(&regions.Members[i].Name)
		regionVal := &regions.Members[i].Value
		region, ok := asObject(regionVal)
		if !ok {
			continue
		}
		regionID := 0
		if v := member(region, "RegionID"); v != nil {
			if n, ok := literalInt(v); ok {
				regionID = n
			}
		}
		if regionID == 0 {
			if n, err := strconv.Atoi(regionKey); err == nil {
				regionID = n
			}
		}
		if regionID == 0 {
			continue
		}
		nodesVal := member(region, "Nodes")
		nodes, ok := asArray(nodesVal)
		if !ok {
			continue
		}
		for idx := range nodes.Elements {
			nodeObj, ok := asObject(&nodes.Elements[idx])
			if !ok {
				continue
			}
			hv := member(nodeObj, "HostName")
			if hv != nil && literalString(hv) == hostName {
				return regionKey, region, regionID, idx, nodeObj, true
			}
		}
	}
	return "", nil, 0, 0, nil, false
}

func chooseRegionID(regions *hujson.Object) (int, error) {
	used := map[int]bool{}
	if regions != nil {
		for i := range regions.Members {
			key := literalString(&regions.Members[i].Name)
			if n, err := strconv.Atoi(key); err == nil {
				used[n] = true
			}
			if region, ok := asObject(&regions.Members[i].Value); ok {
				if v := member(region, "RegionID"); v != nil {
					if n, ok := literalInt(v); ok {
						used[n] = true
					}
				}
			}
		}
	}
	for rid := minRegionID; rid <= maxRegionID; rid++ {
		if !used[rid] {
			return rid, nil
		}
	}
	return 0, fmt.Errorf("no unused custom DERP region ID in 900-999")
}

func asObject(v *hujson.Value) (*hujson.Object, bool) {
	if v == nil {
		return nil, false
	}
	obj, ok := v.Value.(*hujson.Object)
	return obj, ok
}

func asArray(v *hujson.Value) (*hujson.Array, bool) {
	if v == nil {
		return nil, false
	}
	arr, ok := v.Value.(*hujson.Array)
	return arr, ok
}

func member(obj *hujson.Object, name string) *hujson.Value {
	if obj == nil {
		return nil
	}
	for i := range obj.Members {
		if literalString(&obj.Members[i].Name) == name {
			return &obj.Members[i].Value
		}
	}
	return nil
}

func literalString(v *hujson.Value) string {
	if v == nil {
		return ""
	}
	lit, ok := v.Value.(hujson.Literal)
	if !ok || lit.Kind() != '"' {
		return ""
	}
	return lit.String()
}

func literalInt(v *hujson.Value) (int, bool) {
	if v == nil {
		return 0, false
	}
	lit, ok := v.Value.(hujson.Literal)
	if !ok || lit.Kind() != '0' {
		return 0, false
	}
	n, err := strconv.Atoi(string(lit))
	return n, err == nil
}

func isNull(v *hujson.Value) bool {
	if v == nil {
		return true
	}
	lit, ok := v.Value.(hujson.Literal)
	return ok && lit.Kind() == 'n'
}

func valueEquals(v *hujson.Value, desired any) bool {
	switch d := desired.(type) {
	case string:
		if v == nil {
			return false
		}
		lit, ok := v.Value.(hujson.Literal)
		return ok && lit.Kind() == '"' && lit.String() == d
	case int:
		n, ok := literalInt(v)
		return ok && n == d
	default:
		return false
	}
}

func escapePointer(s string) string {
	s = strings.ReplaceAll(s, "~", "~0")
	s = strings.ReplaceAll(s, "/", "~1")
	return s
}
