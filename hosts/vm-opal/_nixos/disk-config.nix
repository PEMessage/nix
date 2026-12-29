# Generic QEMU/KVM disk layout, applied by nixos-anywhere + disko.
#
# Hybrid GPT so it boots in UEFI (EF00 ESP + removable GRUB) and also keeps
# the EF02 BIOS boot partition for a legacy fallback. /dev/vda is virtio-blk;
# override with disko.devices.disk.main.device if the hypervisor exposes
# SATA/SCSI instead (e.g. /dev/sda).
{ lib, ... }:
{
  disko.devices = {
    disk.main = {
      device = lib.mkDefault "/dev/vda";
      type = "disk";
      content = {
        type = "gpt";
        partitions = {
          bios = {
            name = "bios";
            size = "1M";
            type = "EF02"; # bios_grub, for GRUB on GPT (legacy fallback)
          };
          boot = {
            name = "boot";
            size = "1G";
            type = "EF00"; # EFI system partition
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          root = {
            name = "root";
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
              mountOptions = [ "defaults" ];
            };
          };
        };
      };
    };
  };
}
