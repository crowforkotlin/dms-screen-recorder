#!/usr/bin/env bash
# Screen Recorder X — wf-recorder front-end.
#
# Usage:
#   record.sh record-screen <codec> <fps> <quality> <audio 0|1> <format> <resolution> <save dir>
#   record.sh record-area   <codec> <fps> <quality> <audio 0|1> <format> <resolution> <save dir>
#   record.sh stop
#   record.sh status        exit 0 while a recording started by this script is running
set -u

ACTION="${1:-}"
CODEC="${2:-libx264}"
FRAMERATE="${3:-60}"
QUALITY="${4:-medium}"
AUDIO="${5:-0}"
FORMAT="${6:-mp4}"
RESOLUTION="${7:-native}"
SAVE_DIR="${8:-$HOME/Videos}"

STATE_DIR="${XDG_RUNTIME_DIR:-/tmp}"
STATE_FILE="$STATE_DIR/dms-screen-recorder.state"
PENDING_FILE="$STATE_DIR/dms-screen-recorder.pending"
LOG_FILE="$STATE_DIR/dms-screen-recorder.log"

notify() {
    local urgency="$1"
    shift
    if command -v dms >/dev/null 2>&1 && dms notify -u "$urgency" "Screen Recorder" "$*" >/dev/null 2>&1; then
        return 0
    fi
    command -v notify-send >/dev/null 2>&1 && notify-send -u "$urgency" "Screen Recorder" "$*" >/dev/null 2>&1
    return 0
}

die() {
    notify critical "$*"
    printf 'dms-screen-recorder: %s\n' "$*" >&2
    exit 1
}

# State layout: pid|start_epoch|file|container|fps|resolution
read_state() {
    [ -f "$STATE_FILE" ] || return 1
    IFS='|' read -r ST_PID ST_START ST_FILE ST_CONTAINER ST_FPS ST_RES < "$STATE_FILE"
    [ -n "${ST_PID:-}" ]
}

write_state() {
    printf '%s|%s|%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" "$5" "$6" > "$STATE_FILE"
}

recorder_pid() {
    read_state || return 1
    kill -0 "$ST_PID" 2>/dev/null || return 1
    printf '%s' "$ST_PID"
}

file_duration() {
    command -v ffprobe >/dev/null 2>&1 || return 1
    local d
    d=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$1" 2>/dev/null) || return 1
    case "$d" in ''|*[!0-9.]*) return 1 ;; esac
    printf '%s' "$d"
}

# Current output refresh rate in whole Hz, empty when it cannot be determined.
output_refresh_hz() {
    local hz=""
    if command -v niri >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
        hz=$(niri msg --json focused-output 2>/dev/null |
            jq -r '.modes[.current_mode].refresh_rate // empty' 2>/dev/null) || hz=""
        case "$hz" in
            ''|null|*[!0-9]*) hz="" ;;
            *) hz=$((hz / 1000)) ;;
        esac
    fi
    if [ -z "$hz" ] && command -v dms >/dev/null 2>&1; then
        hz=$(dms randr 2>/dev/null |
            awk '/Refresh:/ {v = $2; gsub(/[^0-9]/, "", v); if (v != "") { print v; exit }}') || hz=""
    fi
    case "${hz:-}" in ''|0|*[!0-9]*) hz="" ;; esac
    printf '%s' "$hz"
}

# Wait up to $2 * 0.05s for pid $1 to disappear.
wait_exit() {
    local pid="$1" tries="$2" _
    for _ in $(seq 1 "$tries"); do
        kill -0 "$pid" 2>/dev/null || return 0
        sleep 0.05
    done
    return 1
}

