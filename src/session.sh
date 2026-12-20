#!/usr/bin/env bash
set -euo pipefail
app=io.github.electronstudio.WeylusCommunityEdition
here=$(dirname "$(realpath "$0")")
state=${XDG_STATE_HOME:-$HOME/.local/state}/sscrean
debug=()
encoder=()
audio=off
while [[ $# -gt 0 ]]; do
    case $1 in
        --audio) audio=combined ;;
        --audio-only) audio=only ;;
        --debug) debug=(--debug); export WEYLUS_LOG_LEVEL=debug ;;
        --vaapi) encoder=(--try-vaapi) ;;
        *) break ;;
    esac
    shift
done
for device in /sys/bus/usb/devices/*; do
    if [[ $(cat "$device/idVendor" 2>/dev/null || true) == 04e8 ]]; then
        echo "Samsung ${device##*/}  $(cat "$device/speed") Mb/s  $(cat "$device/configuration")"
    fi
done
case ${1:-} in
    --browser)
        port=${2:-1702}
        [[ $port =~ ^(170[1-9]|1710)$ ]] || exit 2
        adb -d reverse --list | awk -v p="tcp:$port" '$2==p && $3==p {ok=1} END{exit !ok}' ||
            { echo "No active USB forwarding on $port. Check the port in the running terminal."; exit 1; }
        url="http://127.0.0.1:$port/"
        curl --noproxy '*' -fsS --max-time 3 "$url" | grep -E 'src="lib.js"|usb-draw-inline' >/dev/null ||
            { echo 'Could not verify the Weylus page.'; exit 1; }
        handlers=$(adb -d shell cmd package query-activities --components --user current \
            -a android.intent.action.VIEW -c android.intent.category.BROWSABLE -d "$url" | tr -d '\r')
        echo "Android URL handlers:"
        echo "$handlers"
        while read -r browser; do
            [[ $browser == org.mozilla.firefox ]] && continue
            echo "Testing $url with $browser"
            if adb -d shell am start -W -a android.intent.action.VIEW -d "$url" -p "$browser"; then exit; fi
        done < <(awk -F/ '/^[a-zA-Z0-9_.]+\// && !seen[$1]++ {print $1}' <<<"$handlers")
        echo 'No alternate handler launched. Use --debug for browser diagnostics.'
        exit 1 ;;

    --check)
        for bin in adb flatpak ss pactl parec curl zenity flock python3; do
            command -v "$bin" || echo "Missing $bin"
        done
        python3 -c 'import gi; gi.require_version("Soup","3.0"); from gi.repository import Soup; print("libsoup", Soup.get_major_version(), Soup.get_minor_version())' || echo 'Audio Python bindings unavailable'
        lsusb -t || true
        LC_ALL=C flatpak info "$app" | grep -i version || echo 'Weylus is missing'
        adb devices -l || echo 'ADB unavailable'
        for unit in pipewire pipewire-pulse xdg-desktop-portal xdg-desktop-portal-hyprland; do
            printf '%s ' "$unit"
            systemctl --user is-active "$unit" || true
        done
        if [[ -w /dev/uinput ]]; then echo 'uinput writable'; else echo 'uinput requires temporary access'; fi
        if compgen -G "$state/usb-status.*" >/dev/null; then
            logs=("$state"/usb-status.*)
            latest=${logs[0]}
            for file in "${logs[@]}"; do if [[ $file -nt $latest ]]; then latest=$file; fi; done
            echo "Last debug log ($latest)"
            tail -12 "$latest"
        fi
        exit ;;
    --install)
        sudo pacman -S --needed android-tools android-udev xdg-desktop-portal-hyprland python curl acl python-gobject libsoup3 libpulse zenity flatpak iproute2 usbutils util-linux
        if ! flatpak remotes --columns=name | grep -Fx flathub >/dev/null; then
            echo 'Add the Flathub remote before installing Weylus. See https://flathub.org/setup/Arch'
            exit 1
        fi
        flatpak install --or-update flathub "$app"
        echo 'Log out and back into Hyprland, reconnect the phone and run this script without arguments.'
        exit ;;
    '') ;;
    *) echo 'Use --browser PORT, --check, --install, --debug or no arguments'; exit 2 ;;
