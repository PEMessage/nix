{ ... }:
{
  # Browser-based device configurators (M HUB for MCHOSE mice, VIA/QMK for
  # keyboards, headset EQ pages, ...) speak WebHID, which opens /dev/hidraw*
  # directly. systemd's udev rules never tag hidraw with uaccess, so NixOS
  # ships those nodes as root:root 0600: a page can still list the device the
  # user already granted, but every open() fails with "Failed to open the
  # device" and the settings are silently dropped. 60-steam-vr.rules does
  # exactly this for VR headsets.
  #
  # MODE="0660" is load-bearing, not cosmetic: logind adds the uaccess ACL as a
  # named user entry whose mask is the group permission bits, so a 0600 node
  # would mask the ACL back to no access. Seat-scoped, so only the local
  # logged-in user gets it, which is on par with the /dev/input/event* access
  # the compositor already has.
  #
  # The file number is load-bearing too. extraRules would land in 99-local.rules,
  # but the tag only turns into an ACL via 73-seat-late.rules
  # (`TAG=="uaccess", RUN{builtin}+="uaccess"`), which udev parses before 99, so
  # a device added mid-session never got an ACL — only a later seat activation
  # re-triggered the already-tagged nodes and fixed them. Shipping our own 70-*
  # file puts the tag before 73 so the add event applies the ACL right away.
  # (Do not instead add RUN{builtin}+="uaccess" in extraRules: nixpkgs verifies
  # the rules with systemd-minimal's udevadm, which has no uaccess builtin and
  # aborts the build with "Unknown builtin command".)
  flake.aspects.hidraw.nixos = { pkgs, ... }: {
    services.udev.packages = [
      (pkgs.writeTextFile {
        name = "hidraw-uaccess-udev-rules";
        destination = "/etc/udev/rules.d/70-hidraw-uaccess.rules";
        text = ''
          KERNEL=="hidraw*", SUBSYSTEM=="hidraw", MODE="0660", TAG+="uaccess"
        '';
      })
    ];
  };
}
