{
  description = "NixOS transcription: Meetily packaged for NixOS";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
    in
    {
      packages.${system} = rec {
        meetily = pkgs.callPackage ./pkgs/meetily/package.nix { };
        default = meetily;
      };

      homeManagerModules = rec {
        meetily = import ./modules/home-manager.nix self;
        default = meetily;
      };

      checks.${system} = rec {
        # buzz-gate builds checks.x86_64-linux.default.
        default = pkgs.linkFarmFromDrvs "nixos-transcription-checks" [
          hm-module-eval
          meetily-starts
        ];
        hm-module-eval = pkgs.callPackage ./checks/hm-module-eval.nix {
          module = self.homeManagerModules.meetily;
          meetily = self.packages.${system}.meetily;
        };
        meetily-starts = pkgs.callPackage ./checks/meetily-starts.nix {
          meetily = self.packages.${system}.meetily;
        };
      };

      formatter.${system} = pkgs.nixpkgs-fmt;
    };
}
