{ config, pkgs, myConstants, ... }:

{
  virtualisation.oci-containers.containers.${myConstants.services.feishin.containerName} = {
    image = "ghcr.io/jeffvli/feishin:${myConstants.services.feishin.version}";
    
    ports = [ (myConstants.bindLocal myConstants.services.feishin.port) ];

    environment = {
      SERVER_NAME = "Navidrome";
      SERVER_TYPE = "navidrome"; 
      SERVER_URL = "https://${myConstants.services.navidrome.subdomain}.${myConstants.publicDomain}";

      SERVER_LOCK = "true";         # Cleaner login (hides server URL editing)
      ANALYTICS_DISABLED = "true";  # Disables built-in Umami tracking script
    };

    extraOptions = [
      "--memory=128m"
      "--memory-reservation=32m"
      "--cpus=0.5"
    ];
  };
}