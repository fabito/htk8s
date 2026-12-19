#!/bin/bash
# Radarr, Sonarr, Lidarr and Readarr can hardlink a finished download into the
# library only when both paths are on the same mount. Otherwise they copy it,
# and every download takes twice the space while it seeds.
#
# These apps mount /opt/htpc once, at /data. This script points the paths
# they already use (/downloads, /movies, ...) into /data, so their settings
# don't change. MEDIA_LINKS lists the paths as "/path=dir-under-data".
#
# The linuxserver images run it as root before the app starts:
# https://docs.linuxserver.io/general/container-customization/#custom-scripts
set -u
status=0
for link in ${MEDIA_LINKS:-}; do
  path=${link%%=*}
  target=/data/${link#*=}
  if [ ! -d "$target" ]; then
    mkdir -p "$target" && chown "${PUID:-1000}:${PGID:-1000}" "$target"
  fi
  [ -L "$path" ] || rmdir "$path" 2>/dev/null
  ln -sfn "$target" "$path"
  if [ "$(readlink "$path")" = "$target" ]; then
    echo "[media-links] $path -> $target"
  else
    echo "[media-links] ERROR: could not link $path to $target"
    status=1
  fi
done
exit "$status"
