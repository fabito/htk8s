#!/bin/bash
#
# This script automates the upgrade of the installed apps in overlays/x86 and overlays/x86-intel-gpu
#

set -euo pipefail

KUSTOMIZATION_FILES=("overlays/x86/kustomization.yaml" "overlays/x86-intel-gpu/kustomization.yaml")
# Images kept at their pinned tag and never upgraded automatically.
SKIPPED_IMAGES=("emby/embyserver")
UPDATED_APPS_COUNT=0
COMMIT_MESSAGE_BODY=""

DOCKER_HUB_API="https://hub.docker.com/v2/repositories"
MAX_TAG_PAGES=10

# Docker Hub repository for an image name: lscr.io/linuxserver/jellyfin -> linuxserver/jellyfin.
# Fails for other registries (ghcr.io, quay.io, ...), which are not supported.
docker_hub_repo() {
    local image_name=${1#lscr.io/}
    image_name=${image_name#docker.io/}
    [[ "$image_name" =~ ^[^/.]+/[^/]+$ ]] || return 1
    echo "$image_name"
}

# The floating tag that tracks the same release channel as the pinned tag:
#   4.1.4-r0-ls369            -> latest
#   nightly-0.4.16.2788-ls395 -> nightly
#   4.11.0.21-amd64           -> latest-amd64
channel_tag() {
    local tag=$1 channel=latest suffix=""
    [[ "$tag" =~ ^([a-z]+)-[v0-9] ]] && channel=${BASH_REMATCH[1]}
    [[ "$tag" =~ -(amd64|arm64v8|arm32v7)$ ]] && suffix="-${BASH_REMATCH[1]}"
    echo "${channel}${suffix}"
}

# A regex matching tags shaped like the pinned one, with every version number generalised:
#   4.1.4-r0-ls369 -> ^[0-9]+(\.[0-9]+)*-r[0-9]+(\.[0-9]+)*-ls[0-9]+(\.[0-9]+)*$
# This keeps 4.1.5-r0-ls376 and drops siblings such as 4.1.5 or version-4.1.5-r0.
tag_pattern() {
    printf '^%s$' "$(printf '%s' "$1" | sed -E 's/[0-9]+(\.[0-9]+)*/#/g; s/\./\\./g; s/#/[0-9]+(\\.[0-9]+)*/g')"
}

# The latest stable tag is the tag shaped like the pinned one that points at the same image
# as the channel tag (usually `latest`). Publishers move `latest` only on stable releases, so
# this skips betas and nightlies even when their tag names look like plain version numbers.
get_latest_tag() {
    local image_name=$1 current_tag=$2
    local repo channel pattern digest url response candidates latest_tag=""

    echo "Fetching tags for $image_name..." >&2

    if ! repo=$(docker_hub_repo "$image_name"); then
        echo "Unsupported registry for $image_name. Keeping current tag: $current_tag" >&2
        echo "$current_tag"
        return
    fi

    channel=$(channel_tag "$current_tag")
    pattern=$(tag_pattern "$current_tag")
    digest=$(curl -fsSL "$DOCKER_HUB_API/$repo/tags/$channel" | jq -r '.digest // empty' || true)
    if [[ -z "$digest" ]]; then
        echo "No '$channel' tag found for $image_name. Keeping current tag: $current_tag" >&2
        echo "$current_tag"
        return
    fi

    url="$DOCKER_HUB_API/$repo/tags/?page_size=100&ordering=last_updated"
    for ((page = 1; page <= MAX_TAG_PAGES; page++)); do
        response=$(curl -fsSL "$url" || true)
        candidates=$(jq -r --arg digest "$digest" --arg pattern "$pattern" \
            '.results[]? | select(.digest == $digest and (.name | test($pattern))) | .name' <<<"$response" || true)
        if [[ -n "$candidates" ]]; then
            latest_tag=$(sort -V <<<"$candidates" | tail -n 1)
            break
        fi
        url=$(jq -r '.next // empty' <<<"$response" || true)
        [[ -n "$url" ]] || break
    done

    if [[ -z "$latest_tag" ]]; then
        echo "No tag shaped like $current_tag matches '$channel' for $image_name. Keeping current tag" >&2
        echo "$current_tag"
    elif [[ "$(printf '%s\n%s\n' "$current_tag" "$latest_tag" | sort -V | tail -n 1)" != "$latest_tag" ]]; then
        echo "Stable tag $latest_tag is older than $current_tag for $image_name. Keeping current tag" >&2
        echo "$current_tag"
    else
        echo "$latest_tag"
    fi
}

for KUSTOMIZATION_FILE in "${KUSTOMIZATION_FILES[@]}"; do
    # Make a temporary copy to work on
    TMP_KUSTOMIZATION_FILE=$(mktemp)
    cp "$KUSTOMIZATION_FILE" "$TMP_KUSTOMIZATION_FILE"

    image_count=$(yq e '.images | length' "$TMP_KUSTOMIZATION_FILE")

    for i in $(seq 0 $((image_count - 1))); do
        name=$(yq e ".images[$i].name" "$TMP_KUSTOMIZATION_FILE")
        current_tag=$(yq e ".images[$i].newTag" "$TMP_KUSTOMIZATION_FILE")

        if [[ " ${SKIPPED_IMAGES[*]} " == *" $name "* ]]; then
            echo "Skipping $name (pinned at $current_tag)" >&2
            continue
        fi

        echo "Processing image: $name with current tag: $current_tag" >&2
        latest_tag=$(get_latest_tag "$name" "$current_tag")

        if [[ -n "$latest_tag" && "$latest_tag" != "$current_tag" ]]; then
            echo "Updating $name from $current_tag to $latest_tag" >&2
            yq -i ".images[$i].newTag = \"$latest_tag\"" "$TMP_KUSTOMIZATION_FILE"
            UPDATED_APPS_COUNT=$((UPDATED_APPS_COUNT + 1))
            COMMIT_MESSAGE_BODY="${COMMIT_MESSAGE_BODY}* ${name} from ${current_tag} to ${latest_tag}\n"
        else
            echo "No update found for $name. Current tag is the latest stable." >&2
        fi
    done

    # Replace the original file with the updated one
    mv "$TMP_KUSTOMIZATION_FILE" "$KUSTOMIZATION_FILE"
    echo "$KUSTOMIZATION_FILE updated." >&2
done

if [ "$UPDATED_APPS_COUNT" -gt 0 ]; then
    echo "apps_updated=true" >> "$GITHUB_OUTPUT"
    COMMIT_MESSAGE=$(printf "chore(apps): Automated app upgrades\n\n%b" "${COMMIT_MESSAGE_BODY}")
    echo "commit_message<<EOF" >> "$GITHUB_OUTPUT"
    echo -e "$COMMIT_MESSAGE" >> "$GITHUB_OUTPUT"
    echo "EOF" >> "$GITHUB_OUTPUT"
else
    echo "apps_updated=false" >> "$GITHUB_OUTPUT"
fi
