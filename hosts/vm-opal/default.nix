# Minimal, self-contained VM host. Deliberately imports no profiles/aspects:
# everything needed to boot and be reachable lives here and in _nixos/.
# Works on a generic QEMU/KVM VM (including fnOS); override the disk device
# with `disko.devices.disk.main.device` if it is not /dev/vda.
{ inputs, config, ... }:
{
  flake.modules.nixos."host.vm-opal" = { ... }: {
    imports = [
      inputs.disko.nixosModules.disko
      ./_nixos/disk-config.nix
    ];

    # --- Virtualisation ---------------------------------------------------
    # Guest agent for host-side shutdown/reboot, IP discovery, etc.
    services.qemuGuest.enable = true;

    # --- Network ----------------------------------------------------------
    networking.useDHCP = true;
    networking.firewall.enable = true;

    # --- SSH --------------------------------------------------------------
    # Root login is key-only by default. Add a key here (or a normal user
    # with wheel) before exposing the VM beyond the local console.
    # users.users.root.openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAA..." ];
    services.openssh.enable = true;

    # --- Nix --------------------------------------------------------------
    nix.settings.experimental-features = [ "nix-command" "flakes" ];
  };

  flake.nixosConfigurations.vm-opal = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    specialArgs = { inherit inputs; };
    modules = [
      ./_nixos/configuration.nix
      config.flake.modules.nixos."host.vm-opal"
    ];
  };
}
