package main

import (
	"bufio"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	iofs "io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	"nat-derper/internal/natderper"

	"golang.org/x/term"
)

const authPickupSeconds = 30

type inputReader struct {
	reader *bufio.Reader
}

func (in *inputReader) readLine(prompt string) (string, error) {
	fmt.Fprint(os.Stdout, prompt)
	line, err := in.reader.ReadString('\n')
	if err != nil && len(line) == 0 {
		return "", err
	}
	return strings.TrimSpace(line), nil
}

func (in *inputReader) readSecret(prompt string) (string, error) {
	fmt.Fprint(os.Stderr, prompt)
	fd := int(os.Stdin.Fd())
	if term.IsTerminal(fd) {
		line, err := term.ReadPassword(fd)
		fmt.Fprintln(os.Stderr)
		if err != nil {
			return "", err
		}
		return strings.TrimSpace(string(line)), nil
	}
	line, err := in.reader.ReadString('\n')
	if err != nil && len(line) == 0 {
		return "", err
	}
	return strings.TrimSpace(line), nil
}

func openBrowser(url string, noBrowser bool) {
	fmt.Printf("Open: %s\n", url)
	if noBrowser {
		return
	}
	if os.Getenv("DISPLAY") == "" && os.Getenv("WAYLAND_DISPLAY") == "" {
		return
	}
	path, err := exec.LookPath("xdg-open")
	if err != nil {
		return
	}
	cmd := exec.Command(path, url)
	if err := cmd.Start(); err == nil {
		go func() { _ = cmd.Wait() }()
	}
}

func cmdLogin(cfg natderper.Settings, args []string) int {
	fs := flag.NewFlagSet("login", flag.ContinueOnError)
	fs.SetOutput(os.Stderr)
	oauth := false
	noBrowser := false
	fs.BoolVar(&oauth, "oauth", false, "use OAuth client credentials instead of an API token")
	fs.BoolVar(&noBrowser, "no-browser", false, "do not open the admin console in a browser")
	fs.StringVar(&cfg.DataDir, "data-dir", cfg.DataDir, "data directory (certs, auth file)")
	addAPIFlags(fs, &cfg)
	if code, ok := parseFlags(fs, args); !ok {
		return code
	}

	tokenFile := cfg.TokenFile()
	parent := filepath.Dir(tokenFile)
	if info, err := os.Stat(parent); err != nil || !info.IsDir() {
		fmt.Fprintf(os.Stderr, "Directory %s does not exist yet. Start the service once "+
			"(nixos-rebuild switch) so systemd creates it, or create it with the right owner.\n", parent)
		return 1
	}

	auth := natderper.NewAuth(tokenFile, cfg.APIBase, cfg.Tailnet)

	fmt.Println("Tailscale's management API does not offer a browser/device OAuth login flow.\n" +
		"Integration credentials must be created once in the admin console; this\n" +
		"helper validates them and stores them locally so the running service can\n" +
		"pick them up automatically.")

	in := &inputReader{reader: bufio.NewReader(os.Stdin)}
	var content string
	if oauth {
		url := "https://login.tailscale.com/admin/settings/oauth"
		fmt.Println("Create an OAuth client with the policy_file scope, then paste its values:\n  " + url)
		openBrowser(url, noBrowser)
		clientID, err := in.readLine("OAuth client ID: ")
		if err != nil {
			clientID = ""
		}
		clientSecret, err := in.readSecret("OAuth client secret: ")
		if err != nil {
			clientSecret = ""
		}
		if clientID == "" || clientSecret == "" {
			fmt.Fprintln(os.Stderr, "Aborted: empty client ID or secret.")
			return 1
		}
		info := natderper.CredentialInfo{
			Type:         "oauth",
			Path:         tokenFile,
			ClientID:     clientID,
			ClientSecret: clientSecret,
		}
		if err := natderper.ValidateCredentials(cfg.APIBase, cfg.Tailnet, info); err != nil {
			fmt.Fprintf(os.Stderr, "OAuth credential validation failed: %v\n", err)
			return 1
		}
		encoded, _ := json.Marshal(map[string]string{
			"type":          "oauth",
			"client_id":     clientID,
			"client_secret": clientSecret,
		})
		content = string(encoded) + "\n"
	} else {
		url := "https://login.tailscale.com/admin/settings/keys"
		fmt.Println("Create an API access token (tskey-api-...) in the admin console:\n  " + url + "\n" +
			"Use --oauth instead if you prefer OAuth client credentials.")
		openBrowser(url, noBrowser)
		token, err := in.readSecret("API access token: ")
		if err != nil {
			token = ""
		}
		if token == "" {
			fmt.Fprintln(os.Stderr, "Aborted: empty token.")
			return 1
		}
		info := natderper.CredentialInfo{Type: "token", Path: tokenFile, Token: token}
		if err := natderper.ValidateCredentials(cfg.APIBase, cfg.Tailnet, info); err != nil {
			fmt.Fprintf(os.Stderr, "Token validation failed: %v\n", err)
			return 1
		}
		content = token + "\n"
	}

	if err := auth.StoreCredentials(content); err != nil {
		if errors.Is(err, iofs.ErrPermission) {
			fmt.Fprintf(os.Stderr, "Cannot write %s: permission denied.\n"+
				"Make sure your user is listed in services.natDerper.authUsers and\n"+
				"that its group membership is active (re-login, or run `newgrp\n"+
				"nat-derper` in this shell after switching).\n", tokenFile)
		} else {
			fmt.Fprintf(os.Stderr, "Cannot write %s: %v\n", tokenFile, err)
		}
		return 1
	}

	fmt.Printf("Saved %s (owner+group readable/writable as appropriate). The running "+
		"nat-derper service will pick it up automatically within %ds.\n", tokenFile, authPickupSeconds)
	return 0
}
