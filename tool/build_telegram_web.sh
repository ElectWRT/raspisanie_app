#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

drift_version="2.31.0"
sqlite3_version="2.9.4"
worker_sha256="f0a9b87085f732fd7b6ee7eb34d3858c556f05d221eb1febfc443649cd365752"
sqlite3_sha256="922a76b182b6af69b030c8e2fdd3283ecc8e827248b20e4b1f3f3db170b52117"

locked_version() {
  awk -v package="$1" '
    { sub(/\r$/, "") }
    $0 == "  " package ":" { in_package = 1; next }
    in_package && /^  [^ ]/ { exit }
    in_package && $1 == "version:" {
      gsub(/"/, "", $2)
      print $2
      exit
    }
  ' pubspec.lock
}

if [[ "$(locked_version drift)" != "$drift_version" ]]; then
  echo "Expected drift $drift_version in pubspec.lock." >&2
  exit 1
fi
if [[ "$(locked_version sqlite3)" != "$sqlite3_version" ]]; then
  echo "Expected sqlite3 $sqlite3_version in pubspec.lock." >&2
  exit 1
fi

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{ print $1 }'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{ print $1 }'
  else
    echo "Install sha256sum or shasum to verify downloaded web assets." >&2
    return 1
  fi
}

mkdir -p web
temp_dir="$(mktemp -d)"
cleanup() {
  rm -f -- "$temp_dir/drift_worker.js" "$temp_dir/sqlite3.wasm"
  rmdir "$temp_dir"
}
trap cleanup EXIT

fetch_verified() {
  local filename="$1"
  local url="$2"
  local expected_sha256="$3"
  local destination="web/$filename"

  if [[ -f "$destination" ]] && [[ "$(sha256_of "$destination")" == "$expected_sha256" ]]; then
    echo "Using verified $destination"
    return
  fi

  echo "Downloading $filename"
  curl --fail --location --retry 3 --connect-timeout 15 "$url" --output "$temp_dir/$filename"
  local actual_sha256
  actual_sha256="$(sha256_of "$temp_dir/$filename")"
  if [[ "$actual_sha256" != "$expected_sha256" ]]; then
    echo "SHA-256 mismatch for $filename: $actual_sha256" >&2
    return 1
  fi
  mv "$temp_dir/$filename" "$destination"
}

fetch_verified \
  drift_worker.js \
  "https://github.com/simolus3/drift/releases/download/drift-$drift_version/drift_worker.js" \
  "$worker_sha256"
fetch_verified \
  sqlite3.wasm \
  "https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-$sqlite3_version/sqlite3.wasm" \
  "$sqlite3_sha256"

# Flutter's default web compiler is dart2js; leave --wasm disabled for the
# worker-backed Drift adapter and Telegram Mini App browser compatibility.
flutter build web --no-web-resources-cdn --dart-define="VERIFY_BOT=${VERIFY_BOT:-false}"
