{
  description = "Build Node.js projects with npm, pnpm, or yarn from a single flake input";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs =
    { self, nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];

      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f (import nixpkgs { inherit system; }));

      libFor =
        pkgs:
        (import ./lib/mk_node_app.nix { inherit pkgs; })
        // (import ./lib/mk_node_deps.nix { inherit pkgs; })
        // (import ./lib/mk_node_apps.nix { inherit pkgs; })
        // (import ./lib/mk_node_apps_update_script.nix {
          inherit pkgs;
          libPath = ./lib;
        });

      mkNodeAppWithPkgs =
        { pkgs, ... }@args: (libFor pkgs).mkNodeApp (builtins.removeAttrs args [ "pkgs" ]);

      mkNodeDepsWithPkgs =
        { pkgs, ... }@args: (libFor pkgs).mkNodeDeps (builtins.removeAttrs args [ "pkgs" ]);

      mkNodeAppsWithPkgs =
        { pkgs, ... }@args: (libFor pkgs).mkNodeApps (builtins.removeAttrs args [ "pkgs" ]);

      mkNodeAppsUpdateScriptWithPkgs =
        { pkgs, ... }@args:
        (libFor pkgs).mkNodeAppsUpdateScript (builtins.removeAttrs args [ "pkgs" ]);

      perSystem = forAllSystems libFor;
    in
    {
      lib = perSystem // {
        mkNodeApp = mkNodeAppWithPkgs;
        mkNodeDeps = mkNodeDepsWithPkgs;
        mkNodeApps = mkNodeAppsWithPkgs;
        mkNodeAppsUpdateScript = mkNodeAppsUpdateScriptWithPkgs;
      };

      checks = forAllSystems (
        pkgs:
        import ./tests/checks.nix {
          inherit pkgs;
          mkNodeApp = self.lib.${pkgs.stdenv.hostPlatform.system}.mkNodeApp;
          mkNodeAppWithPkgs = self.lib.mkNodeApp;
          mkNodeDeps = self.lib.${pkgs.stdenv.hostPlatform.system}.mkNodeDeps;
          mkNodeDepsWithPkgs = self.lib.mkNodeDeps;
          mkNodeApps = self.lib.${pkgs.stdenv.hostPlatform.system}.mkNodeApps;
          mkNodeAppsWithPkgs = self.lib.mkNodeApps;
          mkNodeAppsUpdateScript =
            self.lib.${pkgs.stdenv.hostPlatform.system}.mkNodeAppsUpdateScript;
          mkNodeAppsUpdateScriptWithPkgs = self.lib.mkNodeAppsUpdateScript;
        }
      );

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