stop_recording() {
    local pid file container fps res start
    pid=$(recorder_pid) || pid=""
    if [ -n "$pid" ]; then
        read_state
        file="$ST_FILE"; container="$ST_CONTAINER"; fps="$ST_FPS"; res="$ST_RES"; start="$ST_START"
        # SIGINT lets wf-recorder finalize the container; wait for it instead of
        # converting (or reporting) a half-written file.
        kill -INT "$pid" 2>/dev/null
        wait_exit "$pid" 300 || kill -TERM "$pid" 2>/dev/null
        wait_exit "$pid" 40
        rm -f "$STATE_FILE"
    fi
    [ -n "${file:-}" ] && [ -f "$file" ] || exit 0

    if [ "${container:-}" = "gif" ]; then
        local out="${file%.*}.gif"
        local filter="fps=${fps:-15}"
        case "${res:-native}" in
            native|'') ;;
            *x*)
                local w="${res%x*}" h="${res#*x}"
                case "$w$h" in
                    ''|*[!0-9]*) ;;
                    *) filter="$filter,scale=$w:$h:flags=lanczos" ;;
                esac
                ;;
        esac
        filter="$filter,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse"
        if command -v ffmpeg >/dev/null 2>&1 && ffmpeg -y -v error -i "$file" -vf "$filter" "$out" 2>/dev/null; then
            rm -f "$file"
        else
            notify critical "GIF conversion failed; kept $(basename "$file")"
        fi
        exit 0
    fi

    # Realtime encoders silently shorten the file when they cannot keep up with
    # the requested framerate. Report it instead of leaving a sped-up video.
    local wall dur
    wall=$(( $(date +%s) - ${start:-$(date +%s)} ))
    if [ "$wall" -ge 3 ] && dur=$(file_duration "$file"); then
        if awk -v d="$dur" -v w="$wall" 'BEGIN { exit !(d / w < 0.9) }'; then
            notify normal "Encoder kept only $(awk -v d="$dur" -v w="$wall" 'BEGIN { printf "%.0f", d / w * 100 }')% of the captured time. Lower framerate/resolution or pick h264_vaapi."
        fi
    fi
    exit 0
}

case "$ACTION" in
    stop) stop_recording ;;
    status)
        recorder_pid >/dev/null && exit 0
        # 2: this script is still up but wf-recorder has not started yet (the
        # user is selecting an area), so a start must not be treated as failed.
        PEND_PID=$(cat "$PENDING_FILE" 2>/dev/null) || PEND_PID=""
        [ -n "$PEND_PID" ] && kill -0 "$PEND_PID" 2>/dev/null && exit 2
        exit 1
        ;;
esac

[ "$ACTION" = "record-screen" ] || [ "$ACTION" = "record-area" ] || exit 1

# Publish this shell's pid so `status` can tell "selecting area" (2) from
# "failed to start" (1). The trap covers every exit path, including die().
printf '%s\n' "$$" > "$PENDING_FILE" 2>/dev/null
trap 'rm -f "$PENDING_FILE"' EXIT

recorder_pid >/dev/null && die "A recording is already running."
command -v wf-recorder >/dev/null 2>&1 || die "wf-recorder is not installed."
mkdir -p "$SAVE_DIR" 2>/dev/null
[ -d "$SAVE_DIR" ] && [ -w "$SAVE_DIR" ] || die "Cannot write to $SAVE_DIR"

FLAGS=()

# ── Framerate: never ask for more than the output can deliver. Capturing above
# the refresh rate only duplicates frames and, when the encoder saturates,
# shortens the file's timeline.
case "$FRAMERATE" in
    ''|*[!0-9]*) die "Invalid framerate '$FRAMERATE'." ;;
esac
REFRESH=$(output_refresh_hz)
if [ -n "$REFRESH" ] && [ "$FRAMERATE" -gt "$REFRESH" ]; then
    notify normal "Capped framerate at ${REFRESH} Hz (output refresh rate)."
    FRAMERATE="$REFRESH"
fi
FLAGS+=(-r "$FRAMERATE")

# ── Codec / container compatibility. WebM only muxes VP8/VP9/AV1, so H.264 and
# H.265 would fail and leave a 0-byte file behind.
CONTAINER="${FORMAT:-mp4}"
if [ "$CONTAINER" = "webm" ]; then
    case "$CODEC" in
        *vp8*|*vp9*|*av1*) ;;
        *)
            CODEC="libvpx-vp9"
            notify normal "WebM cannot store $CODEC — recording with VP9."
            ;;
    esac
fi
FLAGS+=(-c "$CODEC")

