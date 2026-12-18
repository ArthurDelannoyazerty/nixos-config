{ myConstants, ... }:

{
  systemd.tmpfiles.rules = [
    "d ${myConstants.paths.servicesSSD}/whats-up-docker/store 0755 root root -"
  ];

  virtualisation.oci-containers.containers.${myConstants.services.whats-up-docker.containerName} = {
    image = "getwud/wud:${myConstants.services.whats-up-docker.version}";

    # Matches caddy.nix, gatus.nix, and docker-prepull.nix.
    # Change to 127.0.0.1 in all four files if you want loopback-only access.
    ports = [ "${myConstants.dockerSocketProxy}:${toString myConstants.services.whats-up-docker.port}:3000" ];

    dependsOn = [ "socket-proxy" ];

    environmentFiles = [
      "${myConstants.paths.servicesSSD}/whats-up-docker/secrets.env"
    ];

    environment = {
      TZ = "Europe/Paris";
      WUD_WATCHER_LOCAL_HOST = "socket-proxy";
      WUD_WATCHER_LOCAL_PORT = "2375";
      WUD_WATCHER_LOCAL_CRON = "30 3 * * *";
    };

    volumes = [
      "${myConstants.paths.servicesSSD}/whats-up-docker/store:/store"
    ];

    extraOptions = [
      "--link=socket-proxy:socket-proxy"
      "--security-opt=no-new-privileges:true"
      "--memory=384m"
      "--memory-reservation=128m"
      "--cpus=0.5"
    ];
  };
}