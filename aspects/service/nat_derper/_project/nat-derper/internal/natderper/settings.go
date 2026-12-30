package natderper

import (
	"os"
	"path/filepath"
)

const tlsServerName = "app.internal"

type Settings struct {
	Hostname string
	Port     int
	PortMin  int
	PortMax  int

	RuntimeDir string
	DataDir    string
	DerperBin  string
	APIBase    string
	Tailnet    string
}

func DefaultSettings() Settings {
	return Settings{
		Hostname:   "derp.local",
		Port:       23456,
		PortMin:    30000,
		PortMax:    32767,
		RuntimeDir: envOr("NAT_DERPER_RUNTIME_DIR", "/run/nat-derper"),
		DataDir:    envOr("NAT_DERPER_DATA_DIR", "/var/lib/nat-derper"),
		DerperBin:  "derper",
		APIBase:    "https://api.tailscale.com",
		Tailnet:    "-",
	}
}

// StateFile, CertDir and TokenFile are derived from the base directories;
// they are deliberately not configurable independently.
func (s Settings) StateFile() string {
	return filepath.Join(s.RuntimeDir, "state.json")
}

func (s Settings) CertDir() string {
	return filepath.Join(s.DataDir, "certs")
}

func (s Settings) TokenFile() string {
	return filepath.Join(s.DataDir, "tailscale-api-token")
}

func envOr(key, def string) string {
	if v, ok := os.LookupEnv(key); ok {
		return v
	}
	return def
}
