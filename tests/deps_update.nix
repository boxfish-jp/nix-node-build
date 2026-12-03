{ pkgs }:
{
  deps-update-python =
    pkgs.runCommand "check-deps-update-python"
      {
        nativeBuildInputs = [
          pkgs.bash
          pkgs.coreutils
          pkgs.diffutils
          pkgs.findutils
          pkgs.gnugrep
        ];
      }
      ''
        ${pkgs.bash}/bin/bash ${./deps_update_test.sh} ${pkgs.python3}/bin/python3 ${../lib/mk_node_apps_deps_update.py}
        touch $out
      '';
}
