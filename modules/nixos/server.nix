# /modules/nixos/server.nix
{ pkgs, ... }:

{
  # Enable OpenSSH
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no"; # Only allow user login
    };
  };

  networking.firewall.checkReversePath = "loose";
  networking.firewall.allowedTCPPorts = [ 22 ];
  networking.firewall.trustedInterfaces = [ "tailscale0" "docker0" ];

  virtualisation.oci-containers.backend = "docker";

  # Useful Homelab/Server CLI Tools
  environment.systemPackages = with pkgs; [
    # Network Debugging
    dig           # DNS lookup
    tcpdump       # Packet analyzer
    nmap          # Network scanner (check open ports)
    ethtool       # Network card config
    cloudflared  

    # Disk/System Management
    iotop         # I/O usage monitor (like top for disk)
    lm_sensors    # CPU temp / fan speeds
    smartmontools # Check HDD/SSD health (S.M.A.R.T)
    parted        # Disk partitioning

    # Container Management
    ctop          # Top-like interface for container metrics

    # Media/GPU debugging
    intel-gpu-tools
    libva-utils
  ];
  
}