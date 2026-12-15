#!/bin/bash
# stage-image.sh BUNDLE_DIR IMAGE
# Copies a built pd-cosmic bundle (out/ or out-arm64/) into /opt/cosmic of a PureDarwin
# disk image with an ext4 Darwin root partition, and adds a launchd job that runs COSMIC.
# Needs Linux, root (loop mounts) and an image with a GPT table. Work on a copy of the image.
#
#   COSMIC_AUTOSTART_CMD  command the session starts once the compositor is up (default cosmic-term)
#   COSMIC_REPLACE_ARGON  1 (default) disables org.puredarwin.argon so cosmic owns the display
set -euo pipefail

BUNDLE="${1:?usage: stage-image.sh BUNDLE_DIR IMAGE}"
IMAGE="${2:?usage: stage-image.sh BUNDLE_DIR IMAGE}"
AUTOSTART="${COSMIC_AUTOSTART_CMD:-cosmic-term}"
REPLACE_ARGON="${COSMIC_REPLACE_ARGON:-1}"
MNT="${MNT:-/mnt/pdroot-stage}"

[ -d "$BUNDLE/bin" ] || { echo "no $BUNDLE/bin, build first" >&2; exit 1; }

LOOP="$(sudo losetup -fP --show "$IMAGE")"
cleanup() { sudo umount "$MNT" 2>/dev/null || true; sudo losetup -d "$LOOP" 2>/dev/null || true; }
trap cleanup EXIT

# the partition nodes show up a moment after losetup returns
for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ -e "${LOOP}p1" ] && break
    sudo partx -a "$LOOP" 2>/dev/null || true
    sleep 0.5
done

ROOTPART=""
sleep 1
for p in "${LOOP}"p*; do
    [ -e "$p" ] || continue
    if [ "$(sudo blkid -o value -s TYPE "$p" 2>/dev/null)" = "ext4" ]; then ROOTPART="$p"; fi
done
# a bare ext4 image, such as the M1 darwin-vm ramdisk, has no partition table
if [ -z "$ROOTPART" ] && [ "$(sudo blkid -o value -s TYPE "$LOOP" 2>/dev/null)" = "ext4" ]; then ROOTPART="$LOOP"; fi
[ -n "$ROOTPART" ] || { echo "no ext4 root in $IMAGE" >&2; exit 1; }

sudo mkdir -p "$MNT"
sudo mount "$ROOTPART" "$MNT"

sudo rm -rf "$MNT/opt/cosmic"
sudo mkdir -p "$MNT/opt"
sudo cp -a "$BUNDLE" "$MNT/opt/cosmic"
sudo chown -R 0:0 "$MNT/opt/cosmic"

# session wrapper: the bundle's start script with the settings this image needs
sudo tee "$MNT/usr/libexec/cosmic-session-pd" >/dev/null <<EOF
#!/bin/sh
export HOME=/var/root
export COSMIC_AUTOSTART_CMD="${AUTOSTART}"
export XDG_RUNTIME_DIR=/var/run/user/0
mkdir -p -m 0700 "\$XDG_RUNTIME_DIR"
exec /opt/cosmic/bin/start-cosmic-pd
EOF
sudo chmod 755 "$MNT/usr/libexec/cosmic-session-pd"

sudo tee "$MNT/System/Library/LaunchDaemons/org.puredarwin.cosmic.plist" >/dev/null <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>org.puredarwin.cosmic</string>
	<key>ProgramArguments</key>
	<array>
		<string>/usr/libexec/cosmic-session-pd</string>
	</array>
	<key>EnvironmentVariables</key>
	<dict>
		<key>HOME</key>
		<string>/var/root</string>
		<key>SHELL</key>
		<string>/bin/zsh</string>
		<key>PATH</key>
		<string>/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
	</dict>
	<key>WorkingDirectory</key>
	<string>/var/root</string>
	<key>StandardOutPath</key>
	<string>/var/log/cosmic.log</string>
	<key>StandardErrorPath</key>
	<string>/var/log/cosmic.log</string>
	<key>RunAtLoad</key>
	<true/>
</dict>
</plist>
EOF
sudo chmod 644 "$MNT/System/Library/LaunchDaemons/org.puredarwin.cosmic.plist"

if [ "$REPLACE_ARGON" = 1 ]; then
    sudo mv "$MNT/System/Library/LaunchDaemons/org.puredarwin.argon.plist" \
        "$MNT/System/Library/LaunchDaemons/org.puredarwin.argon.plist.disabled" 2>/dev/null || true
fi

sudo sync
echo "staged $BUNDLE into $ROOTPART as /opt/cosmic"
