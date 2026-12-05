#!/usr/bin/env bash
# Turn the mp3 files in this folder into mp4 videos with a still image.
# Author: Fahad ALGhathbar (فهد الغثبر) — MIT Licence
# Repository: https://github.com/fahad4x4/convert-a-mp3-to-mp4

set -euo pipefail

VERSION="1.1.0"
PROG=${0##*/}

IMAGE="photo.png"
OUTDIR="."
FORCE=0
DRY_RUN=0
QUIET=0
CRF=23
PRESET="medium"
AUDIO_BITRATE="192k"

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    C_OK=$'\033[0;32m'; C_WARN=$'\033[1;33m'; C_ERR=$'\033[0;31m'; C_N=$'\033[0m'
else
    C_OK=""; C_WARN=""; C_ERR=""; C_N=""
fi

note() { if (( QUIET == 0 )); then printf '%s\n' "$*"; fi; return 0; }
ok()   { if (( QUIET == 0 )); then printf '%s%s%s\n' "$C_OK" "$*" "$C_N"; fi; return 0; }
warn() { printf '%s%s%s\n' "$C_WARN" "$*" "$C_N" >&2; }
die()  { printf '%s%s%s\n' "$C_ERR" "$*" "$C_N" >&2; exit 1; }

usage() {
    cat <<EOF
${PROG} ${VERSION} — convert every mp3 in this folder into an mp4 with a still image

Usage: ${PROG} [options]

Options:
  -h, --help           show this help and exit
  -V, --version        show the version and exit
  -i, --image FILE     background image (default: $IMAGE)
  -o, --out DIR        output folder (default: this folder)
  -c, --crf N          H.264 quality, lower is better and bigger (default: $CRF)
      --preset NAME    x264 preset: ultrafast … veryslow (default: $PRESET)
  -b, --audio-bitrate  AAC bitrate (default: $AUDIO_BITRATE)
  -f, --force          overwrite existing mp4 files
  -n, --dry-run        show the ffmpeg command for each file, change nothing
  -q, --quiet          print warnings and errors only

The image keeps its own size, rounded to even numbers as H.264 requires.

Files already converted are skipped unless --force is given. A failed
conversion deletes its half-written output.

Exit codes:
  0  every file was converted (or skipped)
  1  at least one file failed
EOF
}

while (( $# )); do
    case $1 in
        -h|--help)          usage; exit 0 ;;
        -V|--version)       printf '%s %s\n' "$PROG" "$VERSION"; exit 0 ;;
        -i|--image)         [[ -n "${2:-}" ]] || die "--image needs a file"; IMAGE=$2; shift ;;
        --image=*)          IMAGE=${1#*=} ;;
        -o|--out)           [[ -n "${2:-}" ]] || die "--out needs a folder"; OUTDIR=$2; shift ;;
        --out=*)            OUTDIR=${1#*=} ;;
        -c|--crf)           [[ -n "${2:-}" ]] || die "--crf needs a number"; CRF=$2; shift ;;
        --crf=*)            CRF=${1#*=} ;;
        --preset)           [[ -n "${2:-}" ]] || die "--preset needs a value"; PRESET=$2; shift ;;
        --preset=*)         PRESET=${1#*=} ;;
        -b|--audio-bitrate) [[ -n "${2:-}" ]] || die "--audio-bitrate needs a value"; AUDIO_BITRATE=$2; shift ;;
        --audio-bitrate=*)  AUDIO_BITRATE=${1#*=} ;;
        -f|--force)         FORCE=1 ;;
        -n|--dry-run)       DRY_RUN=1 ;;
        -q|--quiet)         QUIET=1 ;;
        *)                  die "Unknown option: $1 (try: $PROG --help)" ;;
    esac
    shift
done

if ! [[ "$CRF" =~ ^[0-9]+$ ]] || (( CRF > 51 )); then
    die "--crf must be a whole number between 0 and 51 (got: $CRF)"
fi
case $PRESET in
    ultrafast|superfast|veryfast|faster|fast|medium|slow|slower|veryslow) ;;
    *) die "--preset must be one of: ultrafast, superfast, veryfast, faster, fast, medium, slow, slower, veryslow" ;;
esac

command -v ffmpeg > /dev/null 2>&1 || die "ffmpeg is not installed"

shopt -s nullglob nocaseglob
files=( *.mp3 )
if (( ${#files[@]} == 0 )); then
    die "No mp3 files found in this folder"
fi

[[ -f "$IMAGE" ]] || die "Background image '$IMAGE' not found (use --image to point at one)"

# H.264 requires even width and height, which odd-sized images break.
video_filter="scale=trunc(iw/2)*2:trunc(ih/2)*2"

if (( DRY_RUN == 0 )); then
    mkdir -p "$OUTDIR"
fi

size_of() { stat -c %s -- "$1" 2>/dev/null || echo 0; }
human()   {
    awk -v b="${1:-0}" 'BEGIN {
        if (b < 1024) printf "%d B", b
        else if (b < 1048576) printf "%.0f KB", b / 1024
        else printf "%.1f MB", b / 1048576
    }'
}

converted=0
skipped=0
failed=0
bytes_before=0
bytes_after=0

for file in "${files[@]}"; do
    out="$OUTDIR/${file%.*}.mp4"
    if [[ -e "$out" ]] && (( FORCE == 0 )); then
        note "Skipping $file (already converted, use --force to redo)"
        skipped=$(( skipped + 1 ))
        continue
    fi

    note "Converting: $file -> $out"
    if (( DRY_RUN )); then
        note "  would run: ffmpeg -loop 1 -i \"$IMAGE\" -i \"$file\" -vf \"$video_filter\" -c:v libx264 -crf $CRF -preset $PRESET -tune stillimage -c:a aac -b:a $AUDIO_BITRATE -shortest -pix_fmt yuv420p -movflags +faststart \"$out\""
        continue
    fi

    started=$SECONDS
    if ffmpeg -nostdin -loglevel error -y -loop 1 -i "$IMAGE" -i "$file" \
            -vf "$video_filter" -c:v libx264 -crf "$CRF" -preset "$PRESET" \
            -tune stillimage -c:a aac -b:a "$AUDIO_BITRATE" -shortest \
            -pix_fmt yuv420p -movflags +faststart "$out"; then
        converted=$(( converted + 1 ))
        bytes_before=$(( bytes_before + $(size_of "$file") ))
        bytes_after=$(( bytes_after + $(size_of "$out") ))
        ok "OK: $file -> $(basename "$out") ($(human "$(size_of "$out")"), $(( SECONDS - started ))s)"
    else
        warn "Failed: $file"
        rm -f -- "$out"
        failed=$(( failed + 1 ))
    fi
done

note ""
if (( DRY_RUN )); then
    ok "Dry run finished: nothing was written."
    exit 0
fi

if (( converted > 0 )); then
    note "Input audio: $(human "$bytes_before") -> output video: $(human "$bytes_after")"
fi
note "Converted: $converted · Skipped: $skipped · Failed: $failed"

if (( failed > 0 )); then
    exit 1
fi
ok "Done in ${SECONDS}s."
