package natderper

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"fmt"
	"log"
	"math/big"
	"os"
	"path/filepath"
	"time"
)

type Certificate struct {
	Domain   string
	CertPath string
	KeyPath  string
	Pin      string
}

type SelfSignedCertificate struct {
	Directory         string
	Domain            string
	Days              int
	RenewalNoticeDays int
}

func NewSelfSignedCertificate(directory, domain string) *SelfSignedCertificate {
	return &SelfSignedCertificate{
		Directory:         directory,
		Domain:            domain,
		Days:              365,
		RenewalNoticeDays: 30,
	}
}

func (s *SelfSignedCertificate) certPath() string {
	return filepath.Join(s.Directory, s.Domain+".crt")
}

func (s *SelfSignedCertificate) keyPath() string {
	return filepath.Join(s.Directory, s.Domain+".key")
}

func (s *SelfSignedCertificate) Ensure() (*Certificate, error) {
	if err := os.MkdirAll(s.Directory, 0o750); err != nil {
		return nil, err
	}
	certFile := s.certPath()
	keyFile := s.keyPath()

	needGen := false
	if _, err := os.Stat(certFile); err != nil {
		needGen = true
	} else if _, err := os.Stat(keyFile); err != nil {
		needGen = true
	}

	if !needGen {
		parsed, err := parseCertFile(certFile)
		if err != nil {
			needGen = true
		} else {
			if err := parsed.VerifyHostname(s.Domain); err != nil {
				needGen = true
			}
			pub, ok := parsed.PublicKey.(*ecdsa.PublicKey)
			if !ok || pub.Curve != elliptic.P521() {
				needGen = true
			}
			if !time.Now().Before(parsed.NotAfter) {
				needGen = true
			}
			if !needGen {
				notice := time.Duration(s.RenewalNoticeDays) * 24 * time.Hour
				if time.Until(parsed.NotAfter) < notice {
					log.Printf("certificate for %s expires within %d days; renew it and restart the service",
						s.Domain, s.RenewalNoticeDays)
				}
			}
		}
	}

	if needGen {
		if err := s.generate(certFile, keyFile); err != nil {
			return nil, err
		}
	}

	pin, err := hashCertFile(certFile)
	if err != nil {
		return nil, err
	}
	return &Certificate{
		Domain:   s.Domain,
		CertPath: certFile,
		KeyPath:  keyFile,
		Pin:      "sha256-raw:" + pin,
	}, nil
}

func parseCertFile(path string) (*x509.Certificate, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	block, _ := pem.Decode(data)
	if block == nil {
		return nil, fmt.Errorf("no PEM certificate in %s", path)
	}
	return x509.ParseCertificate(block.Bytes)
}

func (s *SelfSignedCertificate) generate(certFile, keyFile string) error {
	tmpdir, err := os.MkdirTemp(s.Directory, ".cert.")
	if err != nil {
		return err
	}
	defer os.RemoveAll(tmpdir)

	key, err := ecdsa.GenerateKey(elliptic.P521(), rand.Reader)
	if err != nil {
		return err
	}
	serialLimit := new(big.Int).Lsh(big.NewInt(1), 128)
	serial, err := rand.Int(rand.Reader, serialLimit)
	if err != nil {
		return err
	}
	now := time.Now()
	tmpl := x509.Certificate{
		SerialNumber:          serial,
		Subject:               pkix.Name{CommonName: s.Domain},
		NotBefore:             now,
		NotAfter:              now.Add(time.Duration(s.Days) * 24 * time.Hour),
		KeyUsage:              x509.KeyUsageDigitalSignature | x509.KeyUsageKeyEncipherment,
		ExtKeyUsage:           []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		BasicConstraintsValid: true,
		IsCA:                  false,
		DNSNames:              []string{s.Domain},
	}
	der, err := x509.CreateCertificate(rand.Reader, &tmpl, &tmpl, &key.PublicKey, key)
	if err != nil {
		return err
	}
	keyDER, err := x509.MarshalECPrivateKey(key)
	if err != nil {
		return err
	}

	crtTmp := filepath.Join(tmpdir, "cert")
	keyTmp := filepath.Join(tmpdir, "key")
	crtPEM := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der})
	keyPEM := pem.EncodeToMemory(&pem.Block{Type: "EC PRIVATE KEY", Bytes: keyDER})
	if err := os.WriteFile(keyTmp, keyPEM, 0o600); err != nil {
		return err
	}
	if err := os.Chmod(keyTmp, 0o600); err != nil {
		return err
	}
	if err := os.WriteFile(crtTmp, crtPEM, 0o644); err != nil {
		return err
	}
	if err := os.Chmod(crtTmp, 0o644); err != nil {
		return err
	}
	if err := os.Rename(crtTmp, certFile); err != nil {
		return err
	}
	if err := os.Rename(keyTmp, keyFile); err != nil {
		return err
	}
	log.Printf("generated self-signed certificate for %s", s.Domain)
	return nil
}

func hashCertFile(path string) (string, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	block, _ := pem.Decode(data)
	if block == nil {
		return "", fmt.Errorf("no PEM certificate in %s", path)
	}
	sum := sha256.Sum256(block.Bytes)
	return fmt.Sprintf("%x", sum), nil
}
