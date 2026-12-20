#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export WEYLUS_TEST_RUNNER="$work/client"
cat > "$WEYLUS_TEST_RUNNER" <<'SH'
#!/usr/bin/env bash
set -eu
if [[ -n ${WEYLUS_BIN:-} ]]; then
    export LD_LIBRARY_PATH="$(dirname "$WEYLUS_BIN")/../lib"
    exec "$WEYLUS_BIN" "$@"
fi
exec /usr/bin/flatpak run io.github.electronstudio.WeylusCommunityEdition "$@"
SH
chmod +x "$WEYLUS_TEST_RUNNER"
bash -n sscrean
bash -n src/session.sh
python3 src/build_client.py "$WEYLUS_TEST_RUNNER" > "$work/normal.html"
python3 src/build_client.py --debug "$WEYLUS_TEST_RUNNER" > "$work/debug.html"
node tests/controls.cjs "$work/normal.html" "$work/debug.html"
# Read the captured assets instead of launching real Flatpak under a test HOME.
for asset in lib-js style-css index-html; do
    "$WEYLUS_TEST_RUNNER" "--print-$asset" > "$work/--print-$asset"
done
cat > "$WEYLUS_TEST_RUNNER" <<'SH'
#!/usr/bin/env bash
cat "$(dirname "$0")/$1"
SH
node tests/playback.cjs "$work/--print-lib-js" "$work/normal.html"
python3 tests/audio.py
node tests/audio.cjs
SSCREAN_TOKEN=example SSCREAN_AUDIO_PORT=11702 python3 src/build_client.py --debug "$WEYLUS_TEST_RUNNER" > "$work/audio.html"
grep -q 'ws://127.0.0.1:11702/example/' "$work/audio.html"
node tests/controls.cjs "$work/audio.html"
bash tests/reconnect.sh
