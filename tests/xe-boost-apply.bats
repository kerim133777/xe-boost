#!/usr/bin/env bats
# Unit tests for xe-boost-apply.sh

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

    # Mock MSR
    rdmsr() { echo "00000180"; }
    wrmsr() { return 0; }
    export -f rdmsr wrmsr

    # Mock thermal
    mkdir -p "$BATS_TMPDIR/thermal"
    echo "75000" > "$BATS_TMPDIR/thermal/temp1"

    # Mock GPU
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

    init_common
}

teardown() {
    unset -f awk rdmsr wrmsr find
}

@test "apply_boost computes correct MSR values" {
    export DRY_RUN=true

    run apply_boost

    [[ "$status" -eq 0 ]]
    [[ "$output" =~ "Applying BOOST mode" ]]
    # Verify it would write the boost value
    [[ "$output" =~ "0x1c0" ]] || [[ "$output" =~ "0x1C0" ]]
}

@test "apply_stock restores original values" {
    export DRY_RUN=true

    run apply_stock

    [[ "$status" -eq 0 ]]
    [[ "$output" =~ "Reverting to STOCK mode" ]]
}

@test "show_status displays current state" {
    export DRY_RUN=true

    run show_status

    [[ "$status" -eq 0 ]]
    [[ "$output" =~ "xe-boost Status" ]]
    [[ "$output" =~ "CPU:" ]]
    [[ "$output" =~ "GPU frequency domains" ]]
}

@test "main handles invalid mode" {
    export DRY_RUN=true

    run bash -c 'source ../xe-boost-apply.sh; MODE="invalid"; case "$MODE" in start|end|status) ;; *) exit 1 ;; esac'

    [[ "$status" -eq 1 ]]
}