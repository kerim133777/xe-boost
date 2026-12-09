#!/bin/bash
# install-xe-boost.sh - Install Intel Xe GPU Boost with safety checks
# Run as root: sudo ./install-xe-boost.sh

set -euo pipefail

[[ $EUID -ne 0 ]] && { echo "Must run as root"; exit 1; }

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_BIN="/usr/local/bin"
INSTALL_ETC="/etc"
INSTALL_SYSTEMD="/etc/systemd/system"

FILES=(
    "xe-boost-common.sh:$INSTALL_BIN:755"
    "xe-boost-apply.sh:$INSTALL_BIN:755"
    "xe-boost-watcher.sh:$INSTALL_BIN:755"
    "xe-boost-uninstall.sh:$INSTALL_BIN:755"
    "xe-boost.conf:$INSTALL_ETC:644"
    "xe-boost-watcher.service:$INSTALL_SYSTEMD:644"
)

echo "=== Intel Xe GPU Boost Installer ==="
echo "Source: $SRC_DIR"
echo

# Verify source files exist
for entry in "${FILES[@]}"; do
    file="${entry%%:*}"
    [[ -f "$SRC_DIR/$file" ]] || { echo "Missing: $file"; exit 1; }
done

# Pre-flight checks
echo "Pre-flight checks..."

# Check CPU
if ! grep -q "GenuineIntel" /proc/cpuinfo; then
    echo "ERROR: Not an Intel CPU"
    exit 1
fi

model=$(awk -F: '/^model\t/ {print $2; exit}' /proc/cpuinfo | xargs)
echo "CPU model: $model"

# Check GPU freq dirs (search both class/drm and pci devices)
# shellcheck disable=SC2337  # grep -q in pipefail is safe here
if ! (find /sys/class/drm -maxdepth 4 -name "freq0" -type d 2>/dev/null; find /sys/devices/pci* -name "freq0" -type d 2>/dev/null) | grep -q .; then
    echo "ERROR: No Intel Xe GPU frequency control found"
    exit 1
fi
echo "GPU freq control: OK"

# Check power-profiles-daemon
if ! systemctl is-active --quiet power-profiles-daemon 2>/dev/null; then
    echo "WARNING: power-profiles-daemon not running"
    echo "  The watcher will wait for it to start"
fi

# Check msr module
# shellcheck disable=SC2337  # grep -q in pipefail is safe here
if ! lsmod | grep -q "^msr "; then
    echo "Loading MSR module..."
    modprobe msr
    echo "msr" > /etc/modules-load.d/msr.conf
fi

# Dry-run test
echo
echo "Running dry-run test..."
DRY_RUN=true "$SRC_DIR/xe-boost-apply.sh" start
DRY_RUN=true "$SRC_DIR/xe-boost-apply.sh" end
DRY_RUN=true "$SRC_DIR/xe-boost-apply.sh" status

# Confirm installation
echo
read -rp "Proceed with installation? [y/N] " -n 1
echo
[[ "$REPLY" =~ ^[Yy]$ ]] || { echo "Aborted"; exit 1; }

# Install files
echo "Installing files..."
for entry in "${FILES[@]}"; do
    file="${entry%%:*}"
    dest="${entry#*:}"
    dest="${dest%:*}"
    perms="${entry##*:}"
    cp "$SRC_DIR/$file" "$dest/"
    chmod "$perms" "$dest/$file"
    echo "  $dest/$file ($perms)"
done

# Reload and enable
systemctl daemon-reload
systemctl enable --now xe-boost-watcher

echo
echo "=== Installation Complete ==="
echo "Service status:"
systemctl status xe-boost-watcher --no-pager -l
echo
echo "Commands:"
echo "  xe-boost-apply.sh start|end|status    # Manual control"
echo "  xe-boost-apply.sh status              # View current state"
echo "  xe-boost-uninstall.sh                 # Remove everything"
echo "  journalctl -u xe-boost-watcher -f     # View logs"
echo
echo "Config: /etc/xe-boost.conf (edit then restart service)"