# Public entry point of nixos-embedding, a sibling of nixpkgs' nixos/.
# It evaluates modules with nixpkgs' module system but owns its own options
# and build outputs. Step 1: modules -> a rootfs directory, nothing bootable yet.
{ nixpkgs, lib }:
let
  nixpkgsPath = if builtins.isAttrs nixpkgs then nixpkgs.outPath else nixpkgs;
in
{
  embeddingSystem =
    {
      system ? "x86_64-linux",
      modules ? [ ],
      specialArgs ? { },
    }:
    let
      pkgs = import nixpkgsPath { inherit system; };
      baseModules = import ./modules/module-list.nix;
      evaluated = lib.evalModules {
        specialArgs = specialArgs // { inherit lib; };
        modules = [
          # Same idea as NixOS' eval-config.nix: make pkgs available to every
          # module as a regular argument (`{ config, lib, pkgs, ... }:`).
          { _module.args = { inherit pkgs; }; }
        ]
        ++ baseModules
        ++ modules;
      };
    in
    evaluated
    // {
      inherit pkgs lib;
      system = evaluated.config.system.build.rootfs;
    };
}
