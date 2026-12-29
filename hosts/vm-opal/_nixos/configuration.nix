# Machine facts for vm-opal: only rarely-changing things live here: boot
# loader, hostname, locale, stateVersion. Volatile config (VM integration,
# remote access, network) lives in the host module in ../default.nix.
{ ... }:
{
  imports = [ ./hardware-configuration.nix ];

  # UEFI + hybrid GPT (see ./disk-config.nix): EF02 for a legacy GRUB fallback
  # and EF00 (the ESP) mounted at /boot for UEFI boot. Installing as removable
  # avoids depending on writable EFI variables, which are often unavailable
  # under VM firmware / remote installers.
  boot.loader.grub.enable = true;
  boot.loader.grub.efiSupport = true;
  boot.loader.grub.efiInstallAsRemovable = true;
  boot.loader.efi.canTouchEfiVariables = false;

  networking.hostName = "vm-opal";

  time.timeZone = "Asia/Shanghai";
  i18n.defaultLocale = "en_US.UTF-8";

  system.stateVersion = "26.05";
}
