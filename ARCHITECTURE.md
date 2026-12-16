# NixOS Architecture

```text
nixos-perso -> hosts/perso/configuration.nix
├── hosts/perso/hardware-configuration.nix
├── modules/nixos/base.nix
├── modules/nixos/desktop.nix
│   ├── modules/nixos/sound.nix
│   └── modules/hyprland/default.nix
├── modules/gaming/default.nix
├── modules/gaming/minecraft.nix
├── modules/random/antares.nix
└── users/arthur-perso/default.nix
    └── users/arthur-perso/home.nix
        └── modules/home/shell.nix

nixos-portable -> hosts/portable/configuration.nix
├── hosts/portable/hardware-configuration.nix
├── modules/nixos/base.nix
├── modules/nixos/desktop.nix
│   ├── modules/nixos/sound.nix
│   └── modules/hyprland/default.nix
├── modules/gaming/default.nix
└── users/arthur-perso/default.nix
    └── users/arthur-perso/home.nix
        └── modules/home/shell.nix

nixos-homelab -> hosts/homelab/configuration.nix
├── hosts/homelab/hardware-configuration.nix
├── modules/nixos/base.nix
├── modules/nixos/server.nix
├── hosts/homelab/services/media/ (18 services)
├── hosts/homelab/services/monitoring/ (11 services)
├── hosts/homelab/services/random/ (18 services)
├── hosts/homelab/services/security/ (5 services)
└── users/arthur-homelab/default.nix
    └── users/arthur-homelab/home.nix
        └── modules/home/shell.nix

devcontainer -> hosts/devcontainer/default.nix

```

<details>
<summary>Homelab services breakdown</summary>

- **`hosts/homelab/services/media/`** (18): `ariang.nix`, `byparr.nix`, `cleanuparr.nix`, `feishin.nix`, `filebrowser-quantum.nix`, `immich.nix`, `jellyfin.nix`, `komga.nix`, `navidrome-importer.nix`, `navidrome.nix`, `onlyoffice.nix`, `prowlarr.nix`, `qbittorrent.nix`, `radarr.nix`, `recyclarr.nix`, `seer.nix`, `sonarr.nix`, `suwayomi.nix`
- **`hosts/homelab/services/monitoring/`** (11): `alloy.nix`, `borgmatic.nix`, `gatus.nix`, `grafana.nix`, `loki.nix`, `netdata.nix`, `olivetin.nix`, `power-monitor.nix`, `prometheus.nix`, `scrutiny.nix`, `whats-up-docker.nix`
- **`hosts/homelab/services/random/`** (18): `crafty-controller.nix`, `firefox.nix`, `forgejo.nix`, `freshrss.nix`, `homepage.nix`, `litellm.nix`, `local-finance.nix`, `marimo.nix`, `n8n.nix`, `obsidian2docmost.nix`, `quartz.nix`, `romm.nix`, `scanopy.nix`, `security-watchdog.nix`, `stirling-pdf.nix`, `vert.nix`, `vikunja.nix`, `wanderer.nix`
- **`hosts/homelab/services/security/`** (5): `authentik.nix`, `caddy.nix`, `cloudflared.nix`, `docker-socket-proxy.nix`, `lldap.nix`

</details>
