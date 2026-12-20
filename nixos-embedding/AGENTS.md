# AGENTS.md — nixos-embedding

`nixos-embedding/` is a declarative embedded-Linux system builder written in
Nix. It is a **sibling of nixpkgs' `nixos/`**, not a profile, flag, or minimal
variant of NixOS.

Both layers consume the same nixpkgs package set and `lib.evalModules`, but
this one owns its own option tree, evaluation entry point, module set, image
builders, and `system.build` outputs. Architecture follows OpenWrt more than
NixOS: target/subtarget/device hierarchy, per-target libc and kernel, tiny
BusyBox-class userland, read-only rootfs with persistent overlay, image-first
deployment. The difference from OpenWrt is that everything is declared in Nix
and built reproducibly on the host.

## Current milestone

Step 1 is deliberately tiny: `default.nix` calls `lib.evalModules` with the
core module list (`modules/module-list.nix`), which loads `etc.nix` (declares
`embedding.etc`), `hostname.nix` (declares `embedding.hostname` and contributes
`/etc/hostname`), `os-release.nix` (default `/etc/os-release`), and `base.nix`
(upper-layer assembly building `config.system.build.rootfs`). The rootfs tree
contains `/etc/hostname`, `/etc/os-release` and any other `embedding.etc.*`
entries. There is no target, kernel, initramfs, image or QEMU boot yet. The
example configuration lives outside this library at
`hosts/embedding-example/` and exposes
`flake.embeddingConfigurations.embedding-example`. Later steps grow toward the
layout below.

## Hard boundaries

- **Do not import `nixpkgs/nixos/modules` or reuse NixOS options.** No
  `boot.*`, `services.*`, systemd units, NixOS activation scripts, generation
  switching, or NixOS module assumptions. Those belong to a different system.
- **Do not turn this into minimal NixOS.** No systemd requirement, no
  NixOS-style initrd/activation pipeline, and no `nixosSystem` wrapper.
- **Do not copy NixOS module patterns blindly.** The module *system*
  (`lib.evalModules`, `mkIf`, `mkOption`, priorities) is shared; the *system
  being assembled* is ours.
- **Share with nixpkgs, not with `nixos/`.** Use nixpkgs packages, cross sets
  (`pkgsCross`, `pkgsStatic`, `pkgsMusl`), `lib` helpers, and kernel builders
  freely. Small pure image builders in `nixos/lib/` may be adapted only if
  they carry no NixOS module coupling.
- **No runtime dependency on a Nix daemon or writable store.** Systems are
  built and pinned on the host, then flashed. The image builder decides how
  build outputs are laid out in the rootfs; modules describe the system, not
  store paths.

## Architecture (OpenWrt as reference)

- **Target model:** target (arch/SoC family) → optional subtarget → device
  profile. Target definitions own toolchain/libc, kernel source/config/patches,
  bootloader, image format and flash layout. Devices add DTS, blobs, partition
  table and board quirks.
- **libc:** musl by default via nixpkgs cross, static BusyBox/init where
  useful. glibc or vendor toolchains only when unavoidable (e.g. closed
  blobs), scoped to the target that needs them.
- **Kernel:** pinned source + deterministic config + local patches per target,
  built with nixpkgs' kernel builders. No generic distro kernel config.
  Produce kernel image and DTBs; out-of-tree modules build against the exact
  kernel derivation, not NixOS' kernel-module machinery.
- **Userland:** BusyBox-class base, no systemd. PID 1 and service supervision
  are configurable modules, not an assumed init system. Keep base userland
  small; add features explicitly.
- **Images:** final artifact is a flashable image (`config.system.build.image`)
  plus its parts (kernel, DTB, rootfs, bootloader payload). Rootfs is read-only
  (squashfs/erofs) with tmpfs overlay and a persistent state partition by
  default; ext4/UBI/A-B layouts when the target requires them. Separate factory
  and sysupgrade images where relevant. No on-device package manager by default.
- **Configuration:** declarative modules generate `/etc` and runtime config at
  build time; mutable state lives only on explicit persistent paths. Images
  are deterministic and self-contained.

## Layout

Organized like nixpkgs' `nixos/`, plus OpenWrt-style target definitions:

| Path | Role |
|---|---|
| `AGENTS.md` | This file. |
| `default.nix` | Public eval entry point (like `nixos/default.nix`): evaluates a system config and exposes `config`, `options`, `pkgs` and the final image. |
| `lib/` | Eval wrapper (`eval-config.nix`) and pure image builders (squashfs, ext4, UBI, FIT, sysupgrade). No options here. |
| `modules/` | Option declarations and implementations, grouped by domain: `kernel/`, `boot/`, `image/`, `filesystems/`, `network/`, `services/`, `system/`, `users/`, `hardware/`. |
| `modules/module-list.nix` | Canonical import list of always-on core modules (explicit, like `nixos/modules/module-list.nix`). |
| `targets/` | Per-target trees: kernel config/patches, bootloader, image format, subtargets, device modules. |
| `profiles/` | Feature bundles aggregating modules (router, AP, minimal appliance), analogous to `nixos/modules/profiles`. |
| `pkgs/` | Embedding-only derivations: firmware blobs, bootloader tools, BusyBox configs, target patches not belonging in nixpkgs. |
| `tests/` | Eval/build checks and QEMU boot smoke tests for targets and profiles. |

## Conventions

- Write modules as lambdas: `{ config, lib, pkgs, ... }: { options = ...; config = ...; }`.
  Never a bare attrset. Keep option declarations and `config` separated.
- Option namespace is `embedding.*` at the top level of this module tree.
  Build results live under `config.system.build.*`, with
  `config.system.build.image` as the canonical flashable artifact.
- Kernel, libc, bootloader and image-format choices belong to the target, not
  to profiles or service modules. Service modules must stay portable across
  targets.
- A target is added by creating `targets/<target>/...`, registering its device
  in the target module, and adding at least an eval/build check plus a QEMU
  boot test when the target is emulatable. If untestable, document why.
- Prefer nixpkgs packages over local ones. Local firmware/blobs go under
  `pkgs/` or the owning `targets/` tree, pinned by hash, with unfree license
  metadata and scoped to devices that need them.
- Cross-build discipline: never execute target binaries at build time; use
  `buildPackages` for generators. Avoid `builtins.currentSystem`; use the
  evaluated `system`/`pkgs.stdenv.hostPlatform`.
- Every option needs a `type`, sensible default or explicit requiredness, and
  a description. Document why target quirks exist in comments, matching the
  root repo's "comments explain why" rule.
- Tests in `tests/` boot built images under QEMU where possible and assert on
  serial/SSH output. Pure eval checks are not a substitute for a boot test.

## Relation to the repository

- The root flake owns host NixOS configurations; `nixos-embedding/` is an
  independent builder library that happens to share the same nixpkgs pin.
- It is not an aspect and must not be imported into `aspects/`, `profile/`, or
  `hosts/` by default. Wiring it into the flake (e.g. exposing embedding
  systems/images as flake outputs) is a separate, explicit step.
- Host-side build tools for embedded work (emulators, proprietary compilers)
  stay in the root `pkgs/`; target firmware and target userland packages stay
  here.
