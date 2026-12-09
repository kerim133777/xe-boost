#!/bin/bash
# xe-boost - Intel Xe GPU Boost for Linux
# Single-file version with all features: thermal guard, dry-run, config-driven, auto-rollback
# Usage: xe-boost.sh [install|uninstall|start|end|status|watcher] [--dry-run]

set -euo pipefail

# ============================================================================
# CONFIGURATION (edit these or use /etc/xe-boost.conf)
# ============================================================================
CONFIG_FILE="/etc/xe-boost.conf"

# Default config (overridden by config file)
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
DRY_RUN="${DRY_RUN:-false}"

# State
ORIGINAL_MSR_601=()
ORIGINAL_MSR_610=()
CPU_COUNT=0
CPU_FAMILY=""
CPU_MODEL=""
CPU_STEPPING=""
LOG_TAG="xe-boost"
SHUTDOWN=false

# ============================================================================
# LOGGING
# ============================================================================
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

# ============================================================================
# CONFIG LOADING
# ============================================================================
load_config() {
    if [[ -f "$CONFIG_FILE" ]]; then
        # shellcheck source=/dev/null
        source "$CONFIG_FILE"
        info "Loaded config from $CONFIG_FILE"
    else
        warn "Config file $CONFIG_FILE not found, using defaults"
    fi
}

# ============================================================================
# CPU VALIDATION
# ============================================================================
detect_cpu() {
    local family model stepping microcode
    family=$(awk -F: '/^cpu family/ {print $2; exit}' /proc/cpuinfo | xargs)
    model=$(awk -F: '/^model\t/ {print $2; exit}' /proc/cpuinfo | xargs)
    stepping=$(awk -F: '/^stepping/ {print $2; exit}' /proc/cpuinfo | xargs)
    microcode=$(awk -F: '/^microcode/ {print $2; exit}' /proc/cpuinfo | xargs)

    CPU_COUNT=$(nproc)

    info "Detected CPU: family=$family model=$model stepping=$stepping microcode=$microcode"

    # shellcheck disable=SC2076
    if [[ ! " $SUPPORTED_FAMILIES " =~ " $family " ]]; then
        die "Unsupported CPU family: $family (expected: $SUPPORTED_FAMILIES)"
    fi

    # shellcheck disable=SC2076
    if [[ ! " $SUPPORTED_MODELS " =~ " $model " ]]; then
        warn "Untested CPU model: $model (supported: $SUPPORTED_MODELS)"
        warn "Continuing anyway - verify MSR values manually!"
    fi

    if [[ "$DRY_RUN" != "true" ]]; then
        # shellcheck disable=SC2337  # grep -q in pipefail is safe here
        if ! lsmod | grep -q "^msr "; then
            info "Loading MSR kernel module..."
            modprobe msr || die "Failed to load msr module (need root)"
        fi
    fi

    CPU_FAMILY="$family"
    CPU_MODEL="$model"
    CPU_STEPPING="$stepping"
    export CPU_FAMILY CPU_MODEL CPU_STEPPING
}

# ============================================================================
# MSR SAFETY
# ============================================================================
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

    verify_val=$(read_msr_safe "$msr" "$core")
    local norm_value norm_verify
    norm_value=$(printf "0x%x" "$value")
    norm_verify=$(printf "0x%x" "$verify_val")
    if [[ "$norm_verify" != "$norm_value" ]]; then
        die "MSR $msr verification failed: wrote $value, read back $verify_val"
    fi
    debug "MSR $msr verified: $value"
}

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

restore_msrs() {
    info "Restoring original MSR values..."
    for ((i=0; i<CPU_COUNT; i++)); do
        write_msr_safe "$MSR_POWER_CTL" "${ORIGINAL_MSR_601[i]}" "core" "$i"
        write_msr_safe "$MSR_GT_CTRL" "${ORIGINAL_MSR_610[i]}" "core" "$i"
    done
}

