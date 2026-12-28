package natderper

import (
	"crypto/rand"
	"fmt"
	"io"
	"math/big"
	"net"
	"os"
	"os/exec"
	"sync"
	"syscall"
	"time"
)

type ChildProcess struct {
	argv []string
	cmd  *exec.Cmd

	mu       sync.Mutex
	done     chan struct{}
	exitCode *int
}

func NewChildProcess(argv []string) *ChildProcess {
	return &ChildProcess{
		argv: argv,
		done: make(chan struct{}),
	}
}

func (c *ChildProcess) Start() error {
	c.cmd = exec.Command(c.argv[0], c.argv[1:]...)
	c.cmd.Stdout = os.Stdout
	c.cmd.Stderr = os.Stderr
	c.cmd.Stdin = os.Stdin
	if err := c.cmd.Start(); err != nil {
		close(c.done)
		return err
	}
	go func() {
		_ = c.cmd.Wait()
		var rc int
		if state := c.cmd.ProcessState; state != nil {
			if ws, ok := state.Sys().(syscall.WaitStatus); ok && ws.Signaled() {
				rc = -int(ws.Signal())
			} else {
				rc = state.ExitCode()
			}
		}
		c.mu.Lock()
		c.exitCode = &rc
		c.mu.Unlock()
		close(c.done)
	}()
	return nil
}

func (c *ChildProcess) Done() <-chan struct{} {
	return c.done
}

func (c *ChildProcess) ExitCode() (int, bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.exitCode == nil {
		return 0, false
	}
	return *c.exitCode, true
}

func (c *ChildProcess) Stop(timeout time.Duration) {
	select {
	case <-c.done:
		return
	default:
	}
	if c.cmd == nil || c.cmd.Process == nil {
		return
	}
	_ = c.cmd.Process.Signal(syscall.SIGTERM)
	timer := time.NewTimer(timeout)
	defer timer.Stop()
	select {
	case <-c.done:
		return
	case <-timer.C:
	}
	_ = c.cmd.Process.Kill()
	<-c.done
}

// IsPortFree verifies that the port is available on TCP and UDP, for both
// IPv4 and IPv6. Go's tcp6/udp6 networks already bind with IPV6_V6ONLY, so
// the four sockets can be held simultaneously.
func IsPortFree(port int) bool {
	var open []io.Closer
	defer func() {
		for _, c := range open {
			_ = c.Close()
		}
	}()

	listen := func(c io.Closer, err error) bool {
		if err != nil {
			return false
		}
		open = append(open, c)
		return true
	}

	if !listen(net.Listen("tcp4", fmt.Sprintf("0.0.0.0:%d", port))) {
		return false
	}
	if !listen(net.ListenPacket("udp4", fmt.Sprintf("0.0.0.0:%d", port))) {
		return false
	}
	if !listen(net.Listen("tcp6", fmt.Sprintf("[::]:%d", port))) {
		return false
	}
	if !listen(net.ListenPacket("udp6", fmt.Sprintf("[::]:%d", port))) {
		return false
	}
	return true
}

func PickFreePort(portMin, portMax int) (int, error) {
	const attempts = 256
	span := int64(portMax - portMin + 1)
	for range attempts {
		n, err := rand.Int(rand.Reader, big.NewInt(span))
		if err != nil {
			return 0, err
		}
		port := portMin + int(n.Int64())
		if IsPortFree(port) {
			return port, nil
		}
	}
	return 0, fmt.Errorf("no free port in random range %d-%d", portMin, portMax)
}
