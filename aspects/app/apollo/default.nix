# apollo - self-hosted game streaming host for Moonlight / Artemis.
#
# Wraps github:angelus788/apollo-flake (module + package) and adds two local
# fixes needed on this machine:
#
# 1. Clipboard sync on Linux. Upstream leaves platf::get_clipboard() and
#    platf::set_clipboard() as stubs on Linux (they only exist on Windows), so
#    Artemis' clipboard sync fails with "Setting clipboard failed!".
#    apollo-linux-clipboard.patch implements them via wl-clipboard. Apollo's
#    clipboard protocol is text-only, so images are not supported.
#
# 2. KMS screen capture instead of the default Wayland (wlr) backend. The wlr
#    backend never sets img->frame_timestamp, which makes video::encode_run()
#    dereference an empty std::optional and drop every frame after the first
#    keyframe (client shows only the first frame). KMS sets the timestamp.
#    See ~/docs/apollo-moonlight-first-frame-debug.md.
{ inputs, ... }:
{
  flake.aspects.apollo.nixos =
    { lib, pkgs, ... }:
    let
      # Upstream still references the deprecated `xorg.<pkg>` package set, which
      # warns on eval. Feed it the renamed top-level attrs under the old names.
      xorg = {
        libX11 = pkgs.libx11;
        libxcb = pkgs.libxcb;
        libXfixes = pkgs.libxfixes;
        libXrandr = pkgs.libxrandr;
        libXtst = pkgs.libxtst;
        libXi = pkgs.libxi;
        libXdmcp = pkgs.libxdmcp;
      };

      # Build with our pkgs so glibc matches /run/opengl-driver; 26.11 dropped pcre.
      apollo = (pkgs.callPackage "${inputs.apollo-flake.outPath}/apollo-package.nix" {
        inherit xorg;
        pcre = null;
      }).overrideAttrs (old: {
        buildInputs = lib.filter (x: x != null) (old.buildInputs or [ ]);

        # CMake 4.5 rejects Boost.Locale's source_group(TREE ...); IDE-only.
        cmakeFlags = (old.cmakeFlags or [ ]) ++ [
          "-DCMAKE_PROJECT_INCLUDE_BEFORE=${./cmake-no-source-group.cmake}"
        ];

        patches = (old.patches or [ ]) ++ [ ./apollo-linux-clipboard.patch ];

        # The patched code shells out to wl-paste/wl-copy. The apollo module
        # clears the systemd unit's PATH, so put wl-clipboard on the binary's
        # PATH here. Use a binary wrapper (ELF), not a shell script: 26.11's
        # ensure-wrapper-integrity rejects script wrappers as sources for the
        # CAP_SYS_ADMIN security.wrappers.apollo wrapper.
        nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.makeBinaryWrapper ];
        postFixup = (old.postFixup or "") + ''
          wrapProgramBinary "$out/bin/sunshine" \
            --prefix PATH : ${lib.makeBinPath [ pkgs.wl-clipboard ]}
        '';
      });
    in
    {
      imports = [ inputs.apollo-flake.nixosModules.default ];

      services.apollo = {
        enable = true;
        package = apollo;

        # CAP_SYS_ADMIN is required for DRM/KMS screen capture. The module turns
        # this into a security.wrappers.apollo capability wrapper.
        capSysAdmin = true;

        openFirewall = true;

        # The default Wayland (wlr) capture backend is broken (see header
        # comment), so use KMS instead. Note: setting `settings` makes the
        # module pass a read-only config file from the Nix store, so changes
        # made in the web UI will not persist across restarts.
        settings.capture = "kms";
      };
    };
}
