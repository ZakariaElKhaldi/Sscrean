set -eu
tmp=$(mktemp -d)
export HOME="$tmp" XDG_RUNTIME_DIR="$tmp" XDG_STATE_HOME="$tmp/state"
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$HOME"/.var/app/io.github.electronstudio.WeylusCommunityEdition/cache "$HOME/bin"
export PATH="$HOME/bin:$PATH"
cat > "$HOME/bin/adb" <<'SH'
#!/bin/bash
echo "$*" >> "$HOME/log"
case "$*" in
 *get-serialno) echo mock;;
 *reverse*--list*) echo 'UsbFfs tcp:1701 tcp:1701'; [[ ! -e $HOME/active ]] || echo 'UsbFfs tcp:1702 tcp:1702';;
 *--no-rebind*) touch "$HOME/active";;
 *disconnect*) if [[ -e $HOME/unplug ]]; then exec sleep 4; else touch "$HOME/unplug"; rm -f "$HOME/active"; fi;;
esac
SH
cat > "$HOME/bin/flatpak" <<'SH'
#!/bin/bash
case "$*" in
 *--print-*) "$WEYLUS_TEST_RUNNER" "${@: -1}";;
 *--instance-id*) echo 123 >&3; grep -q draw-undo "$5" || exit 1; sleep 1;;
esac
SH
cat > "$HOME/bin/python3" <<'SH'
#!/bin/bash
if [[ $1 == */audio_bridge.py ]]; then
    touch "$4"
    if [[ $2 != "$3" ]]; then exec sleep 6; fi
    exec sleep 1
fi
exec /usr/bin/python3 "$@"
SH
chmod +x "$HOME/bin/"*
function zenity(){ echo draw,audio,vaapi,debug; }
function getfacl(){ :; }
function sudo(){ echo sudo >> "$HOME/log"; }
function pactl(){ :; }
function ss(){ :; }
function curl(){ echo '<!-- usb-draw-inline -->'; }
export -f ss curl sudo pactl getfacl zenity
cd "$(dirname "$0")/.."
./sscrean draw --vaapi
echo "Drawing reconnect completed"
test "$(grep -c 'shell am start.*1702' "$HOME/log")" = 2
grep -q 'reverse --remove tcp:1702' "$HOME/log"

: > "$HOME/log"
rm -f "$HOME/active" "$HOME/unplug"
./sscrean audio
test "$(grep -c 'shell am start.*1702/listen/' "$HOME/log")" = 2
if grep -q sudo "$HOME/log"; then exit 1; fi
grep -q 'reverse --remove tcp:1702' "$HOME/log"
echo 'Audio-only reconnect passed'


: > "$HOME/log"
rm -f "$HOME/active" "$HOME/unplug"
WAYLAND_DISPLAY=mock ./sscrean
test "$(grep -c 'reverse --no-rebind tcp:11702 tcp:11702' "$HOME/log")" = 2
echo 'Combined launcher and port recovery passed'
if ./sscrean audio --debug; then exit 1; fi
if ./sscrean browser 7000; then exit 1; fi
echo 'Invalid option checks passed'