esac
command -v adb >/dev/null && { [[ $audio == only ]] || flatpak info "$app" >/dev/null; } || {
    echo 'Run ./sscrean install first.'; exit 1;
}
if [[ $audio != off ]]; then
    pactl info >/dev/null || { echo 'Start the PipeWire PulseAudio service first.'; exit 1; }
    command -v parec >/dev/null || { echo 'Install libpulse for USB sound.'; exit 1; }
fi
echo 'Unlock the phone and authorize USB debugging.'
adb devices
timeout 45 adb -d wait-for-device || { echo 'No authorized USB device. Check USB debugging and reconnect.'; exit 1; }
serial=$(adb -d get-serialno)
[[ -n $serial && $serial != unknown ]] || exit 1
device=(adb -s "$serial")
"${device[@]}" shell getprop ro.product.model
url=
mappings=$("${device[@]}" reverse --list)
for port in {1701..1710}; do
    if grep -Eq "(^| )tcp:$port( |$)" <<<"$mappings" ||
       [[ -n $(ss -H -ltn "sport = :$port") ]]; then
        echo "Skipping busy port $port."
        continue
    fi
    audio_port=$port
    if [[ $audio == combined ]]; then
        audio_port=$((port+10000))
        if grep -Eq "(^| )tcp:$audio_port( |$)" <<<"$mappings" ||
           [[ -n $(ss -H -ltn "sport = :$audio_port") ]]; then continue; fi
    fi
    url="http://127.0.0.1:$port/"
    break
