{
  description = "infra-v2: NixOS + home-manager (aspect-oriented)";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-26.11";
    nixpkgs-unstable.url = "github:nixos/nixpkgs?ref=nixos-unstable";

    # Security-critical updates (currently the kernel); not followed by any
    # other input, so a CVE fix does not re-pin userland.
    nixpkgs-small.url = "github:nixos/nixpkgs?ref=nixos-26.11-small";

    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Out-of-tree Android binder for the WSL kernel. `nixpkgs` is only used at
    # runtime by its module; the .ko is built by its own pinned nixpkgs-build.
    wsl-binder = {
      url = "github:PEMessage/wsl-binder";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    niri = {
      url = "github:sodiboo/niri-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    dux = {
      url = "github:duxlabs-dev/dux-shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    dux-plugin-registry = {
      url = "github:duxlabs-dev/dux-plugin-registry";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    dux-search = {
      url = "github:duxlabs-dev/dux-search";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    apollo-flake = {
      url = "github:angelus788/apollo-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Voice input frontend for Fcitx5 (daemon + CLI + GUI + addon). Keep its
    # own locked nixpkgs instead of following ours: the Cachix cache below is
    # keyed by that nixpkgs, so following would force a source build.
    vinput.url = "github:vinput-universe/vinput/v3.0.1";

    fcitx5-themes-candlelight = {
      url = "github:thep0y/fcitx5-themes-candlelight";
      flake = false;
    };
    fcitx5-ori-theme = {
      url = "github:Reverier-Xu/Ori-fcitx5";
      flake = false;
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # GPU-PV: share the host GPU with Windows/Linux guests (see the
    # desktop/guesthouse aspect). The flake ships a NixOS module and a
    # repackaged release; follow our nixpkgs so its OVMF/QEMU deps match.
    guesthouse = {
      url = "github:ruxnlabs/guesthouse";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    aagl = {
      url = "github:ezKEa/aagl-gtk-on-nix/release-26.11";
      inputs.nixpkgs.url = "github:nixos/nixpkgs/04607e1165ac22c5fde6dcc54c9e0b3c0487c555";
    };

    flake-parts.url = "github:hercules-ci/flake-parts";
    import-tree.url = "github:denful/import-tree";
    flake-aspects.url = "github:denful/flake-aspects";
    nixpkgs-multiverse.url = "github:fzakaria/nixpkgs-multiverse";
  };

  nixConfig = {
    extra-substituters = [
      # "https://mirrors.cernet.edu.cn/nix-channels/store"
      "https://nix-community.cachix.org"
      "https://niri.cachix.org"
      # Prebuilt aagl launchers; see the `aagl` input below.
      "https://ezkea.cachix.org"
      # Prebuilt vinput packages (see the `vinput` input below).
      "https://fcitx5-vinput.cachix.org"
    ];
    extra-trusted-public-keys = [
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "niri.cachix.org-1:Wv0OmO7PsuocRKzfDoJ3mulSl7Z6oezYhGhR+3W2964="
      "ezkea.cachix.org-1:ioBmUbJTZIKsHmWWXPe1FSFbeVe+afhfgqgTSNd34eI="
      "fcitx5-vinput.cachix.org-1:XpX3AA6+dDIX4qJhb1QM7sbTwX6/qSlGvW8Z5NK6XdU="
    ];
  };

  outputs =
    inputs:
    inputs.flake-parts.lib.mkFlake { inherit inputs; } {
      # Expose `self.debug.options` so nixd can resolve flake-parts option
      # attrpaths (`flake.*` / `config.flake.*`). See: https://flake.parts/debug
      debug = true;
      systems = [ "x86_64-linux" ];

      imports = [
        inputs.flake-aspects.flakeModule
        inputs.flake-parts.flakeModules.modules
        (inputs.import-tree ./aspects)
        (inputs.import-tree ./pkgs)
        (inputs.import-tree ./users)
        (inputs.import-tree ./profile)
        (inputs.import-tree ./hosts)
      ];
    };
}
