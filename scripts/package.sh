#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
addon=AzerothClassifieds
toc="$addon/$addon.toc"
version="$(sed -n 's/^## Version: *//p' "$toc" | tr -d '\r')"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
if [[ -n "${1:-}" ]]; then
    [[ "$1" == "v$version" || "$1" == "v$version-"* ]]
fi
grep -Fxq "## $version" "$addon/CHANGELOG.md"
cmp LICENSE "$addon/LICENSE"
files=("$toc" "$addon/Media/minimap.tga" "$addon/CHANGELOG.md" "$addon/LICENSE")
while IFS= read -r entry; do
    entry="${entry//\\//}"
    [[ -f "$addon/$entry" ]]
    files+=("$addon/$entry")
done < <(tr -d '\r' < "$toc" | sed '/^#/d; /^[[:space:]]*$/d')
mkdir -p dist
staging="$(mktemp -d dist/.package.XXXXXX)"
trap 'rm -r "$staging"' EXIT
archive="$staging/$addon-$version.zip"
zip -qX "$archive" "${files[@]}"
unzip -tq "$archive" >&2
output="dist/$addon-$version.zip"
mv "$archive" "$output"
printf '%s\n' "$output"
