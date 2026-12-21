# nat_derper

Minimal NAT-traversing Tailscale DERP relay. Independent of
`aspects/service/derper`, which targets a host with its own fixed public IP.

## Design (one process, one service, one state file)

`nat-derper.service` runs one Python supervisor (`nat-derper run`) which:

1. Creates/reuses a self-signed ECDSA P-521 **DNS-name** certificate in
   `/var/lib/nat-derper/certs/` (an existing cert with another curve is
   regenerated). Clients verify it by pinning
   `CertName: "sha256-raw:<cert DER SHA256>"`; it is **not** tied to the WAN IP.
2. Maintains a TCP+UDP router mapping for `port` using **NAT-PMP**
   (`natpmpc`), with a 1800s lease renewed every 300s and re-reading the
   router's public IPv4 from the NAT-PMP response.
3. Starts `derper` as a child process listening on the same TCP+UDP port with
   `-verify-clients`.
4. When an auth file exists at `/var/lib/nat-derper/tailscale-api-token`,
   automatically syncs the current node into the tailnet ACL `derpMap`
   whenever IPv4, ports, or certificate hash change. The node name, region
   code, and region name all use the hostname. Existing ACL entries are
   identified by `HostName` (stable across certificate renewals); if absent,
   the custom region ID picks the smallest unused value in 900-999. Thus
   multiple hosts can coexist in one tailnet. Uses ETag `If-Match`, skips
   the POST when the node is already up to date, and does not poll the API
   while nothing changed.
5. Writes `/run/nat-derper/state.json`; `nat-derper map` prints the derpMap
   node and `nat-derper status` prints the full state (including auth and ACL
   sync status).

Why no NAT1 proxy: the TCP/UDP STUN-port-reuse proxy is a lot of moving parts
(extra internal port, HTTP keepalive, TCP/UDP forwarding) and only works on
true full-cone NAT1. Router mapping (NAT-PMP) is simpler and already works
on this network; UPnP is intentionally not implemented. If a future network
needs UPnP or is NAT1-only, add a separate helper, not more branches here.

## Code layout

Single file `_script/nat-derper`, organized into sections:

Generic, business-agnostic components:

- process runner / managed child process
- atomic, thread-safe JSON state file
- local port availability / random port picker
- self-signed ECDSA certificate manager
- network detection + NAT-PMP port mapping and monitor
- OAuth2 client-credentials token cache
- Tailscale API client and credential file handling
- HuJSON round-trip via the small Go helper in `_script/hujson-patch/`
  (official `github.com/tailscale/hujson` Patch API: comments and trailing
  commas are preserved; formatting is normalized with hujson Format)

Business layer and composition:

- DERP node model, ACL derpMap merge, derper invocation
- `NatDerperService` composes certificate, port mapping monitor, ACL sync
  worker and the derper child process
- `run` / `status` / `map` / `login` CLI commands

## Setup

Host config:

```nix
services.natDerper = {
  enable = true;
  authUsers = [ "pem" ]; # users allowed to run `nat-derper login` without sudo
};
```

The service itself always runs as the dedicated unprivileged `nat-derper`
system user (and group). `authUsers` are only added to the `nat-derper` group:
the state directory is group-writable (`0770`), and `nat-derper login` writes
the auth file as `0640 <your-user>:nat-derper`, so the service can read it but
your login user (not the service) owns the credential. The service remains
sandboxed with `ProtectHome=true`, `ProtectSystem=full`, no capabilities, and
cannot modify files in your home.

Options: `hostname` (certificate SNI, default `derp.<hostname>.internal`),
`nodeName` (ACL node/RegionCode/RegionName, default `networking.hostName`;
passed to the service as `--node-name`), `port` (default `null` = random free
high port in 30000-32767 per service start, published via the ACL sync; set a
number to pin it), `authUsers` (default `[]`), `tailscaleApiTokenFile`
(default `/var/lib/nat-derper/tailscale-api-token`, set `null` to disable ACL
sync). Region ID is allocated automatically (smallest unused 900-999, or the
existing region if an ACL node with the same `HostName` exists).

Ingress is allowed per service via
`networking.firewall.allowedSystemdServices = [ "nat-derper" ]`: the
`nat-derper.service` socket cgroup is matched in nftables (systemd maintains
the cgroup set via `NFTSet`). No port or port range is opened, so both the
random port and a pinned `port` work the same way.

After the first switch, a shell that was already logged in needs its new
`nat-derper` group membership refreshed once: log out/in, or run `newgrp
nat-derper`. Without `authUsers`, run `nat-derper login` with sudo once.

```sh
sudo nixos-rebuild switch --flake .#wks-revo
nat-derper login
```

`nat-derper login` opens the relevant Tailscale admin page (if a desktop
session is available; `--no-browser` to skip), prompts for the credential with
hidden input, validates it against the policy API, and writes the file with
mode 600. The running service picks it up automatically within 30 seconds.

Tailscale's management API does **not** have a browser/device OAuth login flow
like `gh auth login`; automation credentials are created once in the admin
console. The helper supports both:

- default: API access token (`tskey-api-...`) from
  `https://login.tailscale.com/admin/settings/keys`
- `nat-derper login --oauth`: OAuth client ID + secret from
  `https://login.tailscale.com/admin/settings/oauth` (create the client with
  `policy_file` scope). The supervisor exchanges client credentials for an
  access token and refreshes it automatically before expiry / on HTTP 401.

The auth file can contain either a plain API token or OAuth client credentials
as JSON; `nat-derper status` reports which type is configured.

## Commands

```sh
nat-derper status   # full state JSON: readiness, public IP, mapping, auth, ACL sync
nat-derper map      # compact DERP node JSON for the ACL derpMap
nat-derper login    # guided API-token setup
nat-derper login --oauth
systemctl status nat-derper
journalctl -u nat-derper
```

Notes:

- The service runs unprivileged (no root, no capabilities); ingress is opened
  declaratively via the firewall's service-cgroup rule, not by the service
  itself. Root is only needed for the normal `nixos-rebuild switch`.
- Clients dial `IPv4` from the derpMap; `HostName` is only TLS SNI/cert name,
  so no public DNS/DDNS record is needed.
- Tailscale ACL update reads and posts HuJSON (`Accept`/`Content-Type:
  application/hujson`); the Go helper patches only the `derpMap` entry with
  the official `tailscale/hujson` Patch API, preserving comments in the rest
  of the policy (formatting is normalized to HuJSON canonical style).
- If the certificate is regenerated (expired / hostname changed), `nat-derper`
  restarts and the new `CertName` is synced automatically.
