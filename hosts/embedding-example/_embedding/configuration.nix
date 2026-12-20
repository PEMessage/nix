# A user module: it only sets option values. The option is declared and turned
# into a build output by nixos-embedding/modules/base.nix.
# The leading underscore directory keeps import-tree from loading this file as
# a flake-parts module.
{ ... }:
{
  embedding.hostname = "embedding-example";
}
