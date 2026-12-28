package natderper

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"

	tsclient "tailscale.com/client/tailscale/v2"
)

type AuthSkipped struct {
	Message string
}

func (e *AuthSkipped) Error() string {
	return e.Message
}

type CredentialInfo struct {
	Type         string
	Path         string
	Message      string
	ClientID     string
	ClientSecret string
	Token        string
}

type Auth struct {
	tokenFile string
	apiBase   string
	tailnet   string

	mu           sync.Mutex
	cachedKey    string
	cachedClient *tsclient.Client
}

func NewAuth(tokenFile, apiBase, tailnet string) *Auth {
	return &Auth{
		tokenFile: tokenFile,
		apiBase:   strings.TrimRight(apiBase, "/"),
		tailnet:   tailnet,
	}
}

func (a *Auth) Read() CredentialInfo {
	if a.tokenFile == "" {
		return CredentialInfo{Type: "disabled", Path: a.tokenFile}
	}
	raw, err := os.ReadFile(a.tokenFile)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return CredentialInfo{Type: "missing", Path: a.tokenFile}
		}
		return CredentialInfo{Type: "error", Path: a.tokenFile, Message: fmt.Sprintf("cannot read auth file %s: %v", a.tokenFile, err)}
	}
	text := strings.TrimSpace(string(raw))
	if text == "" {
		return CredentialInfo{Type: "missing", Path: a.tokenFile}
	}
	if strings.HasPrefix(text, "{") {
		var obj map[string]any
		if err := json.Unmarshal([]byte(text), &obj); err != nil {
			return CredentialInfo{Type: "error", Path: a.tokenFile, Message: fmt.Sprintf("cannot parse auth file %s: %v", a.tokenFile, err)}
		}
		typ, _ := obj["type"].(string)
		if typ == "oauth" {
			id, _ := obj["client_id"].(string)
			secret, _ := obj["client_secret"].(string)
			if id != "" && secret != "" {
				return CredentialInfo{Type: "oauth", Path: a.tokenFile, ClientID: id, ClientSecret: secret}
			}
		}
		if typ == "token" {
			if token, _ := obj["token"].(string); token != "" {
				return CredentialInfo{Type: "token", Path: a.tokenFile, Token: token}
			}
		}
		return CredentialInfo{Type: "error", Path: a.tokenFile, Message: fmt.Sprintf("unrecognized auth file format in %s", a.tokenFile)}
	}
	return CredentialInfo{Type: "token", Path: a.tokenFile, Token: text}
}

func (a *Auth) Describe() map[string]any {
	info := a.Read()
	return map[string]any{
		"path":    a.tokenFile,
		"type":    info.Type,
		"message": info.Message,
	}
}

func newAPIClient(apiBase, tailnet string, info CredentialInfo) (*tsclient.Client, error) {
	baseURL, err := url.Parse(strings.TrimRight(apiBase, "/"))
	if err != nil {
		return nil, err
	}
	if baseURL.Scheme == "" || baseURL.Host == "" {
		return nil, fmt.Errorf("invalid Tailscale API base URL %q", apiBase)
	}
	client := &tsclient.Client{
		BaseURL: baseURL,
		Tailnet: tailnet,
		HTTP:    &http.Client{Timeout: 25 * time.Second},
	}
	switch info.Type {
	case "token":
		client.APIKey = info.Token
	case "oauth":
		client.Auth = &tsclient.OAuth{
			ClientID:     info.ClientID,
			ClientSecret: info.ClientSecret,
		}
	default:
		return nil, fmt.Errorf("unrecognized credential type %q", info.Type)
	}
	return client, nil
}

func credentialKey(info CredentialInfo) string {
	return strings.Join([]string{info.Type, info.Token, info.ClientID, info.ClientSecret}, "\x00")
}

func (a *Auth) Client(force bool) (*tsclient.Client, error) {
	info := a.Read()
	switch info.Type {
	case "disabled":
		return nil, &AuthSkipped{Message: "ACL sync disabled (no tailscaleApiTokenFile)"}
	case "missing":
		return nil, &AuthSkipped{Message: fmt.Sprintf("auth file %s not found", info.Path)}
	case "error":
		if info.Message == "" {
			return nil, fmt.Errorf("invalid auth file")
		}
		return nil, errors.New(info.Message)
	case "token", "oauth":
		key := credentialKey(info)
		a.mu.Lock()
		defer a.mu.Unlock()
		if !force && a.cachedClient != nil && a.cachedKey == key {
			return a.cachedClient, nil
		}
		client, err := newAPIClient(a.apiBase, a.tailnet, info)
		if err != nil {
			return nil, err
		}
		a.cachedClient = client
		a.cachedKey = key
		return client, nil
	default:
		return nil, fmt.Errorf("unrecognized auth type %q", info.Type)
	}
}

func ValidateCredentials(apiBase, tailnet string, info CredentialInfo) error {
	client, err := newAPIClient(apiBase, tailnet, info)
	if err != nil {
		return err
	}
	_, err = client.PolicyFile().Raw(context.Background())
	return err
}

func isUnauthorized(err error) bool {
	var apiErr tsclient.APIError
	return errors.As(err, &apiErr) && apiErr.Status == http.StatusUnauthorized
}

func (a *Auth) StoreCredentials(content string) error {
	path := a.tokenFile
	if path == "" {
		return fmt.Errorf("auth file path is empty")
	}
	parent := filepath.Dir(path)
	if parent == "" {
		parent = "/var/lib/nat-derper"
	}
	parentInfo, err := os.Stat(parent)
	if err != nil {
		return err
	}
	parentStat, _ := parentInfo.Sys().(*syscall.Stat_t)
	var parentGID uint32
	if parentStat != nil {
		parentGID = parentStat.Gid
	}

	f, err := os.CreateTemp(parent, ".auth.")
	if err != nil {
		return err
	}
	tmp := f.Name()
	renamed := false
	defer func() {
		if !renamed {
			_ = os.Remove(tmp)
		}
	}()

	_ = syscall.Fchown(int(f.Fd()), -1, int(parentGID))
	mode := os.FileMode(0o600)
	if st, err := f.Stat(); err == nil {
		if s, ok := st.Sys().(*syscall.Stat_t); ok && s.Gid == parentGID {
			mode = 0o640
		}
	}
	if err := f.Chmod(mode); err != nil {
		_ = f.Close()
		return err
	}
	if _, err := f.WriteString(content); err != nil {
		_ = f.Close()
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	if err := os.Rename(tmp, path); err != nil {
		return err
	}
	renamed = true
	return nil
}
