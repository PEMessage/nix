# Example embedding "host". It lives under hosts/ so import-tree picks it up
# automatically, but it defines a parallel flake output (embeddingConfigurations)
# instead of a NixOS configuration.
{ inputs, ... }:
let
  embedding = import ../../nixos-embedding {
    inherit (inputs) nixpkgs;
    inherit (inputs.nixpkgs) lib;
  };
in
{
  flake.embeddingConfigurations.embedding-example = embedding.embeddingSystem {
    system = "x86_64-linux";
    modules = [ ./_embedding/configuration.nix ];
  };
}
