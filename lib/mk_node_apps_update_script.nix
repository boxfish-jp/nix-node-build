{ pkgs, libPath }:
let
  inherit (pkgs) lib;
in
{
  # Generate a shell application that regenerates a packages file for
  # mkNodeApps from a minimal declaration.
  #
  # mkNodeAppsUpdateScript {
  #   packages = {
  #     my-app = { src = { type = "github"; owner = "..."; repo = "..."; }; };
  #     local-app = { src = "./local-app"; };
  #   };
  #   output = "packages.nix";
  # }
  #
  # Running the generated application resolves every GitHub source to its
  # largest version tag (rev + hash), recomputes the depsHash of every
  # entry, and writes the complete declaration to "output" (which can be
  # overridden with the first command line argument). Import the generated
  # file and pass it to mkNodeApps as its "packages" argument.
  #
  # The declaration must be plain data (strings, numbers, booleans, lists
  # and attribute sets): it is serialized to JSON when this function is
  # evaluated. In the declaration, a string "src" is a path relative to
  # the generated file. "defaults" takes the same common mkNodeApp
  # arguments as mkNodeApps and is only used while recomputing the
  # depsHashes; pass it to mkNodeApps again when building.
  #
  # The nixpkgs used to recompute the depsHashes is taken from
  # "nixpkgsPath", which defaults to pkgs.path (the nixpkgs that produced
  # the given pkgs). Pass it explicitly if that is not the nixpkgs the
  # packages will be built with.
  mkNodeAppsUpdateScript =
    {
      packages,
      defaults ? { },
      name ? "update-node-apps",
      output ? "packages.nix",
      nixpkgsPath ? pkgs.path or null,
    }:
    if nixpkgsPath == null then
      throw "mkNodeAppsUpdateScript: could not determine the nixpkgs source path from pkgs. Pass nixpkgsPath explicitly."
    else
      let
        # Embed the nixpkgs path as a plain string. Interpolating the
        # path itself would copy the whole nixpkgs tree into the store
        # again as a string-context reference; the path is only read by
        # the script at run time. (It stays alive in the store as long as
        # the consuming flake also references that nixpkgs, which is the
        # normal case.)
        nixpkgsPathString = builtins.unsafeDiscardStringContext (builtins.toString nixpkgsPath);
        declaration = pkgs.writeText "node-apps-declaration.json" (
          builtins.toJSON {
            inherit packages defaults;
          }
        );
      in
      pkgs.writeShellApplication {
        inherit name;
        runtimeInputs = [
          pkgs.coreutils
          pkgs.git
          pkgs.nix
          pkgs.python3
        ];
        text = ''
          exec python3 ${libPath}/mk_node_apps_update.py \
            --decl ${declaration} \
            --pkgs-path ${nixpkgsPathString} \
            --lib-path ${libPath} \
            --output "''${1:-${output}}"
        '';
      };
}
