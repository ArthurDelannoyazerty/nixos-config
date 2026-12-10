{ pkgs, config, lib, osConfig, ... }:

let
  version = "2.5.0";

  antaresJar = pkgs.fetchurl {
    url = "PASTE_URL_FROM_STEP_1";
    hash = "sha256-PASTE_HASH_FROM_STEP_1";
  };

  isPortable = osConfig.networking.hostName == "nixos-portable";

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

    installPhase = ''
      runHook preInstall
      mkdir -p $out/share/java $out/bin $out/share/applications
      cp ${antaresJar} $out/share/java/antares.jar

      makeWrapper ${pkgs.jdk25}/bin/java $out/bin/antares \
        --set _JAVA_AWT_WM_NONREPARENTING "1" \
        --add-flags "-Dawt.useSystemAAFontSettings=on" \
        --add-flags "-Dswing.aatext=true" \
        --add-flags "-jar $out/share/java/antares.jar"

      # Tip: if UI looks too small on nixos-portable, add this line before -jar:
      # ''${lib.optionalString isPortable ''--add-flags "-Dsun.java2d.uiScale=1.5"''}

      cp ${desktopItem}/share/applications/* $out/share/applications/
      runHook postInstall
    '';
  };
in
{
  home.packages = [ antares ];

  # Automatic background Git sync (inotify on local saves + 5 min remote poll)
  services.git-sync = {
    enable = true;
    repositories.antares = {
      path = "${config.home.homeDirectory}/antares-workspace";
      uri = "https://github.com/ArthurDelannoyazerty/antares-circuits.git";
      interval = 300;
      # Uses your existing `programs.gh` credential helper instead of Bitwarden's SSH agent
      extraPackages = [ pkgs.gh ];
    };
  };
}