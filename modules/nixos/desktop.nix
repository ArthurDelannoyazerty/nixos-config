{ pkgs, lib, inputs, ... }:

{
  imports = [
    inputs.grub2-themes.nixosModules.default
    inputs.nix-flatpak.nixosModules.nix-flatpak

    ./sound.nix
    ../hyprland
  ];

  /* ------------------------------- Bootloader ------------------------------- */
  boot.loader.systemd-boot.enable = false;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    device = "nodev";
    useOSProber = true;

    extraEntries = ''
      menuentry "BIOS / UEFI Settings" --class uefi {
        fwsetup
      }
    '';
  };

  boot.loader.grub2-theme = {
    enable = true;
    theme = "vimix";
    footer = true;
    screen = "1080p";
    icon = "white";
  };

  services.getty.autologinUser = "arthur";

  /* -------------------------------- Packages -------------------------------- */
  environment.systemPackages = with pkgs; [
    firefox

    # USB / SD card filesystems
    udiskie
    exfatprogs
    ntfs3g
    usbutils

    # File manager (Nemo) & thumbnails
    file-roller
    ffmpegthumbnailer
    evince
    libgsf
    webp-pixbuf-loader
    poppler
    nemo-with-extensions
    nemo-preview

    # Hyprland utilities
    grim
    slurp
    wf-recorder
    wl-clipboard
    libnotify
    imv
  ];

  /* ----------------------------- Wayland Env -------------------------------- */
  environment.sessionVariables = {
    MOZ_ENABLE_WAYLAND = "1";
    NIXOS_OZONE_WL = "1";
    EGL_PLATFORM = "wayland";
  };

  /* ---------------------------- Hardware & FS ------------------------------- */
  boot.kernelModules = [ "coretemp" ];
  boot.supportedFilesystems = [ "ntfs" "exfat" ];

  services.udisks2.enable = true;
  services.gvfs.enable = true;

  /* -------------------------------- Flatpak --------------------------------- */
  services.flatpak = {
    enable = true;
    remotes = [{
      name = "flathub";
      location = "https://dl.flathub.org/repo/flathub.flatpakrepo";
    }];
    packages = [ "com.bitwarden.desktop" ];
    update.auto.enable = true;

    overrides = {
      "com.bitwarden.desktop" = {
        Environment = {
          BITWARDEN_SSH_AUTH_SOCK = "/home/arthur/.var/app/com.bitwarden.desktop/data/.bitwarden-ssh-agent.sock";
        };
      };
    };
  };
}
