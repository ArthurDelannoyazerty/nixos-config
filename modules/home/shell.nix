# /modules/home/shell.nix
{ config, ... }:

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

    # Single source of truth: all shell setup lives in dotfiles/bash/.bashrc
    initExtra = ''
      if [ -f "${dotfilesDir}/bash/.bashrc" ]; then
        source "${dotfilesDir}/bash/.bashrc"
      fi
    '';
  };

  programs.atuin = {
    enable = true;
    enableBashIntegration = false; # Initialized in dotfiles/bash/.bashrc

    settings = {
      auto_sync = false;
      update_check = false;
      style = "compact";
      inline_height = 10;
      show_preview = true;
    };
  };

  programs.direnv = {
    enable = true;
    enableBashIntegration = false; # Initialized in dotfiles/bash/.bashrc
    nix-direnv.enable = true;
    config.global.load_dotenv = true;
    config.global.hide_env_diff = true;

    stdlib = ''
      if command -v devenv >/dev/null 2>&1; then
        eval "$(devenv direnvrc)"
      fi
    '';
  };

  xdg.configFile."starship.toml" = {
    source = link "starship/starship.toml";
    force = true;
  };
}