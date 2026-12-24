#!/bin/bash
# Desktop OpenGL for the game versions that do not draw with Vulkan, into build/gl: Mesa's Zink over MoltenVK, with our slashgl.c.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD; work=$root/build/native; out=$root/build/gl; mesa=$work/mesa
mkdir -p "$work" "$out"
brew list bison > /dev/null 2>&1 || brew install -q bison
brew list ninja > /dev/null 2>&1 || brew install -q ninja
[ -d "$work/meson" ] || { python3 -m venv "$work/meson" && "$work/meson/bin/pip" -q install meson==1.9.1 mako==1.3.10 packaging==25.0 pyyaml==6.0.3 setuptools; }
export PATH="$work/meson/bin:$(brew --prefix bison)/bin:$PATH"
# the same commit as in the launcher for Android
[ -d "$mesa" ] || {
  git init -q "$mesa"; git -C "$mesa" fetch -q --depth 1 https://gitlab.freedesktop.org/mesa/mesa.git 4a433b82f7c88ebecda1af6b1da69440b2a6ceb4
  git -C "$mesa" checkout -q FETCH_HEAD; git -C "$mesa" apply --whitespace=nowarn "$root/native/gl/mesa.patch"; }
cp native/gl/slashgl.{c,h,exp} "$mesa/src/gallium/targets/slashgl/"
if [ ! -d "$work/MoltenVK" ]; then
  curl -fsSL --retry 3 -o "$work/moltenvk.tar" https://github.com/KhronosGroup/MoltenVK/releases/download/v1.4.2/MoltenVK-all.tar
  echo "562a15a29bc358446a56a4091c5f7e08f604184187c1d34f712148b61ef17276  $work/moltenvk.tar" | shasum -a 256 -c -
  tar xf "$work/moltenvk.tar" -C "$work"
fi
sdk=$(xcrun -sdk iphoneos --show-sdk-path)
# MoltenVK's own headers switch this on halfway through, after Vulkan's were read without it
cat > "$work/gl.ini" <<X
[binaries]
c = ['$(xcrun -f clang)']
cpp = ['$(xcrun -f clang++)']
objc = ['$(xcrun -f clang)']
ar = '$(xcrun -f ar)'
strip = '$(xcrun -f strip)'
[built-in options]
c_args = ['-DVK_USE_PLATFORM_IOS_MVK', '-target', 'arm64-apple-ios17.0', '-isysroot', '$sdk']
cpp_args = ['-DVK_USE_PLATFORM_IOS_MVK', '-target', 'arm64-apple-ios17.0', '-isysroot', '$sdk']
objc_args = ['-DVK_USE_PLATFORM_IOS_MVK', '-target', 'arm64-apple-ios17.0', '-isysroot', '$sdk']
c_link_args = ['-target', 'arm64-apple-ios17.0', '-isysroot', '$sdk']
cpp_link_args = ['-target', 'arm64-apple-ios17.0', '-isysroot', '$sdk']
objc_link_args = ['-target', 'arm64-apple-ios17.0', '-isysroot', '$sdk']
[host_machine]
system = 'darwin'
subsystem = 'ios'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'
X
log=$work/gl.log
[ -f "$work/gl/build.ninja" ] || meson setup "$work/gl" "$mesa" --cross-file "$work/gl.ini" -Dbuildtype=release -Db_ndebug=true -Dgallium-drivers=zink -Dvulkan-drivers= -Dplatforms=macos \
  -Dmoltenvk-dir="$work/MoltenVK/MoltenVK" -Degl=disabled -Dglx=disabled -Dgbm=disabled -Dgles1=disabled -Dgles2=disabled -Dopengl=true -Dllvm=disabled -Dzstd=disabled -Dzlib=enabled \
  -Dexpat=disabled -Dxmlconfig=disabled -Dlibunwind=disabled -Dbuild-tests=false -Dvideo-codecs= > "$log" 2>&1 || { tail -40 "$log"; exit 1; }
ninja -C "$work/gl" -k 0 src/gallium/targets/slashgl/libslashgl.dylib > "$log" 2>&1 || { grep -E -A4 "error:|FAILED|Undefined|ld: " "$log" | cut -c1-400 | head -150; exit 1; }
cp "$work/gl/src/gallium/targets/slashgl/libslashgl.dylib" "$out/libslashgl.dylib"
xcrun strip -x "$out/libslashgl.dylib"
xcrun install_name_tool -id @rpath/libslashgl.dylib "$out/libslashgl.dylib"
otool -l "$out/libslashgl.dylib" | grep -q '@loader_path' || xcrun install_name_tool -add_rpath @loader_path "$out/libslashgl.dylib"
codesign -f -s - "$out/libslashgl.dylib"
curl -fsSL https://gitlab.freedesktop.org/mesa/mesa/-/raw/4a433b82f7c88ebecda1af6b1da69440b2a6ceb4/docs/license.rst -o "$out/Mesa.txt" || cp "$mesa/docs/license.rst" "$out/Mesa.txt"
ls -la "$out"; otool -L "$out/libslashgl.dylib"
