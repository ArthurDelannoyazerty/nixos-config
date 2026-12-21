{ config, lib, pkgs, myConstants, ... }:

let
  domain = myConstants.publicDomain;

  cfHeaders = {
    "CF-Access-Client-Id" = "\${CF_ACCESS_CLIENT_ID}";
    "CF-Access-Client-Secret" = "\${CF_ACCESS_CLIENT_SECRET}";
  };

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

  # Layer 2: Through Caddy on localhost (catches 502s, routing bugs, and broken Authentik middleware)
  mkCaddy = {
    name,
    subdomain,
    path ? "/",
    auth ? true,
    ignoreRedirect ? auth,
    conditions ? (if auth then [ "[STATUS] == 302" ] else [ "[STATUS] < 400" ]),
  }: mkEndpoint {
    inherit name conditions;
    group = "Caddy";
    url = "http://127.0.0.1:80${path}";
    interval = "2m";
    extra = {
      headers = {
        Host = "${subdomain}.${domain}";
      };
    } // lib.optionalAttrs ignoreRedirect {
      client = {
        ignore-redirect = true;
      };
    };
  };

  # Layer 3a: Outside via Cloudflare Tunnel + Zero Trust Service Token
  # ignore-redirect = true ensures an expired CF Service Token (302 -> cloudflareaccess.com)
  # fails non-auth endpoints expecting 200 instead of following the login page to a false 200.
  mkExternalZT = {
    name,
    subdomain,
    path ? "/",
    auth ? true,
    conditions ? (
      if auth then
        [ "[STATUS] == 302" "[CERTIFICATE_EXPIRATION] > 168h" ]
      else
        [ "[STATUS] == 200" "[CERTIFICATE_EXPIRATION] > 168h" ]
    ),
  }: mkEndpoint {
    inherit name conditions;
    group = "External";
    url = "https://${subdomain}.${domain}${path}";
    interval = "5m";
    extra = {
      headers = cfHeaders;
      client = {
        ignore-redirect = true;
        timeout = "10s";
      };
    };
  };

  # Layer 3b: Direct public HTTPS (no Cloudflare Zero Trust headers)
  mkExternalPublic = {
    name,
    subdomain,
    path ? "/",
    conditions ? [ "[STATUS] == 200" "[CERTIFICATE_EXPIRATION] > 168h" ],
  }: mkEndpoint {
    inherit name conditions;
    group = "External";
    url = "https://${subdomain}.${domain}${path}";
    interval = "5m";
    extra = {
      client = {
        ignore-redirect = true;
        timeout = "10s";
      };
    };
  };

  # Inverse canary: must NOT be reachable on 172.17.0.1
  mkClosedPort = { name, port }: mkEndpoint {
    name = "${name} (no 172.17 leak)";
    group = "Security Checks";
    url = "tcp://172.17.0.1:${toString port}";
    interval = "10m";
    conditions = [ "[CONNECTED] == false" ];
    extra = {
      client = {
        timeout = "2s";
      };
    };
  };
