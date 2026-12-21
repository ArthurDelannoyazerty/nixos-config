{ config, pkgs, lib, myConstants, ... }:

let
  olivetinUser = config.services.olivetin.user;
  entityFile = "/run/olivetin/services.yaml";

  managedUnits = [
    "docker-${myConstants.services.crafty-controller.containerName}.service"
    "docker-${myConstants.services.firefox.containerName}.service"
    "docker-${myConstants.services.litellm-db.containerName}.service"
    "docker-${myConstants.services.litellm.containerName}.service"
    "docker-${myConstants.services.wanderer-search.containerName}.service"
    "docker-${myConstants.services.wanderer-db.containerName}.service"
    "docker-${myConstants.services.wanderer.containerName}.service"
    "docker-${myConstants.services.scanopy-db.containerName}.service"
    "docker-${myConstants.services.scanopy-daemon.containerName}.service"
    "docker-${myConstants.services.scanopy.containerName}.service"
    "docker-${myConstants.services.n8n.containerName}.service"
  ];

  unitsJsList = lib.concatMapStringsSep ", " (u: ''"${u}"'') managedUnits;

  refreshScript = pkgs.writeShellApplication {
    name = "olivetin-refresh-entities";
    runtimeInputs = with pkgs; [ coreutils systemd ];
    text = ''
      mkdir -p /run/olivetin
      tmp="$(mktemp /run/olivetin/services.yaml.XXXXXX)"
      trap 'rm -f "$tmp"' EXIT

      write_entry() {
        local id="$1"
        local title="$2"
        local desc="$3"
        local main_unit="$4"

        if systemctl is-active --quiet "$main_unit"; then
          local state="active"
          local running="true"
        else
          local state="inactive"
          local running="false"
        fi

        cat >> "$tmp" <<EOF
- id: $id
  title: "$title"
  description: "$desc"
  state: "$state"
  running: $running
EOF
      }

      write_entry "crafty"   "Crafty Controller" "Minecraft Server Manager"    "docker-${myConstants.services.crafty-controller.containerName}.service"
      write_entry "scanopy"  "Scanopy"           "Network Inventory & Scanner" "docker-${myConstants.services.scanopy.containerName}.service"
      write_entry "wanderer" "Wanderer"          "GPX Viewer & Trail Search"   "docker-${myConstants.services.wanderer.containerName}.service"
      write_entry "litellm"  "LiteLLM"           "LLM Gateway Proxy"           "docker-${myConstants.services.litellm.containerName}.service"
      write_entry "firefox"  "Firefox"           "Virtual Browser"             "docker-${myConstants.services.firefox.containerName}.service"
      write_entry "n8n"      "n8n"               "Workflow Automation"         "docker-${myConstants.services.n8n.containerName}.service"

      if [ -f "${entityFile}" ]; then
        cat "$tmp" > "${entityFile}"
        chmod 0644 "${entityFile}"
      else
        chmod 0644 "$tmp"
        mv "$tmp" "${entityFile}"
      fi
    '';
  };

  ctlScript = pkgs.writeShellApplication {
    name = "olivetin-svc-ctl";
    runtimeInputs = with pkgs; [ coreutils systemd refreshScript ];
    text = ''
      action="$1"
      svc="$2"

      case "$action" in
        start|stop) ;;
        *)
          echo "Invalid action: $action" >&2
          exit 2
          ;;
      esac

      case "$svc" in
        crafty)
          units=( "docker-${myConstants.services.crafty-controller.containerName}.service" )
          ;;
        firefox)
          units=( "docker-${myConstants.services.firefox.containerName}.service" )
          ;;
        litellm)
          if [ "$action" = "start" ]; then
            units=(
              "docker-${myConstants.services.litellm-db.containerName}.service"
              "docker-${myConstants.services.litellm.containerName}.service"
            )
          else
            units=(
              "docker-${myConstants.services.litellm.containerName}.service"
              "docker-${myConstants.services.litellm-db.containerName}.service"
            )
          fi
          ;;
        wanderer)
          if [ "$action" = "start" ]; then
            units=(
              "docker-${myConstants.services.wanderer-search.containerName}.service"
              "docker-${myConstants.services.wanderer-db.containerName}.service"
              "docker-${myConstants.services.wanderer.containerName}.service"
            )
          else
            units=(
              "docker-${myConstants.services.wanderer.containerName}.service"
              "docker-${myConstants.services.wanderer-db.containerName}.service"
              "docker-${myConstants.services.wanderer-search.containerName}.service"
            )
          fi
          ;;
        n8n)
          units=( "docker-${myConstants.services.n8n.containerName}.service" )
          ;;
        scanopy)
          if [ "$action" = "start" ]; then
            units=(
              "docker-${myConstants.services.scanopy-db.containerName}.service"
              "docker-${myConstants.services.scanopy-daemon.containerName}.service"
              "docker-${myConstants.services.scanopy.containerName}.service"
            )
          else
            units=(
              "docker-${myConstants.services.scanopy.containerName}.service"
              "docker-${myConstants.services.scanopy-daemon.containerName}.service"
              "docker-${myConstants.services.scanopy-db.containerName}.service"
            )
          fi
          ;;
        *)
          echo "Unknown service: $svc" >&2
          exit 2
          ;;
      esac

      for u in "''${units[@]}"; do
        systemctl "$action" "$u"
      done

      olivetin-refresh-entities
      echo "$svc: $action completed."
    '';
  };
