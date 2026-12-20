# The first nixos-embedding module. A module has two halves:
#   options: the schema (what may be configured)
#   config:  definitions/implementations (what the system becomes)
# This one declares one user-facing option and turns it into a rootfs tree.
{ config, lib, pkgs, ... }:
{
  options.embedding.hostname = lib.mkOption {
    type = lib.types.str;
    default = "embedding";
    description = "Hostname written to /etc/hostname.";
  };

  options.system.build.rootfs = lib.mkOption {
    type = lib.types.package;
    readOnly = true;
    description = "Root filesystem tree (a directory) built from this configuration.";
  };

  config.system.build.rootfs = pkgs.runCommand "nixos-embedding-rootfs" { } ''
    mkdir -p $out/etc
    printf '%s\n' ${lib.escapeShellArg config.embedding.hostname} > $out/etc/hostname
  '';
}
