{ config, pkgs, myConstants, ... }:

{
  virtualisation.oci-containers.containers.${myConstants.services.navidrome.containerName} = {
    image = "ghcr.io/navidrome/navidrome:${myConstants.services.navidrome.version}";

    ports = [ (myConstants.bindLocal myConstants.services.navidrome.port) ];

    environment = {
      # Default music folder 
      ND_MUSICFOLDER = "/music/shared";

      ND_SCANSCHEDULE = "1h";
      ND_LOGLEVEL = "info";
      # ~6 months (182.5 days = 4380h, or 4320h for 180 days)
      ND_SESSIONTIMEOUT = "4380h";
      ND_BASEURL = "";

      ND_UICOVERARTSIZE = "500";
      ND_COVERARTQUALITY = "75";    # ~85% bandwidth reduction
      ND_ENABLEWEBPENCODING = "true";

      ND_COVERARTPRIORITY = "embedded";
      ND_DISCARTPRIORITY = "embedded";
      ND_ENABLEMEDIAFILECOVERART = "true";

      ND_IMAGECACHESIZE = "5GB";
      ND_TRANSCODINGCACHESIZE = "1GB";

      # --- OIDC / SSO REVERSE PROXY AUTH ---
      # Match the header sent by Authentik's Caddy outpost
      ND_EXTAUTH_USERHEADER = "X-Authentik-Username";
      ND_EXTAUTH_TRUSTEDSOURCES = "127.0.0.1/32,172.17.0.0/16";
      ND_EXTAUTH_LOGOUTURL = "https://${myConstants.services.navidrome.subdomain}.${myConstants.publicDomain}/outpost.goauthentik.io/sign_out";
    };

    volumes = [
      "${myConstants.paths.servicesSSD}/navidrome/data:/data"
      "${myConstants.paths.disk4TB}/media/music:/music:ro"
    ];

    extraOptions = [ 
      "--add-host=host.docker.internal:host-gateway" 
      "--memory=512m"
      "--memory-reservation=128m"
      "--cpus=1.0"
    ];
  };
}