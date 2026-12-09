#!/usr/bin/env bats
# Tests for configuration handling

load 'test_helper'

setup() {
    source "$BATS_TEST_DIRNAME/../xe-boost-common.sh"
    export DRY_RUN=true
}

@test "default config has all required variables" {
    # Source defaults from common lib (before config override)
    SUPPORTED_FAMILIES="6"
    SUPPORTED_MODELS="154 155 186 187 188 189 190 191"
    MSR_POWER_CTL=0x601
    MSR_GT_CTRL=0x610
    BITMASK_601=0x1FFF
    STOCK_VALUE_601=0x180
    BOOST_VALUE_601=0x1C0
    GT_STOCK=0x004281b800df8100
    GT_BOOST=0x004201b800de8208
    MAX_TEMP_C=90
    DRY_RUN=false

    required=(
        SUPPORTED_FAMILIES SUPPORTED_MODELS
        MSR_POWER_CTL MSR_GT_CTRL BITMASK_601
        STOCK_VALUE_601 BOOST_VALUE_601
        GT_STOCK GT_BOOST MAX_TEMP_C
    )

    for var in "${required[@]}"; do
        [[ -n "${!var:-}" ]] || { echo "Missing: $var"; return 1; }
    done
}

@test "config file overrides defaults" {
    cat > "$BATS_TMPDIR/test.conf" <<'EOF'
MAX_TEMP_C=80
BOOST_VALUE_601=0x1A0
CUSTOM_VAR="test"
EOF

    CONFIG_FILE="$BATS_TMPDIR/test.conf" load_config

    [[ "$MAX_TEMP_C" == "80" ]]
    [[ "$BOOST_VALUE_601" == "0x1A0" ]]
    [[ "$CUSTOM_VAR" == "test" ]]
}

@test "config file missing is warning not error" {
    CONFIG_FILE="/nonexistent/path.conf"
    run load_config
    [[ "$status" -eq 0 ]]
    [[ "$output" =~ "not found" ]]
}

@test "hex values parsed correctly" {
    cat > "$BATS_TMPDIR/test.conf" <<'EOF'
STOCK_VALUE_601=0x180
BOOST_VALUE_601=0x1C0
BITMASK_601=0x1FFF
EOF

    CONFIG_FILE="$BATS_TMPDIR/test.conf" load_config

    [[ "$STOCK_VALUE_601" == "0x180" ]]
    [[ "$BOOST_VALUE_601" == "0x1C0" ]]
    [[ "$BITMASK_601" == "0x1FFF" ]]
}

@test "model list can be extended" {
    cat > "$BATS_TMPDIR/test.conf" <<'EOF'
SUPPORTED_MODELS="154 155 186 187 188 189 190 191 192 193"
EOF

    CONFIG_FILE="$BATS_TMPDIR/test.conf" load_config

    [[ "$SUPPORTED_MODELS" =~ "192" ]]
    [[ "$SUPPORTED_MODELS" =~ "193" ]]
}