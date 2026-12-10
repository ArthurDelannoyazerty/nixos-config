{ config, pkgs, myConstants, ... }:

let
  # --- SECURITY WATCHDOG FOR CADDY ---
  # Only allow requests from:
  # - 127.0.0.1/32 (The Cloudflare Tunnel daemon running locally)
  # - Your local LAN IP ranges (192.168.0.0/16, etc.)
  # - Your Tailscale network (100.64.0.0/10)
  # Any direct external scan to your router's open ports targeting private domains will be dropped with a 403.
  privateOnly = ''
    @untrusted {
      not remote_ip 127.0.0.1 ::1 192.168.0.0/16 172.16.0.0/12 10.0.0.0/8 100.64.0.0/10 fc00::/7 fe80::/10
    }
    respond @untrusted "Access Denied" 403
  '';

  authentikMiddleware = ''
    # A. Handle Authentik Outpost (Bypass Auth)
    handle /outpost.goauthentik.io/* {
      reverse_proxy 172.17.0.1:${toString myConstants.services.authentik.port}
    }

    # B. Auth Check (Forward to Authentik)
    forward_auth 127.0.0.1:${toString myConstants.services.authentik.port} {
      uri /outpost.goauthentik.io/auth/caddy
      # Copy user details so apps (like Vikunja/Finance) know who logged in
      copy_headers X-Authentik-Username X-Authentik-Groups X-Authentik-Email X-Authentik-Name X-Authentik-Uid X-Authentik-Jw Remote-User Remote-Email Remote-Name Remote-Groups
      header_up Host {host}
    }

    # C. Redirect to Login if Unauthorized (401)
    handle_errors {
      @401 expression {err.status_code} == 401
      handle @401 {
        redir https://${myConstants.services.authentik.subdomain}.${myConstants.publicDomain}/outpost.goauthentik.io/start?rd={request.uri}
      }
    }
  '';

  # Helper to make the config shorter
  domain = myConstants.publicDomain;
in
{
  services.caddy = {
    enable = true;

    dataDir = "${myConstants.paths.servicesSSD}/caddy";

    # Trust Cloudflare IPs so headers like {remote} give the real user IP, not Cloudflare's IP
    globalConfig = ''
      servers {
        trusted_proxies static private_ranges
      }
    '';

    virtualHosts = {
      
      # --- ROOT REDIRECT ---
      "http://${domain}" = {
        extraConfig = ''
          redir https://${myConstants.services.homepage.subdomain}.${domain} permanent
        '';
      };

      # --- AUTHENTIK ITSELF ---
      "http://${myConstants.services.authentik.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          reverse_proxy 172.17.0.1:${toString myConstants.services.authentik.port} {
            header_up Host {host}
            header_up X-Real-IP {remote}
            header_up X-Forwarded-For {remote}
            header_up X-Forwarded-Proto https
          }
        '';
      };

      # --- HOMEPAGE ---
      "http://${myConstants.services.homepage.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          reverse_proxy 172.17.0.1:${toString myConstants.services.homepage.port}
        '';
      };


      # --- ANTARES ---
      "http://${myConstants.services.antares.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}

          reverse_proxy 127.0.0.1:${toString myConstants.services.antares.port} {
            header_up Host {host}
            header_up X-Real-IP {remote}
          }
        '';
      };

      # --- FINANCE ---
      "http://${myConstants.services.finance.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.finance.port}
        '';
      };

      # --- MARIMO EDITOR (owner-only policy in Authentik) ---
      "http://${myConstants.services.marimo.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 127.0.0.1:${toString myConstants.services.marimo.port}
        '';
      };

      # --- LITELLM ---
      "http://${myConstants.services.litellm.subdomain}.${domain}" = {
        extraConfig = ''
          log

          # External OpenAI API routes (Auth enforced by LiteLLM via Bearer sk-... keys)
          handle /v1/* {
            reverse_proxy 127.0.0.1:${toString myConstants.services.litellm.port} {
              header_up Host {host}
              header_up X-Real-IP {remote}
              header_up X-Forwarded-For {remote}
              header_up X-Forwarded-Proto https
            }
          }

          # Admin UI, /key/*, /model/*, /docs (Strictly locked to LAN & Tailscale)
          handle {
            ${privateOnly}

            # Native LiteLLM OIDC -> Authentik.
            reverse_proxy 127.0.0.1:${toString myConstants.services.litellm.port} {
              header_up Host {host}
              header_up X-Real-IP {remote}
              header_up X-Forwarded-For {remote}
              header_up X-Forwarded-Proto https
            }
          }
        '';
      };

      # --- OBSIDIAN TO DOCMOST ---
      "http://${myConstants.services.obsidian2docmost.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.obsidian2docmost.port}
        '';
      };

      # --- MARIMO APPS (read-only gallery) ---
      "http://${myConstants.services.marimo-apps.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 127.0.0.1:${toString myConstants.services.marimo-apps.port}
        '';
      };

      # --- MARIMO PUBLIC GALLERY ---
      "http://${myConstants.services.marimo-public.subdomain}.${domain}" = {
        extraConfig = ''
          log
          
          # Serve the static HTML/WASM files. No proxy, no backend.
          root * ${myConstants.paths.servicesSSD}/marimo-public

          encode zstd gzip

          file_server
        '';
      };

      # --- FIREFOX ---
      "http://${myConstants.services.firefox.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          
          reverse_proxy 172.17.0.1:${toString myConstants.services.firefox.port} {
            header_up Host {host}
            header_up X-Real-IP {remote}
          }
        '';
      };

      # --- JELLYFIN ---
      "${myConstants.services.jellyfin.subdomain}.${domain}" = {
        extraConfig = ''
          log

          # 1. Block accidental Cloudflare Proxy traffic (saving your CF account)
          @cloudflare {
            header Cf-Ray *
          }
          respond @cloudflare "Streaming via Cloudflare is disabled. Please connect directly." 403

          # 2. Pass to Jellyfin
          reverse_proxy 172.17.0.1:${toString myConstants.services.jellyfin.port} {
            header_up Host {host}
            header_up X-Real-IP {remote}
            header_up X-Forwarded-For {remote}
            header_up X-Forwarded-Proto {scheme}
          }
        '';
      };

      # --- ARIANG ---
      "http://${myConstants.services.ariang.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}

          # 1. Bypass Authentik for the RPC endpoint (Secured by RPC_SECRET)
          handle /jsonrpc* {
            reverse_proxy 172.17.0.1:${toString myConstants.services.ariang.rpc-port}
          }

          # 2. Protect the rest of the AriaNg UI with Authentik
          handle {
            # A. Handle Authentik Outpost (Bypass Auth)
            handle /outpost.goauthentik.io/* {
              reverse_proxy 172.17.0.1:${toString myConstants.services.authentik.port}
            }

            # B. Auth Check (Forward to Authentik)
            forward_auth 127.0.0.1:${toString myConstants.services.authentik.port} {
              uri /outpost.goauthentik.io/auth/caddy
              copy_headers X-Authentik-Username X-Authentik-Groups X-Authentik-Email X-Authentik-Name X-Authentik-Uid X-Authentik-Jw Remote-User Remote-Email Remote-Name Remote-Groups
              header_up Host {host}
            }
            
            # C. Actually proxy to AriaNg
            reverse_proxy 172.17.0.1:${toString myConstants.services.ariang.port}
          }

          # 3. Redirect to Login if Unauthorized (401) - MUST BE OUTSIDE `handle`
          handle_errors {
            @401 expression {err.status_code} == 401
            handle @401 {
              redir https://${myConstants.services.authentik.subdomain}.${myConstants.publicDomain}/outpost.goauthentik.io/start?rd={request.uri}
            }
          }
        '';
      };

      # --- VIKUNJA ---
      "http://${myConstants.services.vikunja.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          reverse_proxy 172.17.0.1:${toString myConstants.services.vikunja.port} 
        '';
      };

      # --- ONLYOFFICE ---
      "http://${myConstants.services.onlyoffice.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}

          @blocked path / /welcome* /example*
          handle @blocked {
            respond "404 Not Found" 404
          }

          reverse_proxy 172.17.0.1:${toString myConstants.services.onlyoffice.port} {
            header_up Host {host}
            header_up X-Real-IP {remote}
            header_up X-Forwarded-For {remote}
            header_up X-Forwarded-Proto https
            header_up X-Forwarded-Host {host}
          }
        '';
      };

      # --- STIRLING PDF ---
      "http://${myConstants.services.stirling-pdf.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 127.0.0.1:${toString myConstants.services.stirling-pdf.port}
        '';
      };

      # --- WHAT'S UP DOCKER ---
      "http://${myConstants.services.whats-up-docker.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.whats-up-docker.port}
        '';
      };

      # --- VERT FRONTEND---
      "http://${myConstants.services.vert.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 127.0.0.1:${toString myConstants.services.vert.port}
        '';
      };

      # --- CRAFTY CONTROLLER (Protected from direct public access) ---
      "http://${myConstants.services.crafty-controller.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          
          reverse_proxy https://127.0.0.1:${toString myConstants.services.crafty-controller.port} {
            transport http {
              tls_insecure_skip_verify
              versions 1.1
            }
            header_up Upgrade websocket
            header_up Connection Upgrade
            header_up X-Forwarded-Proto https
            header_up X-Forwarded-For {remote}
            header_up Host {host}
          }
        '';
      };

      # --- SUWAYOMI (Protected from direct public access) ---
      "http://${myConstants.services.suwayomi.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.suwayomi.port}
        '';
      };

      # --- CLEANUPARR (Protected from direct public access) ---
      "http://${myConstants.services.cleanuparr.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.cleanuparr.port}
        '';
      };

      # --- RADARR (Protected from direct public access) ---
      "http://${myConstants.services.radarr.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.radarr.port}
        '';
      };

      # --- FEISHIN ---
      "http://${myConstants.services.feishin.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.feishin.port}
        '';
      };

      # --- NAVIDROME ---
      "http://${myConstants.services.navidrome.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}

          route {
            # Always strip client-supplied identity headers first
            request_header -X-Authentik-*
            request_header -Remote-User

            # 1a. Bypass Authentik for Subsonic (/rest/*), shares (/share/*), and JWT login (/auth/login)
            @navidromePublic {
              path /rest/* /share/* /auth/login
            }
            handle @navidromePublic {
              reverse_proxy 127.0.0.1:${toString myConstants.services.navidrome.port}
            }

            # 1b. Allow CORS preflights from Feishin Web (feishin.arthur-lab.com)
            @corsPreflight {
              method OPTIONS
            }
            handle @corsPreflight {
              reverse_proxy 127.0.0.1:${toString myConstants.services.navidrome.port}
            }

            # 1c. Bypass Authentik ONLY for /api/* requests carrying a Navidrome JWT (e.g. Feishin).
            #     Navidrome's own Web UI has no JWT under ExtAuth and falls through to forward_auth below.
            @navidromeApiToken {
              path /api/*
              header X-ND-Authorization *
            }
            handle @navidromeApiToken {
              reverse_proxy 127.0.0.1:${toString myConstants.services.navidrome.port}
            }

            # 2. Authentik Outpost endpoint (must be evaluated BEFORE forward_auth)
            handle /outpost.goauthentik.io/* {
              reverse_proxy 127.0.0.1:${toString myConstants.services.authentik.port} {
                header_up Host {host}
                header_up X-Forwarded-Proto https
              }
            }

            # 3. Protect the Navidrome Web UI (and its header-authenticated /api/* calls) with Authentik
            handle {
              forward_auth 127.0.0.1:${toString myConstants.services.authentik.port} {
                uri /outpost.goauthentik.io/auth/caddy
                copy_headers X-Authentik-Username X-Authentik-Groups X-Authentik-Email X-Authentik-Name X-Authentik-Uid
                trusted_proxies private_ranges
                header_up Host {host}
                header_up X-Forwarded-Proto https
              }

              reverse_proxy 127.0.0.1:${toString myConstants.services.navidrome.port}
            }
          }
        '';
      };

      # --- COBALT WEB UI (Protected by Authentik SSO + Cloudflare PIN) ---
      "http://${myConstants.services.cobalt-web.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.cobalt-web.port}
        '';
      };

      # --- COBALT API ---
      "http://${myConstants.services.cobalt-api.subdomain}.${domain}" = {
        extraConfig = ''
          log

          # 1. Allow the cryptographically signed tunnel stream (the video/audio download)
          handle /tunnel* {
            reverse_proxy 172.17.0.1:${toString myConstants.services.cobalt-api.port}
          }

          # 2. Allow CORS preflight requests from your browser
          @options method OPTIONS
          handle @options {
            reverse_proxy 172.17.0.1:${toString myConstants.services.cobalt-api.port}
          }

          # 3. Allow AJAX requests originating from your Cobalt Web UI
          @fromWebOrigin header Origin https://${myConstants.services.cobalt-web.subdomain}.${domain}
          handle @fromWebOrigin {
            reverse_proxy 172.17.0.1:${toString myConstants.services.cobalt-api.port}
          }

          # 4. Allow internal Docker network, host, LAN, & Tailscale (for navidrome-importer, etc.)
          @fromInternal client_ip 127.0.0.1 172.16.0.0/12 192.168.0.0/16 10.0.0.0/8 100.64.0.0/10
          handle @fromInternal {
            reverse_proxy 172.17.0.1:${toString myConstants.services.cobalt-api.port}
          }

          # 5. Deny external bots trying to call POST / directly from scripts/curl
          handle {
            respond "Access Denied: Cobalt API is private" 403
          }
        '';
      };

      # --- NAVIDROME IMPORTER (Playlist ingestion pipeline, Authentik-protected) ---
      "http://${myConstants.services.navidrome-importer.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.navidrome-importer.port}
        '';
      };

      # --- KOMGA (Protected from direct public access) ---
      "http://${myConstants.services.komga.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          reverse_proxy 172.17.0.1:${toString myConstants.services.komga.port}
        '';
      };

      # --- BYPARR (Protected from direct public access) ---
      "http://${myConstants.services.byparr.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.byparr.port}
        '';
      };

      # --- TRANGA (Protected from direct public access) ---
      "http://${myConstants.services.tranga.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.tranga.port}
        '';
      };

      # --- QBITTORRENT (Protected from direct public access) ---
      "http://${myConstants.services.qbittorrent.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.qbittorrent.port} {
            header_up Host {host}
            header_up X-Forwarded-Host {host}
            header_up X-Forwarded-For {remote}
          }
        '';
      };

      # --- PROWLARR (Protected from direct public access) ---
      "http://${myConstants.services.prowlarr.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.prowlarr.port}
        '';
      };

      # --- SEERR (Protected from direct public access) ---
      "http://${myConstants.services.seerr.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          reverse_proxy 172.17.0.1:${toString myConstants.services.seerr.port}
        '';
      };

      # --- SONARR (Protected from direct public access) ---
      "http://${myConstants.services.sonarr.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.sonarr.port}
        '';
      };

      # --- QUARTZ (Protected from direct public access) ---
      "http://${myConstants.services.quartz.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware} 
          
          # Serve the static HTML files generated by Quartz
          root * ${myConstants.paths.servicesSSD}/quartz/public
          
          # Handle "Pretty URLs" (try the path, then path.html, then path/index.html)
          try_files {path} {path}.html {path}/index.html

          file_server
        '';
      };

      # --- FRESHRSS ---
      "http://${myConstants.services.freshrss.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          
          # Native OIDC is used here, so we don't apply authentikMiddleware
          reverse_proxy 172.17.0.1:${toString myConstants.services.freshrss.port} {
            header_up Host {host}
            header_up X-Real-IP {remote}
            header_up X-Forwarded-For {remote}
            header_up X-Forwarded-Proto https
            header_up X-Forwarded-Host {host}
            header_up X-Forwarded-Port 443
          }
        '';
      };

      # --- PIPED FRONTEND (UI - Protected by Authentik) ---
      "http://${myConstants.services.piped-frontend.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.piped-frontend.port}
        '';
      };

      # --- PIPED API (Must bypass Authentik so the JS player can reach it) ---
      "http://${myConstants.services.piped-backend.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          reverse_proxy 172.17.0.1:${toString myConstants.services.piped-backend.port}
        '';
      };

      # --- PIPED PROXY (Must bypass Authentik so streams can be fetched) ---
      "http://${myConstants.services.piped-proxy.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          reverse_proxy 172.17.0.1:${toString myConstants.services.piped-proxy.port}
        '';
      };
      

      # --- GLANCES (Protected from direct public access) ---
      "http://${myConstants.services.glances.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.glances.port}
        '';
      };

      # --- FILEBROWSER QUANTUM (Protected from direct public access) ---
      "http://${myConstants.services.filebrowser-quantum.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          reverse_proxy 172.17.0.1:${toString myConstants.services.filebrowser-quantum.port}
        '';
      };

      # --- N8N (Protected from direct public access) ---
      "http://${myConstants.services.n8n.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          
          # 1. Allow external webhooks to bypass Authentik SSO
          handle /webhook/* {
            reverse_proxy 172.17.0.1:${toString myConstants.services.n8n.port}
          }

          # 2. Protect the rest of the n8n UI with Authentik
          handle {
            # A. Handle Authentik Outpost (Bypass Auth)
            handle /outpost.goauthentik.io/* {
              reverse_proxy 172.17.0.1:${toString myConstants.services.authentik.port}
            }

            # B. Auth Check (Forward to Authentik)
            forward_auth 127.0.0.1:${toString myConstants.services.authentik.port} {
              uri /outpost.goauthentik.io/auth/caddy
              copy_headers X-Authentik-Username X-Authentik-Groups X-Authentik-Email X-Authentik-Name X-Authentik-Uid X-Authentik-Jw Remote-User Remote-Email Remote-Name Remote-Groups
              header_up Host {host}
            }
            
            # C. Actually proxy to n8n
            reverse_proxy 172.17.0.1:${toString myConstants.services.n8n.port}
          }

          # 3. Redirect to Login if Unauthorized (401) - MUST BE OUTSIDE `handle`
          handle_errors {
            @401 expression {err.status_code} == 401
            handle @401 {
              redir https://${myConstants.services.authentik.subdomain}.${myConstants.publicDomain}/outpost.goauthentik.io/start?rd={request.uri}
            }
          }
        '';
      };

      # --- ROMM (Protected from direct public access) ---
      "http://${myConstants.services.romm.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          reverse_proxy 172.17.0.1:${toString myConstants.services.romm.port}
        '';
      };

      # --- GRAFANA (Protected from direct public access) ---
      "http://${myConstants.services.grafana.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.grafana.port}
        '';
      };

      # --- SCRUTINY (Protected from direct public access) ---
      "http://${myConstants.services.scrutiny.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.scrutiny.port}
        '';
      };

      # --- UPTIME KUMA (Protected from direct public access) ---
      "http://${myConstants.services.uptime-kuma.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          reverse_proxy 172.17.0.1:${toString myConstants.services.uptime-kuma.port}
        '';
      };

      # --- FORGEJO (Protected from direct public access) ---
      "http://${myConstants.services.forgejo.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.forgejo.port}
        '';
      };

      # --- IMMICH (Public direct entrypoint - Auto HTTPS on 443) ---
      "${myConstants.services.immich.subdomain}.${domain}" = {
        extraConfig = ''
          log
          reverse_proxy 172.17.0.1:${toString myConstants.services.immich.port}
        '';
      };

      # --- NEXTCLOUD (Protected from direct public access) ---
      "http://${myConstants.services.nextcloud.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          reverse_proxy 172.17.0.1:${toString myConstants.services.nextcloud.port} {
            header_up Host {host}
            header_up X-Real-IP {remote}
            header_up X-Forwarded-For {remote}
            header_up X-Forwarded-Proto https
          }
          
          # Crucial for Nextcloud desktop client discovery
          redir /.well-known/carddav /remote.php/dav 301
          redir /.well-known/caldav /remote.php/dav 301
          redir /.well-known/webfinger /index.php/.well-known/webfinger 301
          redir /.well-known/nodeinfo /index.php/.well-known/nodeinfo 301
        '';
      };

      # --- WANDERER WEB (Protected from direct public access) ---
      "http://${myConstants.services.wanderer.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          reverse_proxy 172.17.0.1:${toString myConstants.services.wanderer.port} {
            header_up Host {host}
            header_up X-Real-IP {remote}
            header_up X-Forwarded-For {remote}
            header_up X-Forwarded-Proto https
          }
        '';
      };

      # --- WANDERER DB (Protected from direct public access) ---
      "http://${myConstants.services.wanderer-db.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          reverse_proxy 172.17.0.1:${toString myConstants.services.wanderer-db.port} {
            header_up Host {host}
            header_up X-Real-IP {remote}
            header_up X-Forwarded-For {remote}
            header_up X-Forwarded-Proto https
          }
        '';
      };

      # --- SCANOPY (Protected from direct public access) ---
      "http://${myConstants.services.scanopy.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.scanopy.port}
        '';
      };

      # --- LLDAP (Protected from direct public access) ---
      "http://${myConstants.services.lldap.subdomain}.${domain}" = {
        extraConfig = ''
          ${privateOnly}
          ${authentikMiddleware}
          reverse_proxy 172.17.0.1:${toString myConstants.services.lldap.html-port}
        '';
      };

      # --- NETDATA (Protected from direct public access) ---
      "http://${myConstants.services.netdata.subdomain}.${domain}" = {
        extraConfig = ''
          log
          ${privateOnly}
          ${authentikMiddleware}
          
          # Netdata needs specific headers to know it is behind a proxy
          reverse_proxy 172.17.0.1:${toString myConstants.services.netdata.port} {
             header_up Host {host} 
             header_up X-Forwarded-Host {host}
             header_up X-Forwarded-For {remote}
             header_up X-Forwarded-Proto https
             flush_interval -1 
          }
        '';
      };
    };
  };
}
