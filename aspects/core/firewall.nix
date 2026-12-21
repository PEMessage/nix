# Firewall policy shared by every NixOS host: the nftables backend plus a
# declarative "allow inbound to this systemd service" option.
#
# Linux has no per-executable match in the packet path, so "allow this program"
# is expressed through the service's cgroup: nftables' `socket cgroupv2` looks
# up the socket and matches its cgroup ID. It works in the input hook
# (kernel >= 5.15.35) and does not care which port the service binds, unlike
# opening a port by number. The ID changes whenever a service starts, so
# systemd's `NFTSet=` maintains the set: it adds the unit's cgroup ID when the
# unit is realized and removes it when the unit goes away.
#
# systemd rejects table names containing `-`, so the set cannot live in NixOS's
# `nixos-fw` table. It gets its own table in `networking.nftables.ruleset`
# (not `.tables`, which NixOS deletes and recreates on every reload and would
# thereby throw away the systemd-maintained set). The reload-safe two-step
# definition below flushes only the rule chain, preserving set elements. Since
# `nixos-fw` is a separate table and still drops unmarked packets, the match is
# handed over with a mark bit (OR-ed in, so existing marks are preserved).
{ ... }:
{
  flake.aspects.firewall.nixos =
    { config, lib, ... }:
    let
      cfg = config.networking.firewall.allowedSystemdServices;
      table = "systemd_fw";
      set = "allowed_cgroups";
      mark = "0x40000000";
    in
    {
      options.networking.firewall.allowedSystemdServices = lib.mkOption {
        type = lib.types.listOf (lib.types.strMatching "[A-Za-z0-9@_.-]+");
        default = [ ];
        example = [ "tailscale-derper" ];
        description = ''
          Names of `systemd.services` entries whose inbound TCP and UDP sockets
          may accept connections, regardless of port. Services must stay in the
          default `system.slice` (where their cgroup is at level 2); units in a
          custom slice need a manual rule with the matching cgroup level.
        '';
      };

      config = lib.mkMerge [
        {
          # One firewall backend everywhere. This also blacklists the ip_tables
          # kernel module, so nothing may rely on iptables anymore.
          networking.nftables.enable = true;
        }

        (lib.mkIf (cfg != [ ]) {
          assertions = [
            {
              assertion = !config.networking.nftables.flushRuleset;
              message = "networking.firewall.allowedSystemdServices: networking.nftables.flushRuleset would wipe the systemd-managed cgroup set on every nftables reload.";
            }
          ] ++ map (name: {
            assertion = builtins.hasAttr name config.systemd.services;
            message = "networking.firewall.allowedSystemdServices: systemd service '${name}' does not exist.";
          }) cfg;

          # Defining `ruleset` normally makes NixOS default flushRuleset to
          # true; that would delete the systemd-managed table/set on reload.
          networking.nftables.flushRuleset = false;

          networking.nftables.ruleset = ''
            table inet ${table} {
              set ${set} {
                type cgroupsv2
              }

              chain input_mark {
                type filter hook input priority filter - 10; policy accept;
              }
            }

            flush chain inet ${table} input_mark

            table inet ${table} {
              chain input_mark {
                meta l4proto { tcp, udp } socket cgroupv2 level 2 @${set} meta mark set meta mark | ${mark}
              }
            }
          '';

          networking.firewall.extraInputRules = ''
            meta mark & ${mark} != 0 accept
          '';

          systemd.services = lib.genAttrs cfg (name: {
            after = [ "nftables.service" ];
            serviceConfig.NFTSet = "cgroup:inet:${table}:${set}";
          });

          # The ruleset check runs under LKL in a build sandbox without cgroup2
          # mounted, so `socket cgroupv2` cannot be constructed there. Strip the
          # match only from the check copy; the installed ruleset keeps it.
          networking.nftables.preCheckRuleset = ''
            sed -i -E 's/socket cgroupv2 level 2 ("[^"]*"|@[[:alnum:]_]+)//g' ruleset.conf
          '';
        })
      ];
    };
}
