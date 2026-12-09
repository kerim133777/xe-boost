#!/usr/bin/env bats
# Unit tests for xe-boost-common.sh

load 'test_helper'

setup() {
    # Source the common library
    source "$BATS_TEST_DIRNAME/../xe-boost-common.sh"

    # Mock functions for testing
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

    # Mock rdmsr/wrmsr
    rdmsr() { echo "00000180"; }
    wrmsr() { return 0; }
    export -f rdmsr wrmsr

    # Mock thermal zones
    mkdir -p "$BATS_TMPDIR/thermal"
    echo "85000" > "$BATS_TMPDIR/thermal/temp1"
    echo "78000" > "$BATS_TMPDIR/thermal/temp2"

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
    unset -f rdmsr wrmsr
}

@test "detect_cpu parses family and model correctly" {
    # Override /proc/cpuinfo reading
    function awk() {
        if [[ "$*" == *"/proc/cpuinfo"* ]]; then
            echo "$MOCK_CPUINFO" | grep "$2" | cut -d: -f2 | xargs
        else
            command awk "$@"
        fi
    }
    export -f awk

    detect_cpu

    [[ "$CPU_FAMILY" == "6" ]]
    [[ "$CPU_MODEL" == "186" ]]
    [[ "$CPU_STEPPING" == "3" ]]
    [[ "$CPU_COUNT" -gt 0 ]]
}

@test "load_config reads config file" {
    cat > "$BATS_TMPDIR/test.conf" <<'EOF'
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
    echo "95000" > "$BATS_TMPDIR/thermal/temp1"
    MAX_TEMP_C=90
    run check_thermal
    [[ "$status" -eq 1 ]]
    [[ "$output" =~ "Thermal guard triggered" ]]
}

@test "find_gpu_freq_dirs finds valid directories" {
    # Mock find to return our test dir
    function find() {
        if [[ "$*" == *"freq0"* ]]; then
            echo "$BATS_TMPDIR/gpu/freq0"
        fi
    }
    export -f find

    result=$(find_gpu_freq_dirs)
    [[ "$result" == "$BATS_TMPDIR/gpu/freq0" ]]
}

@test "apply_gpu_freq sets min_freq in dry-run" {
    export DRY_RUN=true

    function find() {
        if [[ "$*" == *"freq0"* ]]; then
            echo "$BATS_TMPDIR/gpu/freq0"
        fi
    }
    export -f find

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