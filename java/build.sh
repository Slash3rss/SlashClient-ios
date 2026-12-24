#!/bin/bash
# Builds Java 25 for the iPhone into build/java. Runs on a Mac with Xcode; the patches come from AngelAuraMC's project
# (the one our Android launcher has its Java from), at a commit where code can also be called back from native libraries.
set -euo pipefail
patches=8d994fa9cd158189106dd9e5bb27a0a556561204
jdk=jdk-25.0.5.1-ga
root=$PWD
export BUILD_IOS=1 J316SAP=1 TARGET_VERSION=25 TARGET=aarch64-apple-ios TARGET_JDK=aarch64 CI=1

brew install wget autoconf fontconfig ldid
brew install --cask xquartz
# their scripts look for Java where macOS keeps it
sudo ln -sfn "$(dirname "$(dirname "$JAVA_HOME")")" /Library/Java/JavaVirtualMachines/boot-25.jdk

mkdir -p build/jdk && cd build/jdk
git init -q . && git fetch -q --depth 1 https://github.com/AngelAuraMC/angelauramc-openjdk-build "$patches" && git checkout -q FETCH_HEAD
# Java asks StikDebug for its memory with an older call, which only works with a script the player would have to pick;
# this is the call from App/JIT.c
sed -i '' 's/^+    asm("brk #0x69 \\n"$/+    asm("mov x1, x0 \\n mov x0, #0 \\n mov x16, #1 \\n brk #0xf00d \\n"/' patches/jre_25/ios/2_mirror_mapping.diff
grep -q 'brk #0xf00d' patches/jre_25/ios/2_mirror_mapping.diff
chmod +x ios-arm64-clang ios-arm64-clang++ macos-host-cc

./3_getlibs.sh
git clone -q --depth 1 --branch "$jdk" https://github.com/openjdk/jdk25u openjdk-25
./6_buildjdk.sh
./7_removejdkdebuginfo.sh

cd "$root"
rm -rf build/java && mkdir -p build/java
cp -R build/jdk/jreout/{conf,legal,lib,release} build/java/
find build/java \( -name '*.dSYM' -o -name '*.debuginfo' \) -prune -exec rm -rf {} +
# programs a phone cannot start
rm -f build/java/lib/jspawnhelper
javac --release 25 -d build/proba java/Proba.java
jar --create --file build/java/proba.jar -C build/proba .
du -sh build/java
find build/java -name '*.dylib' | xargs ls -l
