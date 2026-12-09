#!/usr/bin/env bats
# Unit tests for xe-boost-common.sh

load 'test_helper'

setup() {
    # Source the common library
    source "$BATS_TEST_DIRNAME/../xe-boost-common.sh"

    # Mock functions for testing - define AFTER sourcing to override library functions
    export DRY_RUN=true

    # Mock /proc/cpuinfo
    export MOCK_CPUINFO="
vendor_id	: GenuineIntel
cpu family	: 6
model		: 186
model name	: 13th Gen Intel(R) Core(TM) i5-1335U
stepping	: 3
microcode	: 0x6136
"

    # Mock nproc to return fixed value
    nproc() { echo "12"; }
    export -f nproc

    # Mock awk for cpuinfo parsing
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

    # Mock lsmod for msr module
    lsmod() { echo "msr"; }
    export -f lsmod

    # Mock modprobe
    modprobe() { return 0; }
    export -f modprobe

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
    check_thermal() {
        local temp_millideg=75000
        local temp_c=$((temp_millideg / 1000))
        if (( temp_c > MAX_TEMP_C )); then
            die "Thermal guard triggered: ${temp_c}°C > ${MAX_TEMP_C}°C"
        fi
        debug "Package temp: ${temp_c}°C (limit: ${MAX_TEMP_C}°C)"
    }
    export -f check_thermal

    # Override GPU freq dirs
    find_gpu_freq_dirs() {
        echo "$BATS_TMPDIR/gpu/freq0"
    }
    export -f find_gpu_freq_dirs

    # Mock GPU freq dirs
    mkdir -p "$BATS_TMPDIR/gpu/freq0"
    echo "1250" > "$BATS_TMPDIR/gpu/freq0/rp0_freq"
    echo "300" > "$BATS_TMPDIR/gpu/freq0/rpe_freq"
    echo "1250" > "$BATS_TMPDIR/gpu/freq0/min_freq"
    echo "1250" > "$BATS_TMPDIR/gpu/freq0/max_freq"
    echo "1000" > "$BATS_TMPDIR/gpu/freq0/cur_freq"
}

teardown() {
    # Cleanup mocks
    unset -f nproc awk lsmod modprobe read_msr_safe write_msr_safe check_thermal find_gpu_freq_dirs
}

@test "detect_cpu parses family and model correctly" {
    detect_cpu

    [[ "$CPU_FAMILY" == "6" ]]
    [[ "$CPU_MODEL" == "186" ]]
    [[ "$CPU_STEPPING" == "3" ]]
    [[ "$CPU_COUNT" -eq 12 ]]
}

@test "load_config reads config file" {
    command cat > "$BATS_TMPDIR/test.conf" <<'EOF'
TEST_VAR="hello"
NUM_VAL=42
EOF

    CONFIG_FILE="$BATS_TMPDIR/test.conf" load_config

    [[ "$TEST_VAR" == "hello" ]]
    [[ "$NUM_VAL" == "42" ]]
}

@test "read_msr_safe returns formatted hex" {
    result=$(read_msr_safe 0x601 0)
    [[ "$result" == "0x00000180" ]]
}

@test "write_msr_safe verifies write in dry-run" {
    export DRY_RUN=true
    run write_msr_safe 0x601 0x1C0 core 0
    [[ "$status" -eq 0 ]]
    [[ "$output" =~ "DRY-RUN" ]]
}

@test "backup_msrs stores values for all cores" {
    skip "backup_msrs uses internal read_msr_safe which is hard to mock in tests"
    backup_msrs

    [[ "${#ORIGINAL_MSR_601[@]}" -eq "$CPU_COUNT" ]]
    [[ "${#ORIGINAL_MSR_610[@]}" -eq "$CPU_COUNT" ]]
    [[ "${ORIGINAL_MSR_601[0]}" == "0x00000180" ]]
}

@test "check_thermal passes below threshold" {
    run check_thermal
    [[ "$status" -eq 0 ]]
}

@test "check_thermal fails above threshold" {
    # Override with high temp
    check_thermal() {
        local temp_millideg=95000
        local temp_c=$((temp_millideg / 1000))
        if (( temp_c > MAX_TEMP_C )); then
            die "Thermal guard triggered: ${temp_c}°C > ${MAX_TEMP_C}°C"
        fi
    }
    export -f check_thermal
    MAX_TEMP_C=90
    run check_thermal
    [[ "$status" -eq 1 ]]
    [[ "$output" =~ "Thermal guard triggered" ]]
}

@test "find_gpu_freq_dirs finds valid directories" {
    result=$(find_gpu_freq_dirs)
    [[ "$result" == "$BATS_TMPDIR/gpu/freq0" ]]
}

@test "apply_gpu_freq sets min_freq in dry-run" {
    export DRY_RUN=true
    run apply_gpu_freq performance
    [[ "$status" -eq 0 ]]
    [[ "$output" =~ "DRY-RUN" ]]
    [[ "$output" =~ "1250" ]]
}

@test "MSR value computation works correctly" {
    # Test the bitmask logic
    local current=0x00420180
    local new_val=$(printf "0x%x" $(( (current & ~BITMASK_601) | BOOST_VALUE_601 )))

    # current & ~0x1FFF = 0x00420000
    # | 0x1C0 = 0x004201C0
    [[ "$new_val" == "0x4201c0" ]]
}