{ ... }:
{
  flake.aspects.less.nixos =
    { ... }:
    {
      # Vim-style less keymap with readline-like line editing. NixOS's less
      # module consumes configFile (via LESSKEYIN_SYSTEM); an /etc/lesskey
      # file alone is ignored by the module's environment.
      programs.less = {
        enable = true;
        configFile = ./lesskey;
      };

      # systemd tools ignore $LESS and pass their own options to less.
      # Keep mouse wheel and 4-column horizontal scroll, and apply the same
      # options to journalctl/other journal tools.
      environment.variables.SYSTEMD_LESS = "FRSXMK --shift=4 --mouse";
    };
}
