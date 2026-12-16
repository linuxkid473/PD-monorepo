cat > /tmp/fixsession.py <<'PY'
s=open('/tmp/argon-session').read()
old='''if [ $# -eq 0 ]; then
    set -- /Applications/Utilities/Terminal.app/Contents/MacOS/Terminal
fi'''
new='''if [ $# -eq 0 ]; then
    if [ -e /etc/pd-about-autostart ]; then
        # the menu bar shows About PureDarwin itself, there is no Terminal window
        set -- sleep 2147483647
    else
        set -- /Applications/Utilities/Terminal.app/Contents/MacOS/Terminal
    fi
fi'''
assert old in s
open('/tmp/argon-session.new','w').write(s.replace(old,new))
PY
nix shell nixpkgs#e2fsprogs nixpkgs#android-tools -c bash /tmp/inner5.sh
