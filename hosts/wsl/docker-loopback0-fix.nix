{ ... }:
{
  # WSL2 mirrored networking + native Docker: Docker detects mirrored mode by
  # checking for an executable /usr/bin/wslinfo (moby
  # libnetwork/drivers/bridge/wsl2_linux.go). NixOS-WSL only ships
  # /bin/wslinfo -> /init, and NixOS keeps /usr/bin for environment.usrbinenv,
  # so without this symlink dockerd thinks it is not in mirrored mode and
  # installs only the raw `! -i lo ... --dport N DROP` rule for
  # 127.0.0.1-published ports. Since mirrored mode sends local loopback TCP
  # back through `loopback0` (not `lo`), the SYN is dropped and every
  # localhost-published port times out (moby#48075, moby#53382).
  flake.modules.nixos.docker-loopback0-fix =
    { config, lib, ... }:
    lib.mkIf config.virtualisation.docker.enable {
      # Same mechanism as environment.usrbinenv: create the link from the
      # activation script so it exists before systemd/dockerd start, replacing
      # it atomically.
      system.activationScripts.wslinfo = ''
        if [ -x /bin/wslinfo ]; then
          mkdir -p /usr/bin
          chmod 0755 /usr/bin
          ln -sfn /bin/wslinfo /usr/bin/.wslinfo.tmp
          mv /usr/bin/.wslinfo.tmp /usr/bin/wslinfo
        fi
      '';

      # loopback0 is renamed into existence by hv_netvsc during boot and can
      # appear after dockerd started; dockerd samples the WSL2 mirrored flag
      # only once at startup (moby#53382), so wait for the device first.
      systemd.services.docker = {
        wants = [ "sys-subsystem-net-devices-loopback0.device" ];
        after = [ "sys-subsystem-net-devices-loopback0.device" ];
      };
    };
}
