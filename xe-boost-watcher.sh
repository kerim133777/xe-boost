#!/bin/bash
# xe-boost-watcher.sh - D-Bus monitor for power profile changes
# Automatically applies boost/stock settings based on power-profiles-daemon profile

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/xe-boost-common.sh"

# === STATE ===
SHUTDOWN=false
APPLY_SCRIPT="$SCRIPT_DIR/xe-boost-apply.sh"

# === SIGNAL HANDLING ===
cleanup() {
    info "Shutdown signal received, cleaning up..."
    SHUTDOWN=true
    # Restore stock settings on exit
    if [[ "$DRY_RUN" != "true" ]]; then
        "$APPLY_SCRIPT" end || warn "Failed to restore stock settings on exit"
    fi
}

# === POWER PROFILE DETECTION ===
detect_dbus_dest() {
    # Try power-profiles-daemon first (newer)
    # shellcheck disable=SC2337  # grep -q in pipefail is safe here
    if busctl list --no-legend 2>/dev/null | grep -q "net.hadess.PowerProfiles"; then
        echo "net.hadess.PowerProfiles"
        return
    fi
    # Fallback to UPower (older)
    # shellcheck disable=SC2337  # grep -q in pipefail is safe here
    if busctl list --no-legend 2>/dev/null | grep -q "org.freedesktop.UPower.PowerProfiles"; then
        echo "org.freedesktop.UPower.PowerProfiles"
        return
    fi
    die "No power profile daemon found (tried power-profiles-daemon and UPower)"
}

get_current_profile() {
    powerprofilesctl get 2>/dev/null || echo "balanced"
}

apply_profile() {
    local profile="$1"
    info "Power profile changed: $profile"
    case "$profile" in
        performance)
            "$APPLY_SCRIPT" start
            ;;
        balanced|power-saver|*)
            "$APPLY_SCRIPT" end
            ;;
    esac
}

# === MAIN LOOP ===
main() {
    # Parse arguments
    if [[ "${1:-}" == "--dry-run" ]]; then
        DRY_RUN=true
        info "Running in DRY-RUN mode"
    fi

    trap cleanup SIGTERM SIGINT SIGHUP

    info "Starting xe-boost watcher..."

    init_common

    local dbus_dest
    dbus_dest=$(detect_dbus_dest)
    info "Monitoring D-Bus destination: $dbus_dest"

    # Wait for powerprofilesctl to be ready
    local retries=30
    while ! powerprofilesctl get >/dev/null 2>&1; do
        ((retries--)) || die "Timeout waiting for powerprofilesctl"
        sleep 1
    done

    # Apply initial profile
    local current_profile
    current_profile=$(get_current_profile)
    info "Initial profile: $current_profile"
    apply_profile "$current_profile"

    # Monitor D-Bus for profile changes
    info "Entering D-Bus monitor loop..."
    gdbus monitor --system --dest "$dbus_dest" | while IFS= read -r line; do
        if [[ "$SHUTDOWN" == "true" ]]; then
            break
        fi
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

# Only run main when executed directly, not when sourced
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi