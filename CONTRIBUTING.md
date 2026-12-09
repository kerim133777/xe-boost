# Contributing to xe-boost

Thank you for contributing! This project deals with **hardware-level MSR manipulation** — safety and correctness are paramount.

## Before You Start

1. **Read the code** — understand the MSR safety model in `xe-boost-common.sh`
2. **Test on non-critical hardware** — never test on production systems
3. **Run the full test suite** — `make test` (lint + dry-run + unit tests)

## Development Setup

```bash
git clone https://github.com/kerim133777/xe-boost.git
cd xe-boost
make dev-setup  # Installs shellcheck, bats, etc.
```

## Code Standards

### Shell Scripts
- **ShellCheck clean** — `shellcheck *.sh` must pass
- **POSIX-compatible where possible** — bash 4+ features OK (`[[ ]]`, `local`, arrays)
- **Strict mode** — `set -euo pipefail` at top of every script
- **Functions over inline code** — reuse via `xe-boost-common.sh`
- **Structured logging** — use `log`, `info`, `warn`, `die`, `debug` from common lib

### MSR Safety Rules (NON-NEGOTIABLE)
1. **Never write MSRs without reading back and verifying**
2. **Never use `wrmsr -a` blindly** — use per-core/package scope
3. **Always backup original values before first write**
4. **Always provide rollback path** (signal handlers, uninstall)
5. **Thermal check before every write operation**

### Configuration
- **No hardcoded values in scripts** — everything in `/etc/xe-boost.conf`
- **Document every config option** with units and valid ranges
- **Validate config on load** — fail fast with clear messages

## Testing

### Required Before PR
```bash
# Lint
make lint

# Dry-run full cycle (no hardware writes)
make dry-run

# Unit tests (Bats)
make test

# Integration test (requires root, real hardware)
sudo make integration-test
```

### Test Matrix
| Test | Runs in CI | Requires Root | Requires Hardware |
|------|------------|---------------|-------------------|
| ShellCheck | ✅ | ❌ | ❌ |
| Syntax check | ✅ | ❌ | ❌ |
| Dry-run logic | ✅ | ❌ | ❌ |
| Unit tests | ✅ | ❌ | ❌ |
| Integration | ❌ | ✅ | ✅ |

## Pull Request Process

1. **Fork** → create feature branch (`feature/description`)
2. **Write tests** for new functionality
3. **Update docs** (README, config docs, changelog)
4. **Run full test suite** locally
5. **Open PR** with:
   - Clear description of what/why
   - Hardware tested on (CPU model, kernel version)
   - `make test` output
   - Screenshots of `xe-boost-apply.sh status` before/after (if visual)

## Reporting Issues

Use the issue templates. For hardware-specific issues, include:
```
- CPU: `cat /proc/cpuinfo | grep -E "^(model name|model|stepping|microcode)" | head -4`
- Kernel: `uname -r`
- Distro: `cat /etc/os-release`
- xe-boost-apply.sh status output (redacted if needed)
- journalctl -u xe-boost-watcher --no-pager -n 50
```

## Adding CPU Support

1. Add model to `SUPPORTED_MODELS` in `xe-boost.conf`
2. **Verify MSR layouts** for that generation (Intel SDM Vol 4)
3. Determine correct `STOCK_VALUE_601`, `BOOST_VALUE_601`, `GT_STOCK`, `GT_BOOST`
4. Test extensively with dry-run first
5. Document in `docs/msr-values.md`

## Code of Conduct

Be respectful. This project involves hardware safety — constructive criticism about correctness is welcome, dismissive attitudes are not.

## Questions?

Open a Discussion or issue with the `question` label.