in
{
  security.polkit.enable = true;

  # Allow ONLY the unprivileged olivetin user to start/stop ONLY the 10 managed container units
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (
        action.id == "org.freedesktop.systemd1.manage-units" &&
        subject.user == "${olivetinUser}" &&
        (action.lookup("verb") == "start" || action.lookup("verb") == "stop") &&
        [${unitsJsList}].indexOf(action.lookup("unit")) !== -1
      ) {
        return polkit.Result.YES;
      }
    });
  '';

  systemd.services.olivetin.serviceConfig = {
    RuntimeDirectory = "olivetin";
    RuntimeDirectoryMode = "0755";
    ExecStartPre = "${refreshScript}/bin/olivetin-refresh-entities";
  };

  services.olivetin = {
    enable = true;
    package = pkgs.olivetin-3k;

    path = [
      pkgs.systemd
      pkgs.coreutils
      refreshScript
      ctlScript
    ];

    settings = {
      # Loopback-only: never reachable directly from LAN or Docker without going through Caddy + Authentik
      ListenAddressSingleHTTPFrontend = "127.0.0.1:${toString myConstants.services.olivetin.port}";
      logLevel = "INFO";
      checkForUpdates = false;
      pageTitle = "Homelab Controls";
      showFooter = false;

      # Trusted Header Authorization (Authentik Forward Auth via Caddy)
      authRequireGuestsToLogin = true;
      authHttpHeaderUsername = "X-Authentik-Username";
      authHttpHeaderUserGroup = "X-Authentik-Groups";
      authHttpHeaderUserGroupSep = "|";

      defaultPermissions = {
        view = false;
        exec = false;
        logs = false;
        kill = false;
      };

      accessControlLists = [
        {
          name = "admins";
          matchUsergroups = [ "authentik Admins" ];
          addToEveryAction = true;
          permissions = {
            view = true;
            exec = true;
            logs = true;
            kill = true;
          };
        }
        {
          name = "cron";
          matchUsernames = [ "cron" ];
          permissions = {
            exec = true;
          };
        }
        {
          name = "system_triggers";
          matchUsergroups = [ "system" ];
          permissions = {
            exec = true;
          };
        }
      ];

      entities = [
        {
          file = entityFile;
          name = "svc";
        }
      ];

      actions = [
        {
          title = "Start {{ svc.title }}";
          icon = "&#9654;&#65039;";
          entity = "svc";
          enabledExpression = "{{ eq .CurrentEntity.running false }}";
          shell = "olivetin-svc-ctl start {{ .CurrentEntity.id }}";
          timeout = 120;
        }
        {
          title = "Stop {{ svc.title }}";
          icon = "&#9209;&#65039;";
          entity = "svc";
          enabledExpression = "{{ eq .CurrentEntity.running true }}";
          shell = "olivetin-svc-ctl stop {{ .CurrentEntity.id }}";
          timeout = 120;
        }
        {
          title = "Refresh Service States";
          icon = "&#128260;";
          shell = "olivetin-refresh-entities";
          execOnCron = [ "*/1 * * * *" ];
          acls = [ "cron" "system_triggers" ];
          timeout = 15;
        }
      ];

      dashboards = [
        {
          title = "On-Demand Services";
          contents = [
            {
              title = "{{ svc.title }}";
              type = "fieldset";
              entity = "svc";
              contents = [
                {
                  type = "display";
                  title = ''
                    {{ svc.description }}<br />Status: <strong>{{ svc.state }}</strong>
                  '';
                }
                { title = "Start {{ svc.title }}"; }
                { title = "Stop {{ svc.title }}"; }
              ];
            }
            {
              title = "Controls";
              type = "fieldset";
              contents = [
                { title = "Refresh Service States"; }
              ];
            }
          ];
        }
      ];
    };
  };
}