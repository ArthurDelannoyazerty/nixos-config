{ config, lib, pkgs, myConstants, ... }:

let
  prepullEnvFile = "${myConstants.paths.servicesSSD}/whats-up-docker/prepull.env";
  wudUrl = "http://${myConstants.dockerSocketProxy}:${toString myConstants.services.whats-up-docker.port}";
  wudUnit = "${config.virtualisation.oci-containers.backend}-${myConstants.services.whats-up-docker.containerName}.service";

  # Containers skipped during nightly pre-pull and cleanup:
  # - Hash-tagged images (vert)
  # - Databases and caches (upgrade manually)
  # - Unused or mutable (:latest / :cuttingedge / untagged) containers
  blacklist = [
    myConstants.services.vert.containerName
    myConstants.services.authentik-db.containerName
    myConstants.services.immich-db.containerName
    myConstants.services.immich-redis.containerName
    myConstants.services.romm-db.containerName
    myConstants.services.romm-redis.containerName
    myConstants.services.litellm-db.containerName
    myConstants.services.scanopy-db.containerName
    myConstants.services.tranga-db.containerName
    myConstants.services.navidrome-importer.containerName
    myConstants.services.obsidian2docmost.containerName
    myConstants.services.scanopy.containerName
    myConstants.services.scanopy-daemon.containerName
    myConstants.services.tranga.containerName
    myConstants.services.tranga-api.containerName
    myConstants.services.gluetun.containerName
    "local-finance"
    "socket-proxy"
  ];

  prepullScript = pkgs.writeShellApplication {
    name = "docker-prepull";

    runtimeInputs = with pkgs; [
      coreutils
      curl
      docker
      jq
    ];

    text = ''
      WUD_URL="''${WUD_URL%/}"

      declare -A blacklist=()
      ${lib.concatMapStringsSep "\n      " (name: "blacklist[${lib.escapeShellArg name}]=1") blacklist}

      auth_args=()
      if [ -n "''${WUD_API_TOKEN:-}" ]; then
        auth_args+=(-H "Authorization: Bearer ''${WUD_API_TOKEN}")
      elif [ -n "''${WUD_USER:-}" ] && [ -n "''${WUD_PASS:-}" ]; then
        auth_args+=(-u "''${WUD_USER}:''${WUD_PASS}")
      fi

      # Strip :tag or @digest while keeping registry ports (e.g. localhost:5000/app:1.0)
      strip_image_tag() {
        local ref="$1"
        ref="''${ref%@*}"
        local last_part="''${ref##*/}"
        if [[ "$last_part" == *:* ]]; then
          local prefix="''${ref%/*}"
          if [ "$prefix" = "$ref" ]; then
            printf '%s\n' "''${ref%:*}"
          else
            printf '%s/%s\n' "$prefix" "''${last_part%:*}"
          fi
        else
          printf '%s\n' "$ref"
        fi
      }

      normalize_repo() {
        local r="$1"
        r="''${r#docker.io/}"
        r="''${r#library/}"
        printf '%s\n' "$r"
      }

      resp_file="$(mktemp)"
      trap 'rm -f "$resp_file"' EXIT

      http_code="$(curl -sS --max-time 30 -o "$resp_file" -w '%{http_code}' "''${auth_args[@]}" "$WUD_URL/api/containers")"
      if [ "$http_code" = "401" ] || [ "$http_code" = "403" ]; then
        echo "WUD returned HTTP $http_code. Set WUD_API_TOKEN (or WUD_USER and WUD_PASS) in ${prepullEnvFile}." >&2
        exit 1
      fi
      if [ "$http_code" -lt 200 ] || [ "$http_code" -ge 300 ]; then
        echo "WUD API request failed with HTTP $http_code" >&2
        exit 1
      fi

      if ! jq -e 'type == "array" and length > 0' >/dev/null < "$resp_file"; then
        echo "WUD returned an empty or invalid container list; aborting without pruning." >&2
        exit 1
      fi

      declare -A target_tags=()
      declare -A pull_failed=()

      # 1. Pre-pull latest tag updates reported by WUD
      while IFS=$'\t' read -r name status update_available update_kind current_tag new_tag; do
        [ -n "$name" ] || continue
        [ "$status" = "running" ] || continue

        if [ -n "''${blacklist[$name]:-}" ]; then
          continue
        fi

        [ "$update_available" = "true" ] || continue
        [ "$update_kind" = "tag" ] || continue
        if [ -z "$new_tag" ] || [ "$new_tag" = "null" ] || [ "$new_tag" = "$current_tag" ]; then
          continue
        fi

        if ! current_image="$(docker inspect --format '{{.Config.Image}}' "$name" 2>/dev/null)"; then
          echo "[$name] Warning: failed to inspect container; skipping." >&2
          continue
        fi

        repo="$(strip_image_tag "$current_image")"
        target_image="''${repo}:''${new_tag}"
        target_tags["$name"]="$target_image"

        if docker image inspect "$target_image" >/dev/null 2>&1; then
          echo "[$name] Already pre-pulled: $target_image"
        else
          echo "[$name] Pulling update ($current_tag -> $new_tag): $target_image"
          if ! docker pull --quiet "$target_image"; then
            echo "[$name] Warning: failed to pull $target_image" >&2
            pull_failed["$name"]=1
          fi
        fi
      done < <(
        jq -r '.[] | [
          .name,
          (.status // ""),
          ((.updateAvailable // false) | tostring),
          (.updateKind.kind // ""),
          (.image.tag.value // ""),
          (.result.tag // "")
        ] | @tsv' < "$resp_file"
      )

      # 2. Keep all currently running image IDs + all newly pre-pulled target IDs
      declare -A keep_ids=()
      while IFS= read -r cid; do
        [ -n "$cid" ] || continue
        img_id="$(docker inspect --format '{{.Image}}' "$cid" 2>/dev/null || true)"
        if [ -n "$img_id" ]; then
          keep_ids["$img_id"]=1
        fi
      done < <(docker ps -q)

      if [ "''${#target_tags[@]}" -gt 0 ]; then
        for name in "''${!target_tags[@]}"; do
          target_img="''${target_tags[$name]}"
          target_id="$(docker image inspect --format '{{.Id}}' "$target_img" 2>/dev/null || true)"
          if [ -n "$target_id" ]; then
            keep_ids["$target_id"]=1
          fi
        done
      fi

      # 3. Clean up old/superseded tags only for active, non-blacklisted containers
      while IFS= read -r name; do
        [ -n "$name" ] || continue

        if [ -n "''${blacklist[$name]:-}" ]; then
          continue
        fi

        if [ -n "''${pull_failed[$name]:-}" ]; then
          echo "[$name] Skipping cleanup because pull failed."
          continue
        fi

        current_image="$(docker inspect --format '{{.Config.Image}}' "$name" 2>/dev/null || true)"
        [ -n "$current_image" ] || continue

        current_last="''${current_image##*/}"
        if [[ "$current_last" != *:* ]] || [[ "$current_image" == *:latest ]] || [[ "$current_image" == *:cuttingedge ]]; then
          continue
        fi

        repo="$(strip_image_tag "$current_image")"
        ls_repo="$(normalize_repo "$repo")"

        while IFS=' ' read -r img_ref img_id; do
          [ -n "$img_ref" ] || continue
          [ "$img_ref" != "<none>:<none>" ] || continue
          [[ "$img_ref" != *":<none>" ]] || continue

          if [ -n "''${keep_ids[$img_id]:-}" ]; then
            continue
          fi

          echo "[$name] Pruning old image: $img_ref"
          docker rmi "$img_ref" || true
        done < <(
          docker image ls --no-trunc --format '{{.Repository}}:{{.Tag}} {{.ID}}' "$ls_repo"
        )
      done < <(docker ps --format '{{.Names}}')

      docker image prune -f >/dev/null
      echo "Nightly Docker pre-pull and cleanup finished."
    '';
  };
in
{
  systemd.services.docker-prepull = {
    description = "Pre-pull container updates reported by WUD and prune old tags";

    after = [
      "docker.service"
      wudUnit
      "borgmatic.service"
      "network-online.target"
    ];

    wants = [
      "network-online.target"
      wudUnit
    ];

    requires = [
      "docker.service"
    ];

    unitConfig = {
      RequiresMountsFor = [ myConstants.paths.disk4TB ];
      ConditionPathIsMountPoint = myConstants.paths.disk4TB;
    };

    environment = {
      WUD_URL = wudUrl;
    };

    serviceConfig = {
      Type = "oneshot";
      EnvironmentFile = "-${prepullEnvFile}";
      ExecStart = "${prepullScript}/bin/docker-prepull";
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectHome = true;
    };
  };

  systemd.timers.docker-prepull = {
    description = "Run nightly WUD Docker pre-pull at 04:00";

    wantedBy = [ "timers.target" ];

    timerConfig = {
      OnCalendar = "*-*-* 04:00:00";
      Persistent = false;
      Unit = "docker-prepull.service";
    };
  };
}