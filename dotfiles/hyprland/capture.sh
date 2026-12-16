#!/usr/bin/env bash
set -u -o pipefail

ACTION="${1:-}"
IMG_DIR="$HOME/Pictures"
VID_DIR="$HOME/Videos"
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/hypr-capture.lock"

notify_open() {
    local icon="$1"
    local title="$2"
    local path="$3"

    (
        ACTION_BTN=$(notify-send -i "$icon" -A "default=Open" "$title" "Click to open")
        if [[ "$ACTION_BTN" == *"default"* ]]; then
            nohup nemo "$path" </dev/null >/dev/null 2>&1 &
        fi
    ) </dev/null >/dev/null 2>&1 &
}

# 1. STOP RECORDING LOGIC
if [ "$ACTION" = "record" ] && pgrep -x "wf-recorder" > /dev/null; then
    pkill -INT -x wf-recorder

    # Wait for wf-recorder to flush & finalize the MP4 container (up to 5s)
    for _ in {1..50}; do
        pgrep -x "wf-recorder" >/dev/null || break
        sleep 0.1
    done

    LATEST_VID=$(ls -t "$VID_DIR"/record_*.mp4 2>/dev/null | head -n 1 || true)
    if [ -n "$LATEST_VID" ]; then
        notify_open "video-x-generic" "Recording Stopped" "$LATEST_VID"
    fi
    exit 0
fi

if [ "$ACTION" != "screenshot" ] && [ "$ACTION" != "record" ]; then
    printf 'Usage: %s <screenshot|record>\n' "$0" >&2
    exit 2
fi

# 2. SINGLE-INSTANCE PICKER (prevents multiple overlapping slurp overlays)
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
    exit 0
fi

# 3. Get active workspace and border size
BORDER_SIZE=$(hyprctl getoption general.border_size -j | jq -r '.int // 0')
ACTIVE_WS=$(hyprctl activeworkspace -j | jq -r '.id')

# 4. Visible windows on active workspace (+ pinned windows like PiP), deduplicated
WINDOWS=$(hyprctl clients -j | jq -r \
    --argjson b "$BORDER_SIZE" \
    --argjson ws "$ACTIVE_WS" \
    '[.[] | select(.mapped == true and .hidden != true and (.workspace.id == $ws or .pinned == true) and .size[0] > ($b*2) and .size[1] > ($b*2))
      | "\(.at[0] + $b),\(.at[1] + $b) \(.size[0] - ($b*2))x\(.size[1] - ($b*2))"]
     | unique[]')

# 5. Launch slurp (-o automatically adds logical output boxes for monitors)
if [ -n "$WINDOWS" ]; then
    TARGET=$(printf '%s\n' "$WINDOWS" | slurp -o -b "#00000099" -c "#3498db" -w 2 9>&-)
else
    TARGET=$(slurp -o -b "#00000099" -c "#3498db" -w 2 </dev/null 9>&-)
fi

# Release lock before wl-copy / notification / wf-recorder
flock -u 9
exec 9>&-

if [ -z "$TARGET" ]; then
    exit 0
fi

# 6. EXECUTE CAPTURE
if [ "$ACTION" = "screenshot" ]; then
    mkdir -p "$IMG_DIR"
    FILE="$IMG_DIR/screenshot_$(date +%Y%m%d_%H%M%S).png"
    sleep 0.1
    if grim -g "$TARGET" "$FILE"; then
        wl-copy < "$FILE"
        notify_open "$FILE" "Screenshot Saved" "$FILE"
    fi

elif [ "$ACTION" = "record" ]; then
    mkdir -p "$VID_DIR"
    FILE="$VID_DIR/record_$(date +%Y%m%d_%H%M%S).mp4"

    notify-send "⏺️ Recording Started" "Press shortcut again to stop."
    wf-recorder -g "$TARGET" -f "$FILE" -p pixel_format=yuv420p -c libx264
fi
