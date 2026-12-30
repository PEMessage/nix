{ config, ... }:
{
  flake.modules.nixos.core.imports = [
    config.flake.modules.nixos.nix
    config.flake.modules.nixos.home-manager
    config.flake.modules.nixos.core-tools
    config.flake.modules.nixos.less
    config.flake.modules.nixos.shell
    config.flake.modules.nixos.secrets
    config.flake.modules.nixos.firewall
  ];
}
