# Host-specific NixOS module for vm-citrine: volatile config (remote access,
# network) plus the sops secrets wiring. The host imports it in
# `flake.nixosConfigurations.vm-citrine` below, i.e. it enables itself.
args@{ inputs, config, ... }:
{
  flake.modules.nixos."host.vm-citrine" =
    { config, ... }:
    {
      imports = [
        # disko itself; the layout lives in _nixos/disk-config.nix.
        inputs.disko.nixosModules.disko
        ./_nixos/disk-config.nix
      ];

      # --- Network ----------------------------------------------------------
      # DHCP on the virtio NIC, same as the cloud image did.
      networking.useDHCP = true;
      networking.firewall.enable = true;

      # Aliyun (this is an ECS instance) serves DNS from DHCP as
      # 100.100.2.136/.138 and metadata at 100.100.100.200 — all inside
      # 100.64.0.0/10, the CGNAT range Tailscale claims for itself. Tailscale's
      # default ts-input rule ("-s 100.64.0.0/10 ! -i tailscale0 -j DROP") then
      # drops their replies on arrival, which silently kills all name
      # resolution (looks like "no internet", but IP traffic is fine).
      #
      # The fix is NOT in this repo: the tailnet policy file gives this node the
      # node attribute `disable-linux-cgnat-drop-rule` (applied via the tag
      # `tag:disable-linux-cgnat-drop-rule`), which turns that DROP into a
      # RETURN. Removing the tag breaks DNS again — do not "clean it up".
      # https://tailscale.com/docs/reference/cgnat-interoperability

      # --- Self-hosted DERP relay -------------------------------------------
      # The public IP and port are NOT in git: they live in ./derper.yaml,
      # encrypted to this host's age key, and are read at runtime via sops-nix.
      # verifyClients (default true) restricts the relay to nodes in this
      # tailnet. After first start, pin the printed CertName in the tailnet ACL
      # derpMap (journalctl -u tailscale-derper).
      services.ipDerper = {
        enable = true;
        hostFile = config.sops.secrets."derper-host".path;
        portFile = config.sops.secrets."derper-port".path;
      };

      # --- SSH --------------------------------------------------------------
      # Listen on 18622 on all interfaces; the provider NAT-forwards its public
      # endpoint (:18622) to guest :18622. `openFirewall` defaults
      # to true, so the port is opened automatically.
      #
      # No authorized_keys live in git: log in with the root/pem password,
      # whose hash comes from sops (see below).
      services.openssh = {
        enable = true;
        ports = [ 18622 ];
        settings = {
          PermitRootLogin = "yes";
          PasswordAuthentication = true;
          PerSourcePenalties = "yes";

          # Accept env vars pushed by the client via `ssh -o SetEnv=...`, e.g.
          # so `ssh -R 7890:localhost:7890 -o SetEnv=http_proxy=...` makes
          # tools on the server fetch through the client's proxy.
          AcceptEnv = [
            "http_proxy"
            "HTTP_PROXY"
            "https_proxy"
            "HTTPS_PROXY"
            "socks5h_proxy"
            "SOCKS5H_PROXY"
            "no_proxy"
            "NO_PROXY"
          ];
        };
      };

      # Public SSH is brute-forced continuously. NixOS selects
      # nftables-multiport automatically because networking.nftables.enable is
      # true; ignore the tailnet range so tailnet logins can never be banned.
      services.fail2ban = {
        enable = true;
        bantime = "10min";
        maxretry = 15;
        bantime-increment = {
          enable = true;
          maxtime = "7d";
        };
        jails.sshd.settings = {
          findtime = 600;
          # fail2ban 1.1.1's default systemd backend passes an explicit files
          # list (system.journal + user-1000.journal); when system.journal
          # rotates, the still-valid user journal hides the dead cursor, so
          # _reopenJournal never runs and the jail silently stops seeing sshd
          # logs. rotated=1 + journalflags=1 switches to directory mode with
          # LOCAL_ONLY (system + user journals, no static files list), so
          # systemd follows journal rotation natively.
          backend = "systemd[rotated=1,journalflags=1]";
        };
      };

      # --- Small VM (no swap) ------------------------------------------------
      # zram gives the builder some breathing room without a swap file.
      zramSwap.enable = true;

      # --- Secrets (sops) ----------------------------------------------------
      # `secret.yaml` is encrypted to this host's age key, which lives on the
      # host at /var/lib/sops-nix/key.txt (core secrets aspect) and is shipped
      # only at onboard time (script/onboard.sh). See the secrets repo README.
      sops.defaultSopsFile = ./secret.yaml;

      # DERP endpoint values (public IP + port) are encrypted to the same host
      # key in a separate file, so they can be added without decrypting the
      # main secret.yaml.
      sops.secrets."derper-host".sopsFile = ./derper.yaml;
      sops.secrets."derper-port".sopsFile = ./derper.yaml;

      # neededForUsers: read before users are created, so hashedPasswordFile
      # points at a file that already exists.
      sops.secrets."root-password-hash".neededForUsers = true;
      sops.secrets."pem-password-hash".neededForUsers = true;

      users.users.root.hashedPasswordFile = config.sops.secrets."root-password-hash".path;
      users.users.pem.hashedPasswordFile = config.sops.secrets."pem-password-hash".path;

      home-manager.sharedModules = [ args.config.flake.modules.homeManager."host.vm-citrine" ];
    };

  flake.modules.homeManager."host.vm-citrine" = { ... }: {
    home.stateVersion = "26.05";
  };

  flake.nixosConfigurations.vm-citrine = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    specialArgs = { inherit inputs; };
    modules = [
      ./_nixos/configuration.nix
      config.flake.modules.nixos."host.vm-citrine"
      # flake-parts scope, so `config.flake` is the outer config here.
      config.flake.modules.nixos.kernel
      config.flake.modules.nixos."user.pem"
      config.flake.modules.nixos.server
      config.flake.modules.nixos.derper
    ];
  };
}
