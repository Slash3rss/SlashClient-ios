#!/bin/bash
# The game's native libraries for the iPhone, into build/natives. The window (SDL), sound and fonts are built here. The rest exists
# only for Macs, whose chips and system calls are the same, so those are marked as made for iOS and pointed at iOS's folders.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD; work=$root/build/native; out=$root/build/natives
rm -rf "$out"; mkdir -p "$work" "$out/licenses"

source() { # name, repository, commit
  [ -d "$work/$1" ] || { git init -q "$work/$1"; git -C "$work/$1" fetch -q --depth 1 "https://github.com/$2" "$3"; git -C "$work/$1" checkout -q FETCH_HEAD; }
}
make() { # name, target, the library it makes, its name for the game, options...
  local n=$1 target=$2 made=$3 name=$4; shift 4
  cmake -S "$work/$n" -B "$work/$n-ios" -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_POLICY_VERSION_MINIMUM=3.5 "$@" > "$work/$n.log" 2>&1 \
    && cmake --build "$work/$n-ios" --target "$target" -j4 >> "$work/$n.log" 2>&1 || { tail -60 "$work/$n.log"; return 1; }
  cp -L "$work/$n-ios/$made" "$out/$name"
}
fetch() { # address, file, sha256
  [ -f "$work/$2" ] || curl -fsSL --retry 3 -o "$work/$2" "$1"
  echo "$3  $work/$2" | shasum -a 256 -c -
}

# the same commits as in the launcher for Android, where they are known to work with these versions of the game
source sdl libsdl-org/SDL 4efb4a0d95e8187a77f2574d197e6843e483c5bf
source openal kcat/openal-soft dc7d7054a5b4f3bec1dc23a42fd616a0847af948
source freetype freetype/freetype d23519ac7554609760987cd1731b19795758fb82
# The game waits for typing on many screens where nobody types yet, and SDL would cover half of each with the keyboard. Ours decides when.
keyboard=$work/sdl/src/video/uikit/SDL_uikitviewcontroller.m
if ! grep -q slash_wanted "$keyboard"; then
  perl -0pi -e 's/(bool UIKit_StartTextInput\([^)]*\)\n\{\n)/extern bool slash_wanted;\n$1    if (!slash_wanted) { return true; }\n/; s/if \(SDL_TextInputActive\(window\)\) \{(\s+\[textField becomeFirstResponder\])/if (textFieldFocused) {$1/; s/(prefersStatusBarHidden\n\{\n)/$1    return YES; \/\/ the clock would lie on the game\n/' "$keyboard"
  [ "$(grep -c -e 'if (!slash_wanted)' -e 'if (textFieldFocused) {$' -e 'return YES; // the clock' "$keyboard")" = 5 ]
  events=$work/sdl/src/video/uikit/SDL_uikitevents.m
  perl -0pi -e 's/(void UIKit_PumpEvents\(.*?)(    \/\/ Make sure UIScrollView)/extern void slash_wait(void);\n$1    slash_wait();\n\n$2/s' "$events"
  [ "$(grep -c slash_wait "$events")" = 2 ]
  # the player may want a smaller picture than the screen: everything that asks how many dots a point has gets the same answer
  for f in metalview window modes; do
    perl -0pi -e 's/^/extern float slash_scale(void);\n/; s/screen\.nativeScale;/screen.nativeScale * slash_scale();/g' "$work/sdl/src/video/uikit/SDL_uikit$f.m"
  done
  [ "$(cat "$work"/sdl/src/video/uikit/SDL_uikit{metalview,window,modes}.m | grep -c 'nativeScale \* slash_scale();')" = 4 ]
  cat native/input.c >> "$work/sdl/src/events/SDL_mouse.c"
fi
make sdl SDL3-shared libSDL3.dylib libSDL3.dylib -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_TEST_LIBRARY=OFF & sdl=$!
make openal OpenAL libopenal.dylib libopenal.dylib -DALSOFT_UTILS=OFF -DALSOFT_EXAMPLES=OFF -DALSOFT_TESTS=OFF -DALSOFT_REQUIRE_COREAUDIO=ON & openal=$!
make freetype freetype libfreetype.dylib libfreetype.dylib -DBUILD_SHARED_LIBS=ON -DFT_DISABLE_ZLIB=ON -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_PNG=ON -DFT_DISABLE_HARFBUZZ=ON -DFT_DISABLE_BROTLI=ON & freetype=$!
wait $sdl; wait $openal; wait $freetype

maven=https://repo1.maven.org/maven2
while read -r module hash; do
  fetch "$maven/org/lwjgl/$module/3.4.3/$module-3.4.3-natives-macos-arm64.jar" "$module.jar" "$hash"
  unzip -qoj "$work/$module.jar" 'macos/*.dylib' -d "$out"
