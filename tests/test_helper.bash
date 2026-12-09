#!/usr/bin/env bash
# Test helper for bats tests

# Setup common test environment
export BATS_TMPDIR="${BATS_TMPDIR:-/tmp/xe-boost-tests}"
mkdir -p "$BATS_TMPDIR"

# Mock system commands
mock_cmd() {
    local cmd="$1"
    local output="$2"
    local exit_code="${3:-0}"

    eval "
    function $cmd() {
        echo \"$output\"
        return $exit_code
    }
    export -f $cmd
"
}

# Mock file reads
mock_file() {
    local path="$1"
    local content="$2"
    mkdir -p "$(dirname "$path")"
    echo "$content" > "$path"
}

# Assert helpers
assert_contains() {
    local haystack="$1"
    local needle="$2"
    if [[ "$haystack" != *"$needle"* ]]; then
        echo "Expected to contain: $needle"
        echo "Actual: $haystack"
        return 1
    fi
}

assert_matches() {
    local string="$1"
    local pattern="$2"
    if [[ ! "$string" =~ $pattern ]]; then
        echo "Expected to match: $pattern"
        echo "Actual: $string"
        return 1
    fi
}