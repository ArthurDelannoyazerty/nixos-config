{ config, pkgs, myConstants, ... }:

let
  mkEndpoint = {
    name,
    group,
    url,
    interval ? "60s",
    conditions ? [ "[STATUS] < 400" ],
    extra ? { },
  }: {
    inherit name group url interval conditions;
    ui = {
      hide-url = true;
      hide-hostname = true;
      hide-port = true;
    };
  } // extra;
in
{
  systemd.tmpfiles.rules = [
    "d ${myConstants.paths.servicesSSD}/gatus 0700 root root -"
  ];

  services.gatus = {
    enable = true;

    # Put GATUS_BORGMATIC_TOKEN=... in this file (0600 root:root)
    environmentFile = "${myConstants.paths.servicesSSD}/gatus/secrets.env";

    settings = {
      web = {
        # Bind 0.0.0.0 so both Caddy (127.0.0.1) and Docker Homepage (172.17.0.1) can reach it.
        # Protected from LAN/WAN by the NixOS firewall + security-watchdog.nix.
        address = "0.0.0.0";
        port = myConstants.services.gatus.port;
      };

      storage = {
        type = "sqlite";
        # Mapped by systemd StateDirectory to /var/lib/private/gatus/data.db on host
        path = "/var/lib/gatus/data.db";
      };

      ui = {
        title = "Homelab Status";
        header = "Homelab Status";
        dashboard-heading = "Services";
        dashboard-subheading = "Live health checks";
        dark-mode = true;
        default-sort-by = "group";
        link = "https://${myConstants.services.homepage.subdomain}.${myConstants.publicDomain}";
      };

      # Push-based dead-man's switch for nightly Borgmatic backups (runs at 03:00).
      # Gatus endpoint key will be: Backups_Borgmatic
      external-endpoints = [
        {
          name = "Borgmatic";
          group = "Backups";
          token = "\${GATUS_BORGMATIC_TOKEN}";
          heartbeat = {
            interval = "26h";
          };
        }
      ];

      endpoints = [
        # --- AUTH & CORE ---
        (mkEndpoint {
          name = "Authentik";
          group = "Security";
          url = "http://127.0.0.1:${toString myConstants.services.authentik.port}/-/health/live/";
        })
        (mkEndpoint {
          name = "LLDAP";
          group = "Security";
          url = "http://127.0.0.1:${toString myConstants.services.lldap.html-port}";
        })
        (mkEndpoint {
          name = "Homepage";
          group = "Core";
          url = "http://127.0.0.1:${toString myConstants.services.homepage.port}/api/healthcheck";
          conditions = [ "[STATUS] == 200" ];
        })

        # --- MEDIA & FILES ---
        (mkEndpoint {
          name = "Jellyfin";
          group = "Media";
          url = "http://127.0.0.1:${toString myConstants.services.jellyfin.port}/health";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Immich";
          group = "Media";
          url = "http://127.0.0.1:${toString myConstants.services.immich.port}/api/server/ping";
          conditions = [ "[STATUS] == 200" "[BODY].res == pong" ];
        })
        (mkEndpoint {
          name = "Komga";
          group = "Media";
          url = "http://127.0.0.1:${toString myConstants.services.komga.port}";
        })
        (mkEndpoint {
          name = "Navidrome";
          group = "Media";
          url = "http://127.0.0.1:${toString myConstants.services.navidrome.port}/ping";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Feishin";
          group = "Media";
          url = "http://127.0.0.1:${toString myConstants.services.feishin.port}";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Seerr";
          group = "Media";
          url = "http://127.0.0.1:${toString myConstants.services.seerr.port}/api/v1/status";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "FileBrowser Quantum";
          group = "Media";
          url = "http://127.0.0.1:${toString myConstants.services.filebrowser-quantum.port}";
        })
        (mkEndpoint {
          name = "OnlyOffice";
          group = "Media";
          url = "http://127.0.0.1:${toString myConstants.services.onlyoffice.port}/healthcheck";
          conditions = [ "[STATUS] == 200" ];
        })

        # --- MEDIA AUTOMATION (*ARR & DOWNLOADERS) ---
        (mkEndpoint {
          name = "qBittorrent";
          group = "Downloads";
          url = "http://127.0.0.1:${toString myConstants.services.qbittorrent.port}";
        })
        (mkEndpoint {
          name = "AriaNg";
          group = "Downloads";
          url = "http://127.0.0.1:${toString myConstants.services.ariang.port}";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Sonarr";
          group = "Downloads";
          url = "http://127.0.0.1:${toString myConstants.services.sonarr.port}/ping";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Radarr";
          group = "Downloads";
          url = "http://127.0.0.1:${toString myConstants.services.radarr.port}/ping";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Prowlarr";
          group = "Downloads";
          url = "http://127.0.0.1:${toString myConstants.services.prowlarr.port}/ping";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Byparr";
          group = "Downloads";
          url = "http://127.0.0.1:${toString myConstants.services.byparr.port}/health";
          conditions = [ "[STATUS] < 500" ];
        })
        (mkEndpoint {
          name = "Cleanuparr";
          group = "Downloads";
          url = "http://127.0.0.1:${toString myConstants.services.cleanuparr.port}";
        })
        (mkEndpoint {
          name = "Suwayomi";
          group = "Downloads";
          url = "http://127.0.0.1:${toString myConstants.services.suwayomi.port}";
        })
        (mkEndpoint {
          name = "Navidrome Importer";
          group = "Downloads";
          url = "http://127.0.0.1:${toString myConstants.services.navidrome-importer.port}";
          conditions = [ "[STATUS] < 500" ];
        })

        # --- APPS & TOOLS ---
        (mkEndpoint {
          name = "Forgejo";
          group = "Apps";
          url = "http://127.0.0.1:${toString myConstants.services.forgejo.port}/api/healthz";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "FreshRSS";
          group = "Apps";
          url = "http://127.0.0.1:${toString myConstants.services.freshrss.port}/api/";
          conditions = [
            "[STATUS] == 200"
            "[BODY] == pat(*FreshRSS API endpoints*)"
          ];
        })
        (mkEndpoint {
          name = "Vikunja";
          group = "Apps";
          url = "http://127.0.0.1:${toString myConstants.services.vikunja.port}/api/v1/info";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Stirling PDF";
          group = "Apps";
          url = "http://127.0.0.1:${toString myConstants.services.stirling-pdf.port}/api/v1/info/status";
          conditions = [ "[STATUS] == 200" "[BODY].status == UP" ];
        })
        (mkEndpoint {
          name = "VERT";
          group = "Apps";
          url = "http://127.0.0.1:${toString myConstants.services.vert.port}";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "n8n";
          group = "Apps";
          url = "http://127.0.0.1:${toString myConstants.services.n8n.port}/healthz";
          conditions = [ "[STATUS] == 200" ];
        })
        # (mkEndpoint {
        #   name = "LiteLLM";
        #   group = "Apps";
        #   url = "http://127.0.0.1:${toString myConstants.services.litellm.port}/health/liveliness";
        #   conditions = [ "[STATUS] < 400" ];
        # })
        (mkEndpoint {
          name = "Marimo";
          group = "Apps";
          url = "http://127.0.0.1:${toString myConstants.services.marimo.port}";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Marimo Apps";
          group = "Apps";
          url = "http://127.0.0.1:${toString myConstants.services.marimo-apps.port}";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Marimo Public";
          group = "Apps";
          url = "http://127.0.0.1:80";
          conditions = [ "[STATUS] == 200" ];
          extra = {
            headers = {
              Host = "${myConstants.services.marimo-public.subdomain}.${myConstants.publicDomain}";
            };
          };
        })
        # (mkEndpoint {
        #   name = "Firefox";
        #   group = "Apps";
        #   url = "http://127.0.0.1:${toString myConstants.services.firefox.port}";
        # })
        (mkEndpoint {
          name = "Local Finance";
          group = "Apps";
          url = "http://127.0.0.1:${toString myConstants.services.finance.port}";
          conditions = [ "[STATUS] < 500" ];
        })
        (mkEndpoint {
          name = "Obsidian2Docmost";
          group = "Apps";
          url = "http://127.0.0.1:${toString myConstants.services.obsidian2docmost.port}";
          conditions = [ "[STATUS] < 500" ];
        })
        # (mkEndpoint {
        #   name = "Crafty Controller";
        #   group = "Apps";
        #   url = "https://127.0.0.1:${toString myConstants.services.crafty-controller.port}";
        #   extra = {
        #     client = {
        #       insecure = true;
        #     };
        #   };
        # })
        (mkEndpoint {
          name = "RomM";
          group = "Apps";
          url = "http://127.0.0.1:${toString myConstants.services.romm.port}";
        })
        # (mkEndpoint {
        #   name = "Wanderer";
        #   group = "Apps";
        #   url = "http://127.0.0.1:${toString myConstants.services.wanderer.port}";
        # })
        # (mkEndpoint {
        #   name = "Wanderer DB";
        #   group = "Apps";
        #   url = "http://127.0.0.1:${toString myConstants.services.wanderer-db.port}/api/health";
        #   conditions = [ "[STATUS] == 200" ];
        # })

        # --- MONITORING ---
        (mkEndpoint {
          name = "Grafana";
          group = "Monitoring";
          url = "http://127.0.0.1:${toString myConstants.services.grafana.port}/api/health";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Prometheus";
          group = "Monitoring";
          url = "http://127.0.0.1:${toString myConstants.services.prometheus.port}/-/healthy";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Loki";
          group = "Monitoring";
          url = "http://127.0.0.1:${toString myConstants.services.loki.port}/ready";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Netdata";
          group = "Monitoring";
          url = "http://127.0.0.1:${toString myConstants.services.netdata.port}/api/v1/info";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "OliveTin";
          group = "Monitoring";
          url = "http://127.0.0.1:${toString myConstants.services.olivetin.port}";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Scrutiny";
          group = "Monitoring";
          url = "http://127.0.0.1:${toString myConstants.services.scrutiny.port}/api/health";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Power Monitor";
          group = "Monitoring";
          url = "http://127.0.0.1:${toString myConstants.services.power-monitor.port}";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Whats Up Docker";
          group = "Monitoring";
          # whats-up-docker binds strictly to 172.17.0.1
          url = "http://172.17.0.1:${toString myConstants.services.whats-up-docker.port}";
        })
      ];
    };
  };
}