done <<'LIST'
lwjgl 0cf1eac3c360395846320ec47a5e0da313fbb5ee92414ce09ba7e7cc11274509
lwjgl-opengl 13aafa148f6f2d81403f1eb0635691443a5f463db7c5655d65c83cbdadd6268d
lwjgl-stb c038b8f586214fe762eb0876890103ffc77869c96c94572f13b1428b384df034
lwjgl-vma 88c822e641d78face58b4e8ec53ddced4463f35eb5420e7d754e8cd9daf2beb3
lwjgl-shaderc e72b613dd7fa43410469ae10833f386feb1a5d203694ac1e4b8c64f482938b8d
lwjgl-spvc b73c636a4063707ea51340d7c96f5e6fee8043c4464c02e4c8dd51ea59b2585b
LIST
# the simulator has its own MoltenVK: its graphics can do less than a phone's. It lies outside the folder that goes into the app.
fetch https://github.com/KhronosGroup/MoltenVK/releases/download/v1.4.2/MoltenVK-all.tar moltenvk.tar 562a15a29bc358446a56a4091c5f7e08f604184187c1d34f712148b61ef17276
tar xf "$work/moltenvk.tar" -C "$work"
frameworks=$work/MoltenVK/MoltenVK/dynamic/MoltenVK.xcframework
cp "$frameworks/ios-arm64/MoltenVK.framework/MoltenVK" "$out/libMoltenVK.dylib"
sim=$root/build/natives-simulator
mkdir -p "$sim"
lipo -thin arm64 "$frameworks/ios-arm64_x86_64-simulator/MoltenVK.framework/MoltenVK" -output "$sim/libMoltenVK-real.dylib"
xcrun -sdk iphonesimulator clang -target arm64-apple-ios17.0-simulator -dynamiclib -O2 -I "$work/MoltenVK/MoltenVK/include" \
  -install_name @rpath/libMoltenVK.dylib -o "$sim/libMoltenVK.dylib" native/simulator.c

# Games before 26.3 come with an older LWJGL, whose Java side needs its own: these two folders are looked into first (App/Game.swift).
# 26.2 has 3.4.1, for which those above are right except the Vulkan memory library, and up to 1.21.11 the launcher gives all 3.3.3.
while read -r folder module version hash; do
  fetch "$maven/org/lwjgl/$module/$version/$module-$version-natives-macos-arm64.jar" "$module-$version.jar" "$hash"
  mkdir -p "$out/$folder"
  unzip -qoj "$work/$module-$version.jar" 'macos/*.dylib' -d "$out/$folder"
done <<'LIST'
333 lwjgl 3.3.3 50ac9ca09e59f051dcacf4dc0b2145e9e916e6ab14633b75694231bfe59314a8
333 lwjgl-opengl 3.3.3 f1b3f1de83f973abae3a4bc32db5b229ae5d55cc80dbbc5f7c841812fe20b5fe
333 lwjgl-stb 3.3.3 b1f65875fd9ddd28097be6076029e2b8fab5ebc1626e21cef761611dfca715c2
341 lwjgl-vma 3.4.1 030494afc0a22d148bd8207273ea9f3f9e55e8302cb65a6032b520574f8ed056
LIST
# their window (GLFW) and its messages, over the same SDL
for name in glfw:glfw lwjgl_tinyfd:tinyfd; do
  xcrun -sdk iphoneos clang++ -target arm64-apple-ios17.0 -std=c++20 -O2 -fvisibility=hidden -dynamiclib -I "$work/sdl/include" -I "$work/MoltenVK/MoltenVK/include" \
    -I "$JAVA_HOME_25_arm64/include" -I "$JAVA_HOME_25_arm64/include/darwin" -o "$out/lib${name%:*}.dylib" "native/glfw/${name#*:}.cpp" "$out/libSDL3.dylib" -Wl,-rpath,@loader_path
done
fetch $maven/net/java/dev/jna/jna/5.17.0/jna-5.17.0.jar jna.jar b3a9408e7c51e08ef0e3bfcc08f443f6ec0f6191ba8cd7c18d53d2b22e5bdbc0
unzip -p "$work/jna.jar" com/sun/jna/darwin-aarch64/libjnidispatch.jnilib > "$out/libjnidispatch.dylib"

for lib in "$out"/*.dylib "$out"/3*/*.dylib; do
  if vtool -show-build "$lib" | grep -q 'platform MACOS'; then xcrun vtool -set-build-version ios 17.0 27.2 -replace -output "$lib" "$lib"; fi
  # the window was linked with SDL while that still had a number in its name
  names=(-id "@rpath/$(basename "$lib")" -change @rpath/libSDL3.0.dylib @rpath/libSDL3.dylib)
  while read -r old; do names+=(-change "$old" "$(sed -E 's#/Versions/[^/]+##' <<< "$old")"); done < <(otool -L "$lib" | sed -nE 's#^[[:space:]]+(/System/.*/Versions/[^ ]+) .*#\1#p')
  xcrun install_name_tool "${names[@]}" "$lib"
  codesign -f -s - "$lib"
done

raw=https://raw.githubusercontent.com
cp "$work/sdl/LICENSE.txt" "$out/licenses/SDL.txt"
cp "$work/openal/COPYING" "$out/licenses/OpenAL Soft.txt"
cp "$work/freetype/docs/FTL.TXT" "$out/licenses/FreeType.txt"
cp "$work/MoltenVK/LICENSE" "$out/licenses/MoltenVK.txt"
unzip -p "$work/jna.jar" META-INF/LICENSE META-INF/AL2.0 > "$out/licenses/JNA.txt"
curl -fsSL "$raw/LWJGL/lwjgl3/3.4.3/LICENSE.md" > "$out/licenses/LWJGL.txt"
curl -fsSL "$raw/libffi/libffi/master/LICENSE" > "$out/licenses/libffi.txt"
curl -fsSL "$raw/KhronosGroup/SPIRV-Cross/main/LICENSE" > "$out/licenses/SPIRV-Cross.txt"
curl -fsSL "$raw/google/shaderc/main/LICENSE" > "$out/licenses/shaderc.txt"
otool -L "$out/libglfw.dylib" | grep -q "@rpath/libSDL3.dylib"
for lib in "$out"/*.dylib "$out"/3*/*.dylib; do vtool -show-build "$lib" | grep -E 'dylib|platform'; otool -L "$lib" | tail -n +3; done
