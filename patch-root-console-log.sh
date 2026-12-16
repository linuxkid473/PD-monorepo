set -e
cd ~/out
nix shell nixpkgs#e2fsprogs nixpkgs#android-tools -c bash -c '
P=/System/Library/LaunchDaemons/org.puredarwin.argon.plist
debugfs -R "dump $P /tmp/argon.plist" userdata2.img 2>/dev/null
sed -i "s#/var/log/argon.log#/dev/console#g" /tmp/argon.plist
grep -n "console" /tmp/argon.plist
debugfs -w -R "rm $P" userdata2.img 2>&1 | tail -1
printf "write /tmp/argon.plist $P\nsif $P mode 0100644\n" > /tmp/d2.cmd
debugfs -w -f /tmp/d2.cmd userdata2.img 2>&1 | tail -3
debugfs -R "dump /etc/neuswc.env /tmp/neuswc.env" userdata2.img 2>/dev/null
sed -i "s#/var/log/neuswc.log#/dev/console#" /tmp/neuswc.env
debugfs -w -R "rm /etc/neuswc.env" userdata2.img 2>&1 | tail -1
printf "write /tmp/neuswc.env /etc/neuswc.env\nsif /etc/neuswc.env mode 0100644\n" > /tmp/d3.cmd
debugfs -w -f /tmp/d3.cmd userdata2.img 2>&1 | tail -2
cat /tmp/neuswc.env
e2fsck -fn userdata2.img | tail -2
img2simg userdata2.img userdata3-sparse.img
sha256sum userdata3-sparse.img | cut -c1-16
'
