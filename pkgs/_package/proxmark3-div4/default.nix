# proxmark3 with the workaround from upstream issue #1582:
# https://github.com/RfidResearchGroup/proxmark3/issues/1582#issuecomment-1060360923
#
# Long HF/EMV frames exceed the 16-bit `duration` field in `tracelog_hdr_t`
# and previously got clamped to 0xFFFF (showing end == start for long frames).
# The patch stores duration divided by 4 in firmware and multiplies it back by
# 4 in the client, giving 4x the representable range at the cost of 4-tick
# precision.
#
# A workaround, not an upstream-quality fix: it changes the trace format
# semantics, so the patched client and patched firmware must be used together.
{ proxmark3 }:
proxmark3.overrideAttrs (old: {
  pname = "proxmark3-div4";
  patches = (old.patches or [ ]) ++ [ ./duration-div4.patch ];

  meta = old.meta // {
    description = "${old.meta.description} (16-bit trace duration scaled by 4 for long frames)";
  };
})
