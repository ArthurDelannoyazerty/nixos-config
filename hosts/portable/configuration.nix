{ ... }:

{
  imports = [
    ./hardware-configuration.nix

    ../../modules/nixos/base.nix
    ../../modules/nixos/desktop.nix
    ../../modules/dev
    ../../modules/gaming

    ../../users/arthur-perso/default.nix
  ];

  networking.hostName = "nixos-portable";

  nixpkgs.config.permittedInsecurePackages = [
    "electron-39.8.10"
  ];

  # Power Management for Laptop Battery Life
  services.tlp = {
    enable = true;
    settings = {
      CPU_SCALING_GOVERNOR_ON_AC = "performance";
      CPU_SCALING_GOVERNOR_ON_BAT = "powersave";
      CPU_ENERGY_PERF_POLICY_ON_BAT = "power";
      CPU_ENERGY_PERF_POLICY_ON_AC = "performance";
    };
  };
  services.power-profiles-daemon.enable = false;
}