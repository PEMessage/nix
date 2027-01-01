# Onboarding scripts

Three scripts take a fresh Linux host to a configured NixOS system, plus one
standalone helper for sops-encrypted inputs.

## Pipeline

### 1. `onboard-kexec.sh`

Boot the target into the in-RAM NixOS installer. No nixosConfiguration is
needed and target disks are not touched. The operator's SSH key is uploaded and
survives into the installer for the next steps.

```sh
ROOT_PASS='...' script/onboard-kexec.sh -H root@1.2.3.4 -p 22 -P 22 -y
```

- `-p`: SSH port on the original system
- `-P`: port reaching guest:22 after kexec (default 22; 1:1 NAT uses 22)
- `-i`: operator key (default `~/.ssh/id_ed25519`)

### 2. `onboard-scan.sh`

Read-only on the kexec'd target: run `nixos-generate-config
--show-hardware-config --no-filesystems` over SSH and write
`<DIR>/hardware-configuration.nix`. Existing files are skipped unless `-F`.

```sh
script/onboard-scan.sh -H root@1.2.3.4 -p 22 -d hosts/<host>/_nixos
```

### 3. `onboard-install.sh`

Run nixos-anywhere phases `disko,install,reboot` -- this wipes the target disk.
Extra files are optional; without `--extra-file` nothing is shipped beyond the
NixOS configuration.

```sh
script/onboard-install.sh -H root@1.2.3.4 -p 22 -c <config> -y
```

Repeatable `-e/--extra-file DIR` copies a local tree into `/mnt`:

```sh
script/onboard-install.sh -H root@1.2.3.4 -c <config> -y \
  --extra-file ./extra-files
```

`hosts/<dir>/_nixos/hardware-configuration.nix` must already exist. New host
files are registered with `git add --intent-to-add` automatically.

## `sops-decrypt.sh`

Generic wrapper: decrypt one or more sops files or directory trees, then run a
command with the decrypted paths substituted for placeholders. Temporary
output is removed when the command exits.

```sh
script/sops-decrypt.sh DIR_OR_FILE [DIR_OR_FILE...] -- COMMAND [ARGS...]
```

Placeholders in arguments after `--`:

- `{1}`, `{2}`, ...: path to the Nth input
- `{}` and `<SECRET>`: alias for `{1}`

Examples:

```sh
# Decrypt a host's secrets tree and pass it to onboard-install.sh
SOPS_AGE_KEY=... script/sops-decrypt.sh secrets/hosts/<host>/root -- \
  script/onboard-install.sh -H root@1.2.3.4 -c <config> -y --extra-file '{}'

# Multiple inputs
script/sops-decrypt.sh secrets/root hosts/<host>/secret.yaml -- \
  bash -c 'echo "$1"; cat "$2"' _ '{1}' '{2}'
```

`sops-decrypt.sh` is intentionally not tied to this repo's secrets layout;
`SOPS_AGE_KEY` / `SOPS_AGE_KEY_FILE` are passed through to sops.

## `lib.sh`

Shared helper functions sourced by the scripts above (`die`, `need`, `runcmd`,
`runeval`, `title`, target/identity validation).
