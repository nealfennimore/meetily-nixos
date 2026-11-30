# Evaluate the home-manager module with a stub for home.packages. Home-manager
# is not an input of this flake, so this checks the module logic only: with
# programs.meetily.enable, the Meetily package must be in home.packages, and
# without it, the list must be empty.
{ lib, pkgs, runCommand, module, meetily }:

let
  eval = enable: lib.evalModules {
    modules = [
      module
      {
        options.home.packages = lib.mkOption {
          type = lib.types.listOf lib.types.package;
          default = [ ];
        };
        config._module.args.pkgs = pkgs;
        config.programs.meetily.enable = enable;
      }
    ];
  };
  on = (eval true).config.home.packages;
  off = (eval false).config.home.packages;
in
assert lib.assertMsg (on == [ meetily ]) "enable = true must install exactly the meetily package";
assert lib.assertMsg (off == [ ]) "enable = false must install nothing";
runCommand "hm-module-eval" { } "touch $out"
