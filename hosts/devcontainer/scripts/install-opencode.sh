set -Eeuo pipefail

binary="$HOME/.opencode/bin/opencode"

mkdir -p "$HOME/.local/state" "$HOME/.opencode"

# Prevent concurrent installations.
exec 9>"$HOME/.local/state/opencode-install.lock"
flock -n 9 || exit 0

# Do nothing if OpenCode is already installed and working.
if [[ -x "$binary" ]] &&
    timeout 10s "$binary" --version >/dev/null 2>&1; then
    exit 0
fi

echo "Installing OpenCode..."

# Keep temporary files on the same filesystem as the installation.
tmpdir="$(mktemp -d "$HOME/.opencode/.install.XXXXXXXX")"
trap 'rm -rf -- "$tmpdir"' EXIT
export TMPDIR="$tmpdir"

curl -fsSL \
    --retry 3 \
    --connect-timeout 10 \
    --max-time 60 \
    https://opencode.ai/v2/install \
    -o "$tmpdir/install.sh"

timeout --kill-after=10s 180s \
    bash "$tmpdir/install.sh" --no-modify-path

"$binary" --version

echo "OpenCode installation complete."