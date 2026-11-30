{ ... }:
{
  flake.aspects.fonts = {
    nixos =
      { pkgs, ... }:
      {
        fonts = {
          packages = with pkgs; [
            adwaita-fonts
            noto-fonts-color-emoji
            nerd-fonts.symbols-only
            noto-fonts-cjk-sans
            noto-fonts-cjk-serif
            cascadia-code
            (pkgs.callPackage ../../pkgs/_package/cascadia-next-sc.nix { })
          ];

          fontconfig.defaultFonts = {
            emoji = [ "Noto Color Emoji" ];
            monospace = [
              "Noto Sans Mono CJK SC"
              "DejaVu Sans Mono"
            ];
            sansSerif = [
              "Noto Sans CJK SC"
              "DejaVu Sans"
            ];
            serif = [
              "Noto Serif CJK SC"
              "DejaVu Serif"
            ];
          };
        };
      };
  };
}
