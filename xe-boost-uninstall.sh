#!/bin/bash
# xe-boost-uninstall.sh - Clean removal of xe-boost

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/xe-boost-common.sh"

confirm() {
    local prompt="$1"
    read -rp "$prompt [y/N] " -n 1
    echo
    [[ "$REPLY" =~ ^[Yy]$ ]]
}

main() {
    info "=== xe-boost Uninstaller ==="

    # Stop and disable service
    if systemctl is-active --quiet xe-boost-watcher 2>/dev/null; then
        info "Stopping xe-boost-watcher service..."
        systemctl stop xe-boost-watcher
    fi
    if systemctl is-enabled --quiet xe-boost-watcher 2>/dev/null; then
        info "Disabling xe-boost-watcher service..."
        systemctl disable xe-boost-watcher
    fi

    # Restore stock MSR values
    if confirm "Restore stock MSR values (revert GPU/CPU boost)?"; then
        init_common
        restore_msrs
        apply_gpu_freq "efficient"
        info "Stock values restored"
    fi

    # Remove files
    local files=(
        "/usr/local/bin/xe-boost-common.sh"
        "/usr/local/bin/xe-boost-apply.sh"
        "/usr/local/bin/xe-boost-watcher.sh"
        "/usr/local/bin/xe-boost-uninstall.sh"
        "/etc/xe-boost.conf"
        "/etc/systemd/system/xe-boost-watcher.service"
    )

    for file in "${files[@]}"; do
        if [[ -f "$file" ]]; then
            if confirm "Remove $file?"; then
                rm -f "$file"
                info "Removed $file"
            fi
        fi
    done

    # Reload systemd
    systemctl daemon-reload

    # Remove msr module from auto-load if we added it
    if [[ -f /etc/modules-load.d/msr.conf ]]; then
        if confirm "Remove /etc/modules-load.d/msr.conf?"; then
            rm -f /etc/modules-load.d/msr.conf
            info "Removed msr auto-load config"
        fi
    fi

    info "Uninstall complete. Reboot recommended."
}

main "$@"