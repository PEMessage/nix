# Guesthouse - share the host GPU with Windows/Linux guests via GPU
# paravirtualization (Hyper-V GPU-PV), using the vendor's real guest driver.
#
# Only the NixOS half: the flake's module installs the app, the patched QEMU,
# Secure Boot/TPM OVMF firmware descriptors, and the bridge/clock helpers.
# Needs a supported GPU and, on AMD, /dev/udmabuf (the module/libnix grants it
# to the desktop user; add `programs.guesthouse.users` for SSH-only access).
{ inputs, ... }:
{
  flake.aspects.guesthouse.nixos = { ... }: {
    imports = [ inputs.guesthouse.nixosModules.default ];

    programs.guesthouse.enable = true;

    boot.kernelParams = [
      "udmabuf.size_limit_mb=16384"
      # Upstream measured a Direct3D frame-rate gain in guests with this.
      "transparent_hugepage_shmem=within_size"
    ];
  };
}