in
{
  systemd.tmpfiles.rules = [
    "d ${myConstants.paths.servicesSSD}/gatus 0700 root root -"
  ];

  services.gatus = {
    enable = true;

    # Put these in /var/lib/services/gatus/secrets.env (0600 root:root):
    #   GATUS_BORGMATIC_TOKEN=...
    #   GATUS_PREPULL_TOKEN=...
    #   GATUS_FORGEJO_MIRRORS_TOKEN=...
    #   GATUS_MARIMO_SYNC_TOKEN=...
    #   GATUS_QUARTZ_TOKEN=...
    #   CF_ACCESS_CLIENT_ID=...
    #   CF_ACCESS_CLIENT_SECRET=...
    environmentFile = "${myConstants.paths.servicesSSD}/gatus/secrets.env";

    settings = {
      concurrency = 10;
      metrics = true;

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
        caching = true;
        # 1440 = 24h at 60s, 48h at 2m, 5d at 5m. Long-term (2y) lives in Prometheus/Grafana.
        maximum-number-of-results = 1440;
        maximum-number-of-events = 300;
      };

      ui = {
        title = "Homelab Status";
        header = "Homelab Status";
        dashboard-heading = "Services";
        dashboard-subheading = "Live health checks";
        dark-mode = true;
        default-sort-by = "group";
        link = "https://${myConstants.services.homepage.subdomain}.${domain}";
      };

      # Push-based dead-man's switches for periodic jobs.
      # Keys follow <group>_<name> (lowercased, spaces -> '-'):
      #   backups_borgmatic
      #   jobs_docker-prepull
      #   jobs_forgejo-mirrors
      #   jobs_marimo-git-sync
      #   jobs_quartz-build
      external-endpoints = [
        {
          name = "Borgmatic";
          group = "Backups";
          token = "\${GATUS_BORGMATIC_TOKEN}";
          heartbeat = {
            interval = "26h";
          };
        }
        {
          name = "Docker Prepull";
          group = "Jobs";
          token = "\${GATUS_PREPULL_TOKEN}";
          heartbeat = {
            interval = "26h";
          };
        }
        {
          name = "Forgejo Mirrors";
          group = "Jobs";
          token = "\${GATUS_FORGEJO_MIRRORS_TOKEN}";
          heartbeat = {
            interval = "26h";
          };
        }
        {
          name = "Marimo Git Sync";
          group = "Jobs";
          token = "\${GATUS_MARIMO_SYNC_TOKEN}";
          heartbeat = {
            interval = "1h";
          };
        }
        {
          # Webhook-driven (no heartbeat so quiet weeks don't false-alarm)
          name = "Quartz Build";
          group = "Jobs";
          token = "\${GATUS_QUARTZ_TOKEN}";
        }
      ];

      endpoints = [
        # =====================================================================
        # LAYER 1: LOCAL PORTS (container / host process alive)
        # =====================================================================

        # --- AUTH & CORE ---
        (mkEndpoint {
          name = "Authentik";
          group = "Security";
          url = "http://127.0.0.1:${toString myConstants.services.authentik.port}/-/health/live/";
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
          url = "http://172.17.0.1:${toString myConstants.services.jellyfin.port}/health";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Immich";
          group = "Media";
          url = "http://172.17.0.1:${toString myConstants.services.immich.port}/api/server/ping";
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
          url = "http://172.17.0.1:${toString myConstants.services.filebrowser-quantum.port}";
        })
        (mkEndpoint {
          name = "OnlyOffice";
          group = "Media";
          url = "http://172.17.0.1:${toString myConstants.services.onlyoffice.port}/healthcheck";
          conditions = [ "[STATUS] == 200" ];
        })

        # --- MEDIA AUTOMATION (*ARR & DOWNLOADERS) ---
        (mkEndpoint {
          name = "qBittorrent";
          group = "Downloads";
          url = "http://172.17.0.1:${toString myConstants.services.qbittorrent.port}";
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
          url = "http://172.17.0.1:${toString myConstants.services.sonarr.port}/ping";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Radarr";
          group = "Downloads";
          url = "http://172.17.0.1:${toString myConstants.services.radarr.port}/ping";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Prowlarr";
          group = "Downloads";
          url = "http://172.17.0.1:${toString myConstants.services.prowlarr.port}/ping";
          conditions = [ "[STATUS] == 200" ];
        })
        (mkEndpoint {
          name = "Byparr";
          group = "Downloads";
          url = "http://172.17.0.1:${toString myConstants.services.byparr.port}/health";
          interval = "5m";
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
        # (mkEndpoint {
        #   name = "n8n";
        #   group = "Apps";
        #   url = "http://127.0.0.1:${toString myConstants.services.n8n.port}/healthz";
        #   conditions = [ "[STATUS] == 200" ];
        # })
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
        # (mkEndpoint {
        #   name = "Firefox";
        #   group = "Apps";
        #   url = "http://127.0.0.1:${toString myConstants.services.firefox.port}";
        # })
        (mkEndpoint {
          name = "Local Finance";
          group = "Apps";
          url = "http://172.17.0.1:${toString myConstants.services.finance.port}";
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
          url = "http://172.17.0.1:${toString myConstants.services.romm.port}";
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
          url = "http://127.0.0.1:${toString myConstants.services.whats-up-docker.port}";
        })

        # =====================================================================
        # LAYER 2: CADDY (routing + Authentik forward_auth middleware)
        # =====================================================================
        (mkCaddy { name = "Authentik";           subdomain = myConstants.services.authentik.subdomain;           path = "/-/health/live/"; auth = false; conditions = [ "[STATUS] == 200" ]; })
        (mkCaddy { name = "Homepage";            subdomain = myConstants.services.homepage.subdomain;            path = "/api/healthcheck"; auth = false; conditions = [ "[STATUS] == 200" ]; })
        # Jellyfin & Immich are HTTPS vhosts in caddy.nix, so port 80 returns 308 -> HTTPS
        (mkCaddy { name = "Jellyfin";            subdomain = myConstants.services.jellyfin.subdomain;            auth = false; ignoreRedirect = true; conditions = [ "[STATUS] == 308" ]; })
        (mkCaddy { name = "Immich";              subdomain = myConstants.services.immich.subdomain;              auth = false; ignoreRedirect = true; conditions = [ "[STATUS] == 308" ]; })
        (mkCaddy { name = "Komga";               subdomain = myConstants.services.komga.subdomain;               auth = false; })
        (mkCaddy { name = "Navidrome";           subdomain = myConstants.services.navidrome.subdomain; })
        (mkCaddy { name = "Feishin";             subdomain = myConstants.services.feishin.subdomain; })
        (mkCaddy { name = "Seerr";               subdomain = myConstants.services.seerr.subdomain;               path = "/api/v1/status"; auth = false; conditions = [ "[STATUS] == 200" ]; })
        (mkCaddy { name = "FileBrowser Quantum"; subdomain = myConstants.services.filebrowser-quantum.subdomain; auth = false; })
        (mkCaddy { name = "OnlyOffice";          subdomain = myConstants.services.onlyoffice.subdomain;          path = "/healthcheck"; auth = false; conditions = [ "[STATUS] == 200" ]; })
        (mkCaddy { name = "qBittorrent";         subdomain = myConstants.services.qbittorrent.subdomain; })
        (mkCaddy { name = "AriaNg";              subdomain = myConstants.services.ariang.subdomain; })
        (mkCaddy { name = "Sonarr";              subdomain = myConstants.services.sonarr.subdomain; })
        (mkCaddy { name = "Radarr";              subdomain = myConstants.services.radarr.subdomain; })
        (mkCaddy { name = "Prowlarr";            subdomain = myConstants.services.prowlarr.subdomain; })
        (mkCaddy { name = "Byparr";              subdomain = myConstants.services.byparr.subdomain; })
        (mkCaddy { name = "Cleanuparr";          subdomain = myConstants.services.cleanuparr.subdomain; })
        (mkCaddy { name = "Suwayomi";            subdomain = myConstants.services.suwayomi.subdomain; })
        (mkCaddy { name = "Navidrome Importer";  subdomain = myConstants.services.navidrome-importer.subdomain; })
        (mkCaddy { name = "Forgejo";             subdomain = myConstants.services.forgejo.subdomain; })
        (mkCaddy { name = "FreshRSS";            subdomain = myConstants.services.freshrss.subdomain;            path = "/api/"; auth = false; conditions = [ "[STATUS] == 200" "[BODY] == pat(*FreshRSS API endpoints*)" ]; })
        (mkCaddy { name = "Vikunja";             subdomain = myConstants.services.vikunja.subdomain;             path = "/api/v1/info"; auth = false; conditions = [ "[STATUS] == 200" ]; })
        (mkCaddy { name = "Stirling PDF";        subdomain = myConstants.services.stirling-pdf.subdomain; })
        (mkCaddy { name = "VERT";                subdomain = myConstants.services.vert.subdomain; })
        # (mkCaddy { name = "n8n";                 subdomain = myConstants.services.n8n.subdomain; })
        (mkCaddy { name = "Marimo";              subdomain = myConstants.services.marimo.subdomain; })
        (mkCaddy { name = "Marimo Apps";         subdomain = myConstants.services.marimo-apps.subdomain; })
        (mkCaddy { name = "Marimo Public";       subdomain = myConstants.services.marimo-public.subdomain;       auth = false; conditions = [ "[STATUS] == 200" ]; })
        (mkCaddy { name = "Local Finance";       subdomain = myConstants.services.finance.subdomain; })
        (mkCaddy { name = "Obsidian2Docmost";    subdomain = myConstants.services.obsidian2docmost.subdomain; })
        (mkCaddy { name = "RomM";                subdomain = myConstants.services.romm.subdomain;                auth = false; })
        (mkCaddy { name = "Quartz";              subdomain = myConstants.services.quartz.subdomain; })
        (mkCaddy { name = "Grafana";             subdomain = myConstants.services.grafana.subdomain; })
        (mkCaddy { name = "Netdata";             subdomain = myConstants.services.netdata.subdomain; })
        (mkCaddy { name = "OliveTin";            subdomain = myConstants.services.olivetin.subdomain; })
        (mkCaddy { name = "Scrutiny";            subdomain = myConstants.services.scrutiny.subdomain; })
        (mkCaddy { name = "Whats Up Docker";     subdomain = myConstants.services.whats-up-docker.subdomain; })
        (mkCaddy { name = "Gatus";               subdomain = myConstants.services.gatus.subdomain; })

        # =====================================================================
        # LAYER 3: EXTERNAL (DNS + TLS + Cloudflare Tunnel + Zero Trust)
        # =====================================================================
        (mkExternalZT { name = "Authentik";           subdomain = myConstants.services.authentik.subdomain;           path = "/-/health/live/"; auth = false; })
        (mkExternalZT { name = "Homepage";            subdomain = myConstants.services.homepage.subdomain;            path = "/api/healthcheck"; auth = false; })
        (mkExternalPublic { name = "Jellyfin";        subdomain = myConstants.services.jellyfin.subdomain;            path = "/health"; })
        (mkExternalPublic { name = "Immich";          subdomain = myConstants.services.immich.subdomain;              path = "/api/server/ping"; conditions = [ "[STATUS] == 200" "[BODY].res == pong" "[CERTIFICATE_EXPIRATION] > 168h" ]; })
        (mkExternalZT { name = "Komga";               subdomain = myConstants.services.komga.subdomain;               auth = false; })
        (mkExternalZT { name = "Navidrome";           subdomain = myConstants.services.navidrome.subdomain; })
        (mkExternalZT { name = "Feishin";             subdomain = myConstants.services.feishin.subdomain; })
        (mkExternalZT { name = "Seerr";               subdomain = myConstants.services.seerr.subdomain;               path = "/api/v1/status"; auth = false; })
        (mkExternalZT { name = "FileBrowser Quantum"; subdomain = myConstants.services.filebrowser-quantum.subdomain; auth = false; })
        (mkExternalZT { name = "OnlyOffice";          subdomain = myConstants.services.onlyoffice.subdomain;          path = "/healthcheck"; auth = false; })
        (mkExternalZT { name = "qBittorrent";         subdomain = myConstants.services.qbittorrent.subdomain; })
        (mkExternalZT { name = "AriaNg";              subdomain = myConstants.services.ariang.subdomain; })
        (mkExternalZT { name = "Sonarr";              subdomain = myConstants.services.sonarr.subdomain; })
        (mkExternalZT { name = "Radarr";              subdomain = myConstants.services.radarr.subdomain; })
        (mkExternalZT { name = "Prowlarr";            subdomain = myConstants.services.prowlarr.subdomain; })
        (mkExternalZT { name = "Byparr";              subdomain = myConstants.services.byparr.subdomain; })
        (mkExternalZT { name = "Cleanuparr";          subdomain = myConstants.services.cleanuparr.subdomain; })
        (mkExternalZT { name = "Suwayomi";            subdomain = myConstants.services.suwayomi.subdomain; })
        (mkExternalZT { name = "Navidrome Importer";  subdomain = myConstants.services.navidrome-importer.subdomain; })
        (mkExternalZT { name = "Forgejo";             subdomain = myConstants.services.forgejo.subdomain; })
        (mkExternalZT { name = "FreshRSS";            subdomain = myConstants.services.freshrss.subdomain;            path = "/api/"; auth = false; conditions = [ "[STATUS] == 200" "[BODY] == pat(*FreshRSS API endpoints*)" "[CERTIFICATE_EXPIRATION] > 168h" ]; })
        (mkExternalZT { name = "Vikunja";             subdomain = myConstants.services.vikunja.subdomain;             path = "/api/v1/info"; auth = false; })
        (mkExternalZT { name = "Stirling PDF";        subdomain = myConstants.services.stirling-pdf.subdomain; })
        (mkExternalZT { name = "VERT";                subdomain = myConstants.services.vert.subdomain; })
        # (mkExternalZT { name = "n8n";                 subdomain = myConstants.services.n8n.subdomain; })
        (mkExternalZT { name = "Marimo";              subdomain = myConstants.services.marimo.subdomain; })
        (mkExternalZT { name = "Marimo Apps";         subdomain = myConstants.services.marimo-apps.subdomain; })
        # Switch to mkExternalZT if marimo-public is also gated by your wildcard * Access app
        (mkExternalPublic { name = "Marimo Public";   subdomain = myConstants.services.marimo-public.subdomain; })
        (mkExternalZT { name = "Local Finance";       subdomain = myConstants.services.finance.subdomain; })
        (mkExternalZT { name = "Obsidian2Docmost";    subdomain = myConstants.services.obsidian2docmost.subdomain; })
        (mkExternalZT { name = "RomM";                subdomain = myConstants.services.romm.subdomain;                auth = false; })
        (mkExternalZT { name = "Quartz";              subdomain = myConstants.services.quartz.subdomain; })
        (mkExternalZT { name = "Grafana";             subdomain = myConstants.services.grafana.subdomain; })
        (mkExternalZT { name = "Netdata";             subdomain = myConstants.services.netdata.subdomain; })
        (mkExternalZT { name = "OliveTin";            subdomain = myConstants.services.olivetin.subdomain; })
        (mkExternalZT { name = "Scrutiny";            subdomain = myConstants.services.scrutiny.subdomain; })
        (mkExternalZT { name = "Whats Up Docker";     subdomain = myConstants.services.whats-up-docker.subdomain; })
        (mkExternalZT { name = "Gatus";               subdomain = myConstants.services.gatus.subdomain; })

        # =====================================================================
        # INVERSE / SECURITY CANARIES (green when blocked or unreachable)
        # =====================================================================
        # (mkClosedPort { name = "n8n";       port = myConstants.services.n8n.port; })
        (mkClosedPort { name = "Forgejo";   port = myConstants.services.forgejo.port; })
        (mkClosedPort { name = "Authentik"; port = myConstants.services.authentik.port; })
        (mkClosedPort { name = "Navidrome"; port = myConstants.services.navidrome.port; })
        (mkClosedPort { name = "Firefox";   port = myConstants.services.firefox.port; })

        # LLDAP must stay unexposed through Caddy (passes CF headers so we test past Zero Trust)
        (mkEndpoint {
          name = "LLDAP not exposed";
          group = "Security Checks";
          url = "https://${myConstants.services.lldap.subdomain}.${domain}/";
          interval = "10m";
          conditions = [ "[STATUS] == 404" ];
          extra = {
            headers = cfHeaders;
            client = {
              ignore-redirect = true;
              timeout = "5s";
            };
          };
        })

        # Without CF-Access headers, Cloudflare Zero Trust must intercept (302), never return 200
        (mkEndpoint {
          name = "Cloudflare Zero Trust enforced";
          group = "Security Checks";
          url = "https://${myConstants.services.homepage.subdomain}.${domain}/api/healthcheck";
          interval = "10m";
          conditions = [ "[STATUS] == 302" ];
          extra = {
            client = {
              ignore-redirect = true;
              timeout = "5s";
            };
          };
        })

        # Caddy @blocked rule on OnlyOffice must keep / returning 404
        (mkEndpoint {
          name = "OnlyOffice root blocked";
          group = "Security Checks";
          url = "https://${myConstants.services.onlyoffice.subdomain}.${domain}/";
          interval = "10m";
          conditions = [ "[STATUS] == 404" ];
          extra = {
            headers = cfHeaders;
            client = {
              ignore-redirect = true;
              timeout = "5s";
            };
          };
        })

        # Caddy must block proxied Cloudflare traffic to Jellyfin
        (mkEndpoint {
          name = "Jellyfin blocks Cf-Ray";
          group = "Security Checks";
          url = "https://${myConstants.services.jellyfin.subdomain}.${domain}/health";
          interval = "10m";
          conditions = [ "[STATUS] == 403" ];
          extra = {
            headers = {
              Cf-Ray = "gatus-test";
            };
            client = {
              ignore-redirect = true;
              timeout = "5s";
            };
          };
        })
      ];
    };
  };
}