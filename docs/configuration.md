# Configuration Reference

All tunable values live in `/etc/xe-boost.conf`. The installer creates a default; edit with `sudoedit /etc/xe-boost.conf` and restart the service:

```bash
sudo systemctl restart xe-boost-watcher
```

## CPU Support

| Variable | Default | Description |
|----------|---------|-------------|
| `SUPPORTED_FAMILIES` | `6` | CPU family (Intel = 6). Space-separated list. |
| `SUPPORTED_MODELS` | `154 155 186 187 188 189 190 191` | CPU model numbers (from `/proc/cpuinfo`). Add your model if missing. |

**To find your model:**
```bash
awk -F: '/^model\t/ {print $2; exit}' /proc/cpuinfo | xargs
```

## MSR Registers

| Variable | Default | Description |
|----------|---------|-------------|
| `MSR_POWER_CTL` | `0x601` | MSR address for package power limit (PL1) |
| `MSR_GT_CTRL` | `0x610` | MSR address for GPU/ring frequency control |
| `BITMASK_601` | `0x1FFF` | Bitmask for writable bits in MSR 0x601 (bits 0-12 = PL1) |

> **Warning:** Only change `MSR_POWER_CTL`/`MSR_GT_CTRL` if you've verified the register addresses for your CPU generation (Intel SDM Vol 4). Wrong addresses = system instability.

## Power Limit Values (MSR 0x601)

Values are in **1/8 Watt units** (Intel spec).

| Variable | Default | Formula | Example |
|----------|---------|---------|---------|
| `STOCK_VALUE_601` | `0x180` | `PL1_Watts * 8` | 24W → 192 → `0xC0` (but often `0x180` = 48W on mobile) |
| `BOOST_VALUE_601` | `0x1C0` | `PL1_Watts * 8` | 28W → 224 → `0xE0` (but often `0x1C0` = 56W) |

**Critical:** The defaults are for **Raptor Lake-P/U (13th gen mobile)**. Your OEM may program different stock values. Find yours:

```bash
# Read current MSR 0x601 (requires msr module)
sudo modprobe msr
sudo rdmsr -a 0x601
# Output like: 00420180 → PL1 = 0x180 & 0x1FFF = 384 → 48W
```

Then set `STOCK_VALUE_601` to that value, `BOOST_VALUE_601` to your desired boost.

## GPU Control Values (MSR 0x610)

**Generation-specific!** Do not copy between generations.

| Variable | Default (Raptor Lake) | Description |
|----------|----------------------|-------------|
| `GT_STOCK` | `0x004281b800df8100` | Stock GPU ring/unslice frequency config |
| `GT_BOOST` | `0x004201b800de8208` | Boost GPU ring/unslice frequency config |

To find yours:
```bash
# Read current value
sudo rdmsr -a 0x610
# Use that as GT_STOCK, then research boost value for your gen
```

## Thermal Safety

| Variable | Default | Description |
|----------|---------|-------------|
| `MAX_TEMP_C` | `90` | Abort all MSR writes if any thermal zone exceeds this (°C) |

Set lower (e.g., 80) for laptops with poor cooling. Set higher only with excellent cooling and monitoring.

## Debugging

| Variable | Default | Description |
|----------|---------|-------------|
| `XE_BOOST_DEBUG` | (unset) | Set to `1` in environment for debug logging |
| `DRY_RUN` | `false` | Set to `true` to test without writing MSRs |

```bash
# Enable debug for one command
XE_BOOST_DEBUG=1 xe-boost-apply.sh status

# Dry-run full cycle
DRY_RUN=true xe-boost-apply.sh start
DRY_RUN=true xe-boost-apply.sh end
```

## Example: Custom Config for Different SKU

```bash
# /etc/xe-boost.conf for Alder Lake (12th gen) desktop i5-12600K
SUPPORTED_MODELS="154 155"
MSR_POWER_CTL=0x601
MSR_GT_CTRL=0x610
BITMASK_601=0x1FFF
# Stock PL1 = 125W (0x3E8), Boost = 150W (0x4B0)
STOCK_VALUE_601=0x3E8
BOOST_VALUE_601=0x4B0
# GT values differ - research for Alder Lake desktop
GT_STOCK=0x...
GT_BOOST=0x...
MAX_TEMP_C=95
```

## Validation

On service start, the watcher validates:
1. CPU family/model in allowlist
2. All config variables present
3. MSR module loaded
4. GPU frequency directories exist
5. Thermal zones readable

Failure = service won't start (check `journalctl -u xe-boost-watcher`).