{
  description = "out-of-tree cosmic de port for puredarwin (gpl-3.0), x86_64 and arm64";

  inputs = {
    # share puredarwin's nixpkgs so the host toolchain closure is not duplicated
    nixpkgs.follows = "puredarwin/nixpkgs";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # override with your checkout: --override-input puredarwin "git+file://$HOME/PureDarwin?submodules=1"
    puredarwin = {
      url = "git+https://github.com/PureDarwin/PureDarwin?submodules=1";
    };
  };

  outputs = { self, nixpkgs, rust-overlay, puredarwin }:
    let
      hostSystems = [ "x86_64-linux" "aarch64-linux" ];
      forHosts = f: nixpkgs.lib.genAttrs hostSystems f;

      # per target arch: puredarwin package set, cross toolchain attr, clang triple, rust triple
      archInfo = {
        x86_64 = {
          pdAttr = "x86_64";
          crossAttr = "darwin-cross-toolchain";
          targetTriple = "x86_64-apple-darwin20.4";
          rustTarget = "x86_64-apple-darwin";
          outDir = "out";
          rustFlags = "";
        };
        arm64 = {
          pdAttr = "arm64";
          crossAttr = "arm64-cross-toolchain";
          targetTriple = "arm64-apple-darwin20.4";
          rustTarget = "aarch64-apple-darwin";
          outDir = "out-arm64";
          # rustc defaults aarch64-apple-darwin to apple-m1, which emits ARMv8.1 LSE atomics;
          # puredarwin's oldest arm64 target (A10) is ARMv8.0, same baseline as the clang wrapper
          rustFlags = "-C target-cpu=apple-a10";
        };
      };

      mkTarget = system: arch:
        let
          info = archInfo.${arch};
          pkgs = import nixpkgs {
            inherit system;
            overlays = [ (import rust-overlay) ];
          };
          pd = puredarwin.legacyPackages.${system}.pd.${info.pdAttr};
          tc = puredarwin.legacyPackages.${system}.toolchain;
          cross = tc.${info.crossAttr};
          inherit (info) targetTriple rustTarget outDir rustFlags;
          envTriple = builtins.replaceStrings [ "-" ] [ "_" ] rustTarget;
          envTripleUpper = pkgs.lib.toUpper envTriple;

          rustToolchain = pkgs.rust-bin.stable.latest.default.override {
            targets = [ rustTarget ];
          };

          sdkRoot = "${tc.apple-sdk}/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk";

          # puredarwin c dependencies for cosmic-comp and libcosmic apps
          pdDeps = [
            pd.libSystem
            pd.libdrm
            pd.libdisplayInfo
            pd.mesaNox
            pd.vulkanLoaderNox
            pd.wayland
            pd.waylandProtocols
            pd.xkbcommonNox
            pd.pixman
            pd.dbusNox
            pd.epollShim
            pd.fontconfig
            (pd.freetype-shared or pd.freetype2)
            pd.expat
            pd.zlib
            pd.libiconv
            pd.libpng
          ];

          libPaths = pkgs.lib.concatMapStringsSep " " (d: "-L${d}/lib -L${d}/usr/lib") pdDeps;
          incPaths = pkgs.lib.concatMapStringsSep " " (d: "-I${d}/include -I${d}/usr/include") pdDeps;
          pkgConfigPath = pkgs.lib.concatStringsSep ":" (
            pkgs.lib.concatMap (d: [
              "${d}/lib/pkgconfig"
              "${d}/usr/lib/pkgconfig"
              "${d}/share/pkgconfig"
              "${d}/usr/share/pkgconfig"
            ]) pdDeps
          );

          # linker wrapper invoked by cargo for the darwin target
          pdLinker = pkgs.writeShellScriptBin "pd-cargo-linker" ''
            set -e
            args=()
            skip_next=0
            for a in "$@"; do
              if [ "$skip_next" = "1" ]; then
                skip_next=0
                continue
              elif [ "$skip_next" = "2" ]; then
                skip_next=0
                case "$a" in
                  AppKit|Cocoa|Carbon|CoreGraphics|CoreText|CoreVideo|QuartzCore|Metal|IOSurface) continue ;;
                  *) args+=("-framework" "$a") ;;
                esac
                continue
              fi
              case "$a" in
                -lgbm)
                  continue
                  ;;
                -mmacosx-version-min=*|-arch)
                  if [ "$a" = "-arch" ]; then skip_next=1; fi
                  continue
                  ;;
                -framework)
                  skip_next=2
                  continue
                  ;;
                *)
                  args+=("$a")
                  ;;
              esac
            done
            exec ${cross}/bin/${targetTriple}-clang \
              -isysroot "${sdkRoot}" \
              -mmacosx-version-min=26.5 \
              -fuse-ld=${tc.native-ld}/bin/ld \
              -F${pd.iokit}/System/Library/Frameworks -F${pd.corefoundation}/System/Library/Frameworks -F${pd.foundation}/System/Library/Frameworks -F${pd.coreservices}/System/Library/Frameworks -L${pd.corefoundation}/lib -L${pd.corefoundation}/usr/lib -L${pd.foundation}/lib -L${pd.foundation}/usr/lib -L${pd.libobjc}/usr/lib \
              -L${pd.libSystem}/usr/lib \
              ${libPaths} \
              -Wl,-dylib_file,/usr/lib/system/libdyld.dylib:${pd.libSystem}/usr/lib/system/libdyld.dylib \
              -Wl,-platform_version,macos,26.5,26.5 \
              -Wl,-rpath,/lib -Wl,-rpath,/usr/lib -Wl,-rpath,/usr/local/lib -Wl,-U,_MTLCopyAllDevices \
              "''${args[@]}" \
              -lSystem
          '';

          pdCc = pkgs.writeShellScriptBin "pd-cc" ''
            exec ${cross}/bin/${targetTriple}-clang \
              -isysroot "${sdkRoot}" \
              -mmacosx-version-min=26.5 \
              -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0 \
              -D_DARWIN_C_SOURCE -D__PUREDARWIN__=1 \
              -fno-stack-protector \
              -F${pd.iokit}/System/Library/Frameworks \
              ${incPaths} \
              "$@"
          '';

          patchMap = [
            "src/cosmic-comp:cosmic-comp.patch"
            "src/cosmic-bg:cosmic-bg.patch"
            "src/cosmic-panel:cosmic-panel.patch"
            "src/cosmic-term:cosmic-term.patch"
            "src/cosmic-launcher:cosmic-launcher.patch"
            "src/cosmic-applets:cosmic-applets.patch"
            "src/cosmic-applibrary:cosmic-applibrary.patch"
            "src/cosmic-workspaces-epoch:cosmic-workspaces-epoch.patch"
            "src/cosmic-notifications:cosmic-notifications.patch"
            "src/cosmic-files:cosmic-files.patch"
            "src/cosmic-edit:cosmic-edit.patch"
            "src/cosmic-settings:cosmic-settings.patch"
            "src/pop-launcher:pop-launcher.patch"
            "vendor/smithay:smithay.patch"
            "vendor/libcosmic:libcosmic.patch"
            "vendor/libcosmic/iced:libcosmic-iced.patch"
            "vendor/winit:winit.patch"
            "vendor/softbuffer:softbuffer.patch"
            "vendor/reis:reis.patch"
            "vendor/smithay-client-toolkit:smithay-client-toolkit.patch"
            "vendor/wayland-rs:wayland-rs.patch"
            # wayland-rs.patch uses once_cell and memoffset in wayland-sys but never declares them
            "vendor/wayland-rs:wayland-rs-sys-deps.patch"
            "vendor/xkbcommon-dl:xkbcommon-dl.patch"
          ];

          applyPatchesSnippet = pkgs.lib.concatMapStringsSep "\n" (entry:
            let
              parts = pkgs.lib.splitString ":" entry;
              sub = builtins.elemAt parts 0;
              patch = builtins.elemAt parts 1;
            in ''
              if ! ${pkgs.git}/bin/git -C "$ROOT/${sub}" apply --reverse --check "$ROOT/patches/${patch}" 2>/dev/null; then
                echo "patching ${sub}"
                ${pkgs.git}/bin/git -C "$ROOT/${sub}" apply "$ROOT/patches/${patch}"
              fi
            ''
          ) patchMap;

          buildTools = [
            rustToolchain
            pdLinker
            pdCc
            pkgs.pkg-config
            pkgs.git
            pkgs.ldid
            # host compiler/linker for cargo build scripts and proc macros
            pkgs.stdenv.cc
            cross
            tc.native-ld
            pd.waylandScanner
          ];

          buildEnv = ''
            export CARGO_TARGET_${envTripleUpper}_LINKER="${pdLinker}/bin/pd-cargo-linker"
            export CARGO_TARGET_${envTripleUpper}_RUSTFLAGS="${rustFlags}"
            export CC_${envTriple}="${pdCc}/bin/pd-cc"
            export AR_${envTriple}="${cross}/bin/${targetTriple}-ar"
            export PKG_CONFIG_ALLOW_CROSS="1"
            export PKG_CONFIG_PATH="${pkgConfigPath}"
            export PKG_CONFIG_LIBDIR="${pkgConfigPath}"
            export PD_SDK_ROOT="${sdkRoot}"
          '';

          buildApp = pkgs.writeShellApplication {
            name = "pd-cosmic-build-${arch}";
            runtimeInputs = buildTools;
            text = ''
              set -euo pipefail
              ROOT="''${PD_COSMIC_ROOT:-$PWD}"
              OUT="''${PD_COSMIC_OUT:-$ROOT/${outDir}}"
              export CARGO_TARGET_DIR="''${CARGO_TARGET_DIR:-$ROOT/target-${arch}}"
              ${buildEnv}

              # libPDGOP.a: puredarwin's IOGOPFramebuffer / virtio-gpu scanout client, linked into cosmic-comp
              # for machines without a /dev/dri node
              GOPDIR="$CARGO_TARGET_DIR/pdgop"
              mkdir -p "$GOPDIR"
              pd-cc -O2 -fno-builtin -I${puredarwin}/src/Libraries/PDGOP/include \
                -I${pd.corefoundation}/include -F${pd.corefoundation}/System/Library/Frameworks \
                -c ${puredarwin}/src/Libraries/PDGOP/PDGOP.c -o "$GOPDIR/PDGOP.o"
              ${cross}/bin/${targetTriple}-ar rcs "$GOPDIR/libPDGOP.a" "$GOPDIR/PDGOP.o"
              export CARGO_TARGET_${envTripleUpper}_RUSTFLAGS="${rustFlags} -L native=$GOPDIR"

              # apply puredarwin patches to submodules
              ${applyPatchesSnippet}

              mkdir -p "$OUT"; rm -f "$OUT/build-failures.txt"

              mkdir -p "$OUT/bin" "$OUT/lib" "$OUT/share/applications" "$OUT/share/cosmic" \
                "$OUT/share/icons/Cosmic/scalable/apps" "$OUT/share/icons/hicolor/scalable/apps" \
                "$OUT/share/backgrounds/cosmic" "$OUT/share/pop-launcher/plugins"

              build_crate() {
                local dir="$1" bin="$2" dst="$3"
                shift 3
                echo "=== building $dst ==="
                # locks pinning gettext-sys 0.27.0 leave vendor/gettext-sys (0.27.1) unused and build the C library
                # from source, which fails; re-resolve so the vendored crate is picked
                (cd "$ROOT/src/$dir" && cargo update -p gettext-sys 2>&1 | grep -E "Updating|error" || true)
                if ! (cd "$ROOT/src/$dir" && cargo build --release --target ${rustTarget} "$@"); then
                  echo "$dst" >> "$OUT/build-failures.txt"
                  echo "!!! $dst FAILED"
                  [ -n "''${PD_COSMIC_KEEP_GOING:-}" ] && return 0
                  exit 1
                fi
                cp "$CARGO_TARGET_DIR/${rustTarget}/release/$bin" "$OUT/bin/$dst"
                ldid -S "$OUT/bin/$dst"
                find "$ROOT/src/$dir" -name "*.desktop" -not -path "*/target/*" -exec cp {} "$OUT/share/applications/" \; 2>/dev/null || true
                find "$ROOT/src/$dir" -name "com.system76.*.svg" -not -path "*/target/*" \
                  -exec cp {} "$OUT/share/icons/hicolor/scalable/apps/" \; \
                  -exec cp {} "$OUT/share/icons/Cosmic/scalable/apps/" \; 2>/dev/null || true
              }

              # libcosmic wayland (iced_winit) needs cosmic_protocols::panel_applet, which is missing from the
              # cosmic-protocols rev some crates lock (815b2c5d); repin those to the rev panel/applets/files lock
              pin_protocols() {
                (cd "$ROOT/src/$1" && cargo update -p cosmic-protocols --precise 7410f60f26c711ee4b69e42453cb913fbfeb1922 2>&1 | grep -E "Updating|error" || true)
              }

              # PD_COSMIC_ONLY="cosmic-comp cosmic-term" builds just those (by output name)
              want() { [ -z "''${PD_COSMIC_ONLY:-}" ] || [[ " $PD_COSMIC_ONLY " == *" $1 "* ]]; }

              # no systemd feature: libsystemd and logind are linux-only
              want cosmic-comp && build_crate cosmic-comp cosmic-comp cosmic-comp --no-default-features
              want cosmic-bg && build_crate cosmic-bg cosmic-bg cosmic-bg --no-default-features
              want cosmic-panel && build_crate cosmic-panel cosmic-panel cosmic-panel
              want cosmic-session && build_crate cosmic-session cosmic-session cosmic-session
              want cosmic-term && pin_protocols cosmic-term
              want cosmic-term && build_crate cosmic-term cosmic-term cosmic-term
              want cosmic-launcher && build_crate cosmic-launcher cosmic-launcher cosmic-launcher
              want cosmic-applets && build_crate cosmic-applets cosmic-applets cosmic-applets -p cosmic-applets
              want cosmic-app-library && build_crate cosmic-applibrary cosmic-app-library cosmic-app-library
              want cosmic-workspaces && pin_protocols cosmic-workspaces-epoch
              want cosmic-workspaces && build_crate cosmic-workspaces-epoch cosmic-workspaces cosmic-workspaces
              want cosmic-notifications && pin_protocols cosmic-notifications
              want cosmic-notifications && build_crate cosmic-notifications cosmic-notifications cosmic-notifications
              want pop-launcher && build_crate pop-launcher pop-launcher-bin pop-launcher -p pop-launcher-bin
              want cosmic-files && build_crate cosmic-files cosmic-files cosmic-files --no-default-features --features "bzip2,dbus-config,desktop,lzma-rust2,wayland,wgpu"
              want cosmic-edit && build_crate cosmic-edit cosmic-edit cosmic-edit --no-default-features --features "dbus-config,wayland,wgpu"
              want cosmic-settings && build_crate cosmic-settings cosmic-settings cosmic-settings -p cosmic-settings --no-default-features --features "systemd,wayland,wgpu,single-instance,dbus-config,cosmic-comp-config,page-about,page-date,page-default-apps,page-window-management,page-workspaces"

              for name in cosmic-app-list cosmic-applet-minimize cosmic-applet-notifications cosmic-applet-power cosmic-applet-status-area cosmic-applet-time cosmic-applet-workspaces cosmic-panel-button; do
                ln -sf cosmic-applets "$OUT/bin/$name"
              done

              # stage pop-launcher plugins
              for p in calc desktop_entries files find pop_shell pulse recent scripts terminal web cosmic_toplevel; do
                if [ -d "$ROOT/src/pop-launcher/plugins/src/$p" ]; then
                  mkdir -p "$OUT/share/pop-launcher/plugins/$p"
                  cp "$ROOT/src/pop-launcher/plugins/src/$p/plugin.ron" "$OUT/share/pop-launcher/plugins/$p/" 2>/dev/null || true
                  ln -sf ../../../../bin/pop-launcher "$OUT/share/pop-launcher/plugins/$p/$p"
                fi
              done

              # stage icons, wallpaper, default configs, and session script
              cp -r "$ROOT/vendor/libcosmic/cosmic-icons/freedesktop/"* "$OUT/share/icons/Cosmic/" 2>/dev/null || true
              cp -rn "$ROOT/vendor/libcosmic/cosmic-icons/extra/"* "$OUT/share/icons/Cosmic/" 2>/dev/null || true
              cp "$ROOT/config/hicolor-index.theme" "$OUT/share/icons/hicolor/index.theme"
              cp -r "$ROOT/config/cosmic/"* "$OUT/share/cosmic/"
              cp "$ROOT/scripts/start-cosmic-pd" "$OUT/bin/start-cosmic-pd"
              chmod +x "$OUT/bin/start-cosmic-pd"
              wp=$(find "$ROOT/src/cosmic-wallpapers" -name "orion_nebula*" | head -n 1 || true)
              [ -n "$wp" ] && cp "$wp" "$OUT/share/backgrounds/cosmic/default-wallpaper.jpg"

              # build libxkbcommon.0.dylib from puredarwin static archive for xkbcommon-dl
              pd-cargo-linker -dynamiclib -Wl,-force_load,"${pd.xkbcommonNox}/lib/libxkbcommon.a" \
                -install_name @rpath/libxkbcommon.0.dylib -o "$OUT/lib/libxkbcommon.0.dylib"
              ldid -S "$OUT/lib/libxkbcommon.0.dylib"

              # libraries cosmic-comp links that the base image does not ship
              cp -f "${pd.libdisplayInfo}/lib/libdisplay-info.3.dylib" "$OUT/lib/"
              chmod u+w "$OUT/lib/libdisplay-info.3.dylib"
              ldid -S "$OUT/lib/libdisplay-info.3.dylib"

              # session bus: the base image ships no dbus-daemon
              mkdir -p "$OUT/share/dbus-1"
              for f in dbus-daemon dbus-uuidgen dbus-send; do
                cp -f "${pd.dbusNox}/bin/$f" "$OUT/bin/$f"
                chmod u+w "$OUT/bin/$f"
                ldid -S "$OUT/bin/$f"
              done
              cp -f "${pd.dbusNox}/lib/libdbus-1.3.dylib" "$OUT/lib/"
              chmod u+w "$OUT/lib/libdbus-1.3.dylib"
              ldid -S "$OUT/lib/libdbus-1.3.dylib"
              cp -f "${pd.dbusNox}/share/dbus-1/session.conf" "$OUT/share/dbus-1/session.conf"
              chmod u+w "$OUT/share/dbus-1/session.conf"

              echo "staged puredarwin cosmic bundle in $OUT"
            '';
          };

          devShell = pkgs.mkShell {
            packages = buildTools;
            shellHook = buildEnv;
          };
        in { inherit buildApp devShell; };

      hostArch = system: if system == "aarch64-linux" then "arm64" else "x86_64";
    in {
      devShells = forHosts (system: {
        default = (mkTarget system (hostArch system)).devShell;
        x86_64 = (mkTarget system "x86_64").devShell;
        arm64 = (mkTarget system "arm64").devShell;
      });

      apps = forHosts (system:
        let
          app = arch: {
            type = "app";
            program = "${(mkTarget system arch).buildApp}/bin/pd-cosmic-build-${arch}";
          };
        in {
          default = app (hostArch system);
          build = app (hostArch system);
          x86_64 = app "x86_64";
          arm64 = app "arm64";
        });
    };
}
