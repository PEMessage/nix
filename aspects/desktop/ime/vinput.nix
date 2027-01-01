{ config, inputs, ... }:
let
  fp = config;
in
{
  flake.aspects.vinput = {
    nixos =
      { pkgs, ... }:
      let
        # Cloud-only build: ASR runs through the Doubao IME provider, so the
        # local sherpa-onnx runtime is not needed.
        vinput = inputs.vinput.packages.${pkgs.stdenv.hostPlatform.system}.fcitx5-vinput-lite;
      in
      {
        i18n.inputMethod.fcitx5.addons = [ vinput ];

        home-manager.sharedModules = [ fp.flake.modules.homeManager.vinput ];
      };

    homeManager =
      { config, pkgs, ... }:
      let
        vinput = inputs.vinput.packages.${pkgs.stdenv.hostPlatform.system}.fcitx5-vinput-lite;

        # Doubao IME's unofficial streaming ASR protocol (no API key: it
        # registers an anonymous device identity on first use). Installed at
        # Vinput's managed provider path so the GUI recognises it too.
        doubaoimeProvider = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/vinput-universe/vinput-registry/5277c86272a31aeb101128839fe3961abb6d11db/resources/providers/doubaoime/streaming/entry.py";
          hash = "sha256-FbcQ9RwBxCf8lmQ3C3ZnLSgVlbzxgdrXjJAgHOnd6II=";
        };
        doubaoimeScript = "${config.xdg.dataHome}/vinput/providers/doubaoime/streaming";

        # Start from the package's bundled defaults and only replace the ASR
        # section; parsing a user config does not merge with the defaults.
        vinputDefaults = builtins.fromJSON (
          builtins.readFile "${vinput}/share/vinput/default-config.json"
        );
        vinputConfig = vinputDefaults // {
          asr = vinputDefaults.asr // {
            active_provider = "provider.doubaoime.streaming";
            providers = [
              {
                id = "provider.doubaoime.streaming";
                type = "command";
                command = "python3";
                args = [ doubaoimeScript ];
                timeout_ms = 60000;
              }
            ];
          };
        };
      in
      {
        xdg.configFile."vinput/config.json".text = builtins.toJSON vinputConfig + "\n";
        xdg.dataFile."vinput/providers/doubaoime/streaming".source = doubaoimeProvider;

        # Own the daemon unit from Home Manager so it is enabled per user;
        # starting it lazily via D-Bus would hit the 5s timeout while local
        # ASR cold-starts on the first recording.
        systemd.user.services.vinput-daemon = {
          Unit = {
            Description = "Vinput Voice Input Daemon";
            After = [ "pulseaudio.service" "pipewire-pulse.service" ];
          };

          Service = {
            Type = "dbus";
            BusName = "org.vinput.Daemon";
            ExecStart = "${vinput}/bin/vinput-daemon";
          };

          Install.WantedBy = [ "default.target" ];
        };
      };
  };
}
