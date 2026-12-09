# Usage Guide

## Manual Control

### `xe-boost-apply.sh`

Primary control script for applying/reverting boost settings.

```bash
xe-boost-apply.sh [start|end|status] [--dry-run]
```

| Command | Description |
|---------|-------------|
| `start` | Apply boost: higher PL1, max GPU frequency |
| `end` | Revert to stock: original PL1, efficient GPU frequency |
| `status` | Show current MSR values, GPU frequencies, temperatures |
| `--dry-run` | Simulate without writing MSRs (use with start/end) |

### Examples

```bash
# Check current state
xe-boost-apply.sh status

# Apply boost (requires root)
sudo xe-boost-apply.sh start

# Revert to stock (requires root)
sudo xe-boost-apply.sh end

# Test without hardware changes
xe-boost-apply.sh start --dry-run
xe-boost-apply.sh end --dry-run

# Debug output
XE_BOOST_DEBUG=1 xe-boost-apply.sh status
```

### Status Output

```
=== xe-boost Status ===
CPU: family=6 model=186 stepping=3
Cores: 12
Config: MSR_601=0x601 MSR_610=0x610
Values: stock_601=0x180 boost_601=0x1c0
        gt_stock=0x004281b800df8100 gt_boost=0x004201b800de8208
Thermal limit: 90°C

Current MSR values (per core):
  Core  0: 0x601=0x00420180  0x610=0x004281b800df8100
  Core  1: 0x601=0x00420180  0x610=0x004281b800df8100
  ...

GPU frequency domains:
  /sys/class/drm/card0/device/tile0/gt0/freq0:
    rp0_freq (max)   = 1250 MHz
    rpe_freq (eff)   = 300 MHz
    min_freq (curr)  = 1250 MHz
    max_freq         = 1250 MHz
    cur_freq         = 1250 MHz

Package temp: 65°C (limit: 90°C)
```

---

## Automatic Control (Power Profiles)

The `xe-boost-watcher` service monitors `power-profiles-daemon` and automatically applies settings:

| Power Profile | Action |
|---------------|--------|
| `performance` | Applies boost (`start`) |
| `balanced` | Reverts to stock (`end`) |
| `power-saver` | Reverts to stock (`end`) |

### Usage

```bash
# Switch to performance mode (boost applies automatically)
powerprofilesctl set performance

# Switch back to balanced (stock restored automatically)
powerprofilesctl set balanced

# Check current profile
powerprofilesctl get
```

### Desktop Integration

**GNOME / KDE / XFCE:** Use the system power profile selector in the system tray / settings.

**Command line:**
```bash
# List available profiles
powerprofilesctl list

# Set profile
powerprofilesctl set performance
```

---

## Logging

### View Service Logs

```bash
# Follow live logs
journalctl -u xe-boost-watcher -f

# Last 50 lines
journalctl -u xe-boost-watcher -n 50

# Since last boot
journalctl -u xe-boost-watcher -b

# Filter by level
journalctl -u xe-boost-watcher -p warning
```

### Log Levels

| Level | When |
|-------|------|
| `info` | Normal operations (profile changes, apply/revert) |
| `warning` | Non-fatal issues (config missing, thermal near limit) |
| `error` | Failures (MSR write failed, thermal exceeded) |
| `debug` | Detailed tracing (set `XE_BOOST_DEBUG=1`) |

### Example Log Output

```
Dec 09 11:30:15 hostname xe-boost[1234]: [info] Starting xe-boost watcher...
Dec 09 11:30:15 hostname xe-boost[1234]: [info] Detected CPU: family=6 model=186 stepping=3
Dec 09 11:30:15 hostname xe-boost[1234]: [info] Found 1 GPU frequency domain(s)
Dec 09 11:30:15 hostname xe-boost[1234]: [info] Monitoring D-Bus destination: net.hadess.PowerProfiles
Dec 09 11:30:15 hostname xe-boost[1234]: [info] Initial profile: balanced
Dec 09 11:30:15 hostname xe-boost[1234]: [info] Reverting to STOCK mode...
Dec 09 11:30:15 hostname xe-boost[1234]: [info] Stock mode restored successfully
Dec 09 11:35:22 hostname xe-boost[1234]: [info] Power profile changed: performance
Dec 09 11:35:22 hostname xe-boost[1234]: [info] Applying BOOST mode...
Dec 09 11:35:22 hostname xe-boost[1234]: [info] Boost mode applied successfully
```

---

## Debugging

### Enable Debug Mode

```bash
# One-time
XE_BOOST_DEBUG=1 xe-boost-apply.sh status

# Persistent for service
sudo systemctl edit xe-boost-watcher
# Add:
# [Service]
# Environment=XE_BOOST_DEBUG=1
sudo systemctl restart xe-boost-watcher
```

### Trace Script Execution

```bash
bash -x xe-boost-apply.sh start 2>&1 | head -50
```

### Monitor GPU Frequencies Live

```bash
watch -n 1 'cat /sys/class/drm/card*/device/tile*/gt*/freq0/{min_freq,cur_freq,act_freq} 2>/dev/null'
```

### Check MSR Values Directly

```bash
# Per core
for i in {0..11}; do sudo rdmsr -c $i 0x601; done
for i in {0..11}; do sudo rdmsr -c $i 0x610; done

# All cores
sudo rdmsr -a 0x601
sudo rdmsr -a 0x610
```

---

## Thermal Monitoring

### Check Temperatures

```bash
# All thermal zones
cat /sys/class/thermal/thermal_zone*/temp

# Via sensors (lm_sensors)
sensors

# Watch live
watch -n 1 'sensors; cat /sys/class/thermal/thermal_zone*/temp'
```

### Thermal Guard

The service automatically prevents MSR writes if any thermal zone exceeds `MAX_TEMP_C` (default 90°C). Adjust in `/etc/xe-boost.conf`:

```bash
MAX_TEMP_C=80  # Lower for laptops with poor cooling
```

---

## Benchmarking

### Before/After Comparison

```bash
# 1. Stock baseline
powerprofilesctl set balanced
sleep 5
# Run benchmark (e.g., glmark2, gpu-burn, your workload)

# 2. Boost mode
powerprofilesctl set performance
sleep 5
# Run same benchmark

# 3. Compare results
```

### Recommended Benchmarks

| Tool | Purpose |
|------|---------|
| `glmark2` | OpenGL performance |
| `gpu-burn` | GPU stress test |
| `intel_gpu_top` | Monitor GPU freq/usage live |
| `stress-ng --cpu` | CPU + iGPU combined load |
| Your actual workload | Most relevant |

---

## Common Workflows

### Gaming Session

```bash
# Set performance for gaming
powerprofilesctl set performance

# Play...

# Restore after
powerprofilesctl set balanced
```

### Compile / Build

```bash
# Boost for faster compilation
sudo xe-boost-apply.sh start
make -j$(nproc)
sudo xe-boost-apply.sh end
```

### Battery Life

```bash
# Ensure stock for maximum battery
powerprofilesctl set power-saver
# or
sudo xe-boost-apply.sh end
```

### Testing New Config

```bash
# 1. Edit config
sudoedit /etc/xe-boost.conf

# 2. Test dry-run
xe-boost-apply.sh start --dry-run
xe-boost-apply.sh end --dry-run

# 3. Apply for real
sudo xe-boost-apply.sh start

# 4. Monitor thermals
watch -n 1 sensors

# 5. Revert
sudo xe-boost-apply.sh end
```