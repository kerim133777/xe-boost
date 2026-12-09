# xe-boost

**Safe, configurable Intel Xe GPU boost for Linux** — Unlock higher iGPU frequencies and power limits on Intel 12th–14th gen CPUs with thermal guards, dry-run mode, and automatic power-profile integration.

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
- Read and understand the [Configuration](configuration.md) for your specific CPU SKU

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

## Quick Start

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

---

## Usage

### Manual Control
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

### Automatic (via power profile)
```bash
# Switch to performance → boost applies automatically
powerprofilesctl set performance

# Switch back → stock restored automatically
powerprofilesctl set balanced
```

### Logs & Debugging
```bash
# Follow service logs
journalctl -u xe-boost-watcher -f

# Enable debug logging
XE_BOOST_DEBUG=1 xe-boost-apply.sh status
```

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

## Documentation

- [Installation](installation.md)
- [Usage](usage.md)
- [Configuration Reference](configuration.md)
- [MSR Values by CPU](msr-values.md)
- [Troubleshooting](troubleshooting.md)
- [Contributing](../CONTRIBUTING.md)
- [Security Policy](../SECURITY.md)
- [Changelog](../CHANGELOG.md)

---

## License

MIT License — see [LICENSE](../LICENSE) for details.

---

## Disclaimer

**This software is provided "as is", without warranty of any kind.** The authors are not responsible for any hardware damage, data loss, or system instability resulting from its use. You assume all risk.