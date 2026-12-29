# `pkgs` is an import-tree root (see flake.nix), so this file is the flake module
# for this directory. Package expressions live in `_package/`: import-tree's
# default filter drops any path containing `/_`, so they are never loaded as
# modules.
#
# Everything here is opt-in and lives outside `systemPackages`:
#
#   nix profile add .#qemu-system-mps2
#   nix shell .#qemu-system-mps2
{ inputs, ... }:
{
  perSystem =
    { pkgs, inputs', system, ... }:
    let
      # The Arm compilers are unfree, and flake-parts' `pkgs` has allowUnfree
      # off. Re-import the same nixpkgs with it on; nothing else changes, so
      # the derivations still match the ones used elsewhere in the flake.
      pkgsUnfree = import pkgs.path {
        inherit system;
        config.allowUnfree = true;
      };

      # aagl's launcher links GStreamer 1.26 from its pinned (older) nixpkgs.
      # Keep its plugin set around so the launcher's GTK media backend and
      # Wine's winegstreamer don't get fed the incompatible 1.28 plugins from
      # our FHS. See ./_package/hsr.
      aaglGst = inputs.aagl.inputs.nixpkgs.legacyPackages.${system}.gst_all_1;
    in
    {
      packages = {
        # The fork is based on QEMU 10.0.50; pin a 10.0.x QEMU derivation from
        # multiverse so its build flags and patches don't drift with the main
        # nixpkgs (currently 11.x). 10.0.3 is the newest 10.0.x nixpkgs has.
        qemu-system-mps2 = pkgs.callPackage ./_package/qemu-system-mps2.nix {
          qemu =
            inputs.nixpkgs-multiverse.multiverse.${system}.version "qemu" "10.0.3";
        };

        # Enable SSH on a Xiaomi/Redmi MiWiFi router via web API injection.
        miwifi-enable-ssh = pkgs.callPackage ./_package/miwifi-enable-ssh { };

        # Per-process eBPF traffic monitor; backs the pktz monitoring aspect.
        pktz = pkgs.callPackage ./_package/pktz { };
        # Pinned with nixpkgs-multiverse so the client matches the flashed
        # firmware (4.23346). The source is PEMessage's list-emv fork, which
        # carries the issue #1582 duration-scaling workaround (see
        # ./_package/proxmark3-list-emv/default.nix).
        proxmark3-list-emv = pkgs.callPackage ./_package/proxmark3-list-emv {
          proxmark3 = inputs.nixpkgs-multiverse.multiverse.${system}.version "proxmark3" "4.23346";
        };
        # The launcher stays the cached aagl build; ./_package/hsr only adds
        # our font fix and a current-nixpkgs FHS wrapper (see that file for the
        # cache and glibc constraints).
        honkai-star-rail = pkgs.callPackage ./_package/hsr {
          launcher = inputs'.aagl.packages.honkers-railway-launcher;
          inherit pkgs aaglGst;
        };

        # Arm Compiler 5 (armcc) and Arm Compiler for Embedded 6 (armclang).
        # Proprietary, so not in nixpkgs; see the files for licensing notes.
        arm-compiler-5 = pkgsUnfree.callPackage ./_package/arm-compiler-5.nix { };
        arm-compiler-6 = pkgsUnfree.callPackage ./_package/arm-compiler-6.nix { };
      };
    };
}
