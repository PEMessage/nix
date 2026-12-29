# Machine facts for vm-opal: only rarely-changing things live here: boot
# loader, hostname, locale, stateVersion. Volatile config (VM integration,
# remote access, network) lives in the host module in ../default.nix.
{ modulesPath, ... }:
{
  imports = [
    # Turn off docs/default helper packages (perl, rsync, strace, logrotate,
    # command-not-found, ...) that a minimal headless VM does not need.
    (modulesPath + "/profiles/minimal.nix")
    ./hardware-configuration.nix
  ];

  # Standard UEFI boot for images built by the NixOS image module
  # (`--image-variant raw-efi` / `qemu-efi`).
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.hostName = "vm-opal";

  time.timeZone = "Asia/Shanghai";
  i18n.defaultLocale = "en_US.UTF-8";

  system.stateVersion = "26.05";
}
