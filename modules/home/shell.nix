# /modules/home/shell.nix
{ pkgs, config, lib, ... }:

let
  dotfilesDir = "${config.home.homeDirectory}/nixos-config/dotfiles";
  link = path: config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/${path}";
in
{
  home = {
    username = "arthur";
    homeDirectory = "/home/arthur";
    stateVersion = "25.05";
  };

  programs.bash = {
    enable = true;

    initExtra = ''
      if [ -f "${dotfilesDir}/bash/.bashrc" ]; then
        source "${dotfilesDir}/bash/.bashrc"
      fi
    '';
  };

  programs.atuin = {
    enable = true;
    enableBashIntegration = true;

    settings = {
      auto_sync = false;
      update_check = false;
      style = "compact";
      inline_height = 10;
      show_preview = true;
    };
  };

  xdg.configFile."starship.toml" = {
    source = link "starship/starship.toml";
    force = true;
  };
}