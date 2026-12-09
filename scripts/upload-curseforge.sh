#!/usr/bin/env bash
set -euo pipefail

zip_path=${1:?Provide the release ZIP}
tag=${2:?Provide the release tag}
: "${CURSEFORGE_API_TOKEN:?Set the CURSEFORGE_API_TOKEN repository secret}"
: "${CURSEFORGE_PROJECT_ID:?Set the CurseForge project ID}"
test -f "$zip_path"

interface="$(tr -d '\r' < AzerothClassifieds/AzerothClassifieds.toc | sed -n 's/^## Interface: *//p')"
if [[ ! "$interface" =~ ^([0-9]+)([0-9]{2})([0-9]{2})$ ]]; then
    printf 'Expected a single numeric interface version, got %s\n' "$interface" >&2
    exit 1
fi
game_version="$((10#${BASH_REMATCH[1]})).$((10#${BASH_REMATCH[2]})).$((10#${BASH_REMATCH[3]}))"

api=https://wow.curseforge.com/api
auth_header="X-Api-Token: $CURSEFORGE_API_TOKEN"
# 88568 is the CurseForge game version type for WoW Forever.
game_version_ids="$(
    curl -fsS --connect-timeout 15 --max-time 60 --retry 2 \
        --header "$auth_header" "$api/game/wow/versions" |
        jq -ce --arg version "$game_version" \
            '[.[] | select(.gameVersionTypeID == 88568 and .name == $version) | .id] | select(length == 1)'
)" || { printf 'Could not resolve WoW Forever %s on CurseForge.\n' "$game_version" >&2; exit 1; }

version=${tag#v}
changelog="$(awk -v version="${version%%-*}" '
    $0 == "## " version { found = 1; next }
    found && /^## / { exit }
    found { print }
' AzerothClassifieds/CHANGELOG.md)"
case "$tag" in
    *-alpha*) release_type=alpha ;;
    *-*) release_type=beta ;;
    *) release_type=release ;;
esac
metadata="$(jq -cn --arg name "Azeroth Classifieds $version" \
    --arg changelog "$changelog" --arg type "$release_type" --argjson versions "$game_version_ids" \
    '{displayName: $name, changelog: $changelog, changelogType: "markdown",
      releaseType: $type, gameVersions: $versions}')"

# Uploads create files. Leave retries to the operator so an ambiguous response can be checked first.
response="$(curl -fsS --connect-timeout 15 --max-time 90 --header "$auth_header" \
    --form-string "metadata=$metadata" --form "file=@$zip_path;type=application/zip" \
    "$api/projects/$CURSEFORGE_PROJECT_ID/upload-file")"
file_id="$(jq -er '.id | numbers' <<< "$response")"
printf 'CurseForge accepted %s for WoW Forever %s (file ID %s).\n' "$tag" "$game_version" "$file_id"
