{ ... }:
{
  flake.aspects."user.nixos".nixos = { ... }: {
    users.users.nixos.extraGroups = [ "dialout" "docker" ];
    home-manager.users.nixos = { };
  };
}
