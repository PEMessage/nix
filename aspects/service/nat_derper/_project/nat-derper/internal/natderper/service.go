// Package natderper implements the reusable core of the NAT-traversing
// Tailscale DERP relay supervisor: configuration, state, certificates,
// NAT-PMP mapping, ACL sync, child-process management, and the service loop.
package natderper

import (
	"context"
	"log"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"sync/atomic"
	"syscall"
	"time"
)

// Fixed runtime policy; these are not user-facing configuration.
const (
	natpmpLeaseSeconds = 1800
	natpmpRenewEvery   = 60 * time.Second
	mappingRetryEvery  = 30 * time.Second
	aclSyncEvery       = 30 * time.Second
	skipLogEvery       = 5 * time.Minute
	minErrorBackoff    = time.Minute
	maxErrorBackoff    = 15 * time.Minute
	childStopTimeout   = 5 * time.Second
	mappingStopTimeout = 8 * time.Second
	syncStopTimeout    = 3 * time.Second
)

type Service struct {
	settings Settings
	state    *State
	sync     *Synchronizer

	port     int
	certPin  string
	regionID atomic.Int64
	syncCh   chan struct{}
}

func NewService(s Settings) *Service {
	auth := NewAuth(s.TokenFile(), s.APIBase, s.Tailnet)
	svc := &Service{
		settings: s,
		state:    NewState(s.StateFile(), 0o644),
		sync:     NewSynchronizer(auth, s.Hostname),
		port:     s.Port,
		syncCh:   make(chan struct{}, 1),
	}
	svc.regionID.Store(ProvisionalRegionID)
	return svc
}

func (s *Service) Run() int {
	if err := os.MkdirAll(s.settings.RuntimeDir, 0o755); err != nil {
		log.Printf("cannot create runtime directory: %v", err)
		return 1
	}
	if err := os.MkdirAll(s.settings.DataDir, 0o750); err != nil {
		log.Printf("cannot create data directory: %v", err)
		return 1
	}

	if s.port == 0 {
		port, err := PickFreePort(s.settings.PortMin, s.settings.PortMax)
		if err != nil {
			log.Printf("port selection failed: %v", err)
			return 1
		}
		s.port = port
		log.Printf("selected random high port %d", s.port)
	}

	certificate, err := NewSelfSignedCertificate(s.settings.CertDir(), tlsServerName).Ensure()
	if err != nil {
		log.Printf("certificate setup failed: %v", err)
		return 1
	}
	s.certPin = certificate.Pin

	if err := s.state.Initialize(map[string]any{
		"ready":       false,
		"message":     "starting",
		"hostname":    s.settings.Hostname,
		"port":        s.port,
		"cert_name":   s.certPin,
		"node_name":   s.settings.Hostname,
		"region_id":   ProvisionalRegionID,
		"region_code": s.settings.Hostname,
		"region_name": s.settings.Hostname,
		"derp_map":    nil,
		"acl_sync":    map[string]any{},
	}); err != nil {
		log.Printf("cannot initialize state file: %v", err)
		return 1
	}

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGTERM, syscall.SIGINT)
	defer signal.Stop(sigCh)
	go func() {
		select {
		case sig := <-sigCh:
			if signum, ok := sig.(syscall.Signal); ok {
				log.Printf("received signal %d, shutting down", int(signum))
			} else {
				log.Printf("received signal %s, shutting down", sig)
			}
			cancel()
			s.triggerSync()
		case <-ctx.Done():
		}
	}()

	mapper := NewMapper(s.port, natpmpLeaseSeconds)
	monitor := &PortMappingMonitor{
		Mapper:   mapper,
		Renew:    natpmpRenewEvery,
		Retry:    mappingRetryEvery,
		OnStatus: s.onMappingStatus,
	}
	mappingDone := make(chan struct{})
	go func() {
		defer close(mappingDone)
		monitor.Run(ctx)
	}()

	syncDone := make(chan struct{})
	go func() {
		defer close(syncDone)
		s.aclLoop(ctx)
	}()

	argv := derperCommand(
		s.settings.DerperBin,
		s.port,
		s.settings.DataDir,
		s.settings.CertDir(),
	)
	child := NewChildProcess(argv)
	log.Printf("starting %s", strings.Join(argv, " "))
	if err := child.Start(); err != nil {
		log.Printf("failed to start derper: %v", err)
		cancel()
		s.triggerSync()
		waitDone(mappingDone, mappingStopTimeout)
		waitDone(syncDone, syncStopTimeout)
		s.state.Unlink()
		return 1
	}

	exitCode := 0
	exited := false
	select {
	case <-ctx.Done():
	case <-child.Done():
		exitCode, _ = child.ExitCode()
		exited = true
		log.Printf("derper exited with status %d", exitCode)
		cancel()
		s.triggerSync()
	}
	if !exited {
		if rc, ok := child.ExitCode(); ok {
			exitCode = rc
			exited = true
		}
	}
	child.Stop(childStopTimeout)

	cancel()
	s.triggerSync()
	waitDone(mappingDone, mappingStopTimeout)
	waitDone(syncDone, syncStopTimeout)
	s.state.Unlink()

	if exited && exitCode != 0 {
		return exitCode
	}
	return 0
}

