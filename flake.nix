{
  description = "LearnHarness — an agent harness for efficient learning";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forEachSupportedSystem =
        f:
        nixpkgs.lib.genAttrs supportedSystems (
          system:
          f {
            inherit system;
            pkgs = import nixpkgs { inherit system; };
          }
        );
    in
    {
      formatter = forEachSupportedSystem ({ pkgs, ... }: pkgs.nixfmt-rfc-style);

      packages = forEachSupportedSystem (
        { pkgs, ... }:
        let
          learnharness = pkgs.callPackage ./nix/package.nix { };
        in
        {
          inherit learnharness;
          default = learnharness;
        }
      );

      devShells = forEachSupportedSystem (
        { pkgs, ... }:
        {
          default = pkgs.mkShellNoCC {
            packages = with pkgs; [
              nodejs_22
            ];
          };
        }
      );

      checks = forEachSupportedSystem (
        { system, ... }:
        {
          package = self.packages.${system}.default;
        }
      );
    };
}
