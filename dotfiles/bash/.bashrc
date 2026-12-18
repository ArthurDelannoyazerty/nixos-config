# ==============================================================================
#  UNIVERSAL BASHRC
#  Optimized for NixOS, Dev Containers, Classic Containers, and Standard Linux
# ==============================================================================

# 1. Exit early if not running interactively
# ------------------------------------------------------------------------------
[[ $- != *i* ]] && return

# 2. Path Setup (Crucial for User-installed binaries)
# ------------------------------------------------------------------------------
prepend_path() {
    case ":$PATH:" in
        *":$1:"*) ;;
        *) export PATH="$1:$PATH" ;;
    esac
}

[ -d "$HOME/.local/bin" ] && prepend_path "$HOME/.local/bin"
[ -d "$HOME/.atuin/bin" ] && prepend_path "$HOME/.atuin/bin"
[ -d "$HOME/.opencode/bin" ] && prepend_path "$HOME/.opencode/bin"

# 3. History & Shell Options
# ------------------------------------------------------------------------------
# Append to the history file, don't overwrite it
shopt -s histappend

# Save multi-line commands as one command
shopt -s cmdhist

# Update window size after each command (good for containers)
shopt -s checkwinsize

# Huge history size
HISTSIZE=50000
HISTFILESIZE=100000
HISTCONTROL=ignoreboth:erasedups

# 4. Universal Aliases (Only if command exists)
# ------------------------------------------------------------------------------
# Helper to check if a command exists
exists() { command -v "$1" >/dev/null 2>&1; }

# Color support for ls and grep
if ls --color=auto -d . >/dev/null 2>&1; then
    alias ls='ls --color=auto'
    alias grep='grep --color=auto'
fi

if ls --group-directories-first -d . >/dev/null 2>&1; then
    alias ll='ls -alFh --group-directories-first'
else
    alias ll='ls -alFh'
fi

alias l='ls -CF'
alias la='ls -A'

exists btop   && alias btop='btop --force-utf'
exists nvitop && alias nvitop='nvitop --colorful --interval 1'
exists bat    && alias cat='bat --style=plain --paging=never'
exists eza    && alias ls='eza --icons'
exists eza    && alias ll='eza -al --icons --group-directories-first'

# Smart Bitwarden SSH Agent Detection (only when socket or desktop install exists)
if [ -z "${SSH_AUTH_SOCK:-}" ]; then
    if [ -S "$HOME/.var/app/com.bitwarden.desktop/data/.bitwarden-ssh-agent.sock" ]; then
        # 1. Active Flatpak socket found
        export SSH_AUTH_SOCK="$HOME/.var/app/com.bitwarden.desktop/data/.bitwarden-ssh-agent.sock"
    elif [ -S "$HOME/.bitwarden-ssh-agent.sock" ]; then
        # 2. Active Native socket found
        export SSH_AUTH_SOCK="$HOME/.bitwarden-ssh-agent.sock"
    elif [ -d "$HOME/.var/app/com.bitwarden.desktop" ]; then
        # 3. Fallback for Flatpak systems (before Bitwarden starts)
        export SSH_AUTH_SOCK="$HOME/.var/app/com.bitwarden.desktop/data/.bitwarden-ssh-agent.sock"
    elif [ -d "$HOME/.config/Bitwarden" ]; then
        # 4. Fallback for Native Linux systems
        export SSH_AUTH_SOCK="$HOME/.bitwarden-ssh-agent.sock"
    fi
fi

# 5. Python Virtual Environments
# ------------------------------------------------------------------------------
if [ -z "${VIRTUAL_ENV:-}" ] && [ -f ".venv/bin/activate" ]; then
    source ".venv/bin/activate"
fi

