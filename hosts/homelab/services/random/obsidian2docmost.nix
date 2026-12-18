{ config, pkgs, myConstants, ... }:

{
  virtualisation.oci-containers.containers.${myConstants.services.obsidian2docmost.containerName} = {
    image = "obsidian2docmost:${myConstants.services.obsidian2docmost.version}"; 
    
    ports = [ "127.0.0.1:${toString myConstants.services.obsidian2docmost.port}:8080" ];
  };
}