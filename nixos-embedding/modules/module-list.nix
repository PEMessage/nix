# Core modules loaded for every embedding system. Mirrors
# nixos/modules/module-list.nix: feature modules own their options and
# contribute to shared options; the top-level assembly module builds the final
# artifact. Keep this list explicit and ordered.
[
  ./etc.nix
  ./hostname.nix
  ./os-release.nix
  ./base.nix
]
