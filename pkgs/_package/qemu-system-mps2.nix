# QEMU from PEMessage's fork: it adds an `mps2-fb` dynamic sysbus device to the
# MPS2 machines (framebuffer at 0x41000000, touch controller at 0x41001000), so
# firmware/GUI demos can run on Cortex-M boards with a real display. Reuses
# nixpkgs' derivation to inherit the whole feature set (GTK/SDL/VNC, spice, ...);
# only `src` and the build scope are changed.
{
  qemu,
  fetchFromGitHub,
  fetchFromGitLab,
}:

let
  # Upstream release tarballs vendor QEMU's meson subprojects; a git checkout
  # only carries the wrap files, which meson would then try to download. Fetch
  # the exact revisions those wraps pin instead.
  fetchSubproject =
    repo: rev: hash:
    fetchFromGitLab {
      domain = "gitlab.com";
      owner = "qemu-project";
      inherit repo rev hash;
    };

  keycodemapdb = fetchSubproject "keycodemapdb" "f5772a62ec52591ff6870b7e8ef32482371f22c6"
    "sha256-GbZ5mrUYLXMi0IX4IZzles0Oyc095ij2xAsiLNJwfKQ=";
  softfloat = fetchSubproject "berkeley-softfloat-3" "b64af41c3276f97f0e181920400ee056b9c88037"
    "sha256-Yflpx+mjU8mD5biClNpdmon24EHg4aWBZszbOur5VEA=";
  testfloat = fetchSubproject "berkeley-testfloat-3" "e7af9751d9f9fd3b47911f51a5cfd08af256a9ab"
    "sha256-inQAeYlmuiRtZm37xK9ypBltCJ+ycyvIeIYZK8a+RYU=";
in

(qemu.override {
  # The fork only changes the ARM MPS2 machines (CONFIG_MPS2 is compiled into
  # arm-softmmu), so building every other target would just add hours of build
  # time without adding anything usable.
  hostCpuTargets = [ "arm-softmmu" ];

  # The bundled docs are upstream's and are built with whatever sphinx nixpkgs
  # ships; the 10.0 tree predates it and sphinx warnings are fatal there.
  enableDocs = false;

  # Only the emulator is wanted here: don't build qemu-img/qemu-io/... or the
  # guest agent at all, so there is no second binary to strip afterwards.
  enableTools = false;
  guestAgentSupport = false;
}).overrideAttrs (old: {
  pname = "qemu-system-mps2";
  version = "10.0.50";

  src = fetchFromGitHub {
    owner = "PEMessage";
    repo = "qemu-mps2-framebuffer";
    rev = "3af37cc1964be8f1b5b8cc2dc02285cd73048e29";
    hash = "sha256-wixPvghnNQpxOrvsyyAwNfiDAEbgnst6gxWxKF2ifT0=";
  };

  # postUnpack still runs from the build directory; `source` is the unpacked
  # tree (see "source root is source" in the build log).
  postUnpack = ''
    mkdir -p source/subprojects
    cp -r ${keycodemapdb} source/subprojects/keycodemapdb
    cp -r ${softfloat} source/subprojects/berkeley-softfloat-3
    cp -r ${testfloat} source/subprojects/berkeley-testfloat-3
    chmod -R u+w source/subprojects

    # After a download meson overlays subprojects/packagefiles/<name> (the
    # wrap's `patch_directory`); the directories already exist here, so the
    # wrap machinery is skipped and we have to add the meson.build files.
    cp -r source/subprojects/packagefiles/berkeley-softfloat-3/. \
      source/subprojects/berkeley-softfloat-3/
    cp -r source/subprojects/packagefiles/berkeley-testfloat-3/. \
      source/subprojects/berkeley-testfloat-3/
  '';

  # Never let meson reach for the network: a missing subproject should fail the
  # build loudly instead of silently depending on an unfetched download.
  configureFlags = (old.configureFlags or [ ]) ++ [ "--disable-download" ];

  # nixpkgs' postInstall only adds a `qemu-kvm` alias for the host arch, which
  # does not exist in an arm-softmmu-only build; instead expose the emulator
  # under a fork-specific name and leave nothing else in $out/bin.
  postInstall = ''
    # QEMU finds its data files via /proc/self/exe, so renaming is safe.
    mv $out/bin/qemu-system-arm $out/bin/qemu-system-mps2

    # `enableTools = false` keeps qemu-img & friends out already; this also
    # catches the handful of helpers that are built unconditionally.
    find $out/bin -mindepth 1 -maxdepth 1 ! -name qemu-system-mps2 -delete
  '';

  meta = old.meta // {
    homepage = "https://github.com/PEMessage/qemu-mps2-framebuffer";
    description = "QEMU fork with an MPS2 framebuffer and touch device";
    mainProgram = "qemu-system-mps2";
  };
})
