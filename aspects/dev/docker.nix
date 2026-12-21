{ ... }:
{
  flake.aspects.docker.nixos =
    { pkgs, ... }:
    {
      virtualisation.docker = {
        enable = true;
        # Docker 29's native nftables backend; required because
        # networking.nftables.enable blacklists the ip_tables kernel module.
        daemon.settings."firewall-backend" = "nftables";
        # dockerd shells out to `nft` for its firewall rules; the NixOS unit
        # PATH does not include it by default.
        extraPackages = [ pkgs.nftables ];
      };
      environment.systemPackages = [ pkgs.docker-compose ];
    };
}
