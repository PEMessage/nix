{ config, ... }:
{
  flake.aspects.core-tools = {
    nixos =
      { pkgs, ... }:
      {
        environment.systemPackages = with pkgs; [
          # utils
          git
          vim
          which
          python3
          wget
          bc
          file
          kmod

          # dotfiles
          chezmoi

          # network
          dig
          nixos-firewall-tool
          iperf3

          # build
          gcc
          gnumake
          binutils
          autoconf
          automake

          # toolchain
          uv

          # system
          kbd
          openssl
          lsof

          # zip
          _7zz
          unzip
          unrar
          zip

          # modern unix
          neovim
          fzf
          ripgrep
          tealdeer

          # latest
          unstable.tmux
        ];

        # mesh VPN
        services.tailscale = {
          enable = true;
          package = pkgs.unstable.tailscale;
        };

        # Vim-style less keymap with readline-like line editing.
        environment.etc."lesskey".text = ''
          #command
          # Horizontal scroll (--shift=4 moves 4 columns per press)
          h left-scroll
          l right-scroll
          H noaction

          # Vertical scrolling/page (Vim-like keys)
          ^D forw-scroll
          ^U back-scroll
          ^F forw-screen
          ^B back-screen

          # Top/bottom jumps and search
          gg goto-line
          G goto-end
          / forw-search
          ? back-search
          n repeat-search
          N reverse-search

          # Quit
          q quit
          ZZ quit

          #line-edit
          # Basic editing keys for the search prompt at the bottom
          ^A home
          ^E end
          ^W word-backspace
          ^U kill-line

          #env
          # Use the long option: an unescaped `#` in a lesskey line starts a comment.
          LESS=FRX --shift=4
        '';

        home-manager.sharedModules = [ config.flake.modules.homeManager.core-tools ];
      };

    homeManager =
      { pkgs, ... }:
      {
        home.packages = [
          (pkgs.writeShellScriptBin "pe-chezmoi-init" (builtins.readFile ./script/pe-chezmoi-init))
        ];
      };
  };
}
