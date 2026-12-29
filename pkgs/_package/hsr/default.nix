# Honkai: Star Rail: the prebuilt launcher plus our Wine prefix font fix.
#
# The launcher comes from the `aagl` flake input and is served by the ezkea
# cachix. Nothing here may override or rebuild it: doing so throws away the
# binary cache and starts a full GTK/Rust build. Everything below only
# *references* the cached derivation (cheap wrapper/symlink derivations).
#
# We also replace aagl's `steam-run` wrapper: it pins an older nixpkgs whose
# FHS uses glibc 2.42, while the host Mesa/LLVM are built against glibc 2.44.
# The downloaded Wine runner runs on the FHS glibc and dlopens the host Vulkan
# ICD, so DXVK fails with `libm.so.6: version GLIBC_2.44 not found` and the
# game never starts. Building just the FHS wrapper from our own nixpkgs keeps
# the cached unwrapped launcher but gives Wine a matching userspace.
#
# The fix script itself explains why it exists in ./fix-font.sh.
{ launcher
, pkgs
, aaglGst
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

  # aagl's launcher wrapper invokes a fake pkexec that runs commands without
  # asking for root (used by parts of the launcher that expect root inside
  # the FHS). Keep that behaviour.
  fakePkExec = pkgs.writeShellScriptBin "pkexec" ''
    exec "$@"
  '';

  # aagl's launcher binary is linked against GStreamer 1.26 from its pinned
  # nixpkgs. Its GTK media backend (background video) loads plugins from the
  # FHS default path; if that path holds the current 1.28 plugins, the old
  # 1.26 plugin scanner / runtime rejects them and the launcher aborts with
  # "playbin3 element not found". Point the plugin search path at the old
  # 1.26 plugin set. Wine's newer GStreamer can load these 1.26 plugins too,
  # so cutscenes keep working.
  oldGstPlugins = pkgs.lib.concatStringsSep ":" (map (p: "${p}/lib/gstreamer-1.0") [
    aaglGst.gstreamer.out
    aaglGst.gst-plugins-base
    aaglGst.gst-plugins-good
    aaglGst.gst-plugins-bad
    aaglGst.gst-libav
    aaglGst.gst-vaapi
  ]);

  # Same package set as aagl's steam-run-custom, but built from our nixpkgs so
  # glibc and the Vulkan driver stack match the host's /run/opengl-driver.
  gameEnv = pkgs.buildFHSEnv {
    name = "honkai-star-rail-env";

    runScript = pkgs.writeShellScript "honkai-star-rail-run" ''
      exec ${launcher.unwrapped}/bin/honkers-railway-launcher "$@"
    '';

    multiArch = true;
    includeClosures = true;

    targetPkgs = p: with p; [
      bash
      coreutils
      file
      lsb-release
      pciutils
      glibc_multi.bin
      usbutils
      xdg-utils
      xz
      zenity

      networkmanager
      libcap
      libxtst
      libvdpau

      cabextract
      gamescope
      git
      gnutls
      mangohud
      nss_latest
      p7zip
      xdelta
      unzip
      libwebp
      imagemagick
      winetricks
      zstd

      (p.runCommand "sbin-ldconfig" { } ''
        mkdir -p $out/sbin
        ln -s /bin/ldconfig $out/sbin/ldconfig
      '')

      (p.runCommand "xorg-locale" { } ''
        mkdir -p $out
        ln -s ${p.libx11}/share $out/share
      '')
    ];

    multiPkgs = p: with p; [
      glibc
      libxcrypt
      libGL
      libdrm
      (if p ? libgbm then p.libgbm else p.mesa)
      udev
      libudev0-shim
      libva
      vulkan-loader

      libunwind
      # Needed for HSR cutscenes under winegstreamer.
      gst_all_1.gst-libav
      gst_all_1.gst-plugins-bad
      gst_all_1.gst-plugins-good
    ];

    profile = ''
      unset GIO_EXTRA_MODULES

      export SDL_JOYSTICK_DISABLE_UDEV=1
      export GTK_IM_MODULE='xim'
      export LIBGL_DRIVERS_PATH=/run/opengl-driver/lib/dri:/run/opengl-driver-32/lib/dri
      export __EGL_VENDOR_LIBRARY_DIRS=/run/opengl-driver/share/glvnd/egl_vendor.d:/run/opengl-driver-32/share/glvnd/egl_vendor.d
      export LIBVA_DRIVERS_PATH=/run/opengl-driver/lib/dri:/run/opengl-driver-32/lib/dri
      export VDPAU_DRIVER_PATH=/run/opengl-driver/lib/vdpau:/run/opengl-driver-32/lib/vdpau

      # Override the FHS profile's default 1.28 plugin path (see above).
      export GST_PLUGIN_SYSTEM_PATH_1_0="${oldGstPlugins}"

      export PATH=${fakePkExec}/bin:$PATH
    '';

    privateTmp = true;
    extraBwrapArgs = [ "--bind-try /tmp /tmp" ];
  };

  wrapper = writeShellApplication {
    name = "honkers-railway-launcher";
    text = ''
      exec ${gameEnv}/bin/honkai-star-rail-env "$@"
    '';
  };

  # aagl's cached desktop entry hardcodes the path of its own `steam-run`
  # wrapper (the glibc 2.42 one we deliberately bypass above). Launching from
  # the app menu would still start that wrapper and hit the same DXVK/Vulkan
  # failure, so ship our own entry that points at `wrapper`.
  desktopItem = pkgs.makeDesktopItem {
    name = "honkers-railway-launcher";
    desktopName = "The Honkers Railway Launcher";
    genericName = "The Honkers Railway Launcher";
    categories = [ "Game" ];
    exec = "${wrapper}/bin/honkers-railway-launcher";
    icon = "moe.launcher.the-honkers-railway-launcher";
    startupNotify = true;
    startupWMClass = "moe.launcher.the-honkers-railway-launcher";
  };
in
symlinkJoin {
  name = "honkai-star-rail";

  paths = [
    wrapper
    fontFix
    desktopItem
  ]
  ++ pkgs.lib.optionals (launcher ? passthru) (
    pkgs.lib.optional (launcher.passthru ? icon) launcher.passthru.icon
  );

  meta = launcher.meta // {
    description = "${launcher.meta.description} (bundled with the Wine prefix CJK font fix)";
  };
}
