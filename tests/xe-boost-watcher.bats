#!/usr/bin/env bats
# Unit tests for xe-boost-watcher.sh

load 'test_helper'

setup() {
    export DRY_RUN=true
    source "$BATS_TEST_DIRNAME/../xe-boost-common.sh"

    # Mock CPU detection
    export MOCK_CPUINFO="
vendor_id	: GenuineIntel
cpu family	: 6
model		: 186
model name	: 13th Gen Intel(R) Core(TM) i5-1335U
stepping	: 3
microcode	: 0x6136
"
    function awk() {
        if [[ "$*" == *"/proc/cpuinfo"* ]]; then
            echo "$MOCK_CPUINFO" | grep "$2" | cut -d: -f2 | xargs
        else
            command awk "$@"
        fi
    }
    export -f awk

    rdmsr() { echo "00000180"; }
    wrmsr() { return 0; }
    export -f rdmsr wrmsr

    mkdir -p "$BATS_TMPDIR/thermal"
    echo "75000" > "$BATS_TMPDIR/thermal/temp1"

    mkdir -p "$BATS_TMPDIR/gpu/freq0"
    echo "1250" > "$BATS_TMPDIR/gpu/freq0/rp0_freq"
    echo "300" > "$BATS_TMPDIR/gpu/freq0/rpe_freq"
    echo "1250" > "$BATS_TMPDIR/gpu/freq0/min_freq"

    function find() {
        if [[ "$*" == *"freq0"* ]]; then
            echo "$BATS_TMPDIR/gpu/freq0"
        fi
    }
    export -f find

    # Mock powerprofilesctl
    powerprofilesctl() {
        if [[ "$1" == "get" ]]; then
            echo "balanced"
        fi
    }
    export -f powerprofilesctl

    # Mock busctl
    busctl() {
        echo "net.hadess.PowerProfiles"
    }
    export -f busctl

    init_common
}

teardown() {
    unset -f awk rdmsr wrmsr find powerprofilesctl busctl
}

@test "detect_dbus_dest finds power-profiles-daemon" {
    run detect_dbus_dest
    [[ "$status" -eq 0 ]]
    [[ "$output" == "net.hadess.PowerProfiles" ]]
}

@test "get_current_profile returns balanced by default" {
    run get_current_profile
    [[ "$status" -eq 0 ]]
    [[ "$output" == "balanced" ]]
}

@test "apply_profile calls correct mode" {
    export DRY_RUN=true

    # Track calls
    APPLY_CALLED=""
    xe-boost-apply.sh() {
        APPLY_CALLED="$1"
    }
    export -f xe-boost-apply.sh

    apply_profile performance
    [[ "$APPLY_CALLED" == "start" ]]

    apply_profile balanced
    [[ "$APPLY_CALLED" == "end" ]]

    apply_profile power-saver
    [[ "$APPLY_CALLED" == "end" ]]
}

@test "cleanup restores stock on signal" {
    export DRY_RUN=true
    SHUTDOWN=false

    # Mock apply_stock
    apply_stock() { echo "STOCK_RESTORED"; }

    # Simulate trap
    cleanup
    [[ "$SHUTDOWN" == "true" ]]
}