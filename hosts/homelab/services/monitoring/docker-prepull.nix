{ config, lib, pkgs, myConstants, ... }:

let
  prepullEnvFile = "${myConstants.paths.servicesSSD}/whats-up-docker/prepull.env";
  gatusEnvFile = "${myConstants.paths.servicesSSD}/gatus/secrets.env";
  wudUrl = "http://127.0.0.1:${toString myConstants.services.whats-up-docker.port}";
  wudUnit = "${config.virtualisation.oci-containers.backend}-${myConstants.services.whats-up-docker.containerName}.service";

  # Containers excluded from nightly pre-pull and cleanup:
  # - Hash-tagged images (vert)
  # - Databases and caches (upgrade manually)
  # - Unused or mutable (:latest, :cuttingedge, untagged) containers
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

      # Strip :tag or @digest while preserving registry ports (e.g. localhost:5000/app:1.0)
      strip_image_tag() {
        local ref="''${1%@*}"
        local last="''${ref##*/}"
        if [[ "$last" == *:* ]]; then
          if [ "''${ref%/*}" = "$ref" ]; then
            printf '%s\n' "''${ref%:*}"
          else
            printf '%s/%s\n' "''${ref%/*}" "''${last%:*}"
          fi
        else
          printf '%s\n' "$ref"
        fi
      }

      is_mutable_or_untagged() {
        local ref="''${1%@*}"
        local last="''${ref##*/}"
        [[ "$last" != *:* ]] || [[ "$ref" == *:latest ]] || [[ "$ref" == *:cuttingedge ]]
      }

      normalize_repo() {
        local r="''${1#docker.io/}"
        printf '%s\n' "''${r#library/}"
      }

      pull_with_retry() {
        local img="$1"
        local attempt
        for attempt in 1 2 3; do
          if docker pull --quiet "$img"; then
            return 0
          fi
          if [ "$attempt" -lt 3 ]; then
            echo "  Pull attempt $attempt/3 failed for $img; retrying in $((attempt * 15))s..." >&2
            sleep $((attempt * 15))
          fi
        done
        return 1
      }

      resp_file=""
      gatus_pushed=0

      push_gatus() {
        local ok="$1"
        local err="''${2:-}"
        [ -n "''${GATUS_PREPULL_TOKEN:-}" ] || return 0
        [ -n "''${GATUS_PREPULL_URL:-}" ] || return 0

        if [ "$ok" = "true" ]; then
          curl -fsS --retry 3 --max-time 10 -X POST \
            -H "Authorization: Bearer ''${GATUS_PREPULL_TOKEN}" \
            "''${GATUS_PREPULL_URL}?success=true" >/dev/null || true
        else
          local enc
          enc="$(jq -rn --arg e "$err" '$e | @uri')"
          curl -fsS --retry 3 --max-time 10 -X POST \
            -H "Authorization: Bearer ''${GATUS_PREPULL_TOKEN}" \
            "''${GATUS_PREPULL_URL}?success=false&error=$enc" >/dev/null || true
        fi
        gatus_pushed=1
      }

      cleanup() {
        local rc=$?
        if [ -n "$resp_file" ]; then
          rm -f "$resp_file"
        fi
        if [ "$rc" -ne 0 ] && [ "$gatus_pushed" -eq 0 ]; then
          push_gatus false "exit_code_$rc"
        fi
      }
      trap cleanup EXIT

      resp_file="$(mktemp)"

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

      declare -A target_images=()
      declare -A pull_failed_repos=()

      # 1. Pre-pull latest tag updates reported by WUD
      while IFS=$'\t' read -r name status update_available update_kind current_tag new_tag; do
        [ -n "$name" ] || continue
        [ "$status" = "running" ] || continue
        [ -z "''${blacklist[$name]:-}" ] || continue
        [ "$update_available" = "true" ] || continue
        [ "$update_kind" = "tag" ] || continue
        if [ -z "$new_tag" ] || [ "$new_tag" = "null" ] || [ "$new_tag" = "$current_tag" ]; then
          continue
        fi

        if ! current_image="$(docker inspect --format '{{.Config.Image}}' "$name" 2>/dev/null)"; then
          echo "[$name] Warning: failed to inspect container; skipping." >&2
          continue
        fi

        if is_mutable_or_untagged "$current_image"; then
          continue
        fi

        repo="$(strip_image_tag "$current_image")"
        norm_repo="$(normalize_repo "$repo")"
        target_image="''${repo}:''${new_tag}"
        target_images["$name"]="$target_image"

        if docker image inspect "$target_image" >/dev/null 2>&1; then
          echo "[$name] Already pre-pulled: $target_image"
        else
          echo "[$name] Pulling update ($current_tag -> $new_tag): $target_image"
          if ! pull_with_retry "$target_image"; then
            echo "[$name] Warning: failed to pull $target_image" >&2
            pull_failed_repos["$norm_repo"]=1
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

      # 2. Protect all currently running image IDs + all newly pre-pulled target IDs
      declare -A keep_ids=()
      mapfile -t running_cids < <(docker ps -q)
      if [ "''${#running_cids[@]}" -gt 0 ]; then
        while IFS= read -r img_id; do
          [ -n "$img_id" ] || continue
          keep_ids["$img_id"]=1
        done < <(docker inspect --format '{{.Image}}' "''${running_cids[@]}" 2>/dev/null || true)
      fi

      if [ "''${#target_images[@]}" -gt 0 ]; then
        for name in "''${!target_images[@]}"; do
          target_id="$(docker image inspect --format '{{.Id}}' "''${target_images[$name]}" 2>/dev/null || true)"
          if [ -n "$target_id" ]; then
            keep_ids["$target_id"]=1
          fi
        done
      fi

      # 3. Prune old/superseded tags only for active, non-blacklisted containers
      declare -A seen_repos=()
      while IFS= read -r name; do
        [ -n "$name" ] || continue
        [ -z "''${blacklist[$name]:-}" ] || continue

        current_image="$(docker inspect --format '{{.Config.Image}}' "$name" 2>/dev/null || true)"
        [ -n "$current_image" ] || continue
        if is_mutable_or_untagged "$current_image"; then
          continue
        fi

        repo="$(normalize_repo "$(strip_image_tag "$current_image")")"
        if [ -n "''${seen_repos[$repo]:-}" ]; then
          continue
        fi
        seen_repos["$repo"]=1

        if [ -n "''${pull_failed_repos[$repo]:-}" ]; then
          echo "[$name] Skipping cleanup for $repo because pull failed."
          continue
        fi

        while IFS=' ' read -r img_ref img_id; do
          [ -n "$img_ref" ] || continue
          [[ "$img_ref" != *":<none>" ]] || continue
          [ -z "''${keep_ids[$img_id]:-}" ] || continue

          echo "[$name] Pruning old image: $img_ref"
          docker rmi "$img_ref" || true
        done < <(
          docker image ls --no-trunc --format '{{.Repository}}:{{.Tag}} {{.ID}}' "$repo"
        )
      done < <(docker ps --format '{{.Names}}')

      docker image prune -f >/dev/null

      if [ "''${#pull_failed_repos[@]}" -gt 0 ]; then
        IFS=, read -r failed_list <<< "''${!pull_failed_repos[*]}"
        push_gatus false "pull_failed:$failed_list"
      else
        push_gatus true
      fi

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
      GATUS_PREPULL_URL = "http://127.0.0.1:${toString myConstants.services.gatus.port}/api/v1/endpoints/jobs_docker-prepull/external";
    };

    serviceConfig = {
      Type = "oneshot";
      EnvironmentFile = [
        "-${prepullEnvFile}"
        "-${gatusEnvFile}"
      ];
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
      RandomizedDelaySec = "15m";
      Persistent = false;
      Unit = "docker-prepull.service";
    };
  };
}