done
[[ -n ${url:-} ]] || { echo 'No free ports in 1701-1710.'; exit 1; }
mkdir -p -m 700 "$state"
exec 9>"${XDG_RUNTIME_DIR:-$state}/sscrean.lock"
flock -n 9 || { echo 'Another Sscrean session is active. Stop it before starting a new one.'; exit 1; }
instance_file=$(mktemp)
temporary_acl=false
forwarded=()
audio_pid=''
audio_dir=''
server=''
template=''
watcher=''
cleanup() {
    set +e
    local instance mapped
    if [[ -n $audio_pid ]]; then
        kill "$audio_pid" 2>/dev/null || true
        wait "$audio_pid" 2>/dev/null || true
    fi
    if [[ -n $audio_dir ]]; then
        rm -f "$audio_dir/ready"
        rmdir "$audio_dir"
    fi
    if [[ -n $watcher ]]; then kill "$watcher" 2>/dev/null || true; fi
    instance=$(cat "$instance_file")
    if [[ $instance =~ ^[0-9]+$ ]]; then
        flatpak kill "$instance" 2>/dev/null || true
    elif [[ -n $server && $server != "$audio_pid" ]]; then
        kill "$server" 2>/dev/null || true
    fi
    rm -f "$instance_file"
    if [[ -n $template ]]; then rm -f "$template"; fi
    for mapped in "${forwarded[@]}"; do
        if "${device[@]}" reverse --list | awk -v p="tcp:$mapped" '$2==p && $3==p {found=1} END {exit !found}'; then
            "${device[@]}" reverse --remove "tcp:$mapped" || true
        fi
    done
    if $temporary_acl; then
        if [[ -n $old_acl ]]; then
            sudo setfacl -m "$old_acl" /dev/uinput
        else
            sudo setfacl -x "u:$UID" /dev/uinput
        fi
    fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
if [[ $audio != only && ! -w /dev/uinput ]]; then
    sudo modprobe uinput
    if [[ ! -w /dev/uinput ]]; then
        old_acl=$(getfacl -cpn /dev/uinput | awk -F: -v uid="$UID" '$1=="user" && $2==uid {print $1 ":" $2 ":" substr($3,1,3)}')
        sudo setfacl -m "u:$UID:rw" /dev/uinput
        temporary_acl=true
    fi
fi
forward_usb() {
    local mapped
    for mapped in "${ports[@]}"; do
        "${device[@]}" reverse --no-rebind "tcp:$mapped" "tcp:$mapped" || return 1
        forwarded+=("$mapped")
    done
}
open_page() {
    if ! "${device[@]}" shell am start -a android.intent.action.VIEW -d "$url" >/dev/null; then
        echo 'Could not open Android browser. Unlock the device and retry.' >&2
        return 1
    fi
}
ports=("$port")
if [[ $audio != off ]]; then
    audio_dir=$(mktemp -d)
    token=$(python3 -c 'import secrets; print(secrets.token_hex(24))')
    if [[ $audio == combined ]]; then
        ports+=("$audio_port")
    else
        url+="listen/$token"
    fi
    SSCREAN_TOKEN="$token" python3 "$here/audio_bridge.py" "$audio_port" "$port" "$audio_dir/ready" &
    audio_pid=$!
    for ((i=0;i<100;i++)); do
        [[ -f $audio_dir/ready ]] && break
        kill -0 "$audio_pid" 2>/dev/null || { echo 'USB audio startup failed.'; exit 1; }
        sleep 0.05
    done
    [[ -f $audio_dir/ready ]] || { echo 'USB audio startup timed out.'; exit 1; }
fi
forward_usb || {
    echo 'USB forwarding failed. Check adb -d reverse --list for an existing mapping.'
    exit 1
}
if [[ $audio == only ]]; then
    server=$audio_pid
    echo 'USB audio ready. Press Ctrl+C to stop.'
else
    echo 'Starting Weylus with Wayland capture on localhost. Press Ctrl+C to stop.'
    mkdir -p "$HOME/.var/app/$app/cache"
    template=$(mktemp "$HOME/.var/app/$app/cache/usb-draw.XXXXXXXX")
    SSCREAN_AUDIO_PORT="$audio_port" SSCREAN_TOKEN="${token:-}" WEYLUS_LOG_LEVEL=error python3 "$here/build_client.py" "${debug[@]}" flatpak run "$app" > "$template"
    options=(--custom-index-html "$template" "${encoder[@]}")
    if (( ${#debug[@]} )); then
        log=$(mktemp "$state/usb-status.XXXXXXXX")
        echo "Phone status log: $log"
        exec > >(tee >(python3 -u "$here/read_status.py" > "$log")) 2>&1
    fi
    flatpak run --instance-id-fd=3 "$app" "${options[@]}" --no-gui --wayland-support --bind-address 127.0.0.1 --web-port "$port" 3>"$instance_file" &
    server=$!
fi
services=("$server")
if [[ $audio == combined ]]; then services+=("$audio_pid"); fi
for ((i=0; i<60; i++)); do
    kill -0 "$server" 2>/dev/null || { echo 'Server exited during startup. Check errors above.'; exit 1; }
    if curl --noproxy '*' -fsS --max-time 1 -o /dev/null "$url" 2>/dev/null; then
        if [[ -n $template ]] && ! curl -fsS --noproxy '*' --max-time 3 "$url" | grep 'usb-draw-inline' >/dev/null; then
            echo 'Weylus did not serve the generated page. Check the template or access code.'
            exit 1
        fi
        echo "Laptop server responded. Opening Android browser on port $port."
        open_page
        echo 'Leave this terminal open. Press Ctrl+C to stop.'
        while true; do
            "${device[@]}" wait-for-usb-disconnect &
            watcher=$!
            finished=''
            wait -n -p finished "${services[@]}" "$watcher" || {
                echo 'Server or the USB monitor exited unexpectedly.'
                exit 1
            }
            if [[ $finished != "$watcher" ]]; then
                [[ $finished == "$server" ]] && exit 0
                echo 'Audio service stopped. Closing the USB session.' >&2
                exit 1
            fi
            watcher=''
            forwarded=()
            echo 'USB disconnected. Reconnect the same device within 90 seconds.'
            timeout 90 "${device[@]}" wait-for-usb-device &
            watcher=$!
            wait -n -p finished "${services[@]}" "$watcher" || {
                echo 'Device did not reconnect or server stopped. Closing session.'
                exit 1
            }
            if [[ $finished != "$watcher" ]]; then
                [[ $finished == "$server" ]] && exit 0
                echo 'Audio service stopped. Closing the USB session.' >&2
                exit 1
            fi
            watcher=''
            forward_usb
            open_page
        done
    fi
    sleep 0.25
done
echo "Server did not respond on port $port. Check the errors above."
exit 1
