{ pkgs }:
let
  inherit (pkgs) lib;

  inherit (import ./source.nix { inherit lib; }) isSupportedSource;

  inherit (import ./mk_node_app.nix { inherit pkgs; }) mkNodeApp;

  assertSupportedSource =
    name: src:
    if isSupportedSource src then
      src
    else
      throw "mkNodeApps: entry \"${name}\": src must be a path, a derivation, or a path-like set with an outPath attribute.";
in
{
  mkNodeApps =
    {
      packages,
      defaults ? { },
    }:
    lib.mapAttrs (
      name: entry:
      let
        merged =
          defaults
          // entry
          // {
            src = assertSupportedSource name (
              (defaults // entry).src
                or (throw "mkNodeApps: entry \"${name}\" is missing the required \"src\" attribute.")
            );
          };
      in
      mkNodeApp (merged // lib.optionalAttrs (!(merged ? pname)) { pname = name; })
    ) packages;
}
