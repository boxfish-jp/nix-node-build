{ lib }:
{
  isSupportedSource =
    src: builtins.isPath src || lib.isDerivation src || (builtins.isAttrs src && src ? outPath);
}
