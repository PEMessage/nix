# Arm Compiler for Embedded 6 (AC6): `armclang` plus `armlink`, `armasm`,
# `fromelf`, `armar`.
#
# This is Arm's proprietary LLVM-based compiler, *not* the GNU toolchain that
# nixpkgs ships as `gcc-arm-embedded` / `arm-none-eabi-gcc`: different
# front-end, different flags (`--target=`), different license.
#
# It cannot live in nixpkgs because Arm forbids redistribution, so the tarball
# is pulled from Arm's own artefact server (the one Keil Studio downloads from)
# instead. That server needs no login, unlike the Product Download Hub.
#
# A license is still required to actually compile:
#
#   export ARMLMD_LICENSE_FILE=/path/to/license.dat
#
# Install with:
#
#   nix profile add .#arm-compiler-6
#   nix shell .#arm-compiler-6 -c armclang --version
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "arm-compiler-6";
  version = "6.24";

  src = fetchurl {
    # The URL layout is <version>/<release>; bump both together when upgrading.
    url = "https://artifacts.tools.arm.com/arm-compiler/${finalAttrs.version}/19/standalone-linux-x86_64-rel.tar.gz";
    hash = "sha256-Vc36ILJYjqUiItn4NiWLDgHCICUd30bTlgWTnOB+kRc=";
  };

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ stdenv.cc.cc.lib ];

  dontConfigure = true;
  dontBuild = true;
  # Pre-stripped, signed-by-nobody binaries; stripping only risks damage.
  dontStrip = true;

  # The tarball is a plain tree (bin/ include/ lib/ sw/ license_terms/) with no
  # single top-level directory, so unpack it straight into the build directory.
  sourceRoot = ".";

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -a ./. $out/
    runHook postInstall
  '';

  meta = {
    description = "Arm Compiler for Embedded (armclang, armlink, armasm, fromelf)";
    homepage = "https://developer.arm.com/Tools%20and%20Software/Arm%20Compiler%20for%20Embedded";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "armclang";
  };
})
