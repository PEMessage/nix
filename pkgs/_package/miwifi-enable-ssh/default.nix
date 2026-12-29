# Enable SSH on a Xiaomi/Redmi MiWiFi router via the `set_config_iotdev`
# command injection from right.com.cn thread 4046020. Non-persistent: no
# bdata/crash writes, so a reboot/upgrade may disable SSH again.
#
# The Python script carries a PEP 723 header and is stdlib-only, so it can be
# run directly from the checkout with `uv run ...`; this wrapper runs it from
# the Nix store with nixpkgs' Python instead (offline, no uv needed at runtime).
{ lib, writeShellApplication, python3 }:
(writeShellApplication {
  name = "miwifi-enable-ssh";
  runtimeInputs = [ python3 ];
  text = ''
    exec python3 ${./miwifi-enable-ssh.py} "$@"
  '';
}).overrideAttrs (old: {
  meta = (old.meta or { }) // {
    description = "Enable non-persistent SSH on a Xiaomi/Redmi MiWiFi router";
    mainProgram = "miwifi-enable-ssh";
    platforms = lib.platforms.linux;
  };
})
