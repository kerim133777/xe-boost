# MSR Values by CPU Generation

Reference for known MSR layouts and values. **Verify on your hardware before use.**

## Legend
- **PL1** = Package Power Limit 1 (sustained power, Watts)
- **Units** = 1/8 Watt (Intel spec)
- **Stock** = OEM-programmed value at boot
- **Boost** = Suggested higher value for performance

---

## 12th Generation (Alder Lake) — Family 6, Models 154, 155

| Register | Bits | Field | Stock (Mobile) | Stock (Desktop) | Notes |
|----------|------|-------|----------------|-----------------|-------|
| 0x601 | 12:0 | PL1 Power Limit | 0x180 (48W) | 0x3E8 (125W) | Bits 63:13 = other controls |
| 0x601 | 31:16 | PL2 Power Limit | Varies | Varies | Short-term turbo |
| 0x610 | 63:0 | GT/Ring Control | `0x004281b800df8100` | `0x...` | Generation-specific |

**Mobile SKUs (U/P/H):** Typically 28W–45W PL1 stock
**Desktop SKUs (K/S):** Typically 65W–125W PL1 stock

### Suggested Boost Values (Mobile)
| SKU | Stock PL1 | Boost PL1 | STOCK_VALUE_601 | BOOST_VALUE_601 |
|-----|-----------|-----------|-----------------|-----------------|
| i5-1240P | 28W | 45W | 0x160 | 0x23C |
| i7-1260P | 28W | 52W | 0x160 | 0x2A0 |
| i5-1235U | 15W | 28W | 0xC0 | 0x160 |

---

## 13th Generation (Raptor Lake) — Family 6, Models 186–191

| Register | Bits | Field | Stock (Mobile) | Notes |
|----------|------|-------|----------------|-------|
| 0x601 | 12:0 | PL1 Power Limit | 0x180 (48W) | Same layout as Alder Lake |
| 0x610 | 63:0 | GT/Ring Control | `0x004281b800df8100` | Verified on i5-1335U |

### Verified Values (i5-1335U / Raptor Lake-P)

| Variable | Value | Meaning |
|----------|-------|---------|
| `STOCK_VALUE_601` | `0x180` | 48W PL1 |
| `BOOST_VALUE_601` | `0x1C0` | 56W PL1 (+8W) |
| `GT_STOCK` | `0x004281b800df8100` | Stock GPU config |
| `GT_BOOST` | `0x004201b800de8208` | Boost GPU config |

**GPU Frequencies (i5-1335U):**
- `rp0_freq` (max sustained): 1250 MHz
- `rpe_freq` (efficient): 300 MHz
- `rp1_freq` (turbo): 1300 MHz (if available)

### Other Raptor Lake Mobile SKUs (Estimated)

| SKU | Base PL1 | Suggested Boost | STOCK_VALUE_601 | BOOST_VALUE_601 |
|-----|----------|-----------------|-----------------|-----------------|
| i3-1315U | 15W | 25W | 0xC0 | 0x140 |
| i5-1335U | 28W | 38W | 0x160 | 0x1E0 |
| i7-1360P | 28W | 45W | 0x160 | 0x23C |
| i9-13900H | 45W | 65W | 0x23C | 0x338 |

> **Note:** GT values (`GT_STOCK`/`GT_BOOST`) likely same across Raptor Lake mobile. Verify with `rdmsr 0x610`.

---

## 14th Generation (Raptor Lake Refresh) — Family 6, Models 186–191

**Same silicon as 13th gen** — MSR layouts identical. Only microcode and default PL1 values may differ.

Use 13th gen values as starting point, verify stock with `rdmsr`.

---

## Core Ultra Series 1 (Meteor Lake) — Family 6, Models 190, 191

**Different architecture** — tile-based (Compute, GPU, SoC, IO tiles). MSR layout may differ significantly.

| Register | Known Info |
|----------|------------|
| 0x601 | May not exist or different layout |
| 0x610 | GPU now on separate tile (Xe LPG) |
| New MSRs | Tile-specific power/freq controls |

**Status:** 🟡 Untested. Need Intel SDM Vol 4 for Meteor Lake or hardware access.

### Finding Values on New Hardware

```bash
# 1. Dump all MSRs in range
for msr in {0x600..0x620}; do
  printf "MSR %04x: " $msr
  sudo rdmsr -a $msr 2>/dev/null | head -1
done

# 2. Compare stock vs performance profile
powerprofilesctl set performance
sudo rdmsr -a 0x601
sudo rdmsr -a 0x610
powerprofilesctl set balanced

# 3. Check GPU freq dirs
ls /sys/class/drm/card*/device/tile*/gt*/freq0/
cat /sys/class/drm/card*/device/tile*/gt*/freq0/{rp0_freq,rpe_freq,min_freq}
```

---

## Contributing New Values

If you've verified values for a new SKU:

1. Open a [Hardware Support issue](.github/ISSUE_TEMPLATE/hardware_support.yml)
2. Include `rdmsr` output for 0x601, 0x610 in both profiles
3. Include GPU freq directory contents
4. Test dry-run extensively
5. We'll add to this table and `xe-boost.conf` defaults

---

## References

- Intel SDM Volume 4: Model-Specific Registers
- `man 4 msr` — Linux MSR driver
- `msr-tools` package — `rdmsr`/`wrmsr` utilities
- kernel.org/doc/html/latest/admin-guide/pm/intel_pstate.html