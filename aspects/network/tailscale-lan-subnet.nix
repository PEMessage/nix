# Tailscale LAN subnet router, with FakeHTTP + BBR tuning for throttled
# networks:
#   1. FakeHTTP  - obfuscates TCP as HTTP so the ISP's whitelist upload throttle
#                  stops dropping the DERP connection (TCP).
#   2. BBR + fq + larger buffers - mitigates DERP's TCP-over-TCP cwnd collapse.
#
# Enable per host, e.g. in a host aspect or configuration.nix:
#   services.tailscaleLanSubnet = { enable = true; interface = "enp3s0"; };
{ ... }:
{
  flake.aspects.tailscale-lan-subnet.nixos =
    { config, lib, pkgs, ... }:
    let
      cfg = config.services.tailscaleLanSubnet;
    in
    {
      options.services.tailscaleLanSubnet = {
        enable = lib.mkEnableOption "Tailscale LAN subnet router + FakeHTTP + BBR";

        interface = lib.mkOption {
          type = lib.types.str;
          example = "enp3s0";
          description = "Physical network interface that FakeHTTP operates on.";
        };

        fakeHost = lib.mkOption {
          type = lib.types.str;
          default = "test.ustc.edu.cn";
          description = "Whitelisted Host header FakeHTTP fakes, to bypass ISP upstream throttling.";
        };
      };

      config = lib.mkIf cfg.enable {
        # BBR + fq + bigger TCP buffers: the main fix for TCP-over-TCP over DERP.
        boot.kernelModules = [
          "tcp_bbr"
          "nfnetlink_queue"
        ];
        boot.kernel.sysctl = {
          "net.core.default_qdisc" = "fq";
          "net.ipv4.tcp_congestion_control" = "bbr";
          "net.core.rmem_max" = 67108864;
          "net.core.wmem_max" = 67108864;
          "net.ipv4.tcp_rmem" = "4096 87380 67108864";
          "net.ipv4.tcp_wmem" = "4096 65536 67108864";
          "net.ipv4.tcp_mtu_probing" = 1;
          "net.ipv4.tcp_slow_start_after_idle" = 0;
        };

        # Start after FakeHTTP so TCP handshakes already get the HTTP disguise.
        systemd.services.tailscaled = {
          environment.TS_DEBUG_ALWAYS_USE_DERP = "1";
          after = [ "fakehttp.service" ];
          wants = [ "fakehttp.service" ];
        };

        # Subnet router (forward LAN <-> tailnet). Manual, once, then approve the
        # route in the admin console:
        #   sudo tailscale set --advertise-routes=192.168.123.0/24 --snat-subnet-routes=false
        # LAN devices without Tailscale: route 100.64.0.0/10 via this host's LAN IP.
        services.tailscale.useRoutingFeatures = "server";

        # LAN clients reach *other* 100.x via table 52 (routed, so forwarded by
        # ts-forward), but one for this host's own tailscale IP is delivered
        # locally: it enters INPUT on the LAN NIC and dies in nixos-fw, because
        # only ts-input's `iifname tailscale0` accept would let it through. No LAN
        # prefix needed: INPUT sees local deliveries only, and peers are routed,
        # so `ip daddr 100.64.0.0/10` here can only be one of our own tailnet addresses.
        networking.firewall.extraInputRules = ''
          iifname != "${config.services.tailscale.interfaceName}" ip daddr 100.64.0.0/10 accept
        '';

        # FakeHTTP: disguise TCP as HTTP (needs root + nfnetlink_queue + nftables).
        systemd.services.fakehttp = {
          description = "FakeHTTP (obfuscate TCP as HTTP to bypass ISP throttling)";
          wantedBy = [ "multi-user.target" ];
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          path = [
            pkgs.nftables
            pkgs.kmod
          ];
          serviceConfig = {
            # No `-z`: FakeHTTP uses nft by default, and iptables is
            # unavailable while the ip_tables module is blacklisted.
            ExecStart = "${pkgs.fakehttp}/bin/fakehttp -4 -i ${cfg.interface} -h ${cfg.fakeHost}";
            Restart = "always";
            RestartSec = "3s";
          };
        };
      };
    };
}
