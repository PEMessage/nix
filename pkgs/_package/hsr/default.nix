# Honkai: Star Rail: the prebuilt launcher plus our Wine prefix font fix.
#
# The launcher comes from the `aagl` flake input and is served by the ezkea
# cachix. Nothing here may override or rebuild it: doing so throws away the
# binary cache and starts a full GTK/Rust build. Everything below only
# *references* the cached derivation (cheap wrapper/symlink derivations).
#
# The fix script itself explains why it exists in ./fix-font.sh.
{ launcher
, symlinkJoin
, writeShellApplication
, python3
, fontconfig
, coreutils
, gnugrep
, gnused
}:
let
  fontFix = writeShellApplication {
    name = "honkai-star-rail-font-fix";

    runtimeInputs = [
      python3
      fontconfig
      coreutils
      gnugrep
      gnused
    ];

    text = builtins.readFile ./fix-font.sh;
  };
in
symlinkJoin {
  name = "honkai-star-rail";

  paths = [
    launcher
    fontFix
  ];

  meta = launcher.meta // {
    description = "${launcher.meta.description} (bundled with the Wine prefix CJK font fix)";
  };
}
