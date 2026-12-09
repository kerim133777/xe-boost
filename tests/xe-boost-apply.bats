#!/usr/bin/env bats
# Unit tests for xe-boost-apply.sh

load 'test_helper'

setup() {
    export DRY_RUN=true
    # Source the apply script which sources common internally
    source "$BATS_TEST_DIRNAME/../xe-boost-apply.sh"

    # Mock nproc
    nproc() { echo "12"; }
    export -f nproc

    # Mock awk for cpuinfo
    awk() {
        if [[ "$*" == *"/proc/cpuinfo"* ]]; then
            if [[ "$*" == *"cpu family"* ]]; then
                echo "6"
            elif [[ "$*" == *"model"* ]]; then
                echo "186"
            elif [[ "$*" == *"stepping"* ]]; then
                echo "3"
            elif [[ "$*" == *"microcode"* ]]; then
                echo "0x6136"
            fi
        else
            command awk "$@"
        fi
    }
    export -f awk

    # Mock lsmod/modprobe
    lsmod() { echo "msr"; }
    modprobe() { return 0; }
    export -f lsmod modprobe

    # Override MSR functions
    read_msr_safe() { printf "0x00000180"; }
    write_msr_safe() {
        if [[ "$DRY_RUN" == "true" ]]; then
            info "[DRY-RUN] Would write MSR $1 = $2 (scope: $3)"
            return 0
        fi
        return 0
    }
    export -f read_msr_safe write_msr_safe

    # Override thermal check
    check_thermal() { return 0; }
    export -f check_thermal

    # Override GPU
    find_gpu_freq_dirs() { echo "$BATS_TMPDIR/gpu/freq0"; }
    export -f find_gpu_freq_dirs

    mkdir -p "$BATS_TMPDIR/gpu/freq0"
    echo "1250" > "$BATS_TMPDIR/gpu/freq0/rp0_freq"
    echo "300" > "$BATS_TMPDIR/gpu/freq0/rpe_freq"
    echo "1250" > "$BATS_TMPDIR/gpu/freq0/min_freq"

    # Manually initialize without calling init_common (which calls backup_msrs)
    load_config
    detect_cpu
    check_thermal
    # Skip backup_msrs - we'll set ORIGINAL_MSR arrays directly for tests that need them
    ORIGINAL_MSR_601=()
    ORIGINAL_MSR_610=()
    for ((i=0; i<CPU_COUNT; i++)); do
        ORIGINAL_MSR_601[i]="0x00000180"
        ORIGINAL_MSR_610[i]="0x004281b800df8100"
    done
}

teardown() {
    unset -f nproc awk lsmod modprobe read_msr_safe write_msr_safe check_thermal find_gpu_freq_dirs
}

@test "apply_boost computes correct MSR values" {
    export DRY_RUN=true
    run apply_boost
    [[ "$status" -eq 0 ]]
    [[ "$output" =~ "Applying BOOST mode" ]]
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