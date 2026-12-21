{ config, pkgs, myConstants, ... }:


{
  systemd.tmpfiles.rules =[
    "d ${myConstants.paths.servicesSSD}/n8n 0750 1000 1000 -"
  ];

  virtualisation.oci-containers.containers.${myConstants.services.n8n.containerName} = {
    image = "docker.n8n.io/n8nio/n8n:${myConstants.services.n8n.version}";
    autoStart = false;
    ports =[ "127.0.0.1:${toString myConstants.services.n8n.port}:5678" ];
    volumes =[
      "${myConstants.paths.servicesSSD}/n8n:/home/node/.n8n"
    ];
    environment = {
      # Tell n8n how it is accessed from the outside so webhooks generate correct URLs
      WEBHOOK_URL = "https://${myConstants.services.n8n.subdomain}.${myConstants.publicDomain}/";
      GENERIC_TIMEZONE = "Europe/Paris";

      #Disable the user management as we will use authentik for authentication      
      N8N_USER_MANAGEMENT_DISABLED = "true"; 

      N8N_BLOCK_FILE_ACCESS_TO_N8N_FILES = "false";
      N8N_RESTRICT_FILE_ACCESS_TO = "/home/node/.n8n";
    };

    extraOptions = [
      "--memory=2g"
      "--memory-reservation=512m"
      "--cpus=1.5"
    ];
  };
}