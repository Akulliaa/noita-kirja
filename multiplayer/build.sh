#!/bin/bash
# Builds the Windows setup for "Noita Multiplayer" and puts it on the site.
#
#   multiplayer/build.sh [folder of noita_entangled_worlds] [build name]
#
# Takes target/quant.ew.zip and target/noita_proxy-win.zip from that folder.
# The build name is what players see and compare; without one it's today's date.
# Needs NSIS 3 (sudo apt install nsis) and unzip.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
source=$(cd "${1:-$here/../../noita_entangled_worlds}" && pwd)
build=${2:-$(date +%F)}
out=$here/../public/downloads/noita-multiplayer-setup.exe
info=$here/../public/downloads/noita-multiplayer.json

work=$(mktemp -d)
trap 'rm -rf "${work:?}"' EXIT
unzip -q "$source/target/quant.ew.zip" -d "$work/mod"
unzip -q "$source/target/noita_proxy-win.zip" -d "$work/launcher"
version=$(sed -n 's/^return "\(.*\)"$/\1/p' "$work/mod/files/version.lua")
[ -n "$version" ] || { echo "no version in files/version.lua" >&2; exit 1; }

mkdir -p "$(dirname "$out")"
"${MAKENSIS:-makensis}" -V2 -WX -INPUTCHARSET UTF8 \
  "-DVERSION=$version" "-DNUMBERS=$(grep -oE '^[0-9]+\.[0-9]+\.[0-9]+' <<< "$version")" \
  "-DBUILD=$build" "-DOUT=$out" \
  "-DMOD=$work/mod" "-DLAUNCHER=$work/launcher" "-DLICENSES=$source" \
  "-DICON=$source/noita_proxy/assets/icon.ico" \
  "-DSIZE_KB=$(du -sk "$work" | cut -f1)" \
  "$here/setup.nsi"

if grep -qsF "\"$version\"" "$info"; then
  echo "The version is still $version, launchers only offer higher ones: raise AI_BUILD in" \
    "noita_proxy/src/bookkeeping/releases.rs, then build launcher and mod again." >&2
fi
# launchers look for updates in the first file, the page shows the second one next to the download button
printf '{ "version": "%s", "build": "%s", "bytes": %s }\n' "$version" "$build" "$(stat -c %s "$out")" \
  | tee "$info" "$here/../src/lib/multiplayer.json"
echo "$out"