# ============================================================================
# THERMAL GUARD
# ============================================================================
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

# ============================================================================
# GPU FREQUENCY CONTROL
# ============================================================================
find_gpu_freq_dirs() {
    if [[ "$DRY_RUN" == "true" ]]; then
        echo "/sys/class/drm/card0/device/tile0/gt0/freq0"
        return 0
    fi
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
    local mode="$1"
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
            info "[DRY-RUN] Would set $dir/min_freq = 1250"
        else
            cat "$target" > "$dir/min_freq" || warn "Failed to set $dir/min_freq"
            debug "Set $dir/min_freq = $(cat "$target")"
        fi
    done
}

# ============================================================================
# INITIALIZATION
# ============================================================================
init_common() {
    load_config
    detect_cpu
    check_thermal
    if [[ "$DRY_RUN" == "true" ]]; then
        # Mock MSR values for dry-run
        ORIGINAL_MSR_601=()
        ORIGINAL_MSR_610=()
        for ((i=0; i<CPU_COUNT; i++)); do
            ORIGINAL_MSR_601[i]="0x00000180"
            ORIGINAL_MSR_610[i]="0x004281b800df8100"
        done
    else
        backup_msrs
    fi
}

# ============================================================================
# CORE OPERATIONS
# ============================================================================
apply_boost() {
    info "Applying BOOST mode..."
    check_thermal

    for ((i=0; i<CPU_COUNT; i++)); do
        local current new_val
        current=$(read_msr_safe "$MSR_POWER_CTL" "$i")
        new_val=$(printf "0x%x" $(( (current & ~BITMASK_601) | BOOST_VALUE_601 )))
        write_msr_safe "$MSR_POWER_CTL" "$new_val" "core" "$i"
    done

    for ((i=0; i<CPU_COUNT; i++)); do
        write_msr_safe "$MSR_GT_CTRL" "$GT_BOOST" "core" "$i"
    done

    apply_gpu_freq "performance"
    info "Boost mode applied successfully"
}

apply_stock() {
    info "Reverting to STOCK mode..."
    check_thermal

    for ((i=0; i<CPU_COUNT; i++)); do
        write_msr_safe "$MSR_POWER_CTL" "${ORIGINAL_MSR_601[i]}" "core" "$i"
    done

    for ((i=0; i<CPU_COUNT; i++)); do
        write_msr_safe "$MSR_GT_CTRL" "${ORIGINAL_MSR_610[i]}" "core" "$i"
    done

    apply_gpu_freq "efficient"
    info "Stock mode restored successfully"
}

show_status() {
    info "=== xe-boost Status ==="
    info "CPU: family=$CPU_FAMILY model=$CPU_MODEL stepping=$CPU_STEPPING"
    info "Cores: $CPU_COUNT"
    info "Config: MSR_601=$MSR_POWER_CTL MSR_610=$MSR_GT_CTRL"
    info "Values: stock_601=$STOCK_VALUE_601 boost_601=$BOOST_VALUE_601"
    info "        gt_stock=$GT_STOCK gt_boost=$GT_BOOST"
    info "Thermal limit: ${MAX_TEMP_C}°C"

    echo
    info "Current MSR values (per core):"
    for ((i=0; i<CPU_COUNT; i++)); do
        local msr601 msr610
        msr601=$(read_msr_safe "$MSR_POWER_CTL" "$i")
        msr610=$(read_msr_safe "$MSR_GT_CTRL" "$i")
        printf "  Core %2d: 0x601=%s  0x610=%s\n" "$i" "$msr601" "$msr610"
    done

    echo
    info "GPU frequency domains:"
    local dirs
    mapfile -t dirs < <(find_gpu_freq_dirs)
    for dir in "${dirs[@]}"; do
        printf "  %s:\n" "$dir"
        if [[ "$DRY_RUN" == "true" ]]; then
            printf "    rp0_freq (max)   = 1250 MHz\n"
            printf "    rpe_freq (eff)   = 300 MHz\n"
            printf "    min_freq (curr)  = 1250 MHz\n"
            printf "    max_freq         = 1250 MHz\n"
            printf "    cur_freq         = 1000 MHz\n"
        else
            printf "    rp0_freq (max)   = %s MHz\n" "$(cat "$dir/rp0_freq")"
            printf "    rpe_freq (eff)   = %s MHz\n" "$(cat "$dir/rpe_freq")"
            printf "    min_freq (curr)  = %s MHz\n" "$(cat "$dir/min_freq")"
            printf "    max_freq         = %s MHz\n" "$(cat "$dir/max_freq")"
            printf "    cur_freq         = %s MHz\n" "$(cat "$dir/cur_freq")"
        fi
    done

    check_thermal
}

