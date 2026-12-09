# Troubleshooting Guide

## Quick Diagnostics

```bash
# 1. Check service status
systemctl status xe-boost-watcher

# 2. View logs
journalctl -u xe-boost-watcher --no-pager -n 50

# 3. Run status command
xe-boost-apply.sh status

# 4. Test dry-run
xe-boost-apply.sh start --dry-run
```

---

## Common Issues

### Service Won't Start

**Symptom:** `systemctl status xe-boost-watcher` shows failed

**Check logs:**
```bash
journalctl -u xe-boost-watcher -n 20
```

**Common causes:**

| Error | Cause | Fix |
|-------|-------|-----|
| `Unsupported CPU family` | CPU not in allowlist | Add model to `SUPPORTED_MODELS` in `/etc/xe-boost.conf` |
| `No Intel Xe GPU frequency control directories found` | Wrong GPU driver or no iGPU | Ensure `i915` loaded: `lsmod \| grep i915` |
| `Failed to load msr module` | Module not installed/blocked | `sudo modprobe msr`; check Secure Boot |
| `powerprofilesctl not found` | power-profiles-daemon not installed | `sudo pacman -S power-profiles-daemon` (or distro equivalent) |
| `Thermal guard triggered` | CPU too hot | Check cooling, lower `MAX_TEMP_C`, or wait for cooldown |

### "Command not found" After Install

**Cause:** `/usr/local/bin` not in PATH

**Fix:**
```bash
echo 'export PATH="/usr/local/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
# Or use full path: /usr/local/bin/xe-boost-apply.sh status
```

### MSR Write Fails / Verification Fails

**Symptom:** `wrmsr failed` or `MSR verification failed`

**Causes:**
- **Secure Boot enabled** — MSR writes blocked. Disable in BIOS or sign kernel modules.
- **Wrong MSR address** — Check `MSR_POWER_CTL`/`MSR_GT_CTRL` for your generation.
- **Wrong scope** — Some MSRs are per-package, not per-core. Edit `write_msr_safe` scope.
- **Hypervisor/Virtualization** — MSR access trapped. Run on bare metal.

### GPU Frequencies Don't Change

**Symptom:** `min_freq` stays same after `start`/`end`

**Check:**
```bash
# Verify freq directories
ls -la /sys/class/drm/card*/device/tile*/gt*/freq0/

# Check permissions (should be root:writable)
ls -la /sys/class/drm/card*/device/tile*/gt*/freq0/min_freq

# Manual test
cat /sys/class/drm/card0/device/tile0/gt0/freq0/rp0_freq | sudo tee /sys/class/drm/card0/device/tile0/gt0/freq0/min_freq
```

**Causes:**
- Wrong GPU tile index (multiple tiles, discrete GPU present)
- Kernel version doesn't expose freq control (need 6.6+)
- `i915` module parameter `enable_guc=3` required

### Power Profile Changes Not Detected

**Symptom:** `powerprofilesctl set performance` doesn't trigger boost

**Check:**
```bash
# Verify D-Bus destination
busctl list --no-legend | grep -E "PowerProfiles|UPower"

# Test monitor manually
gdbus monitor --system --dest net.hadess.PowerProfiles

# Check watcher logs
journalctl -u xe-boost-watcher -f
```

**Causes:**
- Wrong D-Bus destination (UPower vs power-profiles-daemon)
- `powerprofilesctl` not in PATH for service user
- D-Bus policy blocking monitor

### Temperatures Too High

**Immediate:**
```bash
# Force revert
sudo xe-boost-apply.sh end

# Check thermals
watch -n 1 'sensors; cat /sys/class/thermal/thermal_zone*/temp'
```

**Adjust:**
```bash
# Lower thermal limit
sudoedit /etc/xe-boost.conf
# MAX_TEMP_C=80
sudo systemctl restart xe-boost-watcher

# Reduce boost PL1
# BOOST_VALUE_601=0x1A0  # lower than 0x1C0
```

### System Instability / Crashes

**If system becomes unstable:**
1. **Hard reboot** (hold power button)
2. **Boot live USB** if needed
3. **Uninstall:** `sudo xe-boost-uninstall.sh` (restores stock MSRs)
4. **Check hardware** — run memtest, stress tests at stock

**Do not** continue using if unstable. Report with full hardware details.

---

## Debugging Tips

### Enable Debug Logging
```bash
# One-time
XE_BOOST_DEBUG=1 xe-boost-apply.sh status

# Persistent (edit service)
sudo systemctl edit xe-boost-watcher
# Add:
# [Service]
# Environment=XE_BOOST_DEBUG=1
sudo systemctl restart xe-boost-watcher
```

### Trace MSR Reads/Writes
```bash
# Watch what the script does
bash -x xe-boost-apply.sh start 2>&1 | head -100
```

### Check Current MSR Values
```bash
# Per core
for i in {0..7}; do sudo rdmsr -c $i 0x601; done
for i in {0..7}; do sudo rdmsr -c $i 0x610; done

# All cores
sudo rdmsr -a 0x601
sudo rdmsr -a 0x610
```

### Verify GPU Frequency Control
```bash
watch -n 1 'cat /sys/class/drm/card*/device/tile*/gt*/freq0/{min_freq,cur_freq,act_freq} 2>/dev/null'
```

---

## Getting Help

1. **Search existing issues** — GitHub Issues tab
2. **Run diagnostics** — Collect output from "Quick Diagnostics" above
3. **Open issue** — Use [Bug Report template](.github/ISSUE_TEMPLATE/bug_report.yml)
4. **Include:**
   - All diagnostic output
   - `xe-boost-apply.sh status`
   - `journalctl -u xe-boost-watcher --no-pager -n 100`
   - Hardware details (CPU, kernel, distro, laptop model)

---

## Emergency Recovery

If system won't boot after xe-boost changes:

1. **Boot parameter:** Add `module_blacklist=msr` to kernel cmdline (GRUB: press `e`, add to `linux` line)
2. **Live USB:** Boot Arch/Ubuntu live, chroot, run uninstall:
   ```bash
   mount /dev/nvme0n1p2 /mnt  # your root partition
   arch-chroot /mnt
   /usr/local/bin/xe-boost-uninstall.sh
   ```
3. **BIOS Reset:** Clear CMOS (removes any MSR persistence — MSRs don't persist across power cycles, but config might)

> **MSRs do not persist across reboots** — they reset to hardware defaults on cold boot. The service re-applies on startup. If you can boot, the service just won't start if config is wrong.