# QEMU from PEMessage's fork: it adds an `mps2-fb` dynamic sysbus device to the
# MPS2 machines (framebuffer at 0x41000000, touch controller at 0x41001000), so
# firmware/GUI demos can run on Cortex-M boards with a real display. Reuses
# nixpkgs' derivation to inherit the whole feature set (GTK/SDL/VNC, spice, ...);
# only `src` and the build scope are changed.
{
  qemu,
  fetchFromGitHub,
}:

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

  # The GitHub archive is a git checkout, so it only carries subproject wrap
  # files; meson would try to download them. The pinned QEMU release tarball
  # vendors those exact subproject revisions (with the packagefiles meson.build
  # overlays already applied), so extract them from there.
  postUnpack = ''
    tar -xf ${qemu.src} --strip-components=2 -C source/subprojects \
      qemu-${qemu.version}/subprojects/keycodemapdb \
      qemu-${qemu.version}/subprojects/berkeley-softfloat-3 \
      qemu-${qemu.version}/subprojects/berkeley-testfloat-3
    chmod -R u+w source/subprojects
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
