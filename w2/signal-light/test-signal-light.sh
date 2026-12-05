#!/bin/bash
# Light tower / buzzer test. Run on the machine while LinuxCNC is running.
#
#   ./test-signal-light.sh monitor [seconds]          log state changes and beeps
#                                                     while you walk through the checklist
#                                                     (default 900 s)
#   ./test-signal-light.sh beep [on_s] [count] [off_s]
#                                                     switch the buzzer output directly,
#                                                     e.g. to check the volume
#                                                     (defaults: beep-on / 3 / beep-off
#                                                     from the running config)
#
# Note: each halcmd call takes ~10-20 ms, so very short beeps in "beep" mode
# come out a little longer than requested. The component itself is exact.

set -u

STATE_NAMES=(estop error off attention running finished not-homed idle)
BUZZER_PIN=lcec.0.DOUT8.dout-4
BUZZER_SIG=signal-light-buzzer

usage() {
    sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
}

require_hal() {
    if ! halcmd getp signal-light.state >/dev/null 2>&1; then
        echo "signal-light component not found - is LinuxCNC running?" >&2
        exit 1
    fi
}

monitor() {
    local duration=${1:-900}
    cat <<'EOF'
Checklist                                         Expected
 1  Reset e-stop                                  red slow flash
 2  Machine on                                    orange slow flash (not homed)
 3  Home all axes                                 orange steady (idle)
 4  Run a short program in auto mode              green steady
 5  Pause / M0                                    orange fast flash, 3 beeps
 6  Resume, let it finish                         green slow flash, 2 beeps
 7  Switch to manual mode                         orange steady
 8  T2 M6 in MDI (manual tool change)             orange fast flash, 3 beeps until confirmed
 9  Trigger a GUI error                           red fast flash for error-time s, 3 beeps
10  Press e-stop                                  red steady, 1 long beep

States: 0 estop, 1 error, 2 off, 3 attention, 4 running, 5 finished, 6 not-homed, 7 idle
EOF
    echo "Logging for ${duration} s, Ctrl+C to stop."
    local prev="" end=$((SECONDS + duration)) s
    while [ $SECONDS -lt $end ]; do
        s=$(halcmd getp signal-light.state 2>/dev/null) || { echo "halcmd failed (LinuxCNC stopped?)"; exit 1; }
        if [ "$s" != "$prev" ]; then
            echo "$(date +%T) state=$s (${STATE_NAMES[$s]})"
            prev=$s
        fi
        [ "$(halcmd getp signal-light.buzzer)" = TRUE ] && echo "$(date +%T)   buzzer"
        sleep 0.05
    done
}

restore_buzzer() {
    halcmd setp "$BUZZER_PIN" FALSE 2>/dev/null
    halcmd net "$BUZZER_SIG" "$BUZZER_PIN"
    echo "Buzzer output reconnected to the light tower."
}

beep() {
    local on=${1:-$(halcmd getp signal-light.beep-on)}
    local count=${2:-3}
    local off=${3:-$(halcmd getp signal-light.beep-off)}
    local i

    echo "Beeping $count x ${on}s (pause ${off}s) on $BUZZER_PIN"
    # Take the output away from the component for the test, always give it back.
    halcmd unlinkp "$BUZZER_PIN"
    trap restore_buzzer EXIT
    trap 'exit 130' INT TERM
    for ((i = 0; i < count; i++)); do
        halcmd setp "$BUZZER_PIN" TRUE
        sleep "$on"
        halcmd setp "$BUZZER_PIN" FALSE
        sleep "$off"
    done
}

case "${1:-}" in
    monitor) require_hal; monitor "${2:-900}" ;;
    beep)    require_hal; beep "${2:-}" "${3:-}" "${4:-}" ;;
    *)       usage ;;
esac