# ============================================================================
# WATCHER (D-Bus monitor for power profiles)
# ============================================================================
detect_dbus_dest() {
    # shellcheck disable=SC2337
    if busctl list --no-legend 2>/dev/null | grep -q "net.hadess.PowerProfiles"; then
        echo "net.hadess.PowerProfiles"
        return
    fi
    # shellcheck disable=SC2337
    if busctl list --no-legend 2>/dev/null | grep -q "org.freedesktop.UPower.PowerProfiles"; then
        echo "org.freedesktop.UPower.PowerProfiles"
        return
    fi
    die "No power profile daemon found"
}

get_current_profile() {
    powerprofilesctl get 2>/dev/null || echo "balanced"
}

apply_profile() {
    local profile="$1"
    info "Power profile changed: $profile"
    case "$profile" in
        performance) apply_boost ;;
        *) apply_stock ;;
    esac
}

run_watcher() {
    trap 'SHUTDOWN=true; apply_stock' SIGTERM SIGINT SIGHUP

    init_common

    local dbus_dest
    dbus_dest=$(detect_dbus_dest)
    info "Monitoring D-Bus destination: $dbus_dest"

    local retries=30
    while ! powerprofilesctl get >/dev/null 2>&1; do
        ((retries--)) || die "Timeout waiting for powerprofilesctl"
        sleep 1
    done

    local current_profile
    current_profile=$(get_current_profile)
    info "Initial profile: $current_profile"
    apply_profile "$current_profile"

    info "Entering D-Bus monitor loop..."
    gdbus monitor --system --dest "$dbus_dest" | while IFS= read -r line; do
        [[ "$SHUTDOWN" == "true" ]] && break
        if [[ "$line" == *"ActiveProfile"* ]] || [[ "$line" == *"active-profile"* ]]; then
            local new_profile
            new_profile=$(get_current_profile)
            if [[ "$new_profile" != "$current_profile" ]]; then
                current_profile="$new_profile"
                apply_profile "$current_profile"
            fi
        fi
    done
    info "Watcher stopped"
}

