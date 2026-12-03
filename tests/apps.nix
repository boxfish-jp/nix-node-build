{
  pkgs,
  mkNodeApps,
  mkNodeAppsWithPkgs,
  mkNodeAppsDepsUpdateScript,
  mkNodeAppsDepsUpdateScriptWithPkgs,
  mkNodeDeps,
  hashes,
}:
let
  inherit (pkgs) lib;
  inherit (import ./lib.nix { inherit pkgs; }) check outputCheck expectThrows;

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

  pathLikeApps = mkNodeApps {
    packages = {
      fixture-npm = {
        src = {
          outPath = "${npmSource}";
        };
        depsHash = hashes.npm;
        version = "1.0.0";
      };
    };
  };

  sharedDeps = mkNodeDeps {
    src = npmSource;
    depsHash = hashes.npm;
    packageManager = "npm";
  };

  updateScript = mkNodeAppsDepsUpdateScript {
    packages = {
      fixture-npm = {
        src = npmSource;
      };
    };
  };

  updateScriptWithPkgs = mkNodeAppsDepsUpdateScriptWithPkgs {
    inherit pkgs;
    packages = {
      fixture-npm = {
        src = npmSource;
      };
    };
  };

  updateScriptWithSharedDeps = mkNodeAppsDepsUpdateScript {
    packages = {
      normal = {
        src = npmSource;
        depsHash = hashes.npm;
      };
      shared = {
        src = throw "skipped entry must not be evaluated";
        deps = sharedDeps;
      };
      nullable = {
        src = npmSource;
        deps = null;
      };
    };
  };

  updateScriptWithSrcDefaults = mkNodeAppsDepsUpdateScript {
    defaults = {
      src = npmSource;
    };
    packages = {
      fixture-npm = { };
    };
  };

  updateScriptWithDerivationDefaults = mkNodeAppsDepsUpdateScript {
    defaults = {
      nodejs = pkgs.nodejs_22;
    };
    packages = {
      fixture-npm = {
        src = npmSource;
      };
    };
  };
in
{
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

  apps-path-like-src-output = outputCheck "apps-path-like-src-output" ''
    test -f ${pathLikeApps.fixture-npm}/package.json
    test -d ${pathLikeApps.fixture-npm}/node_modules/is-number
    grep -q "built with npm" ${pathLikeApps.fixture-npm}/dist/index.html
  '';

  apps-string-src-throws = check "apps-string-src-throws" (
    expectThrows (
      (mkNodeApps {
        packages = {
          bad = {
            src = "./fixtures/npm";
            depsHash = hashes.npm;
          };
        };
      }).bad.drvPath
    )
  );

  apps-deps-update-script-is-a-derivation = check "apps-deps-update-script-is-a-derivation" (
    builtins.seq updateScript.drvPath (builtins.seq updateScriptWithPkgs.drvPath true)
  );

  apps-deps-update-skips-deps-entries = check "apps-deps-update-skips-deps-entries" (
    builtins.seq updateScriptWithSharedDeps.drvPath true
  );

  apps-deps-update-accepts-src-defaults = check "apps-deps-update-accepts-src-defaults" (
    builtins.seq updateScriptWithSrcDefaults.drvPath true
  );

  apps-deps-update-accepts-derivation-defaults = check "apps-deps-update-accepts-derivation-defaults" (
    builtins.seq updateScriptWithDerivationDefaults.drvPath true
  );

  apps-deps-update-targets-content = outputCheck "apps-deps-update-targets-content" ''
    targets=${updateScriptWithSharedDeps.passthru.targets}
    grep -q '"normal"' "$targets"
    grep -q '"nullable"' "$targets"
    if grep -q '"shared"' "$targets"; then
      echo "the shared entry must not be in targets" >&2
      exit 1
    fi
  '';

  apps-deps-update-script-runs = outputCheck "apps-deps-update-script-runs" ''
    ${lib.getExe updateScript} --help >/dev/null
  '';

  apps-deps-update-get-exe = check "apps-deps-update-get-exe" (
    lib.isString (lib.getExe updateScript)
  );
}
