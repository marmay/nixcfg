{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  inputs.agenix = {
    url = "github:ryantm/agenix";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  inputs.home-manager = {
    url = "github:nix-community/home-manager/release-26.11";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  inputs.flake-utils = {
    url = "github:numtide/flake-utils";
  };
  inputs.nixos-hardware = {
    url = "github:NixOS/nixos-hardware/master";
  };
  inputs.davinci-convert = {
    url = "github:marmay/davinci-convert";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  inputs.nix-minecraft = {
    url = "github:Infinidoge/nix-minecraft";
    inputs.nixpkgs.follows = "nixpkgs";
  };
  inputs.roam-server = {
    url = "git+file:///home/markus/devel/hs/roam-server?ref=main";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { self, nixpkgs, home-manager, nixos-hardware, agenix, flake-utils, davinci-convert, nix-minecraft, roam-server, ... }@inputs:
  let
    myOverlays = (import ./bits/overlays/all.nix);
    mkUserPc = { path, system ? "x86_64-linux", extra-modules ? [] }: nixpkgs.lib.nixosSystem {
        system = system;
        specialArgs = {
	  inherit inputs;
	};
        modules = [
          home-manager.nixosModules.default
          {
	    nixpkgs.config.allowUnfree = true;
	    nixpkgs.overlays = [ self.overlays.default ];
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.sharedModules = [ roam-server.homeManagerModules.default ];
          }
          agenix.nixosModules.default
          ./bits/system
          ./users
          path
        ] ++ extra-modules;
      };
  in {
    overlays = { default = nixpkgs.lib.composeManyExtensions myOverlays; };
    nixosConfigurations = {
      bu-ki = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {
	  inherit inputs;
	};
        modules = [
          ./hosts/bu-ki
          agenix.nixosModules.default
        ];
      };
      keller = mkUserPc {
        path = ./hosts/keller;
	extra-modules = [
	  nix-minecraft.nixosModules.minecraft-servers
	];
      };
      nas = mkUserPc {
        path = ./hosts/nas;
      };
      mnb = mkUserPc {
        path = ./hosts/mnb;
        extra-modules = [
          nixos-hardware.nixosModules.lenovo-thinkpad-x13-yoga-3th-gen
        ];
      };
      notebook = mkUserPc {
        path = ./hosts/notebook;
      };
      surface = mkUserPc {
        path = ./hosts/surface;
	system = "aarch64-linux";
	extra-modules = [
	  nixos-hardware.nixosModules.microsoft-surface-pro-intel
	];
      };
    };
    devShells.x86_64-linux.xmonad = let pkgs = nixpkgs.legacyPackages.x86_64-linux; in pkgs.mkShell {
      packages = [
        (pkgs.runCommand "hls-links" {} ''
	   mkdir -p $out/bin
           ln -s ${pkgs.haskell-language-server}/bin/haskell-language-server-9.10.3 $out/bin/haskell-language-server
         '')
        (pkgs.haskellPackages.ghcWithPackages
	  (let cfg = self.nixosConfigurations.mnb.config.services.xserver.windowManager.xmonad;
	    in (hp: [ hp.xmonad ]
                    ++ cfg.extraPackages hp
                    ++ pkgs.lib.optionals cfg.enableContribAndExtras [ hp.xmonad-contrib hp.xmonad-extras ])))
        pkgs.haskell-language-server
        pkgs.ghcid
        pkgs.haskellPackages.fourmolu
        pkgs.haskellPackages.hlint
      ];
    };
  } // flake-utils.lib.eachDefaultSystem (system: {
    legacyPackages = import nixpkgs {
      inherit system;
      config.allowUnfree = true;
      config.overlays = [ self.overlays.default ];
    };
  });
}
