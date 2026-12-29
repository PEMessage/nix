# Minimal, self-contained VM host. Deliberately imports no profiles/aspects:
# everything needed to boot and be reachable lives here and in _nixos/.
# No disko here: `nixos-rebuild build-image` / the image module owns the
# partition layout. Works on a generic UEFI QEMU/KVM VM (including fnOS).
{ inputs, config, ... }:
{
  flake.modules.nixos."host.vm-opal" = { ... }: {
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
