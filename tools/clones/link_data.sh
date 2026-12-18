#!/usr/bin/env bash
# Server data links for the enabled clones (clones.json): in the worldserver's client-data volume, every terrain,
# collision and navmesh file of the source map gets a relative symlink under the clone's ID, e.g.
#   maps/9023232.map -> 0363232.map, vmaps/902.vmtree -> 036.vmtree, mmaps/902.mmap -> 036.mmap.
# The server finds these files by name only; none carries a map ID inside (STAGE2 3.1).
#
#   link_data.sh            dry run: lists what would be linked (read-only)
#   link_data.sh --apply    creates the links (writes to the play setup: needs the user's OK)
#   link_data.sh --remove   deletes the clones' links (symlinks only, never a real file)
#
# Only files named after a clone ID are created or removed; nothing else in the data folder is touched. Real files
# under a clone's name are reported and left alone.
#
# Works on a Docker play setup or a plain server install:
#   ATLAS_DATA_DIR=/home/user/server/data link_data.sh      # plain install: the worldserver's DataDir
#   link_data.sh                                           # Docker: uses ATLAS_DATA_VOLUME when it exists
#
# Environment: ATLAS_DATA_DIR (a plain client-data folder; when set, Docker is not used),
# ATLAS_WORLDSERVER_CONF (default ~/server/etc/worldserver.conf; its DataDir is used when Docker is unavailable),
# ATLAS_DATA_VOLUME (default azerothcore-wotlk_ac-client-data), ATLAS_LINK_IMAGE (a local image with /bin/sh,
# default alpine:3.20).
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
volume="${ATLAS_DATA_VOLUME:-azerothcore-wotlk_ac-client-data}"
image="${ATLAS_LINK_IMAGE:-alpine:3.20}"
mode="dry"

case "${1:-}" in
    "") ;;
    --apply) mode="apply" ;;
    --remove) mode="remove" ;;
    *) echo "usage: $0 [--apply | --remove]" >&2; exit 2 ;;
esac

pairs="$(python3 -I -c '
import json, sys
cfg = json.load(open(sys.argv[1]))
print(" ".join("%d:%d" % (c["id"], c["source"]) for c in cfg["clones"] if c.get("enabled")))
' "$here/clones.json")"

if [ -z "$pairs" ]; then
    echo "no enabled clone in clones.json" >&2
    exit 1
fi

data_dir="${ATLAS_DATA_DIR:-}"
test_root="${ATLAS_LINK_TEST_ROOT:-}"
worldserver_conf="${ATLAS_WORLDSERVER_CONF:-$HOME/server/etc/worldserver.conf}"

if [ -n "$test_root" ]; then
    runner="test"
elif [ -n "$data_dir" ]; then
    runner="local"
elif docker volume inspect "$volume" > /dev/null 2>&1; then
    runner="docker"
else
    if [ -f "$worldserver_conf" ]; then
        data_dir="$(sed -n 's/^[[:space:]]*DataDir[[:space:]]*=[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' \
            "$worldserver_conf" | head -n 1)"
    fi
    if [ -n "$data_dir" ]; then
        echo "using DataDir from $worldserver_conf" >&2
        runner="local"
    else
        echo "no client data found: Docker volume $volume is missing and ATLAS_DATA_DIR is not set" >&2
        echo "on a plain server, set ATLAS_DATA_DIR to the worldserver's DataDir, e.g.:" >&2
        echo "  ATLAS_DATA_DIR=\$HOME/server/data $0" >&2
        exit 1
    fi
fi

if [ "$runner" = "local" ]; then
    [ -d "$data_dir" ] || { echo "data directory $data_dir not found" >&2; exit 1; }
    data_dir="$(cd "$data_dir" && pwd)"
    found=""
    for sub in maps vmaps mmaps; do
        if [ -d "$data_dir/$sub" ]; then found=1; fi
    done
    [ -n "$found" ] || { echo "$data_dir has no maps, vmaps or mmaps folder" >&2; exit 1; }
fi

# Runs in the data root (Docker volume or plain folder); ROOT is that root.
# shellcheck disable=SC2016
script='
set -eu
patterns() { # $1 = 3-digit map ID
    echo "maps $1[0-9][0-9][0-9][0-9].map"
    echo "vmaps $1.vmtree"
    echo "vmaps $1_[0-9][0-9]_[0-9][0-9].vmtile"
    echo "mmaps $1.mmap"
    echo "mmaps $1[0-9][0-9][0-9][0-9].mmtile"
}
for pair in $PAIRS; do
    c=$(printf %03d "${pair%%:*}"); s=$(printf %03d "${pair##*:}")
    if [ "$MODE" = remove ]; then
        patterns "$c" | while read -r dir glob; do
            [ -d "$ROOT/$dir" ] || continue
            cd "$ROOT/$dir"
            for f in $glob; do
                [ -e "$f" ] || [ -L "$f" ] || continue
                if [ -L "$f" ]; then rm "$f"; echo "removed $dir/$f"; else echo "LEFT real file $dir/$f"; fi
            done
        done
        continue
    fi
    patterns "$s" | while read -r dir glob; do
        [ -d "$ROOT/$dir" ] || continue
        cd "$ROOT/$dir"
        for f in $glob; do
            [ -e "$f" ] || continue
            new="$c${f#"$s"}"
            if [ -L "$new" ]; then
                if [ "$(readlink "$new")" = "$f" ]; then echo "ok      $dir/$new -> $f"
                else echo "SKIP    $dir/$new links to $(readlink "$new"), not $f"; fi
            elif [ -e "$new" ]; then
                echo "SKIP    $dir/$new is a real file"
            elif [ "$MODE" = apply ]; then
                ln -s "$f" "$new"; echo "linked  $dir/$new -> $f"
            else
                echo "would   $dir/$new -> $f"
            fi
        done
    done
done
'

case "$runner" in
    test) # self-test against a local folder instead of the real data
        echo "test root $test_root, clones $pairs, mode $mode"
        PAIRS="$pairs" MODE="$mode" ROOT="$test_root" sh -c "$script"
        ;;
    local)
        echo "data $data_dir, clones $pairs, mode $mode"
        PAIRS="$pairs" MODE="$mode" ROOT="$data_dir" sh -c "$script"
        ;;
    docker)
        mount="/d:ro"
        [ "$mode" = "dry" ] || mount="/d"
        echo "volume $volume, clones $pairs, mode $mode"
        docker run --rm --network none -e "PAIRS=$pairs" -e "MODE=$mode" -e ROOT=/d -v "$volume:$mount" -w /d "$image" \
            sh -c "$script"
        ;;
esac
