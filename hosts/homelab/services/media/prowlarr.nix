{ config, myConstants, ... }:

{
  virtualisation.oci-containers.containers."${myConstants.services.prowlarr.containerName}" = {
    image = "lscr.io/linuxserver/prowlarr:${myConstants.services.prowlarr.version}";

    ports = [ (myConstants.bindDocker myConstants.services.prowlarr.port) ];

    environment = { 
      PUID = "1000"; 
      PGID = "1000"; 
      TZ = "Europe/Paris"; 
    };

    volumes = [ "${myConstants.paths.servicesSSD}/prowlarr:/config" ];

    extraOptions = [
      "--memory=1g"
      "--memory-reservation=256m"
      "--cpus=1.0"
    ];
  };
}