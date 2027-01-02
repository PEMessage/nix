{ inputs, config, ... }:
{
  # Host-specific NixOS module: remote access + host-pinned network tweaks.
  # Defined here (not in _nixos/configuration.nix) so that file only holds
  # rarely-changing machine facts (boot loader, hostname, locale, stateVersion).
  # The host imports it below, i.e. it enables itself.
  flake.modules.nixos."host.wks-revo" = { ... }: {
    imports = [
      config.flake.modules.nixos.tailscale-lan-subnet
      config.flake.modules.nixos.nat_derper
      config.flake.modules.nixos.kernel
      config.flake.modules.nixos.panelctl
      config.flake.modules.nixos.ha-bridge
      config.flake.modules.nixos.honkai-star-rail
      config.flake.modules.nixos.guesthouse
      config.flake.modules.nixos.guesthouse-win11-amd-gpu
    ];

    # Host-level DRM guards for the AMD DP AUX I2C error path. A partial AUX
    # write can report a status byte larger than the requested transfer size;
    # dm_dp_aux_transfer() trusts it as a byte count, drm_dp_i2c_drain_msg()
    # subtracts it from size_t msg.size, and the resulting huge value makes
    # drm_dp_i2c_do_msg() divide by zero. These are not monitor-toggle-only,
    # so they live with the host rather than in the monitor-toggle aspect.
    #
    # Both files compile into loadable modules (CONFIG_DRM_AMDGPU=m,
    # CONFIG_DRM_DISPLAY_HELPER=m), so they are rebuilt as standalone modules
    # instead of via `boot.kernelPatches`; that keeps the kernel package and
    # the other modules cached (see aspects/core/kernel.nix). A patch that
    # touches built-in code has to go back to `boot.kernelPatches`.
    boot.kernelModulePatches = [
      {
        module = "drivers/gpu/drm/display";
        patches = [ ./patches/0001-drm-dp-guard-i2c-drain-underflow.patch ];
      }
      {
        module = "drivers/gpu/drm/amd/amdgpu";
        patches = [ ./patches/0002-drm-amdgpu-validate-partial-aux-write.patch ];
      }
    ];

    # Tailscale LAN subnet router + FakeHTTP + BBR (see the
    # tailscale-lan-subnet aspect).
    services.tailscaleLanSubnet = {
      enable = true;
      interface = "enp3s0";
    };

    # NAT-traversing DERP relay (this LAN has no public IP on the host).
    services.natDerper = {
      enable = true;
      authUsers = [ "pem" ];
    };

    services.openssh.enable = true;

    # Receive a remote microphone as a normal PipeWire source. The sender
    # streams VBAN (stream name "mic", UDP 6980) here. PipeWire's vban-recv
    # binds INADDR_ANY for unicast packets regardless of source.ip, so the
    # LAN-only restriction lives in nftables.
    services.pipewire.extraConfig.pipewire."10-vban-mic" = {
      "context.modules" = [
        {
          name = "libpipewire-module-vban-recv";
          args = {
            "source.port" = 6980;
            "sess.latency.msec" = 10;
            "stream.props" = {
              "media.class" = "Audio/Source";
              "node.name" = "vban-mic";
              "node.description" = "VBAN Virtual Mic";
            };
            "stream.rules" = [
              {
                matches = [ { "sess.name" = "mic"; } ];
                actions."create-stream" = { };
              }
            ];
          };
        }
      ];
    };

    networking.firewall.extraInputRules = ''
      ip saddr 192.168.0.0/16 udp dport 6980 accept
      ip saddr != 192.168.0.0/16 udp dport 6980 reject
    '';

    programs.mosh = {
      enable = true;
      openFirewall = true;
    };

    # Bluetooth (this is the only host with radio hardware).
    hardware.bluetooth = {
      enable = true;
      powerOnBoot = true;
    };

    # Dux battery widget and control-center power profile.
    services.upower.enable = true;
    services.power-profiles-daemon.enable = true;

    # Pull in this host's home-manager module (per-user app config).
    home-manager.sharedModules = [ config.flake.modules.homeManager."host.wks-revo" ];
  };

  # Host-specific home-manager module: per-user app config for this host.
  flake.modules.homeManager."host.wks-revo" = { ... }: {
    imports = [ config.flake.modules.homeManager.waynergy ];

    home.stateVersion = "26.05";

    # Waynergy Synergy client (aspect app/waynergy).
    waynergy = {
      enable = true;
      host = "192.168.123.74";
    };
  };

  flake.nixosConfigurations.wks-revo = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    specialArgs = { inherit inputs; };
    modules = [
      ./_nixos/configuration.nix
      config.flake.modules.nixos."host.wks-revo"
      config.flake.modules.nixos."user.pem"
      config.flake.modules.nixos.desktop
      config.flake.modules.nixos.desktop-extra
      config.flake.modules.nixos.vinput
    ];
  };
}
