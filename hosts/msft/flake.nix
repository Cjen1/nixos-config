{
  description = "MSFT Home Manager configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    home-manager.url = "github:nix-community/home-manager/release-26.05";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    # Shared nixpkgs revision for Lean projects; see modules/home-manager/lean.nix.
    lean-nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    review-runes = {
      url = "git+https://github.com/cjen1-msft/review-runes.git";
      flake = false;
    };
  };

  outputs =
    {
      nixpkgs,
      home-manager,
      lean-nixpkgs,
      review-runes,
      ...
    }:
    let
      homeConfiguration =
        extraSpecialArgs:
        home-manager.lib.homeManagerConfiguration {
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
          extraSpecialArgs = extraSpecialArgs // {
            leanNixpkgs = lean-nixpkgs;
          };
          modules = [
            ./home.nix
            (import ./review-runes.nix review-runes)
          ];
        };
    in
    {
      homeConfigurations = {
        cjen1-msft = homeConfiguration {
          isRemote = false;
        };
        remote = homeConfiguration {
          isRemote = true;
        };
      } // nixpkgs.lib.mapAttrs' (alias: _: nixpkgs.lib.nameValuePair "remote-${alias}" (homeConfiguration {
        isRemote = true;
        fleetAlias = alias;
      })) (import ./fleet-registry.nix);
    };
}