func (s *Service) triggerSync() {
	select {
	case s.syncCh <- struct{}{}:
	default:
	}
}

func waitDone(ch <-chan struct{}, timeout time.Duration) {
	timer := time.NewTimer(timeout)
	defer timer.Stop()
	select {
	case <-ch:
	case <-timer.C:
	}
}

func (s *Service) onMappingStatus(status MappingStatus) {
	network := status.Network
	if status.Ready && network != nil {
		node := BuildNode(
			s.settings.Hostname,
			tlsServerName,
			s.port,
			status.PublicIP,
			s.certPin,
			int(s.regionID.Load()),
		)
		method := ""
		var strategy any
		if status.Method != nil {
			method = *status.Method
			strategy = method
		}
		log.Printf("mapped via %s: %s:%d (hostname %s, sni %s)", method, status.PublicIP, s.port, s.settings.Hostname, tlsServerName)
		_ = s.state.Update(map[string]any{
			"ready":     true,
			"message":   status.Message,
			"hostname":  s.settings.Hostname,
			"node_name": s.settings.Hostname,
			"port":      s.port,
			"interface": network.Interface,
			"gateway":   network.Gateway,
			"local_ip":  network.LocalIP,
			"public_ip": status.PublicIP,
			"strategy":  strategy,
			"cert_name": s.certPin,
			"derp_map":  node,
		})
		s.triggerSync()
		return
	}

	log.Printf("%s; retrying", status.Message)
	fields := map[string]any{
		"ready":     false,
		"message":   status.Message,
		"hostname":  s.settings.Hostname,
		"node_name": s.settings.Hostname,
		"port":      s.port,
		"public_ip": status.PublicIP,
		"strategy":  nil,
		"cert_name": s.certPin,
		"derp_map":  nil,
	}
	if network != nil {
		fields["interface"] = network.Interface
		fields["gateway"] = network.Gateway
		fields["local_ip"] = network.LocalIP
	}
	_ = s.state.Update(fields)
}

func (s *Service) currentNode() (Node, bool) {
	ready, _ := s.state.Get("ready").(bool)
	if !ready {
		return Node{}, false
	}
	node, ok := s.state.Get("derp_map").(Node)
	if !ok || node.IPv4 == "" {
		return Node{}, false
	}
	return node, true
}

func (s *Service) aclLoop(ctx context.Context) {
	var lastSynced Node
	hasLast := false
	var lastSkipLog time.Time
	var errorBackoff time.Duration

	for {
		if !waitForSync(ctx, s.syncCh, aclSyncEvery) {
			return
		}
		if ctx.Err() != nil {
			return
		}
		node, ok := s.currentNode()
		if !ok || (hasLast && node == lastSynced) {
			continue
		}

		result, updatedNode := s.sync.SyncOnce(ctx, node)
		aclSync := map[string]any{
			"status":  result.Status,
			"message": result.Message,
			"updated": result.Updated,
			"at":      utcNowISO(),
			"node":    updatedNode,
		}
		switch result.Status {
		case "skipped":
			errorBackoff = 0
			if time.Since(lastSkipLog) > skipLogEvery {
				log.Printf("%s", result.Message)
				lastSkipLog = time.Now()
				_ = s.state.Update(map[string]any{"acl_sync": aclSync})
			}
		case "ok":
			errorBackoff = 0
			lastSynced = updatedNode
			hasLast = true
			s.regionID.Store(int64(updatedNode.RegionID))
			log.Printf("%s", result.Message)
			_ = s.state.Update(map[string]any{
				"acl_sync":  aclSync,
				"derp_map":  updatedNode,
				"region_id": updatedNode.RegionID,
			})
		default:
			errorBackoff *= 2
			if errorBackoff < minErrorBackoff {
				errorBackoff = minErrorBackoff
			}
			if errorBackoff > maxErrorBackoff {
				errorBackoff = maxErrorBackoff
			}
			log.Printf("%s", result.Message)
			_ = s.state.Update(map[string]any{"acl_sync": aclSync})
			if waitContext(ctx, errorBackoff) {
				return
			}
			s.triggerSync()
		}
	}
}

func waitForSync(ctx context.Context, syncCh <-chan struct{}, timeout time.Duration) bool {
	timer := time.NewTimer(timeout)
	defer timer.Stop()
	select {
	case <-syncCh:
	case <-timer.C:
	case <-ctx.Done():
		return false
	}
	return true
}

func waitContext(ctx context.Context, d time.Duration) bool {
	timer := time.NewTimer(d)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return true
	case <-timer.C:
		return false
	}
}

func utcNowISO() string {
	return time.Now().UTC().Format(time.RFC3339Nano)
}

func derperCommand(derperBin string, port int, dataDir, certDir string) []string {
	return []string{
		derperBin,
		"-a", ":" + strconv.Itoa(port),
		"-c", dataDir + "/derper.conf",
		"-certmode", "manual",
		"-certdir", certDir,
		"-http-port", "-1",
		"-home", "blank",
		"-stun-port", strconv.Itoa(port),
		"-verify-clients",
		"-hostname", tlsServerName,
	}
}
