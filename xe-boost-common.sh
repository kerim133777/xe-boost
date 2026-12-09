#!/bin/bash
# xe-boost-common.sh - Shared library for Intel Xe GPU boost
# Provides: CPU detection, MSR safety, logging, configuration

set -euo pipefail

# === CONFIGURATION ===
CONFIG_FILE="/etc/xe-boost.conf"
LOG_TAG="xe-boost"

# Default config (overridden by /etc/xe-boost.conf)
export SUPPORTED_FAMILIES="6"           # Intel family
export SUPPORTED_MODELS="154 155 186 187 188 189 190 191"  # Alder Lake, Raptor Lake, Meteor Lake
export MSR_POWER_CTL=0x601              # MSR_IA32_PERF_CTL / PKG_POWER_LIMIT
export MSR_GT_CTRL=0x610                # MSR_RING_RATIO_LIMIT / GT control
export BITMASK_601=0x1FFF               # Bits we're allowed to modify (PL1 power limit)
export STOCK_VALUE_601=0x180            # Default PL1 (24W = 0x180/8)
export BOOST_VALUE_601=0x1C0            # Boost PL1 (28W = 0x1C0/8)
export GT_STOCK=0x004281b800df8100      # MSR 0x610 stock value
export GT_BOOST=0x004201b800de8208      # MSR 0x610 boost value
export MAX_TEMP_C=90                    # Thermal guard threshold
export DRY_RUN="${DRY_RUN:-false}"      # Set true to test without writing MSRs

# === STATE ===
ORIGINAL_MSR_601=()
ORIGINAL_MSR_610=()
CPU_COUNT=0

# === LOGGING ===
log() {
    local level="$1"; shift
    if [[ "$DRY_RUN" == "true" ]]; then
        logger -t "$LOG_TAG" -p "user.$level" "[DRY-RUN] $*"
        echo "[$level] [DRY-RUN] $*" >&2
    else
        logger -t "$LOG_TAG" -p "user.$level" "$*"
        echo "[$level] $*" >&2
    fi
}

die() { log "err" "$*"; exit 1; }
warn() { log "warning" "$*"; }
info() { log "info" "$*"; }
debug() { [[ "${XE_BOOST_DEBUG:-}" == "1" ]] && log "debug" "$*"; true; }

# === CONFIG LOADING ===
load_config() {
    if [[ -f "$CONFIG_FILE" ]]; then
        # shellcheck source=/dev/null
        source "$CONFIG_FILE"
        info "Loaded config from $CONFIG_FILE"
    else
        warn "Config file $CONFIG_FILE not found, using defaults"
    fi
}

# === CPU VALIDATION ===
detect_cpu() {
    local family model stepping microcode
    family=$(awk -F: '/^cpu family/ {print $2; exit}' /proc/cpuinfo | xargs)
    model=$(awk -F: '/^model\t/ {print $2; exit}' /proc/cpuinfo | xargs)
    stepping=$(awk -F: '/^stepping/ {print $2; exit}' /proc/cpuinfo | xargs)
    microcode=$(awk -F: '/^microcode/ {print $2; exit}' /proc/cpuinfo | xargs)

    CPU_COUNT=$(nproc)

    info "Detected CPU: family=$family model=$model stepping=$stepping microcode=$microcode"

    # Validate family
    # shellcheck disable=SC2076  # RHS of =~ is intentionally quoted for literal match
    if [[ ! " $SUPPORTED_FAMILIES " =~ " $family " ]]; then
        die "Unsupported CPU family: $family (expected: $SUPPORTED_FAMILIES)"
    fi

    # Validate model
    # shellcheck disable=SC2076  # RHS of =~ is intentionally quoted for literal match
    if [[ ! " $SUPPORTED_MODELS " =~ " $model " ]]; then
        warn "Untested CPU model: $model (supported: $SUPPORTED_MODELS)"
        warn "Continuing anyway - verify MSR values manually!"
    fi

    # Verify MSR access (module or built-in)
    # shellcheck disable=SC2337  # grep -q in pipefail is safe here
    if ! lsmod | grep -q "^msr "; then
        if [[ -e /dev/cpu/0/msr ]]; then
            debug "MSR support built into kernel"
        else
            info "Loading MSR kernel module..."
            modprobe msr || die "Failed to load msr module (need root)"
        fi
    fi

    export CPU_FAMILY="$family" CPU_MODEL="$model" CPU_STEPPING="$stepping"
}

# === MSR SAFETY ===
read_msr_safe() {
    local msr="$1" core="${2:-0}"
    if [[ "$DRY_RUN" == "true" ]]; then
        printf "0x00000180"
        return 0
    fi
    local val
    val=$(rdmsr -p "$core" -x "$msr" 2>/dev/null) || die "Failed to read MSR $msr on core $core"
    printf "0x%s" "$val"
}

