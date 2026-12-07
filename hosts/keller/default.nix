{ config, lib, pkgs, ... }:

{
  imports = [
    ./hardware.nix
    ./minecraft.nix
  ];

  config = {
    system.stateVersion = "22.05";

    networking = {
      hostName = "keller";
      interfaces.enp5s0 = {
        wakeOnLan.enable = true;
      };
      firewall.allowedTCPPorts = [ 80 443 ];
      extraHosts = ''
        10.0.0.10 webuntis.local
        10.0.0.10 content.webuntis.local
      '';
    };

    virtualisation.docker.enable = true;
    hardware.nvidia-container-toolkit.enable = true;

    hardware.keyboard.qmk.enable = true;
    nix.gc.automatic = false;

    marmar = {
      haskell = true;
      nas_client.enable = true;
      nvidiaGpuSupport = true;
      printingSupport = true;
      scanningSupport = true;
      swaySupport = false;
      steam = true;
      uefi = true;
      xmonad.enable = true;
    };

    marmar.users.markus.enable = true;
    marmar.users.markus.extraGroups = [ "cdrom" "video" "render" ];
    home-manager.users.markus.profiles.agda = true;
    home-manager.users.markus.profiles.gui = true;
    home-manager.users.markus.profiles.dev = true;
    home-manager.users.markus.profiles.sway = false;
    home-manager.users.markus.profiles.photo = true;
    home-manager.users.markus.profiles.school = true;

    marmar.users.raphaela.enable = true;
    home-manager.users.raphaela.profiles.school = true;

    marmar.users.gabriel.enable = true;
    home-manager.users.gabriel.profiles.school = true;
    home-manager.users.gabriel.profiles.print3d = true;

    marmar.users.marion.enable = true;

    virtualisation.waydroid.enable = true;

    boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

    nixpkgs.overlays = import ../../bits/overlays/all.nix;

    services.syncthing.enable = true;
    services.postgresql.enable = true;
    services.postgresql.ensureUsers = [ { name = "markus"; ensureDBOwnership = true; ensureClauses = { superuser = true; }; } ];
    services.postgresql.ensureDatabases = [ "markus" ];
    services.postgresql.package = pkgs.postgresql_17;

    environment.etc."sysctl.d/99-for-hogwarts-legacy.conf".text = ''
      vm.max_map_count=1048576
    '';

    environment.systemPackages = with pkgs; [
      llama-cpp-cuda
    ];
  };
}
