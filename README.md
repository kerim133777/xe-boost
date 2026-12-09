# xe-boost

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![ShellCheck](https://github.com/kerim133777/xe-boost/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/kerim133777/xe-boost/actions/workflows/shellcheck.yml)
[![Release](https://github.com/kerim133777/xe-boost/actions/workflows/release.yml/badge.svg)](https://github.com/kerim133777/xe-boost/actions/workflows/release.yml)
[![Made with Bash](https://img.shields.io/badge/Made%20with-Bash-1f425f.svg)](https://www.gnu.org/software/bash/)

> **Safe, configurable Intel Xe GPU boost for Linux** — Unlock higher iGPU frequencies and power limits on Intel 12th–14th gen CPUs with thermal guards, dry-run mode, and automatic power-profile integration.

## ⚠️ Hardware Safety Warning

**This software writes CPU Model Specific Registers (MSRs) directly.** Incorrect values can cause:
- System instability, crashes, or data loss
- Overheating (bypassing Intel's thermal protection)
- Permanent CPU/iGPU degradation
- **Void your warranty**

**Requirements before use:**
- Test on a non-critical system first
- Have a recovery plan (live USB, SSH access, remote management)
- Monitor temperatures during initial testing
- Read and understand the [configuration](docs/configuration.md) for your specific CPU SKU

---

## Features

| Feature | Description |
|---------|-------------|
| 🛡️ **Thermal Guard** | Aborts if any thermal zone exceeds configurable threshold (default 90°C) |
| 🔍 **CPU Validation** | Detects generation/model, validates against allowlist before writing MSRs |
| ✅ **MSR Verification** | Reads back every write, verifies exact value match |
| 🧪 **Dry-Run Mode** | Test all operations without modifying hardware (`--dry-run`) |
| ⚙️ **Config-Driven** | All values in `/etc/xe-boost.conf` — no hardcoded magic numbers |
| 🔄 **Auto Rollback** | Restores original MSRs on service stop, uninstall, or signal |
| 📊 **Structured Logging** | systemd journal with levels (info/warn/err/debug) |
| 🔌 **Power Profile Integration** | Watches `power-profiles-daemon` via D-Bus, applies boost on "performance" |
| 📦 **Systemd Service** | Hardened unit (no-new-privs, minimal capabilities, restart policy) |
| 🗑️ **Clean Uninstall** | `xe-boost-uninstall.sh` removes everything + restores stock |

---

## Supported Hardware

| Generation | Codename | CPU Family | Models | Status |
|------------|----------|------------|--------|--------|
| 12th Gen | Alder Lake | 6 | 154, 155 | ✅ Tested |
| 13th Gen | Raptor Lake | 6 | 186–191 | ✅ Tested (i5-1335U) |
| 14th Gen | Raptor Lake Refresh | 6 | 186–191 | 🟡 Untested |
| Core Ultra | Meteor Lake | 6 | 190, 191 | 🟡 Untested |

**Your CPU:** Run `xe-boost-apply.sh status` to see detected family/model.

---

## Quick Start

### Option 1: Full Install (Multi-File, Systemd Service)
```bash
# Clone and install
git clone https://github.com/kerim133777/xe-boost.git
cd xe-boost
sudo ./install-xe-boost.sh
```

The installer:
1. Runs pre-flight checks (CPU, GPU, power-profiles-daemon)
2. Performs a **dry-run** to verify MSR values
3. Prompts for confirmation before writing anything
4. Installs scripts to `/usr/local/bin`, config to `/etc/xe-boost.conf`
5. Enables and starts the systemd service

### Option 2: Single-File Standalone
```bash
# Download and run directly (no install needed)
curl -fsSL https://raw.githubusercontent.com/kerim133777/xe-boost/master/xe-boost.sh -o xe-boost.sh
chmod +x xe-boost.sh

# Test with dry-run
./xe-boost.sh status --dry-run

# Install systemd service from single file
sudo ./xe-boost.sh install

# Manual control
sudo ./xe-boost.sh start    # Apply boost
sudo ./xe-boost.sh end      # Revert to stock
./xe-boost.sh status        # View current state
./xe-boost.sh watcher       # Run D-Bus monitor (service mode)
```

The single file `xe-boost.sh` contains **all features** (config, CPU detection, MSR safety, thermal guard, GPU freq control, watcher, install/uninstall) in one executable.

---

## Usage

### Manual Control (Multi-File Version)
```bash
# View current state (MSRs, GPU frequencies, temperatures)
xe-boost-apply.sh status

# Apply boost (higher PL1, max GPU freq)
sudo xe-boost-apply.sh start

# Revert to stock
sudo xe-boost-apply.sh end

# Test without writing MSRs
xe-boost-apply.sh start --dry-run
```

### Manual Control (Single-File Version)
```bash
# View current state
./xe-boost.sh status

# Apply boost (higher PL1, max GPU freq)
sudo ./xe-boost.sh start

# Revert to stock
sudo ./xe-boost.sh end

# Test without writing MSRs
./xe-boost.sh start --dry-run
```

### Automatic (via power profile)
```bash
# Switch to performance → boost applies automatically
powerprofilesctl set performance

# Switch back → stock restored automatically
powerprofilesctl set balanced
```

### Logs & Debugging
```bash
# Follow service logs (multi-file)
journalctl -u xe-boost-watcher -f

# Follow service logs (single-file service)
journalctl -u xe-boost -f

# Enable debug logging
XE_BOOST_DEBUG=1 xe-boost-apply.sh status
XE_BOOST_DEBUG=1 ./xe-boost.sh status
```

---

## Configuration

Edit `/etc/xe-boost.conf` (see [full docs](docs/configuration.md)):

```bash
# CPU models to allow (add yours if missing)
SUPPORTED_MODELS="154 155 186 187 188 189 190 191"

# MSR 0x601 PL1 power limit (1/8 Watt units)
# Stock: 24W = 0x180, Boost: 28W = 0x1C0 — VERIFY FOR YOUR SKU!
STOCK_VALUE_601=0x180
BOOST_VALUE_601=0x1C0

# MSR 0x610 GPU control (generation-specific!)
GT_STOCK=0x004281b800df8100
GT_BOOST=0x004201b800de8208

# Thermal guard
MAX_TEMP_C=90
```

> **Critical:** The default MSR values are for **Raptor Lake-P/U (13th gen mobile)**. They **will not work correctly** on other SKUs without modification. Check Intel's datasheet or use `msr-tools` to find your stock values.

---

## Uninstall

### Multi-File Version
```bash
sudo xe-boost-uninstall.sh
```

### Single-File Version
```bash
sudo ./xe-boost.sh uninstall
```

Both uninstallers:
- Stop/disable service
- Restore original MSR values
- Remove all installed files
- Optionally remove `msr` kernel module auto-load

---

## Documentation

- [Configuration Reference](docs/configuration.md)
- [MSR Values by CPU](docs/msr-values.md)
- [Troubleshooting](docs/troubleshooting.md)
- [Contributing](CONTRIBUTING.md)
- [Security Policy](SECURITY.md)
- [Changelog](CHANGELOG.md)

---

## How It Works

```
┌─────────────────────────────────────────────────────────────┐
│                    power-profiles-daemon                     │
│                      (powerprofilesctl)                      │
└──────────────────────────┬──────────────────────────────────┘
                           │ D-Bus: ActiveProfile changed
                           ▼
┌─────────────────────────────────────────────────────────────┐
│                    xe-boost-watcher.sh                       │
│  • Monitors D-Bus for profile changes                        │
│  • Calls xe-boost-apply.sh start/end                         │
└──────────────────────────┬──────────────────────────────────┘
                           │
           ┌───────────────┴───────────────┐
           ▼                               ▼
┌─────────────────────────┐   ┌─────────────────────────┐
│   MSR 0x601 (PL1)       │   │   MSR 0x610 (GT Ctrl)   │
│   Stock → Boost         │   │   Stock → Boost         │
└─────────────────────────┘   └─────────────────────────┘
           │                               │
           └───────────────┬───────────────┘
                           ▼
┌─────────────────────────────────────────────────────────────┐
│  GPU freq: min_freq = rp0_freq (max) ↔ rpe_freq (efficient) │
└─────────────────────────────────────────────────────────────┘
```

---

## License

MIT License — see [LICENSE](LICENSE) for details.

---

## Disclaimer

**This software is provided "as is", without warranty of any kind.** The authors are not responsible for any hardware damage, data loss, or system instability resulting from its use. You assume all risk.