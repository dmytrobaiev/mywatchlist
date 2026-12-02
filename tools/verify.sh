#!/usr/bin/env bash
# verify.sh — the full merge gate of MyWatchList (exit 0 = green).
# Run from the repository root (or a unit worktree).
set -euo pipefail
cd "$(dirname "$0")/.."

# Gradle 8.13 rejects the Java 25 JBR bundled with Android Studio; pin JDK 21 when it exists.
if [ -d /usr/lib/jvm/java-21-openjdk-amd64 ]; then
  export GRADLE_OPTS="${GRADLE_OPTS:-} -Dorg.gradle.java.home=/usr/lib/jvm/java-21-openjdk-amd64"
fi

# assets/.env is git-ignored but declared as an asset: ensure a placeholder exists.
if [ ! -f assets/.env ]; then
  mkdir -p assets
  touch assets/.env
fi

# S (lib/generated/l10n.dart + intl/) is a build output of lib/l10n/**: regenerate it first.
echo "== l10n build"
tools/l10n/build.sh

echo "== flutter pub get"
flutter pub get >/dev/null

echo "== flutter analyze"
flutter analyze

if [ "${MAB_CHECK_RATCHET:-0}" = 1 ]; then
  echo "== deprecation ratchet"
  tools/check-deprecation-ratchet.sh
fi

echo "== flutter test"
flutter test

echo "== dart analyze & test mwl-api"
(cd mwl-api && dart pub get >/dev/null && dart analyze . && dart test)

if [ "${MAB_BUILD_APK:-0}" = 1 ]; then
  echo "== flutter build apk --debug"
  flutter build apk --debug
  if [ -d android/app/src/test ]; then
    echo "== android unit tests"
    (cd android && ./gradlew testDebugUnitTest)
  fi
fi

echo "VERIFY OK"
