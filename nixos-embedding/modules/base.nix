# Upper-layer system assembly: turn the merged options into a rootfs tree.
# Feature modules (etc, hostname, os-release) own their options; this module
# owns only the final artifact, analogous to NixOS' activation/top-level.nix.
{ config, lib, pkgs, ... }:
{
  options.system.build.rootfs = lib.mkOption {
    type = lib.types.package;
    readOnly = true;
    description = "Root filesystem tree (a directory) built from this configuration.";
  };

  config.system.build.rootfs = pkgs.runCommand "nixos-embedding-rootfs" { } ''
    mkdir -p $out/etc
    ${lib.concatStrings (
      lib.mapAttrsToList (
        name: text: ''
          printf '%s' ${lib.escapeShellArg text} > "$out/etc/${name}"
        ''
      ) config.embedding.etc
    )}
  '';
}
