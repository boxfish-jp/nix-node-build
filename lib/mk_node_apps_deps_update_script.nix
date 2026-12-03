{ pkgs }:
let
  inherit (pkgs) lib;

  inherit (import ./mk_node_apps.nix { inherit pkgs; }) mkNodeApps;
in
{
  mkNodeAppsDepsUpdateScript =
    {
      packages,
      defaults ? { },
      name ? "update-node-apps-deps",
      output ? "deps.lock.json",
    }:
    let
      merged = lib.mapAttrs (_: entry: defaults // entry) packages;
      targets = lib.filterAttrs (_: entry: (entry.deps or null) == null) merged;
      staged = lib.mapAttrs (_: entry: entry // { depsHash = lib.fakeHash; }) targets;
      apps = mkNodeApps { packages = staged; };
      # Keep the drv paths as input sources so building the app does not build the deps.
      targetsJson = pkgs.writeText "node-apps-deps-targets.json" (
        builtins.toJSON (
          lib.mapAttrs (
            name: _: builtins.unsafeDiscardOutputDependency (apps.${name}.passthru.deps.drvPath)
          ) targets
        )
      );
      app = pkgs.writeShellApplication {
        inherit name;
        runtimeInputs = [
          pkgs.coreutils
          pkgs.nix
          pkgs.python3
        ];
        text = ''
          exec python3 ${./mk_node_apps_deps_update.py} \
            --targets ${targetsJson} \
            --name ${lib.escapeShellArg name} \
            --default-output ${lib.escapeShellArg output} \
            "$@"
        '';
      };
    in
    app
    // {
      passthru = (app.passthru or { }) // {
        targets = targetsJson;
      };
    };
}
