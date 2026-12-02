{ config, lib, pkgs, inputs, ... }:
let
  forge-1-20-1 = { jre = pkgs.temurin-bin-17; version = "1.20.1-47.3.22"; hash = "sha256-uB4WO6JAvkr269z92xPvZcoX/Grrylyu2iBoxH2rzPs="; };
  forge-1-7-10 = { jre = pkgs.temurin-bin-8; version = "1.7.10-10.13.4.1614-1.7.10"; hash = "sha256-pdYHV9izBZOSM6lC1Ql/p4gW0RbvkILAMGb+Zp4BDH8="; };

  installer = s: pkgs.fetchurl {
    url = "https://maven.minecraftforge.net/net/minecraftforge/forge/${s.version}/forge-${s.version}-installer.jar";
    hash = s.hash;
  };

  forge-server = s: pkgs.writeShellScriptBin "minecraft-server" ''
    if [ ! -f "./forge-${s.version}-universal.jar" ]; then
      ${s.jre}/bin/java -jar ${installer s} --installServer
      rm -f installer.log run.sh run.bat user_jvm_args.txt
    fi
    exec ${s.jre}/bin/java "$@" -jar "./forge-${s.version}-universal.jar" nogui
  '';

in
{
  config =
  {
    nixpkgs.overlays = [ inputs.nix-minecraft.overlay ];
    nixpkgs.config.allowUnfree = true;
    networking.firewall.allowedTCPPorts = [ 24465 ];
    networking.firewall.allowedUDPPorts = [ 24454 24455 24465 ];
    services.minecraft-servers = {
      enable = true;
      eula = true;
      openFirewall = true;
      servers = {
        lord-of-the-rings = {
	  enable = true;
          package = forge-server forge-1-7-10;
          serverProperties = {
            online-mode = false;
            server-port = 24455;
            level-name = "middleearth";
            level-type = "middleearth";
            allow-nether = true;
            enable-rcon = true;
            "rcon.port" = 24465;
            "rcon.password" = "********";
          };
          whitelist = {};
          symlinks = {
            mods = pkgs.linkFarmFromDrvs "mods" (builtins.attrValues {
              LordOfTheRings = pkgs.stdenv.mkDerivation {
                name = "minecraft-mod-lord-of-the-rings-36.15.jar";
                src = ./minecraft-mods/.;
                phases = [ "unpackPhase" "installPhase" ];
                installPhase = ''
                  cp $src/LOTRModv36.15.jar $out
                '';
              };
            });
          };
        };

        main = {
          enable = true;
          package = forge-server forge-1-20-1;
          serverProperties = {
            online-mode = false;
          };
          whitelist = {};
          symlinks = {
            mods = pkgs.linkFarmFromDrvs "mods" (builtins.attrValues {
              VillagerRecruits = pkgs.fetchurl {
                url = "https://cdn.modrinth.com/data/WOg9lm4u/versions/2zXpVxK4/recruits-1.20.1-1.15.2.jar";
                sha512 = "4e96966eca175cc362d5b675c3c08a70ad8ae15b058b445d93b1db95ff87e2cac8ffa37e7e9218d46df52ad704389642d7bda1d4cfa9581ac2d62553d708f61f";
              };
              VillagerWorkers = pkgs.fetchurl {
                url = "https://cdn.modrinth.com/data/Pqlv7VM3/versions/49csRXJc/workers-1.20.1-2.0.3.jar";
                sha512 = "6638b58232ba8f60aecbe4fcae7884f91ec281a6e1f254d6a9b97b95b00c6e8a6f66c368e6539c84afe58b55f4dafee2bedca572c70cd6655f58850a9d4670fd";
              };
              SiegeWeapons = pkgs.fetchurl {
                url = "https://cdn.modrinth.com/data/d4elsJgD/versions/wtETPu9o/siegeweapons-1.20.1-0.2.5.jar";
                sha512 = "e2b782b39e5209d831ea5074348120ac0ebe31b94e583fcd97e26030d2fb2c234ac8a1ad2c313c7d0738b80a3908da4ad7c21ce3214fa3da941082e19fdc111d";
              };
              SmallShips = pkgs.fetchurl {
                url = "https://cdn.modrinth.com/data/rGWEHQrP/versions/58DKgNnY/smallships-forge-1.20.1-2.0.0-b1.4.jar";
                sha512 = "96eb4b05e2ca71e6f608811da0e1687a9744421b84e7c876e9a36cd2cdc30bf3c7174525c0915f87be30bd840d39f7b7aa8e0dde19747a495ff5c1a57b701dac";
              };
              DrinkBeerRefill = pkgs.fetchurl {
                url = "https://cdn.modrinth.com/data/RZwVw5iA/versions/rOSCLvXP/drinkbeer-refill-1.20.1-1.0.5.jar";
                sha512 = "f78966887ff311e359cd32dd8113e4c95592dd731cd9e21db4feb9e3fbe36e6e3b1288c19665dade0a3edd139ac97400a3e1b9cbbff99f80a629b20da6b2efd4";
              };
              AnotherFurniture = pkgs.fetchurl {
                url = "https://cdn.modrinth.com/data/ulloLmqG/versions/S9tNKT5R/another_furniture-forge-1.20.1-3.0.4.jar";
                sha512 = "c57011a7e078cdb05ca05123d2ca3d01b1f3baca3555c067150e23d75268bb250b45a780da1488a49c08c46f6ed38e883f6cd47981babffe43b5f501984f1afc";
              };
	      SimpleVoiceChat = pkgs.fetchurl {
	        url = "https://cdn.modrinth.com/data/9eGKb6K1/versions/S11m0QIb/voicechat-forge-1.20.1-2.6.22.jar";
                sha512 = "I8izpZP+UGr42ODtwK+0U0l3fVzepB/8P6ma/C47m8d3C7mVH2dAF+pbPCPhEbDGAx69YYIMmgtRkeOZLZyHmA==";
              };
	      CastleBlocks = pkgs.fetchurl {
	        url = "https://cdn.modrinth.com/data/Npcn4hpS/versions/R7BxOQU7/castleblocks-1.0.12-forge-1.20.1.jar";
                sha512 = "L+lZt56IIgRK9tIeN+koSriVH5K6huFNSwZiyEOgdDqIS9xqCw0+rEbMoro0Byr+jH6BRa/zurE9lMONcwgKPg==";
              };
            });
          };
        };
      };
    };
  };
}
