{ inputs, config, ... }@args:
{
  flake.modules.nixos."host.wsl" = { config, pkgs, ... }: {
    imports = [
      inputs.wsl-binder.nixosModules.default
      args.config.flake.modules.nixos.wsl-resolvd
      args.config.flake.modules.nixos.docker-loopback0-fix
    ];

    # WSL mirrored networking policy-routes 127.0.0.1 through loopback0 and
    # back into the distro (microsoft/WSL#14063, still open). NixOS's firewall
    # only trusts `lo` by default, so localhost connections arrive as new
    # inbound traffic on an untrusted interface and get dropped (breaks
    # opencode's client->service link, local DNS resolvers, etc.).
    #
    # Upstream NixOS-WSL never handled this: modules/systemd/default.nix masks
    # systemd.services.firewall.enable (inherited from the 2019 initial commit,
    # when WSL was NAT-only and firewall.service was the iptables backend) and
    # it has no loopback0 trust. That mask hid the problem only while the
    # iptables backend was in use; enabling networking.nftables moves the rules
    # to nftables.service, which is not masked, so the default
    # networking.firewall.enable = true actually takes effect. Trust loopback0
    # explicitly until WSL/NixOS-WSL handles it upstream.
    networking.firewall.trustedInterfaces = [ "loopback0" ];

    time.timeZone = "Asia/Shanghai";

    # Out-of-tree binder for Microsoft's kernel; loads via modprobe's `install`
    # rule straight from the store, so /lib/modules is never touched.
    services.wsl-binder.enable = true;

    wsl.useWindowsDriver = true;

    # USB devices reach WSL through usbipd, and this module is also the only
    # thing that turns services.udev back on (WSL defaults it off, there is no
    # hardware to probe). Without it no udev rules are generated at all, so the
    # adb rule in the android-tools aspect would never run.
    wsl.usbip.enable = true;

    # The device attached here advertises its adb function as ff/ff/ff.
    programs.android-tools.vendorUsb = true;

    # Foreign binaries (the host's nvidia-smi, vendor CUDA wheels, ...) go
    # through nix-ld, and NIX_LD_LIBRARY_PATH is the only library path they
    # consult. Expose the Windows driver libs there instead of polluting the
    # global LD_LIBRARY_PATH: Nix-built programs already find them in
    # /run/opengl-driver via hardware.graphics.extraPackages above.
    programs.nix-ld.libraries = [ config.wsl.wslLib ];

  };

  # Every WSL distro shares the one NixOS-WSL machine config above; the
  # per-host module only pins the hostname, so several distros can be
  # registered side by side and each rebuilt with `--flake .#<host>`.
  flake.modules.nixos."host.wsl-coal" = { lib, ... }: {
    networking.hostName = "wsl-coal";
    system.stateVersion = lib.mkForce "26.05";
    home-manager.sharedModules = [ config.flake.modules.homeManager."host.wsl-coal" ];
  };

  flake.modules.nixos."host.wsl-beryl" = { lib, ... }@nixos: {
    networking.hostName = "wsl-beryl";
    system.stateVersion = lib.mkForce "26.05";

    home-manager.sharedModules = [ config.flake.modules.homeManager."host.wsl-beryl" ];
    systemd.services.tailscaled = {
      environment.TS_DEBUG_ALWAYS_USE_DERP = "1";
    };

    # Docker GPU access on WSL: the driver comes from the Windows host, so use
    # CDI's WSL discovery (driver store + /dev/dxg) and a stub "driver" package
    # instead of nvidia_x11, which would try to build a kernel module for a
    # kernel WSL does not use.
    hardware.nvidia.package = nixos.config.wsl.wslLib;
    hardware.nvidia-container-toolkit = {
      enable = true;
      discovery-mode = "wsl";
      suppressNvidiaDriverAssertion = true;
      mount-nvidia-executables = false;
      mount-nvidia-docker-1-directories = false;
    };
  };

  flake.modules.homeManager."host.wsl-coal" = { ... }: {
    home.stateVersion = "26.05";
  };

  flake.modules.homeManager."host.wsl-beryl" = { ... }: {
    home.stateVersion = "26.05";
  };

  flake.nixosConfigurations.wsl-coal = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    specialArgs = { inherit inputs; };
    modules = [
      ./_nixos/configuration.nix
      config.flake.modules.nixos."host.wsl"
      config.flake.modules.nixos."host.wsl-coal"
      config.flake.modules.nixos.desktop
      config.flake.modules.nixos."user.nixos"
    ];
  };

  flake.nixosConfigurations.wsl-beryl = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    specialArgs = { inherit inputs; };
    modules = [
      ./_nixos/configuration.nix
      config.flake.modules.nixos."host.wsl"
      config.flake.modules.nixos."host.wsl-beryl"
      config.flake.modules.nixos.desktop
      config.flake.modules.nixos."user.nixos"
    ];
  };
}