write_msr_safe() {
    local msr="$1" value="$2" scope="${3:-package}" core="${4:-0}"
    local verify_val

    if [[ "$DRY_RUN" == "true" ]]; then
        info "[DRY-RUN] Would write MSR $msr = $value (scope: $scope)"
        return 0
    fi

    case "$scope" in
        package) wrmsr -p "$core" "$msr" "$value" ;;
        core)    wrmsr -p "$core" "$msr" "$value" ;;
        *)       die "Invalid scope: $scope" ;;
    esac || die "wrmsr failed for MSR $msr"

    # Verify write (normalize hex: strip leading zeros after 0x)
    verify_val=$(read_msr_safe "$msr" "$core")
    local norm_value norm_verify
    norm_value=$(printf "0x%x" "$value")
    norm_verify=$(printf "0x%x" "$verify_val")
    if [[ "$norm_verify" != "$norm_value" ]]; then
        die "MSR $msr verification failed: wrote $value, read back $verify_val"
    fi
    debug "MSR $msr verified: $value"
}

# Save original MSR values for rollback
backup_msrs() {
    info "Backing up original MSR values..."
    ORIGINAL_MSR_601=()
    ORIGINAL_MSR_610=()
    for ((i=0; i<CPU_COUNT; i++)); do
        ORIGINAL_MSR_601[i]=$(read_msr_safe "$MSR_POWER_CTL" "$i")
        ORIGINAL_MSR_610[i]=$(read_msr_safe "$MSR_GT_CTRL" "$i")
        debug "Core $i: 0x601=${ORIGINAL_MSR_601[i]} 0x610=${ORIGINAL_MSR_610[i]}"
    done
}

# Restore original MSR values (use config stock values for reliability)
restore_msrs() {
    info "Restoring stock MSR values from config..."
    for ((i=0; i<CPU_COUNT; i++)); do
        write_msr_safe "$MSR_POWER_CTL" "$STOCK_VALUE_601" "core" "$i"
        write_msr_safe "$MSR_GT_CTRL" "$GT_STOCK" "core" "$i"
    done
}

# === THERMAL GUARD ===
check_thermal() {
    local temp_millideg temp_c
    temp_millideg=$(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | sort -nr | head -1)
    if [[ -n "$temp_millideg" ]]; then
        temp_c=$((temp_millideg / 1000))
        if (( temp_c > MAX_TEMP_C )); then
            die "Thermal guard triggered: ${temp_c}°C > ${MAX_TEMP_C}°C"
        fi
        debug "Package temp: ${temp_c}°C (limit: ${MAX_TEMP_C}°C)"
    else
        warn "Could not read thermal zone temps"
    fi
}

# === GPU FREQUENCY DETECTION ===
find_gpu_freq_dirs() {
    local dirs=()
    # Search both /sys/class/drm (shallow) and /sys/devices/pci* (for xe driver paths)
    # Avoid find -L which can hang on deep symlink chains
    local search_paths=()
    while IFS= read -r -d '' dir; do
        search_paths+=("$dir")
    done < <(find /sys/class/drm -maxdepth 4 -name "freq0" -type d -print0 2>/dev/null)
    while IFS= read -r -d '' dir; do
        search_paths+=("$dir")
    done < <(find /sys/devices/pci* -name "freq0" -type d -print0 2>/dev/null)

    for dir in "${search_paths[@]}"; do
        if [[ -f "$dir/rp0_freq" && -f "$dir/rpe_freq" && -f "$dir/min_freq" ]]; then
            dirs+=("$dir")
        fi
    done

    if [[ ${#dirs[@]} -eq 0 ]]; then
        die "No Intel Xe GPU frequency control directories found"
    fi
    info "Found ${#dirs[@]} GPU frequency domain(s)"
    printf '%s\n' "${dirs[@]}"
}

apply_gpu_freq() {
    local mode="$1"  # "performance" or "efficient"
    local dirs
    mapfile -t dirs < <(find_gpu_freq_dirs)

    for dir in "${dirs[@]}"; do
        local target
        if [[ "$mode" == "performance" ]]; then
            target="$dir/rp0_freq"
        else
            target="$dir/rpe_freq"
        fi

        if [[ "$DRY_RUN" == "true" ]]; then
            info "[DRY-RUN] Would set $dir/min_freq = $(cat "$target")"
        else
            cat "$target" > "$dir/min_freq" || warn "Failed to set $dir/min_freq"
            debug "Set $dir/min_freq = $(cat "$target")"
        fi
    done
}

# === INITIALIZATION ===
init_common() {
    load_config
    detect_cpu
    check_thermal
    backup_msrs
}

# Export functions for sourced scripts
export -f log die warn info debug
export -f read_msr_safe write_msr_safe backup_msrs restore_msrs check_thermal
export -f find_gpu_freq_dirs apply_gpu_freq init_common