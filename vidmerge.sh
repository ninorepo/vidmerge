#!/usr/bin/env bash

set -euo pipefail

# merge-mp4.sh
#
# Features:
# - Merge multiple MP4 files
# - Output option: -o output.mp4
# - -widest  : scale videos into widest video size
# - -highest : scale videos into highest video size
# - -blurfill: fill empty area with blurred background
# - default background is black
#
# Requirements:
# - ffmpeg
# - ffprobe
#
# Example:
# ./merge-mp4.sh -o out.mp4 a.mp4 b.mp4 c.mp4
#
# ./merge-mp4.sh -widest -blurfill -o out.mp4 a.mp4 b.mp4
#
# ./merge-mp4.sh -highest -o out.mp4 *.mp4

OUTPUT="output.mp4"
MODE="widest"
BLURFILL=0

INPUTS=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        -o)
            OUTPUT="$2"
            shift 2
            ;;
        -widest)
            MODE="widest"
            shift
            ;;
        -highest)
            MODE="highest"
            shift
            ;;
        -blurfill)
            BLURFILL=1
            shift
            ;;
        *)
            INPUTS+=("$1")
            shift
            ;;
    esac
done

if [[ ${#INPUTS[@]} -lt 1 ]]; then
    echo "Usage:"
    echo "  $0 [-widest|-highest] [-blurfill] -o out.mp4 input1.mp4 input2.mp4 ..."
    exit 1
fi

TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

MAX_W=0
MAX_H=0

echo "Analyzing videos..."

for f in "${INPUTS[@]}"; do
   read -r W H < <(
    ffprobe -v error \
        -select_streams v:0 \
        -show_entries stream=width,height \
        -of default=noprint_wrappers=1:nokey=1 \
        "$f" | xargs
)


    if [[ "$MODE" == "widest" ]]; then
        if (( W > MAX_W )); then
            MAX_W="$W"
        fi
    fi

    if [[ "$MODE" == "highest" ]]; then
        if (( H > MAX_H )); then
            MAX_H="$H"
        fi
    fi

    # keep both for final canvas
    if (( W > MAX_W )); then
        MAX_W="$W"
    fi

    if (( H > MAX_H )); then
        MAX_H="$H"
    fi
done

TARGET_W="$MAX_W"
TARGET_H="$MAX_H"

# make even
TARGET_W=$(( TARGET_W / 2 * 2 ))
TARGET_H=$(( TARGET_H / 2 * 2 ))

echo "Target size: ${TARGET_W}x${TARGET_H}"

LISTFILE="$TMPDIR/list.txt"

INDEX=0

for f in "${INPUTS[@]}"; do
    OUTFILE="$TMPDIR/${INDEX}.mp4"

    if [[ "$BLURFILL" -eq 1 ]]; then

        ffmpeg -y -i "$f" \
            -filter_complex "\
[0:v]scale=${TARGET_W}:${TARGET_H}:force_original_aspect_ratio=increase,boxblur=20:1,crop=${TARGET_W}:${TARGET_H}[bg]; \
[0:v]scale=${TARGET_W}:${TARGET_H}:force_original_aspect_ratio=decrease[fg]; \
[bg][fg]overlay=(W-w)/2:(H-h)/2" \
            -fps_mode cfr \
	    -r 30 \
	    -c:v libx264 \
            -pix_fmt yuv420p \
	    -preset ultrafast \
            -crf 28 \
            -c:a aac \
	    -b:a 192k \
	    -ar 48000 \
	    -ac 2 \
            -movflags +faststart \
            "$OUTFILE"

    else

        ffmpeg -y -i "$f" \
            -vf "scale=${TARGET_W}:${TARGET_H}:force_original_aspect_ratio=decrease,pad=${TARGET_W}:${TARGET_H}:(ow-iw)/2:(oh-ih)/2:black" \
            -fps_mode cfr \
	    -r 30 \
	    -c:v libx264 \
	    -pix_fmt yuv420p \
            -preset ultrafast \
            -crf 28 \
            -c:a aac \
	    -b:a 192k \
	    -ar 48000 \
	    -ac 2 \
	    -movflags +faststart \
            "$OUTFILE"

    fi

    echo "file '$OUTFILE'" >> "$LISTFILE"

    INDEX=$((INDEX + 1))
done

echo "Merging..."

ffmpeg -y \
    -f concat \
    -safe 0 \
    -i "$LISTFILE" \
    -c copy \
    "$OUTPUT"

echo
echo "Done:"
echo "  $OUTPUT"

