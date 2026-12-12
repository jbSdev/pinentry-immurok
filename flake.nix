{
  description = "Touch-first pinentry for gpg-agent using the immurok fingerprint key";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Only used by `checks`; consumers can point it at their own copy with
    # `inputs.home-manager.follows`.
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      overlays.default = final: _prev: {
        pinentry-immurok = final.callPackage ./nix/package.nix { };
      };

      packages = forAllSystems (pkgs: rec {
        pinentry-immurok = pkgs.callPackage ./nix/package.nix { };
        default = pinentry-immurok;
      });

      homeModules = {
        pinentry-immurok = ./nix/home-manager.nix;
        default = self.homeModules.pinentry-immurok;
      };

      checks = forAllSystems (
        pkgs:
        let
          args = { inherit self pkgs home-manager; };
        in
        {
          # The package build runs shellcheck and the protocol tests.
          package = self.packages.${pkgs.stdenv.hostPlatform.system}.pinentry-immurok;
          home-manager = import ./tests/home-manager.nix args;
          formatting =
            pkgs.runCommand "pinentry-immurok-formatting"
              {
                nativeBuildInputs = [
                  pkgs.nixfmt
                  pkgs.shfmt
                ];
              }
              ''
                find ${self} -name '*.nix' -exec nixfmt --check {} +
                shfmt -d ${self}/pinentry-immurok ${self}/tests/protocol.sh ${self}/tests/stubs
                touch $out
              '';
        }
      );

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [
            pkgs.shellcheck
            pkgs.shfmt
            pkgs.nixfmt
          ];
        };
      });
    };
}
