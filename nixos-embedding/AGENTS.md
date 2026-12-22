# AGENTS.md — nixos-embedding

`nixos-embedding/` is a declarative embedded-Linux system builder in Nix. It is
a **sibling of nixpkgs' `nixos/`**, not a profile, flag, or minimal NixOS.

It shares nixpkgs packages and `lib.evalModules` with NixOS, but owns its option
tree, eval entry point, module set, image builders, and `system.build` outputs.
Architecture follows OpenWrt: target/subtarget/device hierarchy, per-target libc
and kernel, BusyBox-class userland, read-only rootfs with persistent overlay,
image-first deployment — but fully declared in Nix and built reproducibly on the
host.

## Current milestone

Step 1 is intentionally tiny. `default.nix` calls `lib.evalModules` with
`modules/module-list.nix`, which loads `etc.nix` (`embedding.etc`),
`hostname.nix` (`embedding.hostname` + `/etc/hostname`), `os-release.nix`
(default `/etc/os-release`), and `base.nix` (assembles
`config.system.build.rootfs`). The rootfs contains `/etc/hostname`,
`/etc/os-release`, and any other `embedding.etc.*` entries.

No target, kernel, initramfs, image, or QEMU boot yet. The example config lives
at `hosts/embedding-example/` and exposes only
`flake.embeddingConfigurations.embedding-example`.

## Hard boundaries

- **Never import `nixpkgs/nixos/modules` or reuse NixOS options.** No `boot.*`,
  `services.*`, systemd units, NixOS activation, generation switching, or NixOS
  module assumptions.
- **Not minimal NixOS.** No systemd requirement, NixOS initrd/activation
  pipeline, or `nixosSystem` wrapper.
- **Share the module system, not its system.** `lib.evalModules`, `mkIf`,
  `mkOption`, and priorities are shared; the assembled system is ours.
- **Share with nixpkgs, not `nixos/`.** Use nixpkgs packages, `pkgsCross`,
  `pkgsStatic`, `pkgsMusl`, `lib` helpers, and kernel builders. Pure image
  builders from `nixos/lib/` may be adapted only if free of NixOS module coupling.
- **No runtime Nix daemon or writable store.** Systems are built and pinned on
  the host, then flashed. The image builder lays out build outputs; modules
  describe the system, not store paths.

## Architecture (OpenWrt as reference)

- **Targets:** target (arch/SoC family) → optional subtarget → device profile.
  Targets own toolchain/libc, kernel source/config/patches, bootloader, image
  format, and flash layout. Devices add DTS, blobs, partition table, and board
  quirks.
- **libc:** musl by default via nixpkgs cross; static BusyBox/init where useful.
  glibc or vendor toolchains only when unavoidable (e.g. closed blobs), scoped
  to that target.
- **Kernel:** pinned source + deterministic config + local patches per target,
  built with nixpkgs kernel builders. No generic distro kernel config. Produce
  kernel image and DTBs; out-of-tree modules build against the exact kernel
  derivation, not NixOS kernel-module machinery.
- **Userland:** BusyBox-class base, no systemd. PID 1 and service supervision
  are configurable modules. Keep the base small; add features explicitly.
- **Images:** `config.system.build.image` is the canonical flashable artifact,
  with parts (kernel, DTB, rootfs, bootloader payload) exposed separately. Rootfs
  is read-only (squashfs/erofs) with tmpfs overlay and persistent state
  partition; ext4/UBI/A-B when required. Separate factory and sysupgrade images
  where relevant. No on-device package manager by default.
- **Configuration:** declarative modules generate `/etc` and runtime config at
  build time; mutable state lives only on explicit persistent paths. Images are
  deterministic and self-contained.

## Prior art

Design references only (no blind copying; keep our boundaries):

- **celun** — https://github.com/celun/celun — non-NixOS embedded Linux on
  nixpkgs with its own `devices/`, `modules/`, `pkgs/`, `lib/` layout.
- **MicrOS** — https://github.com/snugnug/micros — not-os hard fork;
  `lib.microsSystem`, runit default, kernel + initrd + small squashfs.
- **not-os** — https://github.com/cleverca22/not-os — minimal runit-based
  read-only squashfs OS with iPXE/signed boot and QEMU tests.
- **NixNG** — https://github.com/nix-community/NixNG — no-systemd minimal
  sibling; currently container-oriented, good module design.

Adjacent (NixOS-based or build-tool wrappers, not parallel systems):
`mobile-nixos`, `nixos-generators`, `nixos-images`, `nixos-hardware`,
`nixos-on-arm`, `buildroot_flake`, `nix-buildroot`, `nix-for-embedded-folks`.

Our niche: a fully NixOS-parallel system with OpenWrt-style target hierarchy,
musl/BusyBox userland, and read-only rootfs/overlay image model.

## Layout

| Path | Role |
|---|---|
| `default.nix` | Public eval entry point: exposes `config`, `options`, `pkgs`, final image. |
| `lib/` | Eval wrapper (`eval-config.nix`) and pure image builders (squashfs, ext4, UBI, FIT, sysupgrade). No options. |
| `modules/` | Option declarations and implementations: `kernel/`, `boot/`, `image/`, `filesystems/`, `network/`, `services/`, `system/`, `users/`, `hardware/`. |
| `modules/module-list.nix` | Canonical import list of always-on core modules. |
| `targets/` | Per-target trees: kernel config/patches, bootloader, image format, subtargets, devices. |
| `profiles/` | Feature bundles (router, AP, minimal appliance), like `nixos/modules/profiles`. |
| `pkgs/` | Embedding-only derivations: firmware blobs, bootloader tools, BusyBox configs, target patches not in nixpkgs. |
| `tests/` | Eval/build checks and QEMU boot smoke tests for targets and profiles. |

## Conventions

- Modules are lambdas: `{ config, lib, pkgs, ... }: { options = ...; config = ...; }`.
  Never bare attrsets; separate option declarations from `config`.
- Options live under `embedding.*`; build results under `config.system.build.*`,
  with `config.system.build.image` as the canonical flashable artifact.
- Target choices (kernel, libc, bootloader, image format) belong to targets, not
  profiles or service modules. Service modules stay portable across targets.
- New target: create `targets/<target>/...`, register the device in the target
  module, add at least an eval/build check plus a QEMU boot test if emulatable
  (document why if not).
- Prefer nixpkgs packages. Local firmware/blobs live under `pkgs/` or the owning
  target tree, pinned by hash, with unfree license metadata, scoped to devices
  that need them.
- Cross-build: never execute target binaries at build time; use `buildPackages`
  for generators. Avoid `builtins.currentSystem`; use `system` /
  `pkgs.stdenv.hostPlatform`.
- Every option needs a `type`, sensible default or explicit requiredness, and a
  description. Comments explain **why**.
- Tests boot images under QEMU where possible and assert on serial/SSH output.
  Pure eval checks are not a substitute for a boot test.

## Relation to the repository

- The root flake owns host NixOS configurations; `nixos-embedding/` is an
  independent builder library sharing the nixpkgs pin.
- It is not an aspect and must not be imported into `aspects/`, `profile/`, or
  NixOS host configurations. The example lives at `hosts/embedding-example/` and
  only defines `flake.embeddingConfigurations` (never
  `flake.nixosConfigurations`). Adding more embedding flake outputs is a
  separate, explicit step.
- Host-side embedded tools (emulators, proprietary compilers) stay in root
  `pkgs/`; target firmware and userland packages stay here.
