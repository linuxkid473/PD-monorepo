set -e
cd ~/j2
cp --reflink=auto userdata/userdata.img ~/out/userdata2.img
chmod u+w ~/out/userdata2.img
LLVM=/nix/store/30c1zsjxpbzk917a9a4i0126hjb9pfjd-puredarwin-llvm-21.1.8/usr/lib/libLLVM.dylib
DRM=/nix/store/vz3pa40931gf68ynr37cj0wx2cx9j3db-puredarwin-libdrm-amdgpu-2.4.133/lib/libdrm.2.dylib
{
echo "write $LLVM /usr/lib/libLLVM.dylib"
echo "sif /usr/lib/libLLVM.dylib mode 0100755"
echo "write $DRM /lib/libdrm.2.dylib"
echo "sif /lib/libdrm.2.dylib mode 0100755"
for l in libGL.1 libEGL.1 libGLESv2.2 libgallium-26.1.6; do echo "symlink /usr/lib/$l.dylib pd-msm-mesa/$l.dylib"; done
for l in libwayland-client.0 libwayland-server.0 libwayland-cursor.0 libwayland-egl.1; do echo "symlink /lib/$l.dylib ../usr/lib/$l.dylib"; done
} > /tmp/dbg.cmd
nix shell nixpkgs#e2fsprogs -c bash -c "debugfs -w -f /tmp/dbg.cmd ~/out/userdata2.img 2>&1 | tail -20; e2fsck -fn ~/out/userdata2.img | tail -3; img2simg ~/out/userdata2.img ~/out/userdata2-sparse.img 2>&1 || true"
