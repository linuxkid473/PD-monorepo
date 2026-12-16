set -e
cd /home/vihaannathan/out
MB=$(find -L /home/vihaannathan/j2/menubar -path "*MenuBar.app/Contents/MacOS/MenuBar" -type f | head -1)
D=userdata5.img
S=/usr/libexec/argon-session
MBP=/System/Library/CoreServices/MenuBar.app/Contents/MacOS/MenuBar
simg2img userdata4-sparse.img $D
rm -f userdata4-sparse.img
debugfs -R "dump $S /tmp/argon-session" $D >/dev/null 2>&1
python3 /tmp/fixsession.py
: > /tmp/empty
{
echo "rm $MBP"
echo "rm $S"
echo "write $MB $MBP"
echo "sif $MBP mode 0100755"
echo "write /tmp/argon-session.new $S"
echo "sif $S mode 0100755"
echo "write /tmp/empty /etc/pd-about-autostart"
echo "sif /etc/pd-about-autostart mode 0100644"
} > /tmp/d5.cmd
debugfs -w -f /tmp/d5.cmd $D 2>&1 | grep -v "^debugfs:" | tail -8
e2fsck -fn $D | tail -2
img2simg $D userdata5-sparse.img
ls -l userdata5-sparse.img
sha256sum userdata5-sparse.img | cut -c1-16
debugfs -R "cat $S" $D 2>/dev/null | sed -n 118,130p
