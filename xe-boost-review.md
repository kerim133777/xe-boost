# Intel Xe GPU Boost Script - Security & Correctness Review

## ⚠️ CRITICAL WARNING
This script writes **Model Specific Registers (MSRs)** directly. Wrong values can:
- Cause immediate system instability/crashes
- Overheat CPU/iGPU (bypassing thermal protection)
- Permanently degrade hardware
- Void warranty

**Test on a non-critical system first. Have a recovery plan (live USB, remote access).**

---

## Original Script Analysis

### What it attempts to do:
1. Detect Intel GPU frequency control directories (`/sys/class/drm/card*/device/tile*/gt*/freq0`)
2. Read MSR 0x601 (power/performance control)
3. Calculate "stock" vs "boost" values for MSR 0x601
4. Write MSR 0x601 and 0x610 to unlock higher GPU frequencies
5. Set `min_freq = rp0_freq` (max performance) vs `min_freq = rpe_freq` (efficient)
6. Create a systemd service that watches `powerprofilesctl` and applies settings

### Issues Found:

| Severity | Issue | Impact |
|----------|-------|--------|
| **CRITICAL** | No CPU generation validation | MSR layouts differ per generation; 13th gen (Raptor Lake) ≠ 12th gen ≠ 14th gen ≠ Meteor Lake ≠ Arrow Lake |
| **CRITICAL** | Hardcoded MSR bitmask `0x1FFF` and values `0x180`/`0x1c0` | Only valid for specific SKUs; may write garbage on others |
| **CRITICAL** | No verification of `wrmsr` success | Silent failure leaves system in unknown state |
| **HIGH** | `wrmsr -a` writes to **ALL cores** | Some MSRs are per-package or per-die; `-a` may be wrong |
| **HIGH** | No thermal/power limit awareness | Bypasses Intel's built-in protection (PL1/PL2/Tau) |
| **HIGH** | `trap 'kill 0'` in watcher | Kills **entire process group** on exit - too aggressive |
| **MEDIUM** | Fragile glob `/sys/class/drm/card*/device/tile*/gt*/freq0` | Breaks on multi-GPU, different kernel versions, or discrete GPU present |
| **MEDIUM** | No logging/debugging | Impossible to diagnose failures |
| **MEDIUM** | Assumes `powerprofilesctl` exists and works | Not on all distros; systemd-inhibit may block |
| **MEDIUM** | No rollback/cleanup on uninstall | Leaves modified MSRs persistently |
| **LOW** | `rdmsr -0` outputs hex with leading zeros stripped | `16#$RAW_601` fails on values like `000001c0` |
| **LOW** | No `set -e` in generated scripts | Errors in generated scripts continue silently |

---

## CPU-Specific Context (Your i5-1335U / Raptor Lake-P)

| Register | Typical Use | Notes for Raptor Lake |
|----------|-------------|----------------------|
| **MSR 0x601** | `MSR_PKG_POWER_LIMIT` or `MSR_IA32_PERF_CTL` | Layout differs from Alder Lake; bits [14:0] = PL1 power limit (W) |
| **MSR 0x610** | `MSR_RING_RATIO_LIMIT` or `MSR_GT_PERF_STATUS` | GPU ring/unslice frequency control |

**Your GPU freq info:**
- `rp0_freq` (max sustained): 1250 MHz
- `rpe_freq` (efficient): 300 MHz
- Current `min_freq`: 1250 MHz (already at max!)

---

## Improved Version - Key Improvements

1. **CPU generation detection** - validates supported architectures
2. **MSR validation** - reads back after write, verifies expected bits changed
3. **Per-package MSR writes** - uses correct scope (package vs core)
4. **Thermal guard** - reads package temp, refuses if > 90°C
5. **Structured logging** - systemd journal with levels
6. **Safe process management** - no `kill 0`, proper signal handling
7. **Rollback capability** - stores original MSR values, restores on stop
8. **Configuration file** - not hardcoded values
9. **Dry-run mode** - test without writing MSRs
10. **Uninstall script** - clean removal

---

## Files in Improved Version

1. `/usr/local/bin/xe-boost-common.sh` - Shared functions, CPU detection, MSR safety
2. `/usr/local/bin/xe-boost-apply.sh` - Apply/restore GPU performance mode
3. `/usr/local/bin/xe-boost-watcher.sh` - D-Bus monitor with proper signal handling
4. `/etc/xe-boost.conf` - Configuration (tunable per system)
5. `/etc/systemd/system/xe-boost-watcher.service` - Systemd unit
6. `/usr/local/bin/xe-boost-uninstall.sh` - Clean removal