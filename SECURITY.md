# Security Policy

## Reporting a Vulnerability

**Do not open public issues for security vulnerabilities.**

Email: **security@xe-boost.example.com** (or use GitHub Security Advisories)

Include:
- Description of the vulnerability
- Steps to reproduce
- Affected versions
- Potential impact (hardware damage, privilege escalation, etc.)
- Suggested fix (if any)

We aim to respond within 48 hours and release a fix within 7 days for critical issues.

## Threat Model

This software operates at **ring 0** (kernel level) via MSR writes. The threat model includes:

| Threat | Mitigation |
|--------|------------|
| Malicious config values | Root-only config file (644, root:root), validation on load |
| MSR write corruption | Read-back verification, bitmask restrictions |
| Thermal runaway | Thermal guard checks before every write |
| Persistent malicious state | Rollback on service stop, uninstall restores stock |
| Supply chain | Signed releases, reproducible builds, pinned dependencies |
| Unauthorized access | systemd hardening (NoNewPrivileges, minimal capabilities) |

## Secure Configuration

- Config file: `/etc/xe-boost.conf` — **must be root-owned, 644**
- Scripts: `/usr/local/bin/xe-boost-*` — **root-owned, 755**
- systemd service: Runs as root with `CAP_SYS_RAWIO` only
- MSR module: Loaded at boot via `/etc/modules-load.d/msr.conf`

## Verifying Integrity

```bash
# Verify installed files match release
curl -sL https://github.com/kerim133777/xe-boost/releases/download/vX.Y.Z/sha256sums.txt | sha256sum -c

# Verify git tags are signed
git tag -v vX.Y.Z
```

## Supported Versions

| Version | Supported |
|---------|-----------|
| 0.1.x   | ✅ Current |
| < 0.1   | ❌ No support |

## Hardware Safety Disclosure

**This software intentionally bypasses CPU power/thermal limits.** This is a feature, not a vulnerability. However:

- Misconfiguration can cause hardware damage
- No software can fully protect against user error at this level
- Always test with `--dry-run` first
- Monitor temperatures during initial use

## Acknowledgements

Security researchers who responsibly disclose issues will be credited in releases (with permission).