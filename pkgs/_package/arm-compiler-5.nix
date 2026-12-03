# Arm Compiler 5.06 update 7 (build 960), the legacy Arm C/C++ compiler
# (`armcc`). Kept around for projects that have not been ported to AC6's
# `armclang`; the two toolchains are unrelated implementations. Also *not*
# `gcc-arm-embedded`: AC5 is Arm's own proprietary compiler.
#
# Two quirks make this package look unusual:
#
#  * The host tools are 32-bit i386 binaries, so the derivation is built with
#    the i686 stdenv: that way autoPatchelfHook gives them `/lib/ld-linux.so.2`
#    and a 32-bit glibc, which is what they need on NixOS.
#  * Arm ships the Linux release as an InstallAnywhere self-extracting
#    `Installer/setup.sh` (a login-gated download on the Product Download Hub).
#    Running that 32-bit installer inside a build sandbox buys nothing: the
#    payload is just a gzipped tarball appended to the script at the byte offset
#    recorded in its `PAYLOAD_START_BYTE=` header, so it is extracted directly.
#
# `bin64/` is dropped on purpose: it exists for 64-bit hosts and mixes a 64-bit
# `armlink` with 32-bit `armcc`, which one autoPatchelfHook pass cannot patch
# consistently. The 32-bit linker from `bin/` is the classic AC5 one and links
# firmware just fine.
#
# A license is required at run time:
#
#   export ARMLMD_LICENSE_FILE=/path/to/license.dat
#
# Install with:
#
#   nix profile add .#arm-compiler-5
#   nix shell .#arm-compiler-5 -c armcc --version
#
# The tarball is the official Arm build (revision 1194, `sw/manifest.txt` and
# `sw/checksums.txt` are part of the tree), mirrored because the official
# download needs an Arm account. Point `src` at your own copy if you prefer:
#
#   nix shell --impure --expr \
#     'let p = (builtins.getFlake (toString ./.)).packages.x86_64-linux; in
#      p.arm-compiler-5.override { src = /home/me/ARMCompiler_506_Linux_x86_b960.tar.gz; }'
{
  lib,
  pkgsi686Linux,
  fetchurl,
}:

pkgsi686Linux.stdenv.mkDerivation (finalAttrs: {
  pname = "arm-compiler-5";
  version = "5.06u7";

  src = fetchurl {
    url = "https://github.com/Qliangw/arm_compiler_bak/releases/download/AC5/ARMCompiler_506_Linux_x86_b960.tar.gz";
    hash = "sha256-PtZ2sLwPAbrxeIjHGfG0wQwSqIUX9wxJUdyFZC72POM=";
  };

  nativeBuildInputs = [ pkgsi686Linux.autoPatchelfHook ];

  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  # Keep the tarball's layout (`Installer/setup.sh`, `releasenotes.html`) in the
  # build directory instead of letting unpackPhase chdir into `Installer`.
  sourceRoot = ".";

  installPhase = ''
    runHook preInstall

    payload=$(sed -n 's/^PAYLOAD_START_BYTE=\([0-9]\+\).*/\1/p' Installer/setup.sh)
    test -n "$payload"

    mkdir -p $out
    tail -c+"$payload" Installer/setup.sh | gunzip -c | tar -x --no-same-owner -C $out
    rm -rf $out/bin64

    runHook postInstall
  '';

  meta = {
    description = "Arm Compiler 5 (armcc) legacy embedded C/C++ toolchain";
    homepage = "https://developer.arm.com/documentation/ka005198";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    # Built by pkgsi686Linux, so the derivation itself is an i686 package.
    platforms = [ "i686-linux" ];
    mainProgram = "armcc";
    # Both compilers ship the same helper names (armlink, armasm, armar,
    # fromelf). When both are in one profile, let AC6 win those: its `armclang`
    # must link with its own `armlink`. AC5's tree stays reachable through its
    # store path for `AC5_TOOLCHAIN_5_06_0=$(...)/bin`.
    priority = 10;
  };
})
