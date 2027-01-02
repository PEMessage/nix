# Guesthouse - share the host GPU with Windows/Linux guests via GPU
# paravirtualization (Hyper-V GPU-PV), using the vendor's real guest driver.
#
# Only the NixOS half: the flake's module installs the app, the patched QEMU,
# Secure Boot/TPM OVMF firmware descriptors, and the bridge/clock helpers.
# Needs a supported GPU and, on AMD, /dev/udmabuf (the module/libnix grants it
# to the desktop user; add `programs.guesthouse.users` for SSH-only access).
{ inputs, ... }:
{
  flake.aspects.guesthouse.nixos =
    { config, lib, pkgs, ... }:
    let
      # Guesthouse's screen viewer paints its floating bar with fontdue and
      # asks fc-match for a font. On NixOS that resolves to Noto Sans CJK's
      # variable TTC, which fontdue renders as empty glyphs. Give only the
      # viewer standalone static Noto Sans CJK SC faces from the same family.
      extractTtcFace = ./_script/extract-ttc-face.py;
      notoStatic = pkgs.noto-fonts-cjk-sans-static;
      notoCjkTtc = "${notoStatic}/share/fonts/opentype/noto-cjk/NotoSansCJK-Regular.ttc";
      screenFonts = pkgs.runCommand "guesthouse-screen-noto-cjk-fonts" {
        nativeBuildInputs = [ (pkgs.python3.withPackages (ps: [ ps.fonttools ])) ];
      } ''
        mkdir -p $out
        # Face 2 is Noto Sans CJK SC; face 7 is Noto Sans Mono CJK SC.
        python3 ${extractTtcFace} ${notoCjkTtc} 2 $out/NotoSansCJKsc-Regular.otf
        python3 ${extractTtcFace} ${notoCjkTtc} 7 $out/NotoSansMonoCJKsc-Regular.otf
      '';

      screenFontConfig = pkgs.writeText "guesthouse-screen-fonts.conf" ''
        <?xml version="1.0"?>
        <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
        <fontconfig>
          <cachedir prefix="xdg">fontconfig</cachedir>
          <dir>${screenFonts}</dir>
          <match target="pattern">
            <test qual="any" name="family"><string>sans-serif</string></test>
            <edit name="family" mode="assign" binding="strong"><string>Noto Sans CJK SC</string></edit>
          </match>
          <match target="pattern">
            <test qual="any" name="family"><string>monospace</string></test>
            <edit name="family" mode="assign" binding="strong"><string>Noto Sans Mono CJK SC</string></edit>
          </match>
        </fontconfig>
      '';

      guesthousePackage =
        (inputs.guesthouse.packages.${pkgs.stdenv.hostPlatform.system}.guesthouse).overrideAttrs
          (old: {
            postFixup = (old.postFixup or "") + ''
              mv $out/lib/guesthouse/guesthouse-screen $out/lib/guesthouse/guesthouse-screen.real
              makeWrapper $out/lib/guesthouse/guesthouse-screen.real \
                $out/lib/guesthouse/guesthouse-screen \
                --set FONTCONFIG_FILE ${screenFontConfig}
            '';
          });
    in
    {
      imports = [ inputs.guesthouse.nixosModules.default ];

      programs.guesthouse = {
        enable = true;
        package = guesthousePackage;
      };

      boot.kernelParams = [
        "udmabuf.size_limit_mb=16384"
        # Upstream measured a Direct3D frame-rate gain in guests with this.
        "transparent_hugepage_shmem=within_size"
      ];
    };
}
