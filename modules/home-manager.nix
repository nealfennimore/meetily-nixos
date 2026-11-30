# Home-manager module for Meetily.
#
# Usage in a flake:
#   imports = [ nixos-transcription.homeManagerModules.meetily ];
#   programs.meetily.enable = true;
self:
{ config, lib, pkgs, ... }:

let
  cfg = config.programs.meetily;
in
{
  options.programs.meetily = {
    enable = lib.mkEnableOption "Meetily, a meeting recorder with transcripts and summaries";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.meetily;
      defaultText = lib.literalExpression "nixos-transcription.packages.\${system}.meetily";
      description = "The Meetily package to install.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];
  };
}
