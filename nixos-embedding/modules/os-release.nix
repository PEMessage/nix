# A feature module: it contributes one /etc file and demonstrates
# lib.mkDefault (a normal user definition wins over this default).
{ lib, ... }:
{
  config.embedding.etc."os-release" = lib.mkDefault ''
    NAME="nixos-embedding"
    ID=nixos-embedding
    PRETTY_NAME="nixos-embedding (learning slice)"
  '';
}
