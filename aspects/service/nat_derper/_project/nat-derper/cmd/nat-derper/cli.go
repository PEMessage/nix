package main

import (
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"log"
	"os"

	"nat-derper/internal/natderper"
)

func Run(args []string) int {
	log.SetOutput(os.Stdout)
	log.SetPrefix("nat-derper: ")
	log.SetFlags(0)

	cfg := natderper.DefaultSettings()
	cmd := "run"
	if len(args) > 0 {
		cmd = args[0]
		args = args[1:]
	}
	switch cmd {
	case "run":
		return cmdRun(cfg, args)
	case "map":
		return cmdMap(cfg, args)
	case "status":
		return cmdStatus(cfg, args)
	case "login", "auth":
		return cmdLogin(cfg, args)
	default:
		fmt.Fprintln(os.Stderr, "usage: nat-derper {run [flags]|status [flags]|map [flags]|login [flags]}")
		return 2
	}
}

func addDirFlags(fs *flag.FlagSet, cfg *natderper.Settings) {
	fs.StringVar(&cfg.DataDir, "data-dir", cfg.DataDir, "data directory (certs, auth file)")
	fs.StringVar(&cfg.RuntimeDir, "runtime-dir", cfg.RuntimeDir, "runtime directory (state file)")
}

func addAPIFlags(fs *flag.FlagSet, cfg *natderper.Settings) {
	fs.StringVar(&cfg.APIBase, "api-base", cfg.APIBase, "Tailscale API base URL")
	fs.StringVar(&cfg.Tailnet, "tailnet", cfg.Tailnet, "Tailscale tailnet (- for default)")
}

// parseFlags returns (exitCode, continue). For -h it returns (0, false);
// for invalid arguments it returns (2, false).
func parseFlags(fs *flag.FlagSet, args []string) (int, bool) {
	if err := fs.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return 0, false
		}
		return 2, false
	}
	if fs.NArg() > 0 {
		fmt.Fprintf(os.Stderr, "nat-derper %s: unexpected argument: %s\n", fs.Name(), fs.Arg(0))
		return 2, false
	}
	return 0, true
}

func cmdRun(cfg natderper.Settings, args []string) int {
	fs := flag.NewFlagSet("run", flag.ContinueOnError)
	fs.SetOutput(os.Stderr)
	fs.StringVar(&cfg.Hostname, "hostname", cfg.Hostname, "ACL node/region name (TLS SNI/cert name is fixed to app.internal)")
	fs.IntVar(&cfg.Port, "port", cfg.Port, "fixed public TCP/UDP port (0 = random in port-min..port-max)")
	fs.IntVar(&cfg.PortMin, "port-min", cfg.PortMin, "minimum random port")
	fs.IntVar(&cfg.PortMax, "port-max", cfg.PortMax, "maximum random port")
	fs.StringVar(&cfg.DerperBin, "derper-bin", cfg.DerperBin, "derper binary path")
	addDirFlags(fs, &cfg)
	addAPIFlags(fs, &cfg)
	if code, ok := parseFlags(fs, args); !ok {
		return code
	}
	return natderper.NewService(cfg).Run()
}

func loadState(cfg natderper.Settings) map[string]any {
	stateFile := cfg.StateFile()
	raw, err := os.ReadFile(stateFile)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			fmt.Fprintf(os.Stderr, "nat-derper: %s not found; is the service running?\n", stateFile)
		} else {
			fmt.Fprintf(os.Stderr, "nat-derper: cannot read %s: %v\n", stateFile, err)
		}
		return nil
	}
	var st map[string]any
	if err := json.Unmarshal(raw, &st); err != nil {
		fmt.Fprintf(os.Stderr, "nat-derper: cannot read %s: %v\n", stateFile, err)
		return nil
	}
	return st
}

func cmdMap(cfg natderper.Settings, args []string) int {
	fs := flag.NewFlagSet("map", flag.ContinueOnError)
	fs.SetOutput(os.Stderr)
	addDirFlags(fs, &cfg)
	if code, ok := parseFlags(fs, args); !ok {
		return code
	}
	st := loadState(cfg)
	if st == nil {
		return 1
	}
	ready, _ := st["ready"].(bool)
	node, ok := st["derp_map"].(map[string]any)
	ipv4 := ""
	if ok {
		ipv4, _ = node["IPv4"].(string)
	}
	if !ready || !ok || ipv4 == "" {
		message, _ := st["message"].(string)
		if message == "" {
			message = "unknown"
		}
		fmt.Fprintf(os.Stderr, "nat-derper: endpoint not ready: %s\n", message)
		return 1
	}
	encoded, err := json.Marshal(node)
	if err != nil {
		fmt.Fprintf(os.Stderr, "nat-derper: cannot encode derp_map: %v\n", err)
		return 1
	}
	fmt.Println(string(encoded))
	return 0
}

func cmdStatus(cfg natderper.Settings, args []string) int {
	fs := flag.NewFlagSet("status", flag.ContinueOnError)
	fs.SetOutput(os.Stderr)
	addDirFlags(fs, &cfg)
	addAPIFlags(fs, &cfg)
	if code, ok := parseFlags(fs, args); !ok {
		return code
	}
	st := loadState(cfg)
	if st == nil {
		return 1
	}
	auth := natderper.NewAuth(cfg.TokenFile(), cfg.APIBase, cfg.Tailnet)
	st["auth"] = auth.Describe()
	encoded, err := json.MarshalIndent(st, "", "  ")
	if err != nil {
		fmt.Fprintf(os.Stderr, "nat-derper: cannot encode state: %v\n", err)
		return 1
	}
	fmt.Println(string(encoded))
	return 0
}
