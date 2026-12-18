#!/usr/bin/env nix-shell
#!nix-shell -i bash -p curl jq
# shellcheck shell=bash

set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$script_dir" rev-parse --show-toplevel)
file="$script_dir/package.nix"
system=x86_64-linux

# The public download link always points to the latest build and redirects
# to a versioned URL like .../Builds/EGLv2/<version>%2B<build>/Linux/...
location=$(curl -sI https://launcher-public-service-prod06.ol.epicgames.com/launcher/api/installer/download/EpicGamesLauncher-x86_64.deb |
  grep -i '^location:' | tr -d '\r')

if [[ ! $location =~ /Builds/EGLv2/([^/]+)%2B([^/]+)/Linux/ ]]; then
  echo "unexpected redirect: $location" >&2
  exit 1
fi
version=${BASH_REMATCH[1]}
build=${BASH_REMATCH[2]}

current=$(nix eval --raw "path:$repo#legacyPackages.$system.epic-games-launcher.version")
if [[ $version == "$current" ]]; then
  echo "epic-games-launcher is already up to date ($version)"
  exit 0
fi

url="https://content-download-egs.distro.on.epicgames.com/Builds/EGLv2/${version}%2B${build}/Linux/EpicGamesLauncher-x86_64.deb"
hash=$(nix store prefetch-file --json "$url" | jq -r .hash)

sed -i \
  -e "s/version = \"[^\"]*\";/version = \"$version\";/" \
  -e "s/build = \"[^\"]*\";/build = \"$build\";/" \
  -e "s|hash = \"sha256-[^\"]*\";|hash = \"$hash\";|" \
  "$file"

echo "updated epic-games-launcher to $version ($build)"
