#!/usr/bin/env bash
# PES2018 diagnostic build: sharif 0.3.2 + input logging patch.
# Runs inside GitHub Actions (see .github/workflows/build.yml, which is a
# thin wrapper around this script). Mirrors the proven KOX build steps.
set -euxo pipefail

WS="${GITHUB_WORKSPACE:-$PWD}"

# JDK 17 (preinstalled on the runner image)
if [ -n "${JAVA_HOME_17_X64:-}" ]; then export JAVA_HOME="$JAVA_HOME_17_X64"; fi
export PATH="$JAVA_HOME/bin:$PATH"
java -version

# Host tools
sudo apt-get update
sudo apt-get install -y build-essential clang cmake ninja-build git curl unzip

# Android SDK components (SDK itself is preinstalled on the runner)
SDK="${ANDROID_HOME:-/usr/local/lib/android/sdk}"
export ANDROID_HOME="$SDK"
yes | "$SDK/cmdline-tools/latest/bin/sdkmanager" --licenses > /dev/null 2>&1 || true
"$SDK/cmdline-tools/latest/bin/sdkmanager" \
  "platforms;android-35" "build-tools;35.0.0" "ndk;28.2.13676358" "cmake;3.22.1"

# Upstream source at 0.3.2
git clone --depth 1 --branch 0.3.2 \
  https://github.com/sharifhidayatulloh/pes2018-recomp "$WS/upstream"

# Game binary from the public Xclipse "game-files" release (not stored here).
# The expected-XEX hash stays at the upstream default on purpose: the app
# then accepts the game files already installed from the retail dump.
mkdir -p "$WS/upstream/GAME"
curl -fL -o "$WS/upstream/GAME/default.xex" \
  https://github.com/netherfiles/pes2018-recomp-xclipse/releases/download/game-files/default.xex
test -s "$WS/upstream/GAME/default.xex"
sha256sum "$WS/upstream/GAME/default.xex"

# Input diagnostics patch
cd "$WS/upstream"
git apply "$WS/patches/input-diagnostics.patch"
grep -c "input-diag" runtime/kernel/keystroke.cpp runtime/kernel/input.cpp

# Native library
chmod +x ./build.sh
export ANDROID_NDK_HOME="$SDK/ndk/28.2.13676358"
JOBS=2 PROFILE=balanced DIAGNOSTICS=ON GAME="$PWD/GAME" ./build.sh
test -s build-android/libpes17.so
mkdir -p prebuilt/arm64-v8a
cp build-android/libpes17.so prebuilt/arm64-v8a/libpes17.so
cp "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so" \
   prebuilt/arm64-v8a/libc++_shared.so

# APK (debug-signed by the gradle fallback, installable)
cd "$WS/upstream/android"
export PES17_VERSION_NAME=0.3.2-diag1
export PES17_VERSION_CODE=30
export PES17_BUILD_SHA=input-diagnostics
export PES17_BUILD_STAMP="${GITHUB_RUN_NUMBER:-local}"
export PES17_NDK_VERSION=28.2.13676358
export PES17_NATIVE_OPTIMISATION=-O2
chmod +x ./gradlew
./gradlew --no-daemon --stacktrace \
  -PprebuiltNative="$WS/upstream/prebuilt" \
  :app:assembleRelease
ls -la app/build/outputs/apk/release/