# 6. Functions
# ------------------------------------------------------------------------------
ports() {
    if ! exists ss || ! exists awk; then
        echo "Error: 'ss' or 'awk' is missing. Cannot list ports."
        return 1
    fi

    local width=75
    local separator
    separator=$(printf "%${width}s" "" | tr ' ' '-')

    # Header
    printf "%-8s %-8s %-20s %-${width}s %s\n" "PORT" "PID" "PROCESS" "EXECUTABLE" "CWD"
    printf "%-8s %-8s %-20s %s %s\n" "----" "---" "-------" "$separator" "---"

    ss -lntp | awk -v width="$width" '
        NR > 1 && match($0, /users:\(\("[^"]+",pid=[0-9]+/) {
            proc = substr($0, RSTART, RLENGTH);
            sub(/^users:\(\("/, "", proc);
            split(proc, m, "\"");
            name = m[1];
            pid = m[2];
            sub(/^,pid=/, "", pid);
            split($4, a, ":");
            port = a[length(a)];

            cmd_exe = "readlink -f /proc/" pid "/exe 2>/dev/null";
            if ((cmd_exe | getline exe) <= 0) exe = "N/A";
            close(cmd_exe);

            cmd_cwd = "readlink -f /proc/" pid "/cwd 2>/dev/null";
            if ((cmd_cwd | getline cwd) <= 0) cwd = "N/A";
            close(cmd_cwd);

            # Truncate path if too long
            if (length(exe) > width) exe = substr(exe, 1, width - 3) "...";

            printf "%-8s %-8s %-20s %-" width "s %s\n", port, pid, name, exe, cwd;
        }
    ' | sort -n
}

# 7. Auto-Bootstrap Missing CLI Tools (Non-NixOS / Classic Containers)
# ------------------------------------------------------------------------------
_bashrc_fail_marker="/tmp/.bashrc-bootstrap-failed-${UID:-$(id -u)}"

if { ! exists starship || ! exists direnv; } && exists curl && [ ! -f "$_bashrc_fail_marker" ]; then
    if mkdir -p "$HOME/.local/bin" 2>/dev/null && [ -w "$HOME/.local/bin" ]; then
        prepend_path "$HOME/.local/bin"

        if ! exists direnv; then
            bin_path="$HOME/.local/bin" curl -sfL --connect-timeout 2 --max-time 15 \
                https://direnv.net/install.sh | bash >/dev/null 2>&1 \
                || touch "$_bashrc_fail_marker"
        fi

        if ! exists starship; then
            curl -fsSL --connect-timeout 2 --max-time 15 \
                https://starship.rs/install.sh | sh -s -- -y -b "$HOME/.local/bin" >/dev/null 2>&1 \
                || touch "$_bashrc_fail_marker"
        fi

        hash -r
    fi
fi
unset _bashrc_fail_marker

# 8. Command Not Found Hook (Optional, Arch pkgfile)
# ------------------------------------------------------------------------------
if [ -f /usr/share/doc/pkgfile/command-not-found.bash ]; then
    source /usr/share/doc/pkgfile/command-not-found.bash
fi

# 9. Shell Integrations (Order matters: direnv -> starship -> atuin)
# ------------------------------------------------------------------------------
# 1) direnv first so env changes are visible when starship renders the prompt
if exists direnv; then
    _direnv_cfg="${XDG_CONFIG_HOME:-$HOME/.config}/direnv"
    if [ ! -e "$_direnv_cfg/direnv.toml" ]; then
        mkdir -p "$_direnv_cfg" 2>/dev/null &&
        printf '[global]\nload_dotenv = true\nhide_env_diff = true\n' > "$_direnv_cfg/direnv.toml" 2>/dev/null
    fi
    if [ ! -e "$_direnv_cfg/direnvrc" ] && exists devenv; then
        mkdir -p "$_direnv_cfg" 2>/dev/null &&
        printf 'if command -v devenv >/dev/null 2>&1; then\n  eval "$(devenv direnvrc)"\nfi\n' > "$_direnv_cfg/direnvrc" 2>/dev/null
    fi
    unset _direnv_cfg

    if ! declare -F _direnv_hook >/dev/null 2>&1; then
        eval "$(direnv hook bash)"
    fi
fi

# 2) starship prompt (with clean fallback)
if exists starship; then
    if ! declare -F starship_precmd >/dev/null 2>&1; then
        eval "$(starship init bash)"
    fi
else
    export PS1="\[\033[01;32m\]\u@\h\[\033[00m\]:\[\033[01;34m\]\w\[\033[00m\]\$ "
fi

# 3) atuin last (Atuin >= 18.18 bundles bash-preexec automatically)
if exists atuin && [[ :$SHELLOPTS: =~ :(vi|emacs): ]] && ! declare -F __atuin_history >/dev/null 2>&1; then
    eval "$(atuin init bash)"
fi

# ---------------------------------------------------------------------------- #
#                                 HELP FUNCTION                                #
# ---------------------------------------------------------------------------- #

h() {
    local target_domain=$1

    # ---------------------------------------------------------
    # SPECIAL HANDLER: Starship Prompt Explanation
    # ---------------------------------------------------------
    if [ "$target_domain" = "starship" ]; then
        echo -e "\n\033[1;34m=== STARSHIP PROMPT EXPLANATION ===\033[0m"
        echo -e "\n\033[1;37mYour prompt is dynamic. Many fields are 'contextual' and only appear when relevant\033[0m"
        echo -e "\033[1;37m(e.g., the Python icon appears only when in a Python project or virtualenv).\033[0m\n"

        echo -e "\033[1;33m1. ALWAYS VISIBLE & CORE FIELDS\033[0m"
        echo -e "  \033[36m  path\033[0m      : Current directory (\033[31m󰌾\033[0m means you don't have write permissions)"
        echo -e "  \033[34m─\033[0m           : Dynamic filler line stretching across the screen"
        echo -e "  \033[36m18:32 \033[0m     : Current local time"
        echo -e "  \033[37m / \033[0m       : OS Logo (e.g., Ubuntu, Arch, NixOS, Windows)"
        echo -e "  \033[32m❯\033[0m / \033[31m❯\033[0m       : Prompt character (\033[32mGreen\033[0m = OK, \033[31mRed\033[0m = Last command failed)\n"

        echo -e "\033[1;33m2. GIT INFORMATION (Visible only in Git repositories)\033[0m"
        echo -e "  \033[32m branch\033[0m    : Current Git branch"
        echo -e "  \033[37m+1 !2 ?3 ✘4\033[0m : Changes -> \033[32m+\033[0m(Staged) \033[33m!\033[0m(Modified) \033[35m?\033[0m(Untracked) \033[31m✘\033[0m(Deleted) \033[34m»\033[0m(Renamed) \033[36m*\033[0m(Stashed) \033[31m~\033[0m(Conflicted)"
        echo -e "  \033[37m⇡1 ⇣2\033[0m       : Commits Ahead (⇡) or Behind (⇣) the remote branch"
        echo -e "  \033[37m⇠1 ⇢2\033[0m       : Diverged (you have local commits, and remote has new commits)\n"

        echo -e "\033[1;33m3. EXECUTION & ENVIRONMENT (Visible when triggered)\033[0m"
        echo -e "  \033[31m✘ 127\033[0m       : The last command failed with this specific error code"
        echo -e "  \033[37m10s \033[0m       : Command duration (Appears if a command takes longer than 3 seconds)"
        echo -e "  \033[36m✦ 2\033[0m         : Number of background jobs running (e.g., commands paused with Ctrl+Z)"
        echo -e "  \033[33mdirenv\033[0m      : Directory environment status (loaded/allowed)"
        echo -e "  \033[33m host\033[0m      : Hostname (Only appears when you are connected via SSH)\n"

        echo -e "\033[1;33m4. CONTEXTUAL LANGUAGES & TOOLS (Visible in specific project folders)\033[0m"
        echo -e "  \033[33m \033[0m          : Python (Virtual environment active or .py files present)"
        echo -e "  \033[31m \033[0m          : Node.js (package.json or .js files present)"
        echo -e "  \033[31m󱘗 \033[0m          : Rust (Cargo.toml or .rs files present)"
        echo -e "  \033[32m /  \033[0m      : C / C++"
        echo -e "  \033[34m \033[0m          : CMake"
        echo -e "  \033[31m \033[0m          : Java"
        echo -e "  \033[34m \033[0m          : Lua"
        echo -e "  \033[31m \033[0m          : Ruby"
        echo -e "  \033[32m \033[0m          : Conda Environment"
        echo -e "  \033[34m \033[0m          : Docker Context or Container active"
        echo -e "\n\033[1;32m💡 Pro Tip:\033[0m Contextual tools gracefully hide themselves when you leave their directory!"
        return
    fi

    # ---------------------------------------------------------
    # DATA DEFINITION
    # Format:  domain:command:Short description of the command
    # ---------------------------------------------------------
    local raw_data="
system:lshw:List detailed hardware configuration
system:hwinfo:Detailed hardware information
system:dmidecode:Read SMBIOS/DMI hardware info
system:ps:Snapshot of current running processes (procps)
system:grep:Search text for patterns (gnugrep)
system:find:Search for files in a directory hierarchy
system:tar:Store or extract files from an archive
system:unzip:Extract zip archives
system:zip:Create zip archives
network:dig:DNS lookup and debugging
network:tcpdump:Network packet analyzer
network:nmap:Network scanner and port checker
network:ethtool:Network interface controller configuration
network:cloudflared:Cloudflare tunnel daemon
network:curl:Transfer data from or to a server
network:wget:Network file downloader
network:netstat:Print network connections and routing tables
network:nmtui:Wifi TUI
storage:iotop:I/O usage monitor (like top for disk)
storage:smartctl:Check HDD/SSD health (smartmontools)
storage:parted:Disk partitioning tool
storage:duf:Modern, user-friendly disk usage utility
monitoring:htop:Interactive process viewer
monitoring:btop:Modern, visually appealing resource monitor
monitoring:nvitop:Interactive NVIDIA GPU monitor
monitoring:lsof:List open files and the processes using them
monitoring:sensors:Check CPU temperatures and fan speeds
monitoring:killall:Kill processes by their name
docker:lazydocker:Terminal UI to manage Docker containers
docker:ctop:Top-like interface for container metrics
hyprland:waybar:Highly customizable Wayland status bar
hyprland:rofi:Application launcher and window switcher
hyprland:kitty:Fast, feature-rich GPU-based terminal
hyprland:hyprlock:Screen locker for Hyprland
hyprland:wl-copy:Copy content to the Wayland clipboard
hyprland:wl-paste:Paste content from the Wayland clipboard
hyprland:grim:Take screenshots (entire screen or region)
hyprland:slurp:Select a specific region for screenshots
hyprland:dunst:Lightweight notification daemon
audio:pavucontrol:GUI volume mixer for PulseAudio/PipeWire
audio:pactl:PulseAudio CLI tools to manage sound
tools:git:Distributed version control system
tools:vim:Highly configurable text editor
tools:bat:A cat clone with syntax highlighting
tools:eza:A modern replacement for the ls command
tools:fzf:Command-line fuzzy finder
tools:tree:Display directories as trees
tools:direnv:Load/unload directory environments (.envrc)
fonts:fc-list:List all available fonts on the system
fonts:fc-match:Match and display the closest font
shortcuts:Super + Enter:Open Kitty terminal
shortcuts:Super + D:Open Rofi app launcher
shortcuts:Super + Shift + S:Take a screenshot with grim/slurp
"

    # Remove empty lines
    local clean_data
    clean_data=$(echo "$raw_data" | grep -v '^\s*$')

    # Extract domains, preserving their first-seen order
    local domains
    domains=$(echo "$clean_data" | awk -F':' '{if (!seen[$1]++) print $1}')

    # Helper function to print the table for a specific domain
    print_domain() {
        local d=$1
        echo -e "\n\033[1;34m=== $d ===\033[0m"
        printf "\033[1m %s | %-18s | %s\033[0m\n" "OK" "Command" "Description"
        echo "----+--------------------+--------------------------------------------------"

        echo "$clean_data" | awk -F':' -v dom="$d" 'tolower($1) == tolower(dom)' | while IFS=":" read -r dom cmd desc; do
            local icon="❌"
            if [ "$dom" = "shortcuts" ]; then
                icon="⚡"
            elif command -v "$cmd" >/dev/null 2>&1; then
                icon="✅"
            fi
            printf " %s | \033[36m%-18s\033[0m | %s\n" "$icon" "$cmd" "$desc"
        done
    }

    if [ -z "$target_domain" ]; then
        for d in $domains; do
            print_domain "$d"
        done

        echo -e "\n\033[1;33m>>> Available Domains:\033[0m"
        echo "starship, $(echo "$domains" | paste -sd, - | sed 's/,/, /g')"
    else
        local matched_domain
        matched_domain=$(echo "$domains" | grep -i "^$target_domain$")

        if [ -z "$matched_domain" ]; then
            echo -e "\n\033[31mError: Domain '$target_domain' not found.\033[0m"
            echo -e "\n\033[1;33m>>> Available Domains:\033[0m"
            echo "starship, $(echo "$domains" | paste -sd, - | sed 's/,/, /g')"
        else
            print_domain "$matched_domain"
        fi
    fi

    echo -e "\n\033[1;32m💡 Hint:\033[0m Use \033[1;37mtldr <command>\033[0m"
}