{ config, pkgs, myConstants, ... }:

{
  virtualisation.oci-containers.containers."${myConstants.services.onlyoffice.containerName}" = {
    image = "onlyoffice/documentserver:${myConstants.services.onlyoffice.version}";
    
    environment = {
      JWT_ENABLED = "true";
    };

    environmentFiles =[
      "${myConstants.paths.servicesSSD}/onlyoffice/secrets.env"
    ];

    ports =[
      "${myConstants.dockerSocketProxy}:${toString myConstants.services.onlyoffice.port}:80"
    ];

    extraOptions = [
      "--memory=4g"
      "--memory-reservation=1g"
      "--cpus=2.0"
    ];
  };
}