{ pkgs }:
let
  inherit (pkgs) lib;

  inherit (import ./mk_node_app.nix { inherit pkgs; }) mkNodeApp;

  # Expand the src of one entry into a value mkNodeApp accepts.
  # Supported forms:
  # - a path or a derivation: passed through unchanged
  # - { type = "github"; owner; repo; rev; hash; ... }: expanded with
  #   pkgs.fetchFromGitHub. Every attribute other than "type" is forwarded,
  #   so fetchFromGitHub options such as fetchSubmodules can be given too.
  resolveSource =
    name: src:
    if builtins.isPath src || lib.isDerivation src then
      src
    else if builtins.isAttrs src && (src.type or null) == "github" then
      pkgs.fetchFromGitHub (removeAttrs src [ "type" ])
    else if builtins.isAttrs src then
      throw "mkNodeApps: entry \"${name}\": unsupported src specification. Use a path, a derivation, or { type = \"github\"; owner; repo; rev; hash; }."
    else
      throw "mkNodeApps: entry \"${name}\": src must be a path, a derivation, or a declarative source specification.";
in
{
  # Build a set of Node.js projects from a single declarative expression.
  #
  # mkNodeApps {
  #   packages = {
  #     my-app = {
  #       version = "1.0.0";
  #       src = { type = "github"; owner = "..."; repo = "..."; rev = "..."; hash = "..."; };
  #       depsHash = "sha256-...";
  #     };
  #     local-app = { src = ./local-app; depsHash = "sha256-..."; };
  #   };
  #   defaults = { pruneDev = true; };
  # }
  # => { my-app = «derivation»; local-app = «derivation»; }
  #
  # Each entry takes the same arguments as mkNodeApp. "defaults" is merged
  # under every entry, so an entry wins over "defaults". When an entry does
  # not set "pname", the entry name is used as the pname.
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
            src = resolveSource name (
              (defaults // entry).src
                or (throw "mkNodeApps: entry \"${name}\" is missing the required \"src\" attribute.")
            );
          };
      in
      mkNodeApp (
        merged // lib.optionalAttrs (!(merged ? pname)) { pname = name; }
      )
    ) packages;
}
