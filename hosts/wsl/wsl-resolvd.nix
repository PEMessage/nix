{ ... }:
{
  flake.modules.nixos.wsl-resolvd = { config, lib, pkgs, ... }: {
    wsl.wslConf.network.generateResolvConf = false;
    services.resolved.enable = true;

    # resolvconf's default attempts `systemctl try-restart --no-block
    # nscd.service` on every resolv.conf update; with nsncd (which does
    # not cache) this is unnecessary and rapid NetworkManager IPv6 updates
    # can trip nscd's start limit (systemd 262). Neutralize it.
    networking.resolvconf.extraConfig = lib.optionalString config.services.nscd.enableNsncd ''
      libc_restart='true'
    '';

    systemd.services.wsl-resolv-conf = {
      description = "Import WSL /mnt/wsl/resolv.conf into systemd-resolved";
      wantedBy = [ "multi-user.target" ];
      wants = [ "systemd-resolved.service" ];
      after = [ "systemd-resolved.service" ];
      unitConfig.ConditionPathExists = "/mnt/wsl/resolv.conf";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = pkgs.writeShellScript "wsl-resolv-conf" ''
          set -euo pipefail
          ${pkgs.coreutils}/bin/install -d -m 0755 /run/systemd/resolved.conf.d
          ${pkgs.gawk}/bin/awk '
            $1 == "nameserver" { ns = ns (ns == "" ? "" : " ") $2 }
            $1 == "search" || $1 == "domain" {
              for (i = 2; i <= NF; i++) sd = sd (sd == "" ? "" : " ") $i
            }
            END {
              print "[Resolve]"
              if (ns != "") print "DNS=" ns
              if (sd != "") print "Domains=" sd
            }
          ' /mnt/wsl/resolv.conf > /run/systemd/resolved.conf.d/wsl.conf
          ${config.systemd.package}/bin/systemctl try-reload-or-restart systemd-resolved.service
        '';
      };
    };

    # Re-run the import whenever WSL regenerates the file.
    systemd.paths.wsl-resolv-conf = {
      wantedBy = [ "multi-user.target" ];
      pathConfig.PathChanged = [ "/mnt/wsl/resolv.conf" ];
    };
  };
}
