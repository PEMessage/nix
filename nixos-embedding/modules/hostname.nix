# Owns the hostname option and contributes /etc/hostname. Like NixOS'
# tasks/network-interfaces.nix, the feature module both declares its option
# and wires it into the shared environment.etc option.
{ config, lib, ... }:
{
  options.embedding.hostname = lib.mkOption {
    type = lib.types.str;
    default = "embedding";
    description = "Hostname written to /etc/hostname.";
  };

  config.embedding.etc.hostname = "${config.embedding.hostname}\n";
}
