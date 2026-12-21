# Minimal NAT-traversing Tailscale DERP relay (one service, one state file).
#
# Design:
#   - The host has no public IP; the LAN router owns the public IPv4.
#   - One supervisor process (`nat-derper run`) owns everything:
#       * self-signed DNS-name certificate, pinned via CertName = sha256-raw:...
#       * router mapping: NAT-PMP (natpmpc)
#       * derper child process on the same TCP+UDP port
#       * ACL derpMap sync via the Tailscale API when IPv4/ports/cert change
#   - Clients dial the derpMap IPv4 field; HostName is only the TLS SNI/cert
#     name and needs no DNS record. Only IPv4/ports in the ACL ever change.
#
# This aspect is independent of `aspects/service/derper` (fixed public IP).
{ ... }:
{
  flake.aspects.nat_derper.nixos =
    { config, lib, pkgs, ... }:
    let
      cfg = config.services.natDerper;
      portMin = 30000;
      portMax = 32767;

      hujsonPatch = pkgs.buildGoModule {
        pname = "nat-derper-hujson-patch";
        version = "0.1.0";
        src = ./_script/hujson-patch;
        proxyVendor = true;
        vendorHash = "sha256-UewGxn1P05Eup6yE3Dwm3s0ujKL3NUDA4Fhz3+9NNVI=";
      };

      tool = pkgs.writeShellScriptBin "nat-derper" ''
        export PYTHONDONTWRITEBYTECODE=1
        export NAT_DERPER_HUJSON_PATCH_BIN="${hujsonPatch}/bin/hujson-patch"
        exec ${pkgs.python3}/bin/python3 ${./_script/nat-derper} "$@"
      '';
    in
    {
      options.services.natDerper = {
        enable = lib.mkEnableOption "NAT-traversing Tailscale DERP relay";

        hostname = lib.mkOption {
          type = lib.types.str;
          default = "derp.${config.networking.hostName}.internal";
          description = ''
            Stable TLS SNI / certificate DNS name. It does not need a public
            DNS record because clients dial the derpMap IPv4 field directly.
          '';
        };

        port = lib.mkOption {
          type = lib.types.nullOr lib.types.port;
          default = null;
          example = 23456;
          description = ''
            Fixed public TCP/UDP port for DERP and STUN. The default `null`
            picks a random free high port from 30000-32767 on every service
            start; the chosen port is published into the ACL derpMap by the
            automatic sync. Set a number only if you want to pin it.
          '';
        };

        nodeName = lib.mkOption {
          type = lib.types.str;
          default = config.networking.hostName;
          description = ''
            ACL derpMap node `Name` (also used for `RegionCode`/`RegionName`).
            Defaults to the hostname so several hosts can share one tailnet
            without colliding; passed to `nat-derper run --node-name`.
          '';
        };

        authUsers = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [ "pem" ];
          description = ''
            Existing login users allowed to write the auth file via
            `nat-derper login`. They are added to the `nat-derper` group and
            can write the state directory; the service itself still runs as
            the isolated `nat-derper` system user.
          '';
        };

        tailscaleApiTokenFile = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = "/var/lib/nat-derper/tailscale-api-token";
          example = "/run/secrets/tailscale-api-token";
          description = ''
            Root/service-readable file containing a Tailscale API access token
            (tskey-api-...). When present, the supervisor automatically syncs
            this node into the tailnet ACL derpMap whenever IPv4/ports/cert
            change. Set to null to disable ACL sync (use `nat-derper map`).
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = config.services.tailscale.enable;
            message = "services.natDerper requires services.tailscale.enable = true (-verify-clients).";
          }
          {
            assertion = builtins.match "[A-Za-z0-9.-]+" cfg.hostname != null;
            message = "services.natDerper.hostname must contain only letters, digits, dots, and dashes.";
          }
        ]
        ++ map (u: {
          assertion = config.users.users ? ${u};
          message = "services.natDerper.authUsers entry ${u} must be an existing user.";
        }) cfg.authUsers;

        users.groups.nat-derper = { };
        users.users = lib.mkMerge (
          [
            {
              nat-derper = {
                isSystemUser = true;
                group = "nat-derper";
                description = "NAT DERP relay";
                home = "/var/lib/nat-derper";
              };
            }
          ]
          ++ map (u: {
            ${u} = {
              extraGroups = [ "nat-derper" ];
            };
          }) cfg.authUsers
        );

        # Ingress is allowed by matching the nat-derper.service socket cgroup
        # rather than opening a port/range: whichever port the supervisor picks
        # (random or pinned), the socket belongs to this service.
        networking.firewall.allowedSystemdServices = [ "nat-derper" ];

        environment.systemPackages = [ tool ];

        systemd.services.nat-derper = {
          description = "NAT-traversing Tailscale DERP relay";
          wantedBy = [ "multi-user.target" ];
          after = [ "network-online.target" "tailscaled.service" ];
          wants = [ "network-online.target" "tailscaled.service" ];
          path = [
            pkgs.python3
            pkgs.libnatpmp
            pkgs.iproute2
            pkgs.openssl
            pkgs.coreutils
          ];
          environment = {
            NAT_DERPER_HOSTNAME = cfg.hostname;
            NAT_DERPER_PORT = if cfg.port == null then "0" else toString cfg.port;
            NAT_DERPER_PORT_MIN = toString portMin;
            NAT_DERPER_PORT_MAX = toString portMax;
            NAT_DERPER_RUNTIME_DIR = "/run/nat-derper";
            NAT_DERPER_DATA_DIR = "/var/lib/nat-derper";
            NAT_DERPER_STATE_FILE = "/run/nat-derper/state.json";
            NAT_DERPER_TOKEN_FILE = if cfg.tailscaleApiTokenFile == null then "" else cfg.tailscaleApiTokenFile;
            NAT_DERPER_BIN = lib.getExe' config.services.tailscale.package.derper "derper";
            SSL_CERT_FILE = "/etc/ssl/certs/ca-bundle.crt";
          };
          serviceConfig = {
            Type = "simple";
            ExecStart = "${tool}/bin/nat-derper run --node-name ${lib.escapeShellArg cfg.nodeName}";
            User = "nat-derper";
            Group = "nat-derper";
            StateDirectory = "nat-derper";
            # Group-writable so authUsers can drop the auth file; service stays
            # owned by the isolated nat-derper user.
            StateDirectoryMode = "0770";
            RuntimeDirectory = "nat-derper";
            RuntimeDirectoryMode = "0755";
            Restart = "always";
            RestartSec = "5sec";

            CapabilityBoundingSet = [ "" ];
            DeviceAllow = null;
            LockPersonality = true;
            NoNewPrivileges = true;
            MemoryDenyWriteExecute = true;
            PrivateDevices = true;
            PrivateTmp = true;
            ProcSubset = "pid";
            ProtectClock = true;
            ProtectControlGroups = true;
            ProtectHome = true;
            ProtectHostname = true;
            ProtectKernelLogs = true;
            ProtectKernelModules = true;
            ProtectKernelTunables = true;
            ProtectProc = "invisible";
            ProtectSystem = "full";
            RestrictAddressFamilies = [
              "AF_INET"
              "AF_INET6"
              "AF_UNIX"
              "AF_NETLINK"
            ];
            RestrictNamespaces = true;
            RestrictRealtime = true;
            SystemCallArchitectures = "native";
            SystemCallFilter = [ "@system-service" ];
          };
        };
      };
    };
}
