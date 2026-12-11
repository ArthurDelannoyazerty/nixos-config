{ pkgs, config, lib, ... }:

let
  version = "2.5.0";

  antaresJar = pkgs.fetchurl {
    url = "https://github.com/flandreas/antares/releases/download/v2.5.0/antares-2.5.0-all.jar";
    hash = "sha256-pMBQXcSkB7fjOjvUj6LIEjVOduqztIM83R276sqAcfI=";
  };

  isPortable = config.networking.hostName == "nixos-portable";

  desktopItem = pkgs.makeDesktopItem {
    name = "antares";
    desktopName = "Antares";
    comment = "Digital Logic Circuit Simulator";
    exec = "antares %f";
    terminal = false;
    categories = [ "Education" "Electronics" "Engineering" ];
  };

  antares = pkgs.stdenvNoCC.mkDerivation {
    pname = "antares";
    inherit version;
    dontUnpack = true;
    nativeBuildInputs = [ pkgs.makeWrapper ];

    # Tip: if UI looks too small on nixos-portable, add:
    #   ${lib.optionalString isPortable ''--add-flags "-Dsun.java2d.uiScale=1.5"''}
    # inside makeWrapper below (before --add-flags "-jar ...").
    installPhase = ''
      runHook preInstall
      mkdir -p $out/share/java $out/bin $out/share/applications
      cp ${antaresJar} $out/share/java/antares.jar

      makeWrapper ${pkgs.jdk25}/bin/java $out/bin/antares \
        --set _JAVA_AWT_WM_NONREPARENTING "1" \
        --add-flags "-Dsun.java2d.xrender=false" \
        --add-flags "-Xms512m" \
        --add-flags "-Xmx4g" \
        --add-flags "-Dawt.useSystemAAFontSettings=on" \
        --add-flags "-Dswing.aatext=true" \
        --add-flags "-jar $out/share/java/antares.jar"

      cp ${desktopItem}/share/applications/* $out/share/applications/
      runHook postInstall
    '';
  };
in
{
  environment.systemPackages = [ antares ];

  home-manager.users.arthur.services.git-sync = {
    enable = true;
    repositories.antares = {
      path = "/home/arthur/antares-workspace";
      uri = "https://github.com/ArthurDelannoyazerty/antares-circuits.git";
      interval = 300;
      extraPackages = [ pkgs.gh ];
    };
  };
}