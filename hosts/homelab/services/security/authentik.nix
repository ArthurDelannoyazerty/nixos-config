{ config, pkgs, myConstants, ... }:

let
  envFile = "${myConstants.paths.servicesSSD}/authentik/secrets.env";

  # Common optimization settings to make Authentik fast on Homelabs
  commonEnv = {
    # Disable the massive GeoIP download (Save RAM and CPU)
    AUTHENTIK_ERROR_REPORTING__ENABLED = "false";
    AUTHENTIK_DISABLE_STARTUP_ANALYTICS = "true";
    AUTHENTIK_AUTHENTIK__GEOIP = "/dev/null"; # This effectively disables GeoIP
    
    
    AUTHENTIK_POSTGRESQL__HOST = myConstants.services.authentik-db.containerName;
    AUTHENTIK_POSTGRESQL__USER = "authentik";
    AUTHENTIK_POSTGRESQL__NAME = "authentik";


    AUTHENTIK_WEB__WORKERS = "1";         # Only run 1 server process (Default is based on CPU cores)
    AUTHENTIK_WORKER__CONCURRENCY = "1";  # Only run 1 background worker
    AUTHENTIK_WEB__THREADS = "2";         # Reduce threads per worker
  };
in
{
  # Virtual user for secrets owning
  users.groups.authentik = { gid = 1000; };
  users.users.authentik = {
    isSystemUser = true;
    group = "authentik";
  };

  virtualisation.oci-containers.containers = {
    # Server
    ${myConstants.services.authentik.containerName} = {
      image = "ghcr.io/goauthentik/server:${myConstants.services.authentik.version}";
      dependsOn = [ 
        myConstants.services.authentik-db.containerName
      ];
      cmd = [ "server" ];
      ports = [ (myConstants.bindLocal myConstants.services.authentik.port) ];

      environment = commonEnv // {
        AUTHENTIK_LISTEN__HTTP = "0.0.0.0:${toString myConstants.services.authentik.port}";
        AUTHENTIK_WEB__BASE_URL = "https://${myConstants.services.authentik.subdomain}.${myConstants.publicDomain}";
      };
      environmentFiles = [ envFile ];
      volumes = [ 
        "${myConstants.paths.servicesSSD}/authentik/media:/media" 
        "${myConstants.paths.servicesSSD}/authentik/custom-templates:/templates" 
       ];
      extraOptions = [ 
        "--add-host=host.docker.internal:host-gateway" 
        "--link=${myConstants.services.authentik-db.containerName}:${myConstants.services.authentik-db.containerName}" 
        "--memory=1g"
        "--memory-reservation=512m"
        "--cpus=1.0"
      ];
    };

    # The Database
    ${myConstants.services.authentik-db.containerName} = {
      image = "docker.io/library/postgres:${myConstants.services.authentik-db.version}";
      environment = {
        POSTGRES_DB = "authentik";
        POSTGRES_USER = "authentik";
      };
      environmentFiles = [ envFile ];
      volumes = [ "${myConstants.paths.servicesSSD}/authentik/postgres:/var/lib/postgresql/data" ];
      # mapping from the leftover Redis 6379 to Postgres 5432
      ports = [ "127.0.0.1:${toString myConstants.services.authentik-db.port}:5432" ];
      extraOptions = [
        "--memory=512m"
        "--memory-reservation=256m"
        "--cpus=1.0"
      ];
    };

    # The Worker
    ${myConstants.services.authentik-worker.containerName} = {
      image = "ghcr.io/goauthentik/server:${toString myConstants.services.authentik-worker.version}";
      dependsOn = [ (myConstants.services.authentik-db.containerName) ];
      cmd = [ "worker" ];
      environment = commonEnv;
      environmentFiles = [ envFile ];
      volumes = [ 
        "${myConstants.paths.servicesSSD}/authentik/media:/media" 
        "${myConstants.paths.servicesSSD}/authentik/certs:/certs"  
      ];
      extraOptions = [ 
        "--link=${myConstants.services.authentik-db.containerName}:${myConstants.services.authentik-db.containerName}" 
        "--memory=1g"
        "--memory-reservation=512m"
        "--cpus=1.0"
      ];
    };
  };
} 