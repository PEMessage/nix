# Declarative Guesthouse Windows 11 guest on the host's AMD GPU.
#
# `guesthouse-win11-amd-gpu-provision` is a one-shot, idempotent script:
# downloads the ISO and AMD Windows driver if needed, creates the machine, and
# runs Guesthouse's unattended Windows install.
{ ... }:
{
  flake.aspects.guesthouse-win11-amd-gpu.nixos =
    { config, lib, pkgs, ... }:
    let
      # Change these here if needed. `iso = null` resolves the official
      # Microsoft Chinese Simplified x64 ISO; otherwise set a local path or
      # direct URL.
      machineName = "win11-amd-gpu";
      iso = null;
      isoLocale = "zh-cn";
      isoLanguage = "chinese (simplified)";
      isoEditionId = "3813";
      amdDriver = "https://drivers.amd.com/drivers/whql-amd-software-adrenalin-edition-26.10.2-win11-b.exe";
      cores = 6;
      ramGiB = 12;
      diskGiB = 160;
      vramGiB = 4;
      lean = true;
      remoteDesktop = true;

      python = pkgs.python3.withPackages (ps: [ ps.curl-cffi ]);

      isoLink = pkgs.writeText "guesthouse-win11-iso-link.py" (
        builtins.readFile ./_script/win11-iso-link.py
      );

      guestSettings = pkgs.writeText "guesthouse-win11-guest-settings.ps1" (
        builtins.readFile ./_script/win11-guest-settings.ps1
      );

      provision = pkgs.writeShellScriptBin "guesthouse-win11-amd-gpu-provision" (
        lib.replaceStrings
          [
            "@PATH@"
            "@GH@"
            "@PYTHON@"
            "@ISO_LINK@"
            "@GUEST_SETTINGS@"
            "@NAME@"
            "@ISO_INPUT@"
            "@DRIVER_INPUT@"
            "@CORES@"
            "@RAM_GIB@"
            "@DISK_GIB@"
            "@VRAM_GIB@"
            "@LEAN@"
            "@REMOTE_DESKTOP@"
            "@ISO_LOCALE@"
            "@ISO_LANGUAGE@"
            "@ISO_EDITION_ID@"
          ]
          [
            (lib.makeBinPath [ pkgs.coreutils pkgs.jq pkgs.curl pkgs.aria2 ])
            "${config.programs.guesthouse.package}/bin/guesthouse-vm"
            "${python}/bin/python3"
            "${isoLink}"
            "${guestSettings}"
            (lib.escapeShellArg machineName)
            (lib.escapeShellArg (if iso == null then "" else iso))
            (lib.escapeShellArg amdDriver)
            (lib.escapeShellArg (toString cores))
            (lib.escapeShellArg (toString ramGiB))
            (lib.escapeShellArg (toString diskGiB))
            (lib.escapeShellArg (toString vramGiB))
            (lib.escapeShellArg (if lean then "on" else "off"))
            (lib.escapeShellArg (if remoteDesktop then "on" else "off"))
            (lib.escapeShellArg isoLocale)
            (lib.escapeShellArg isoLanguage)
            (lib.escapeShellArg isoEditionId)
          ]
          (builtins.readFile ./_script/guesthouse-win11-amd-gpu-provision)
      );
    in
    {
      # One-shot manual provisioning; no systemd unit, nothing runs on login.
      environment.systemPackages = [ provision ];
    };
}
