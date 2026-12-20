# /etc option declaration. Other modules only contribute entries; this module
# owns the schema, just like a NixOS option module.
{ lib, ... }:
{
  options.embedding.etc = lib.mkOption {
    type = lib.types.attrsOf lib.types.lines;
    default = { };
    description = "Files under /etc, keyed by relative path, with text contents.";
  };
}