case "$CODEC" in
    *vaapi*)
        case "$QUALITY" in low) FLAGS+=(-p qp=35);; high) FLAGS+=(-p qp=15);; *) FLAGS+=(-p qp=25);; esac
        # B-frames add reorder latency and showed up as duplicated frames in
        # realtime capture; keep the stream in display order.
        FLAGS+=(-b 0)
        ;;
    libvpx*)
        case "$QUALITY" in low) FLAGS+=(-p crf=36);; high) FLAGS+=(-p crf=26);; *) FLAGS+=(-p crf=32);; esac
        FLAGS+=(-p deadline=realtime -p cpu-used=5)
        ;;
    *)
        case "$QUALITY" in low) FLAGS+=(-p crf=28);; high) FLAGS+=(-p crf=18);; *) FLAGS+=(-p crf=23);; esac
        ;;
esac

if [ "$AUDIO" = "1" ]; then
    FLAGS+=(--audio-backend=pipewire -a)
    # WebM needs Opus; the default AAC track makes the muxer reject the header.
    [ "$CONTAINER" = "webm" ] && FLAGS+=(-C libopus)
fi

# ── Resolution. A VAAPI encoder reads GPU surfaces, so a software "scale"
# filter inside the graph aborts wf-recorder; scale_vaapi keeps it on the GPU.
# min() makes the preset a ceiling instead of upscaling past the source.
if [ -n "$RESOLUTION" ] && [ "$RESOLUTION" != "native" ] && [ "$CONTAINER" != "gif" ]; then
    W="${RESOLUTION%x*}"
    H="${RESOLUTION#*x}"
    case "$W$H" in
        ''|*[!0-9]*)
            notify critical "Ignoring invalid resolution '$RESOLUTION'."
            ;;
        *)
            if [ "${CODEC#*vaapi}" != "$CODEC" ]; then
                FLAGS+=(-F "scale_vaapi=w='min($W,iw)':h='min($H,ih)':format=nv12:out_range=full:force_original_aspect_ratio=decrease:force_divisible_by=2")
            else
                FLAGS+=(-F "scale=w='min($W,iw)':h='min($H,ih)':force_original_aspect_ratio=decrease:force_divisible_by=2")
            fi
            ;;
    esac
fi

if [ "$ACTION" = "record-area" ]; then
    if command -v slurp >/dev/null 2>&1; then
        GEOM=$(slurp 2>/dev/null) || GEOM=""
    elif command -v dms >/dev/null 2>&1 && dms screenshot --help 2>/dev/null | grep -q -- '--geometry'; then
        GEOM=$(dms screenshot -g --no-confirm 2>/dev/null) || GEOM=""
    else
        die "Area recording needs 'slurp' — install it (e.g. pacman -S slurp)."
    fi
    [ -n "$GEOM" ] || exit 0
    FLAGS+=(-g "$GEOM")
fi

if [ "$CONTAINER" = "gif" ]; then
    FILE="$SAVE_DIR/recording_$(date +%Y%m%d_%H%M%S).mp4"
else
    FILE="$SAVE_DIR/recording_$(date +%Y%m%d_%H%M%S).${CONTAINER}"
fi

: > "$LOG_FILE"
wf-recorder -y "${FLAGS[@]}" -f "$FILE" 2>"$LOG_FILE" &
REC_PID=$!
write_state "$REC_PID" "$(date +%s)" "$FILE" "$CONTAINER" "$FRAMERATE" "$RESOLUTION"

# wf-recorder validates the codec/container/filter combination only after it has
# opened the wayland connection; catch that before reporting a started recording.
sleep 0.4
if ! kill -0 "$REC_PID" 2>/dev/null; then
    rm -f "$STATE_FILE"
    die "$(grep -viE 'selected region|Setting codec option' "$LOG_FILE" 2>/dev/null | tail -n 2 | tr '\n' ' ' || echo 'wf-recorder failed to start')"
fi

wait "$REC_PID"
STATUS=$?
rm -f "$STATE_FILE"
case "$STATUS" in
    0|130|124) ;;
    *) die "wf-recorder exited with status $STATUS." ;;
esac
exit 0
