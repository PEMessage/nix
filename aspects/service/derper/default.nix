# Self-hosted Tailscale DERP relay reachable by bare public IP.
#
# derper self-signs an IP-SAN certificate when `-hostname` is an IP. Pin the
# printed CertName in the tailnet ACL derpMap (use `derper-map-print`).
#
# Host IP and port are read at runtime from root-only files (typically
# sops-nix secrets) so they never appear in git. The same port is used for
# DERP/TCP and STUN/UDP.
{ ... }:
{
  flake.aspects.derper.nixos =
    { config, lib, pkgs, ... }:
    let
      cfg = config.services.ipDerper;
      derper = lib.getExe' config.services.tailscale.package.derper "derper";

      start = pkgs.writeShellScript "tailscale-derper-start" ''
        set -euo pipefail
        host="$(tr -d '\r\n' < "$CREDENTIALS_DIRECTORY/derper-host")"
        port="$(tr -d '[:space:]' < "$CREDENTIALS_DIRECTORY/derper-port")"
        exec ${derper} \
          -a ":$port" \
          -c /var/lib/derper/derper.key \
          -certmode manual \
          -certdir /var/lib/derper/certs \
          -http-port -1 \
          -stun-port "$port" \
          -verify-clients \
          -hostname "$host"
      '';
    in
    {
      options.services.ipDerper = {
        enable = lib.mkEnableOption "IP-only Tailscale DERP relay";

        hostFile = lib.mkOption {
          type = lib.types.str;
          description = "File containing the public IP/hostname for `-hostname`.";
        };

        portFile = lib.mkOption {
          type = lib.types.str;
          description = "File containing the DERP/TCP and STUN/UDP port.";
        };
      };

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [
          (pkgs.writeShellScriptBin "derper-map-print" (
            builtins.readFile ./_script/derper-map-print
          ))
        ];

        assertions = [
          {
            assertion = config.services.tailscale.enable;
            message = "services.ipDerper requires services.tailscale.enable = true (-verify-clients).";
          }
        ];

        systemd.services.tailscale-derper = {
          description = "Tailscale DERP relay (IP-only, self-signed)";
          wantedBy = [ "multi-user.target" ];
          after = [ "network-online.target" "tailscaled.service" ];
          wants = [ "network-online.target" "tailscaled.service" ];
          serviceConfig = {
            ExecStart = "${start}";
            LoadCredential = [
              "derper-host:${cfg.hostFile}"
              "derper-port:${cfg.portFile}"
            ];
            DynamicUser = true;
            StateDirectory = "derper";
            Restart = "always";
            RestartSec = "5sec";
            Type = "simple";

            # Same sandboxing as nixos/modules/services/networking/tailscale-derper.nix.
            CapabilityBoundingSet = [ "" ];
            DeviceAllow = null;
            LockPersonality = true;
            NoNewPrivileges = true;
            MemoryDenyWriteExecute = true;
            PrivateDevices = true;
            PrivateUsers = true;
            ProcSubset = "pid";
            ProtectClock = true;
            ProtectControlGroups = true;
            ProtectHostname = true;
            ProtectKernelLogs = true;
            ProtectKernelModules = true;
            ProtectKernelTunables = true;
            ProtectProc = "invisible";
            RestrictAddressFamilies = [
              "AF_INET"
              "AF_INET6"
              "AF_UNIX"
            ];
            RestrictNamespaces = true;
            RestrictRealtime = true;
            SystemCallArchitectures = "native";
            SystemCallFilter = [ "@system-service" ];
          };
        };

        networking.firewall.extraCommands = ''
          derper_port="$(tr -d '[:space:]' < ${lib.escapeShellArg cfg.portFile})"
          ip46tables -A nixos-fw -p tcp --dport "$derper_port" -j nixos-fw-accept
          ip46tables -A nixos-fw -p udp --dport "$derper_port" -j nixos-fw-accept
        '';

        systemd.services.firewall.after = [ "sops-install-secrets.service" ];
      };
    };
}
