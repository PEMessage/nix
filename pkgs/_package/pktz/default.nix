# pktz — eBPF per-process / per-connection network traffic monitor.
#
# Upstream ships the compiled eBPF objects (internal/collector/pktz_bpf*.o)
# checked in, so only the Go build is needed. No clang/bpftool at build time.
{
  lib,
  buildGoModule,
  fetchFromGitHub,
}:
buildGoModule rec {
  pname = "pktz";
  version = "0.3.0";

  src = fetchFromGitHub {
    owner = "immanuwell";
    repo = "pktz";
    rev = version;
    hash = "sha256-ZN93HibeBxy+DgJKP9Q7opj94s1hUJbVh2O8Zf4NdDE=";
  };

  # go.mod is at the repository root; the module lives in main.go.
  vendorHash = "sha256-2Z5iTX87sCwa28FKshy8fCi1NSBQ0XodP4Qrus4Nj3A=";

  # Expose the rest of what the TUI sees on /metrics: process PPS / retransmit
  # counters and per-connection traffic (local/remote/proto/state + rates).
  patches = [ ./metrics-extended.patch ];

  ldflags = [ "-s" "-w" ];

  meta = {
    description = "eBPF-powered network traffic monitor, per process and per connection";
    homepage = "https://github.com/immanuwell/pktz";
    license = lib.licenses.mit;
    mainProgram = "pktz";
    platforms = lib.platforms.linux;
  };
}
