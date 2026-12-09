# Changelog

All notable changes to this project will be documented in this format.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Comprehensive README with badges, architecture diagram, safety warnings
- CONTRIBUTING.md with MSR safety rules
- SECURITY.md with vulnerability reporting process
- GitHub Actions CI (ShellCheck, syntax, dry-run tests)
- Dependabot config for GitHub Actions updates
- Issue templates (bug, feature, hardware-support)
- PR template with hardware testing checklist
- Documentation site structure (mkdocs.yml)
- Configuration reference documentation
- MSR values reference by CPU generation
- Troubleshooting guide
- Makefile for common development tasks
- Bats unit test framework setup
- justfile alternative for task running

### Changed
- Refactored all scripts to use shared library (`xe-boost-common.sh`)
- Moved all tunable values to `/etc/xe-boost.conf`
- Added thermal guard (max 90°C default)
- Added dry-run mode (`--dry-run` flag)
- Added MSR read-back verification after every write
- Added per-core MSR scope (no more blind `wrmsr -a`)
- Added structured logging with levels
- Added CPU generation validation with allowlist
- Added graceful signal handling (SIGTERM/SIGINT/SIGHUP)
- Hardened systemd service (capabilities, no-new-privs, protect-*)
- Improved uninstall script with confirmation prompts

### Removed
- Hardcoded MSR bitmasks and values from scripts
- Fragile glob paths for GPU frequency directories
- `trap 'kill 0'` nuclear cleanup
- Silent error continuation

## [0.1.0] - 2024-12-09

### Added
- Initial implementation based on Gemini script
- Basic MSR 0x601/0x610 manipulation
- GPU frequency control (min_freq = rp0_freq/rpe_freq)
- power-profiles-daemon D-Bus integration
- Systemd service
- Basic install/uninstall scripts

---

## Versioning Policy

- **MAJOR**: Breaking config changes, MSR layout changes, removed features
- **MINOR**: New features, new CPU support, non-breaking config additions
- **PATCH**: Bug fixes, documentation, CI improvements, minor config defaults

## Release Process

1. Update `CHANGELOG.md` with release notes
2. Tag: `git tag -s vX.Y.Z -m "Release vX.Y.Z"`
3. Push tag: `git push origin vX.Y.Z`
4. GitHub Action builds release artifacts
5. Publish GitHub Release with notes