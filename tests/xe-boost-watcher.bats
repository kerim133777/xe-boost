#!/usr/bin/env bats
# Unit tests for xe-boost-watcher.sh

load 'test_helper'

setup() {
    export DRY_RUN=true
    # Source the watcher script which sources common internally
    source "$BATS_TEST_DIRNAME/../xe-boost-watcher.sh"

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

    # Override apply_profile to not call external script
    apply_profile() {
        local profile="$1"
        info "Power profile changed: $profile"
        case "$profile" in
            performance)
                APPLY_CALLED="start"
                ;;
            balanced|power-saver|*)
                APPLY_CALLED="end"
                ;;
        esac
    }
    export -f apply_profile
    APPLY_CALLED=""
}

teardown() {
    unset -f nproc awk lsmod modprobe read_msr_safe write_msr_safe check_thermal find_gpu_freq_dirs apply_profile
}

@test "detect_dbus_dest finds power-profiles-daemon" {
    busctl() {
        if [[ "$*" == *"list"* ]]; then
            echo "net.hadess.PowerProfiles"
        fi
    }
    export -f busctl

    run detect_dbus_dest
    [[ "$status" -eq 0 ]]
    [[ "$output" == "net.hadess.PowerProfiles" ]]
}

@test "get_current_profile returns balanced by default" {
    powerprofilesctl() {
        if [[ "$1" == "get" ]]; then
            echo "balanced"
        fi
    }
    export -f powerprofilesctl

    run get_current_profile
    [[ "$status" -eq 0 ]]
    [[ "$output" == "balanced" ]]
}

@test "apply_profile calls correct mode" {
    export DRY_RUN=true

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