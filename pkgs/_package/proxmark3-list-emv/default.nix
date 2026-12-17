# proxmark3 from PEMessage's fork, `list-emv` branch:
# https://github.com/PEMessage/proxmark3/tree/list-emv
#
# The branch carries the workaround from upstream issue #1582:
# https://github.com/RfidResearchGroup/proxmark3/issues/1582#issuecomment-1060360923
#
# Long HF/EMV frames exceed the 16-bit `duration` field in `tracelog_hdr_t`
# and previously got clamped to 0xFFFF (showing end == start for long frames).
# The branch stores duration divided by 4 in firmware and multiplies it back by
# 4 in the client, giving 4x the representable range at the cost of 4-tick
# precision.
#
# A workaround, not an upstream-quality fix: it changes the trace format
# semantics, so the patched client and patched firmware must be used together.
{
  fetchFromGitHub,
  proxmark3,
}:
proxmark3.overrideAttrs (old: {
  pname = "proxmark3-list-emv";
  src = fetchFromGitHub {
    owner = "PEMessage";
    repo = "proxmark3";
    rev = "2e0a2e4185d59d09b934de02d91c39c73e401f73"; # list-emv
    hash = "sha256-k752At04iZ76aZHwqSC5GhpbhFrJoxmWBjUMjFIlac8=";
  };

  meta = old.meta // {
    description = "${old.meta.description} (16-bit trace duration scaled by 4 for long frames)";
  };
})
