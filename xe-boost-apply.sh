#!/bin/bash
# xe-boost-apply.sh - Apply or revert Intel Xe GPU boost settings
# Usage: xe-boost-apply.sh [start|end|status] [--dry-run]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/xe-boost-common.sh"

# Parse arguments (handle both direct execution and sourcing)
MODE="${1:-}"
# shellcheck disable=SC2034  # DRY_RUN is used by sourced xe-boost-common.sh
if [[ -n "${2:-}" && "$2" == "--dry-run" ]] || [[ "${1:-}" == "--dry-run" ]]; then
    DRY_RUN=true
    [[ "${1:-}" == "--dry-run" ]] && MODE="${2:-}"
fi

show_usage() {
    cat <<EOF
Usage: $0 [start|end|status] [--dry-run]

  start      Apply boost settings (higher PL1, max GPU freq)
  end        Revert to stock settings
  status     Show current MSR values and GPU freq state
  --dry-run  Simulate without writing MSRs (use with start/end)

Config: /etc/xe-boost.conf
EOF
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
        printf "    rp0_freq (max)   = %s MHz\n" "$(cat "$dir/rp0_freq")"
        printf "    rpe_freq (eff)   = %s MHz\n" "$(cat "$dir/rpe_freq")"
        printf "    min_freq (curr)  = %s MHz\n" "$(cat "$dir/min_freq")"
        printf "    max_freq         = %s MHz\n" "$(cat "$dir/max_freq")"
        printf "    cur_freq         = %s MHz\n" "$(cat "$dir/cur_freq")"
    done

    check_thermal
}

apply_boost() {
    info "Applying BOOST mode..."
    check_thermal

    # MSR 0x601: Increase PL1 power limit (bits 0-12)
    # Keep other bits unchanged, only modify the power limit field
    for ((i=0; i<CPU_COUNT; i++)); do
        local current new_val
        current=$(read_msr_safe "$MSR_POWER_CTL" "$i")
        # Clear bits 0-12, set to BOOST_VALUE_601
        new_val=$(printf "0x%x" $(( (current & ~BITMASK_601) | BOOST_VALUE_601 )))
        write_msr_safe "$MSR_POWER_CTL" "$new_val" "core" "$i"
    done

    # MSR 0x610: GPU ring/unslice frequency unlock
    for ((i=0; i<CPU_COUNT; i++)); do
        write_msr_safe "$MSR_GT_CTRL" "$GT_BOOST" "core" "$i"
    done

    # GPU min_freq = rp0_freq (max sustained)
    apply_gpu_freq "performance"

    info "Boost mode applied successfully"
}

apply_stock() {
    info "Reverting to STOCK mode..."
    check_thermal

    # Restore MSR 0x601 to original PL1
    for ((i=0; i<CPU_COUNT; i++)); do
        write_msr_safe "$MSR_POWER_CTL" "${ORIGINAL_MSR_601[i]}" "core" "$i"
    done

    # Restore MSR 0x610
    for ((i=0; i<CPU_COUNT; i++)); do
        write_msr_safe "$MSR_GT_CTRL" "${ORIGINAL_MSR_610[i]}" "core" "$i"
    done

    # GPU min_freq = rpe_freq (efficient)
    apply_gpu_freq "efficient"

    info "Stock mode restored successfully"
}

# Main - only run when executed directly, not when sourced
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    init_common

    case "$MODE" in
        start)
            apply_boost
            ;;
        end)
            apply_stock
            ;;
        status)
            show_status
            ;;
        *)
            show_usage
            exit 1
            ;;
    esac
fi