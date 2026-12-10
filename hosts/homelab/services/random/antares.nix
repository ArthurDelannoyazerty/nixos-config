{ config, pkgs, lib, myConstants, ... }:

let
  version = myConstants.services.antares.version;
  dockerfile = ./antares/Dockerfile;

  # Automatically changes whenever you edit the Dockerfile OR bump version in constants.nix
  dockerfileHash = builtins.substring 0 8 (builtins.hashFile "sha256" dockerfile);
  imageName = "local/antares:${version}-${dockerfileHash}";

  # Clean isolated build context containing ONLY the Dockerfile
  buildContext = pkgs.writeTextDir "Dockerfile" (builtins.readFile dockerfile);
in
{
  systemd.tmpfiles.rules = [
    "d ${myConstants.paths.servicesSSD}/antares/config 0755 1000 1000 -"
    "d ${myConstants.paths.disk4TB}/antares-circuits 0755 1000 1000 -"
  ];

  # Runs docker build only when this exact version+Dockerfile tag isn't built yet
  systemd.services."docker-${myConstants.services.antares.containerName}".preStart = lib.mkBefore ''
    if ! ${pkgs.docker}/bin/docker image inspect "${imageName}" >/dev/null 2>&1; then
      ${pkgs.docker}/bin/docker build --pull \
        --build-arg ANTARES_VERSION="${version}" \
        -t "${imageName}" \
        "${buildContext}"
    fi
  '';

  virtualisation.oci-containers.containers.${myConstants.services.antares.containerName} = {
    image = imageName;
    ports = [ "127.0.0.1:${toString myConstants.services.antares.port}:3000" ];

    environment = {
      PUID = "1000";
      PGID = "1000";
      TZ = "Europe/Paris";
    };

    volumes = [
      "${myConstants.paths.servicesSSD}/antares/config:/config:rw"
      "${myConstants.paths.disk4TB}/antares-circuits:/config/circuits:rw"
    ];

    extraOptions = [
      "--security-opt=seccomp=unconfined"
      "--shm-size=1gb"
      "--device=/dev/dri:/dev/dri" # Uses your Intel iGPU VA-API from configuration.nix for Selkies
    ];
  };
}