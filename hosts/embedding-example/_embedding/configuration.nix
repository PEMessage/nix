# A user module: it only sets option values. The options are declared and
# turned into a build output by nixos-embedding/modules/base.nix.
# The leading underscore directory keeps import-tree from loading this file as
# a flake-parts module.
{ ... }:
{
  embedding.hostname = "embedding-example";

  # Multiple modules can contribute entries to the same option; evalModules
  # merges these attrsets together with hostname and os-release.
  embedding.etc.motd = ''
    Welcome to the nixos-embedding learning slice.
  '';
}
