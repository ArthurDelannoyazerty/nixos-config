{ config, lib, ... }:

{
  imports = [
    ./hardware-configuration.nix

    ../../modules/nixos/base.nix
    ../../modules/nixos/desktop.nix
    ../../modules/dev
    ../../modules/gaming
    ../../modules/gaming/minecraft.nix
    ../../modules/random/antares.nix

    ../../users/arthur-perso/default.nix
  ];

  networking.hostName = "nixos-perso";

  services.xserver.xkb.layout = "us";

  # Performance
  powerManagement.cpuFreqGovernor = "performance";

  # NVIDIA + Wayland overrides (merged with desktop.nix sessionVariables)
  environment.sessionVariables = {
    LIBVA_DRIVER_NAME = "nvidia";
    GBM_BACKEND = "nvidia-drm";
    __GLX_VENDOR_LIBRARY_NAME = "nvidia";
    NVD_BACKEND = "direct";
    MOZ_DISABLE_RDD_SANDBOX = "1";
    __GL_GSYNC_ALLOWED = "0";
    __GL_VRR_ALLOWED = "0";
  };

  boot.kernelParams = [ "nvidia_drm.modeset=1" "nvidia_drm.fbdev=1" ];
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.nvidia = {
    modesetting.enable = true;
    open = false;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
  };

  services.xserver.deviceSection = ''
    Option "Coolbits" "4"
  '';

  # Broadcom WiFi + desktop fan sensors (coretemp is in desktop.nix)
  nixpkgs.config.allowInsecurePredicate = pkg:
    lib.hasPrefix "broadcom-sta-" pkg.name;

  boot.kernelModules = [ "nct6775" "wl" ];
  boot.extraModulePackages = [ config.boot.kernelPackages.broadcom_sta ];
  boot.blacklistedKernelModules = [ "b43" "bcma" "brcmfmac" "brcmsmac" "ssb" ];
  boot.extraModprobeConfig = ''
    options cfg80211 ieee80211_regdom=FR
  '';
  hardware.wirelessRegulatoryDatabase = true;
}