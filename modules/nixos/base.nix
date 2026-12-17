{ pkgs, lib, inputs, ... }:


let 
  system = pkgs.stdenv.hostPlatform.system;
  indexPackages = inputs.nix-index-database.packages.${system};

  commaWithDb = pkgs.callPackage
    "${inputs.nix-index-database}/comma-wrapper.nix"
    {
      nix-index-database = indexPackages.nix-index-stable-small-database;
    };
in 
{
  # Basic system settings
  system.stateVersion = "25.05";
  time.timeZone = "Europe/Paris";
  i18n.defaultLocale = "en_US.UTF-8";

  console.useXkbConfig = true;
  services.xserver.xkb.layout = lib.mkDefault "fr";
  services.tailscale.enable = lib.mkDefault true;

  # Documentation DAG Nix config
  imports = [
    inputs.home-manager.nixosModules.home-manager
  ];

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "backup";
  };

  # Enable networking
  networking.networkmanager.enable = true;

  # Nix settings
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nixpkgs.config.allowUnfree = true;

  # run dynamically linked binaries 
  programs.nix-ld.enable = true;

  programs.nh = {
    enable = true;
    flake = "/home/arthur/nixos-config";
  };

  # Install common system-wide packages
  environment.systemPackages = with pkgs; [
    git
    git-lfs
    gh
    vim
    curl
    wget
    unixtools.ping
    openssl
    openssh
    lshw
    util-linux
    coreutils
    findutils
    gnutar
    procps
    gnugrep
    which
    htop
    btop
    nvitop
    tldr
    dmidecode 
    lsof 
    unixtools.netstat
    hwinfo
    gzip
    unzip
    unrar
    zip
    lm_sensors
    iw
    iwd
    jq
    ripgrep
    nix-tree
    direnv
    devenv
    commaWithDb     # comma wrapper 

    ffmpeg
    chromaprint

    python3 
    uv

    lazydocker
    lazyjournal

    tree
    starship
    killall
    duf
    bat 
    eza  
    fzf 
  ];

  virtualisation.docker.enable = true;

  programs.gdk-pixbuf.modulePackages = [ pkgs.librsvg ];

  programs.coolercontrol.enable = true;

  fonts.fontDir.enable = true;
  fonts.packages = with pkgs; [
    nerd-fonts.iosevka
    nerd-fonts.iosevka-term
  ];

  # Add binary caches to speed up downloads
  nix.settings = {
    substituters = [
      "https://cache.nixos.org/"
      "https://nix-community.cachix.org"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
    ];
  };
}