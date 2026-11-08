{ config, lib, pkgs, ... }:
let
  geogebraMime = pkgs.writeTextDir "share/mime/packages/geogebra.xml" ''
    <?xml version="1.0" encoding="UTF-8"?>
    <mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
      <mime-type type="application/vnd.geogebra.file">
        <comment>GeoGebra-Datei</comment>
        <glob pattern="*.ggb" weight="80"/>
      </mime-type>
      <mime-type type="application/vnd.geogebra.tool">
        <comment>GeoGebra-Werkzeug</comment>
        <glob pattern="*.ggt" weight="80"/>
      </mime-type>
    </mime-info>
  '';
in
{
  options.profiles.school = lib.mkEnableOption "School profile";

  config = lib.mkIf config.profiles.school {
    profiles.latex = true;
    
    home.packages = with pkgs; [
      # Schule
      anki
      # davinci-resolve
      gnumake
      geogebra6
      geogebraMime
      gimp
      inkscape
      libreoffice
      ocamlPackages.cpdf
      onedrive
      pandoc
      pdf2svg
      teams-for-linux
      xournalpp
    ];

    xdg.mimeApps.defaultApplications = {
      "application/vnd.geogebra.file" = "geogebra-ggb.desktop";
      "application/vnd.geogebra.tool" = "geogebra-ggb.desktop";
    };
  };
}
