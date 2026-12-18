{ pkgs, myConstants, ... }:

let
  gatusEnvFile = "${myConstants.paths.servicesSSD}/gatus/secrets.env";
  forgejoTokenFile = "${myConstants.paths.servicesSSD}/forgejo/mirror-check.env"; # FORGEJO_TOKEN=<read:repository token>

  mirrorCheckScript = pkgs.writeShellApplication {
    name = "forgejo-mirror-check";

    runtimeInputs = with pkgs; [
      coreutils
      curl
      jq
    ];

    text = ''
      FORGEJO_URL="http://127.0.0.1:${toString myConstants.services.forgejo.port}"
      GATUS_URL="http://127.0.0.1:${toString myConstants.services.gatus.port}/api/v1/endpoints/jobs_forgejo-mirrors/external"
      MAX_AGE_SECONDS=$((36 * 3600))
      now="$(date +%s)"

      push_gatus() {
        local ok="$1"
        local err="''${2:-}"
        if [ "$ok" = "true" ]; then
          curl -fsS --retry 3 --max-time 10 -X POST \
            -H "Authorization: Bearer $GATUS_FORGEJO_MIRRORS_TOKEN" \
            "$GATUS_URL?success=true" >/dev/null
        else
          local enc
          enc="$(jq -rn --arg e "$err" '$e | @uri')"
          curl -fsS --retry 3 --max-time 10 -X POST \
            -H "Authorization: Bearer $GATUS_FORGEJO_MIRRORS_TOKEN" \
            "$GATUS_URL?success=false&error=$enc" >/dev/null
        fi
      }

      stale=()
      checked=0
      page=1

      while true; do
        if ! body="$(curl -fsS --max-time 15 -H "Authorization: token $FORGEJO_TOKEN" "$FORGEJO_URL/api/v1/user/repos?limit=50&page=$page")"; then
          push_gatus false "forgejo_api_unreachable"
          exit 1
        fi

        count="$(jq 'length' <<< "$body")"
        [ "$count" -gt 0 ] || break

        while IFS=$'\t' read -r full_name updated; do
          [ -n "$full_name" ] || continue
          checked=$((checked + 1))

          if [ -z "$updated" ] || [[ "$updated" == 0001-* ]]; then
            stale+=("$full_name:never")
            continue
          fi

          updated_epoch="$(date -d "$updated" +%s 2>/dev/null || echo 0)"
          age=$((now - updated_epoch))
          if [ "$age" -gt "$MAX_AGE_SECONDS" ]; then
            stale+=("$full_name:$((age / 3600))h")
          fi
        done < <(
          jq -r '.[] | select(.mirror == true) | [.full_name, (.mirror_updated // "")] | @tsv' <<< "$body"
        )

        [ "$count" -eq 50 ] || break
        page=$((page + 1))
      done

      if [ "$checked" -eq 0 ]; then
        echo "No pull mirrors found."
        push_gatus true
        exit 0
      fi

      if [ "''${#stale[@]}" -gt 0 ]; then
        IFS=, read -r msg <<< "''${stale[*]}"
        echo "Stale mirrors: $msg" >&2
        push_gatus false "stale:$msg"
        exit 1
      fi

      echo "All $checked pull mirror(s) synced within 36h."
      push_gatus true
    '';
  };
in
{
  systemd.services.forgejo-mirror-check = {
    description = "Verify Forgejo pull mirrors synced recently and push status to Gatus";
    after = [ "network-online.target" "gatus.service" ];
    wants = [ "network-online.target" ];

    serviceConfig = {
      Type = "oneshot";
      EnvironmentFile = [
        gatusEnvFile
        forgejoTokenFile
      ];
      ExecStart = "${mirrorCheckScript}/bin/forgejo-mirror-check";
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectHome = true;
    };
  };

  systemd.timers.forgejo-mirror-check = {
    description = "Check Forgejo pull mirrors every 8 hours";
    wantedBy = [ "timers.target" ];

    timerConfig = {
      OnBootSec = "15m";
      OnUnitActiveSec = "8h";
      Unit = "forgejo-mirror-check.service";
    };
  };
}