{
  pkgs,
  mkNodeApps,
  mkNodeAppsWithPkgs,
  mkNodeAppsUpdateScript,
  mkNodeAppsUpdateScriptWithPkgs,
  hashes,
}:
let
  inherit (pkgs) lib;
  inherit (import ./lib.nix { inherit pkgs; }) check outputCheck;

  npmSource = ./fixtures/npm;

  apps = mkNodeApps {
    packages = {
      fixture-npm = {
        src = npmSource;
        depsHash = hashes.npm;
        version = "1.0.0";
      };
    };
  };

  defaultsApps = mkNodeApps {
    defaults = {
      pruneDev = true;
    };
    packages = {
      pruned = {
        src = npmSource;
        depsHash = hashes.npm;
      };
      unpruned = {
        src = npmSource;
        depsHash = hashes.npm;
        pruneDev = false;
      };
    };
  };

  githubApp = mkNodeApps {
    packages = {
      gh = {
        src = {
          type = "github";
          owner = "boxfish-jp";
          repo = "nix-node-build";
          rev = "v0.1.0";
          hash = lib.fakeHash;
        };
        depsHash = lib.fakeHash;
        packageManager = "npm";
      };
    };
  };

  generatedApps = mkNodeApps {
    packages = import ./fixtures/packages.nix;
  };

  updateScript = mkNodeAppsUpdateScript {
    packages = {
      fixture-npm = {
        src = "./fixtures/npm";
      };
    };
  };

  updateScriptWithPkgs = mkNodeAppsUpdateScriptWithPkgs {
    inherit pkgs;
    packages = {
      fixture-npm = {
        src = "./fixtures/npm";
      };
    };
  };
in
{
  apps-npm = apps.fixture-npm;
  apps-generated = generatedApps.fixture-npm;
  apps-update-script = updateScript;

  apps-npm-output = outputCheck "apps-npm-output" ''
    test -f ${apps.fixture-npm}/package.json
    test -d ${apps.fixture-npm}/node_modules/is-number
    grep -q "built with npm" ${apps.fixture-npm}/dist/index.html
  '';

  apps-pname-defaults-to-entry-name = check "apps-pname-defaults-to-entry-name" (
    apps.fixture-npm.name == "fixture-npm-1.0.0"
  );

  apps-with-pkgs-output = outputCheck "apps-with-pkgs-output" ''
    grep -q "built with npm" ${
      (mkNodeAppsWithPkgs {
        inherit pkgs;
        packages = {
          fixture-npm = {
            src = npmSource;
            depsHash = hashes.npm;
          };
        };
      }).fixture-npm
    }/dist/index.html
  '';

  apps-defaults-are-merged-under-entries = outputCheck "apps-defaults-are-merged-under-entries" ''
    test -d ${defaultsApps.pruned}/node_modules/is-number
    test ! -e ${defaultsApps.pruned}/node_modules/is-odd
    test -d ${defaultsApps.unpruned}/node_modules/is-odd
  '';

  apps-github-src-expands-to-fetch-from-github = check "apps-github-src-expands-to-fetch-from-github" (
    githubApp.gh.src.drvPath
    == (pkgs.fetchFromGitHub {
      owner = "boxfish-jp";
      repo = "nix-node-build";
      rev = "v0.1.0";
      hash = lib.fakeHash;
    }).drvPath
    && githubApp.gh.name == "gh-0.0.0"
  );

  apps-generated-file-output = outputCheck "apps-generated-file-output" ''
    test -d ${generatedApps.fixture-npm}/node_modules/is-number
    grep -q "built with npm" ${generatedApps.fixture-npm}/dist/index.html
  '';

  apps-update-script-is-a-derivation = check "apps-update-script-is-a-derivation" (
    lib.isDerivation updateScript && lib.isDerivation updateScriptWithPkgs
  );
}
