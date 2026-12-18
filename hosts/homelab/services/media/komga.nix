{ config, myConstants, ... }:

{
  virtualisation.oci-containers.containers."${myConstants.services.komga.containerName}" = {
    image = "gotson/komga:${myConstants.services.komga.version}";

    ports = [ "127.0.0.1:${toString myConstants.services.komga.port}:25600" ];

    environmentFiles = [
      "${myConstants.paths.servicesSSD}/komga/secrets.env"
    ];

    environment = { 
      PUID = "1000"; 
      PGID = "1000"; 
      TZ = "Europe/Paris"; 
    };

    volumes = [
      # Komga config
      "${myConstants.paths.servicesSSD}/komga:/config"
      
      "${myConstants.paths.disk4TB}/media/manga:/media/manga"
      "${myConstants.paths.disk4TB}/media/comics:/media/comics" 
      "${myConstants.paths.disk4TB}/media/light_novel:/media/light_novel" 
      "${myConstants.paths.disk4TB}/media/ebook:/media/ebook" 

    ];

    extraOptions = [
      "--dns=1.1.1.1"
      "--dns=8.8.8.8"
      "--memory=2g"
      "--memory-reservation=512m"
      "--cpus=2.0"
    ];
  };
}