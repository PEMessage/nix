package natderper

import (
	"context"
	"fmt"
	"log"
	"net"
	"reflect"
	"strings"
	"time"

	gw "github.com/jackpal/gateway"
	natpmplib "github.com/jackpal/go-nat-pmp"
)

// The library's default timeout is around 128 seconds; a local gateway that
// does not speak NAT-PMP should fail fast enough for the monitor to retry.
const natpmpTimeout = 5 * time.Second

type NetworkInfo struct {
	Interface string
	Gateway   string
	LocalIP   string
}

type MappingStatus struct {
	Ready    bool
	Message  string
	Network  *NetworkInfo
	PublicIP string
	Method   *string
}

type RouterPortMapper struct {
	Port          int
	Lease         int
	activeNetwork *NetworkInfo
}

func NewMapper(port, lease int) *RouterPortMapper {
	return &RouterPortMapper{Port: port, Lease: lease}
}

func (m *RouterPortMapper) DetectNetwork() (NetworkInfo, error) {
	gatewayIP, err := gw.DiscoverGateway()
	if err != nil {
		return NetworkInfo{}, fmt.Errorf("cannot determine default gateway: %w", err)
	}
	localIP, err := gw.DiscoverInterface()
	if err != nil {
		return NetworkInfo{}, fmt.Errorf("cannot determine local IPv4 address: %w", err)
	}
	gw4 := gatewayIP.To4()
	if gw4 == nil {
		return NetworkInfo{}, fmt.Errorf("default gateway %s is not IPv4", gatewayIP)
	}
	local4 := localIP.To4()
	if local4 == nil || !localIP.IsGlobalUnicast() || localIP.IsLoopback() || localIP.IsLinkLocalUnicast() {
		return NetworkInfo{}, fmt.Errorf("no global IPv4 address on default route interface")
	}
	iface, err := interfaceForIP(local4)
	if err != nil {
		return NetworkInfo{}, err
	}
	return NetworkInfo{
		Interface: iface,
		Gateway:   gw4.String(),
		LocalIP:   local4.String(),
	}, nil
}

func interfaceForIP(ip net.IP) (string, error) {
	ifaces, err := net.Interfaces()
	if err != nil {
		return "", fmt.Errorf("no interface with address %s: %w", ip, err)
	}
	for _, ifi := range ifaces {
		addrs, err := ifi.Addrs()
		if err != nil {
			continue
		}
		for _, addr := range addrs {
			var aip net.IP
			switch v := addr.(type) {
			case *net.IPNet:
				aip = v.IP
			case *net.IPAddr:
				aip = v.IP
			}
			if aip.Equal(ip) {
				return ifi.Name, nil
			}
		}
	}
	return "", fmt.Errorf("no interface with address %s", ip)
}

func newClient(gateway string) (*natpmplib.Client, error) {
	ip := net.ParseIP(gateway)
	if ip == nil {
		return nil, fmt.Errorf("invalid gateway IP %q", gateway)
	}
	ip4 := ip.To4()
	if ip4 == nil {
		return nil, fmt.Errorf("gateway %s is not IPv4", gateway)
	}
	return natpmplib.NewClientWithTimeout(ip4, natpmpTimeout), nil
}

func fetchPublicIP(gateway string) (string, error) {
	client, err := newClient(gateway)
	if err != nil {
		return "", err
	}
	result, err := client.GetExternalAddress()
	if err != nil {
		return "", err
	}
	ip := net.IPv4(
		result.ExternalIPAddress[0],
		result.ExternalIPAddress[1],
		result.ExternalIPAddress[2],
		result.ExternalIPAddress[3],
	)
	if ip.Equal(net.IPv4zero) {
		return "", nil
	}
	return ip.String(), nil
}

func (m *RouterPortMapper) PublicIP(gateway string) string {
	if gateway == "" {
		return ""
	}
	ip, err := fetchPublicIP(gateway)
	if err != nil {
		return ""
	}
	return ip
}

func (m *RouterPortMapper) mapProto(gateway, proto string) (bool, error) {
	client, err := newClient(gateway)
	if err != nil {
		return false, err
	}
	result, err := client.AddPortMapping(strings.ToLower(proto), m.Port, m.Port, m.Lease)
	if err != nil {
		return false, err
	}
	if int(result.InternalPort) != m.Port || int(result.MappedExternalPort) != m.Port {
		return false, fmt.Errorf(
			"NAT-PMP mapped local port %d to public port %d, expected %d",
			result.InternalPort, result.MappedExternalPort, m.Port,
		)
	}
	return true, nil
}

func (m *RouterPortMapper) unmapProto(gateway, proto string) {
	if gateway == "" {
		return
	}
	client, err := newClient(gateway)
	if err != nil {
		return
	}
	_, _ = client.AddPortMapping(strings.ToLower(proto), m.Port, 0, 0)
}

func (m *RouterPortMapper) Ensure(network NetworkInfo) string {
	okTCP, err := m.mapProto(network.Gateway, "TCP")
	if err != nil {
		log.Printf("natpmp TCP failed: %v", err)
	}
	if !okTCP {
		return ""
	}
	okUDP, err := m.mapProto(network.Gateway, "UDP")
	if err != nil {
		log.Printf("natpmp UDP failed: %v", err)
	}
	if !okUDP {
		m.unmapProto(network.Gateway, "TCP")
		return ""
	}
	m.activeNetwork = &network

	publicIP, err := fetchPublicIP(network.Gateway)
	if err != nil {
		log.Printf("natpmp public address lookup failed: %v", err)
		return ""
	}
	if publicIP == "" {
		log.Printf("natpmp public address lookup returned no address")
		return ""
	}
	return publicIP
}

func (m *RouterPortMapper) CleanupActive() string {
	network := m.activeNetwork
	if network == nil {
		return ""
	}
	m.unmapProto(network.Gateway, "TCP")
	m.unmapProto(network.Gateway, "UDP")
	m.activeNetwork = nil
	return "natpmp"
}

type PortMappingMonitor struct {
	Mapper   *RouterPortMapper
	Renew    time.Duration
	Retry    time.Duration
	OnStatus func(MappingStatus)
}

func (p *PortMappingMonitor) Run(ctx context.Context) {
	defer func() {
		if method := p.Mapper.CleanupActive(); method != "" {
			log.Printf("removed %s mapping on shutdown", method)
		}
	}()

	var lastStatus *MappingStatus
	for {
		if ctx.Err() != nil {
			return
		}
		network, err := p.Mapper.DetectNetwork()
		if err != nil {
			log.Printf("network detection failed: %v", err)
			if waitCtx(ctx, p.Retry) {
				return
			}
			continue
		}

		publicIP := p.Mapper.Ensure(network)
		status := MappingStatus{Network: &network, PublicIP: publicIP}
		wait := p.Renew
		if publicIP != "" {
			method := "natpmp"
			status.Ready = true
			status.Message = "mapped via natpmp"
			status.Method = &method
		} else {
			p.Mapper.CleanupActive()
			wait = p.Retry
			status.Message = "no router mapping available (NAT-PMP failed)"
			status.PublicIP = p.Mapper.PublicIP(network.Gateway)
		}
		if lastStatus == nil || !reflect.DeepEqual(status, *lastStatus) {
			p.OnStatus(status)
			snapshot := status
			lastStatus = &snapshot
		}
		if waitCtx(ctx, wait) {
			return
		}
	}
}

func waitCtx(ctx context.Context, d time.Duration) bool {
	timer := time.NewTimer(d)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return true
	case <-timer.C:
		return false
	}
}
