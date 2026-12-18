{ pkgs, ... }:

{
  # Define the user in NixOS
  users.users.arthur = {
    isNormalUser = true;
    # description = "Arthur Delannoy";
    extraGroups = [ "wheel" "networkmanager" "docker" ]; 
    shell = pkgs.bash;
    
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG2RiQ1/cp72Z7cEZ045o5qs9sbf9uW+N197PAsLsv/0"
    ];
  };

  # Import Home Manager for this user automatically
  home-manager.users.arthur = import ./home.nix;
}