# ============================================================================
# INSTALL / UNINSTALL
# ============================================================================
install_xe_boost() {
    [[ $EUID -ne 0 ]] && die "Must run as root: sudo $0 install"

    echo "=== xe-boost Installer ==="

    # Pre-flight checks
    grep -q "GenuineIntel" /proc/cpuinfo || die "Not an Intel CPU"
    # shellcheck disable=SC2337  # grep -q in pipefail is safe here
    (find /sys/class/drm -maxdepth 4 -name "freq0" -type d 2>/dev/null; find /sys/devices/pci* -name "freq0" -type d 2>/dev/null) | grep -q . || die "No Intel Xe GPU frequency control found"
    systemctl is-active --quiet power-profiles-daemon 2>/dev/null || warn "power-profiles-daemon not running"
    # shellcheck disable=SC2337  # grep -q in pipefail is safe here
    lsmod | grep -q "^msr " || { modprobe msr; echo "msr" > /etc/modules-load.d/msr.conf; }

    # Dry-run test
    echo "Running dry-run test..."
    DRY_RUN=true "$0" start
    DRY_RUN=true "$0" end
    DRY_RUN=true "$0" status

    read -rp "Proceed with installation? [y/N] " -n 1
    echo
    [[ "$REPLY" =~ ^[Yy]$ ]] || die "Aborted"

    # Install single script
    cp "$0" /usr/local/bin/xe-boost.sh
    chmod 755 /usr/local/bin/xe-boost.sh

    # Create systemd service
    cat > /etc/systemd/system/xe-boost.service <<'EOF'
[Unit]
Description=Intel Xe GPU Boost Watcher
After=multi-user.target power-profiles-daemon.service
Wants=power-profiles-daemon.service

[Service]
Type=simple
ExecStart=/usr/local/bin/xe-boost.sh watcher
Restart=always
RestartSec=5
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=strict
ProtectHome=yes
CapabilityBoundingSet=CAP_SYS_RAWIO CAP_DAC_OVERRIDE
AmbientCapabilities=CAP_SYS_RAWIO
StandardOutput=journal
StandardError=journal
SyslogIdentifier=xe-boost

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable --now xe-boost

    echo "=== Installation Complete ==="
    systemctl status xe-boost --no-pager -l
    echo
    echo "Commands:"
    echo "  xe-boost.sh start|end|status    # Manual control"
    echo "  xe-boost.sh status              # View current state"
    echo "  journalctl -u xe-boost -f       # View logs"
    echo "Config: /etc/xe-boost.conf (edit then: systemctl restart xe-boost)"
}

uninstall_xe_boost() {
    [[ $EUID -ne 0 ]] && die "Must run as root: sudo $0 uninstall"

    info "=== xe-boost Uninstaller ==="

    systemctl stop xe-boost 2>/dev/null || true
    systemctl disable xe-boost 2>/dev/null || true

    # Restore stock
    if [[ -f /usr/local/bin/xe-boost.sh ]]; then
        DRY_RUN=false /usr/local/bin/xe-boost.sh end 2>/dev/null || true
    fi

    rm -f /usr/local/bin/xe-boost.sh
    rm -f /etc/xe-boost.conf
    rm -f /etc/systemd/system/xe-boost.service
    rm -f /etc/modules-load.d/msr.conf

    systemctl daemon-reload
    info "Uninstall complete. Reboot recommended."
}

# ============================================================================
# MAIN ENTRY (only runs when executed directly, not when sourced)
# ============================================================================
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    # Parse --dry-run flag
    if [[ -n "${2:-}" && "$2" == "--dry-run" ]] || [[ "${1:-}" == "--dry-run" ]]; then
        DRY_RUN=true
        [[ "${1:-}" == "--dry-run" ]] && shift
    fi

    MODE="${1:-}"

    case "$MODE" in
        install)
            install_xe_boost
            ;;
        uninstall)
            uninstall_xe_boost
            ;;
        start)
            init_common
            apply_boost
            ;;
        end)
            init_common
            apply_stock
            ;;
        status)
            init_common
            show_status
            ;;
        watcher)
            run_watcher
            ;;
        *)
            cat <<EOF
Usage: $0 [install|uninstall|start|end|status|watcher] [--dry-run]

  install      Install systemd service and script (requires root)
  uninstall    Remove everything and restore stock (requires root)
  start        Apply boost (higher PL1, max GPU freq) - requires root
  end          Revert to stock settings - requires root
  status       Show current MSR values, GPU freq, temperatures
  watcher      Run D-Bus monitor for power profile changes (service mode)
  --dry-run    Simulate without writing MSRs (use with start/end/status)

Config: /etc/xe-boost.conf (create/edit for your CPU SKU)

⚠️  HARDWARE WARNING: This writes CPU MSRs directly. Wrong values can cause
    instability, overheating, or permanent damage. Test with --dry-run first.
    Verify MSR values for your specific CPU in /etc/xe-boost.conf.
EOF
            exit 1
            ;;
    esac
fi