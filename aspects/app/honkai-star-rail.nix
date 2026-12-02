# Telemetry blocking for miHoYo/HoYoverse games, borrowed from aagl's NixOS
# module rather than duplicated here. Deliberately only the module half: the
# launcher itself stays opt-in per user (`nix profile add .#honkai-star-rail`,
# see pkgs/default.nix), so we do *not* set
# `programs.honkers-railway-launcher.enable` — that would put a second copy in
# the system profile, built against our nixpkgs instead of the cached one.
#
# What we want out of it is `networking.mihoyo-telemetry.block`, the /etc/hosts
# rules the launcher checks before it agrees to start the game: it refuses to
# run when log-upload.* still resolves to a routable address.
{ inputs, ... }:
{
  flake.aspects.honkai-star-rail = {
    nixos = { ... }: {
      imports = [ inputs.aagl.nixosModules.default ];
      networking.mihoyo-telemetry.block = true;
    };
  };
}
