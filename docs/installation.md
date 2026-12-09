# Installation

## Prerequisites

- **Linux kernel 6.6+** (for GPU frequency control via `i915`)
- **Intel CPU** (12th–14th gen, see [Supported Hardware](../index.md#supported-hardware))
- **Root access** (for MSR writes, systemd service)
- **power-profiles-daemon** (for automatic profile switching)
- **msr kernel module** (auto-loaded by installer)

### Install Dependencies

| Distribution | Command |
|--------------|---------|
| Arch / CachyOS | `sudo pacman -S power-profiles-daemon` |
| Fedora | `sudo dnf install power-profiles-daemon` |
| Ubuntu / Debian | `sudo apt install power-profiles-daemon` |
| openSUSE | `sudo zypper install power-profiles-daemon` |

Enable the daemon:
```bash
sudo systemctl enable --now power-profiles-daemon
```

---

## Install xe-boost

### Option 1: From Source (Recommended)

```bash
git clone https://github.com/kerim133777/xe-boost.git
cd xe-boost
sudo ./install-xe-boost.sh
```

### Option 2: From Release

```bash
# Download latest release
VERSION="v0.1.0"  # Check releases page
curl -L "https://github.com/kerim133777/xe-boost/releases/download/${VERSION}/xe-boost-${VERSION#v}.tar.gz" | tar xz
cd xe-boost-*
sudo ./install-xe-boost.sh
```

---

## What the Installer Does

1. **Pre-flight checks:**
   - Verifies Intel CPU with supported model
   - Checks for GPU frequency control directories (`/sys/class/drm/.../freq0`)
   - Verifies `power-profiles-daemon` is running
   - Loads `msr` kernel module

2. **Dry-run validation:**
   - Runs `xe-boost-apply.sh start --dry-run`
   - Runs `xe-boost-apply.sh end --dry-run`
   - Shows `xe-boost-apply.sh status` output
   - **Prompts for confirmation** before any real writes

3. **Installs files:**
   ```
   /usr/local/bin/xe-boost-common.sh      # Shared library
   /usr/local/bin/xe-boost-apply.sh       # Manual control
   /usr/local/bin/xe-boost-watcher.sh     # D-Bus monitor
   /usr/local/bin/xe-boost-uninstall.sh   # Clean removal
   /etc/xe-boost.conf                     # Configuration
   /etc/systemd/system/xe-boost-watcher.service
   ```

4. **Enables service:**
   ```bash
   systemctl daemon-reload
   systemctl enable --now xe-boost-watcher
   ```

---

## Post-Install Verification

```bash
# Check service status
systemctl status xe-boost-watcher

# View current state
xe-boost-apply.sh status

# Test automatic switching
powerprofilesctl set performance
xe-boost-apply.sh status  # Should show boost applied
powerprofilesctl set balanced
xe-boost-apply.sh status  # Should show stock restored
```

---

## Configuration

Edit `/etc/xe-boost.conf` to match your hardware:

```bash
sudoedit /etc/xe-boost.conf
sudo systemctl restart xe-boost-watcher
```

See [Configuration Reference](configuration.md) for all options.

**Critical:** Default MSR values are for **Raptor Lake-P/U (13th gen mobile)**. You **must** verify/update for your specific CPU SKU.

---

## Uninstall

```bash
sudo xe-boost-uninstall.sh
```

This will:
1. Stop and disable the systemd service
2. Restore original MSR values (stock)
3. Remove all installed files
4. Optionally remove `msr` module auto-load

---

## Troubleshooting Installation

| Issue | Solution |
|-------|----------|
| `msr` module won't load | Disable Secure Boot in BIOS, or sign kernel modules |
| `power-profiles-daemon` not found | Install package for your distro (see table above) |
| No GPU freq dirs | Ensure `i915` driver loaded: `lsmod \| grep i915` |
| Permission denied | Run installer with `sudo` |
| Service fails to start | Check `journalctl -u xe-boost-watcher -n 20` |

See [Troubleshooting](troubleshooting.md) for more.