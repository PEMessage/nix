# `pkgs` is an import-tree root (see flake.nix), so this file is the flake module
# for this directory. Package expressions live in `_package/`: import-tree's
# default filter drops any path containing `/_`, so they are never loaded as
# modules.
#
# Exposing the fork as a flake package (rather than a `systemPackages` entry)
# keeps it opt-in:
#
#   nix profile add .#qemu-system-mps2
#   nix shell .#qemu-system-mps2
{ ... }:
{
  perSystem =
    { pkgs, inputs', ... }:
    {
      packages.qemu-system-mps2 = pkgs.callPackage ./_package/qemu-system-mps2.nix { };

      packages.honkai-star-rail = inputs'.aagl.packages.honkers-railway-launcher;
    };
}
