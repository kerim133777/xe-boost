## Description
<!-- Clear description of what this PR does and why -->

## Type of Change
- [ ] Bug fix
- [ ] New feature
- [ ] Documentation update
- [ ] Refactoring (no functional changes)
- [ ] CI/CD improvement
- [ ] New hardware support
- [ ] Security improvement

## Hardware Tested
<!-- Required for any changes affecting MSR writes, GPU control, or thermal logic -->
| CPU | Kernel | Distro | Test Mode |
|-----|--------|--------|-----------|
| e.g. i5-1335U (model 186) | 6.12.0 | CachyOS | dry-run / live |

## Testing Checklist
- [ ] `make lint` passes (ShellCheck clean)
- [ ] `make test` passes (unit tests)
- [ ] `make dry-run` passes (logic validation)
- [ ] Manual `xe-boost-apply.sh status` output reviewed
- [ ] If hardware changes: tested on target CPU with thermal monitoring
- [ ] Config changes documented in `docs/configuration.md`
- [ ] CHANGELOG.md updated (Unreleased section)

## Safety Review (Required for MSR/thermal/hardware changes)
- [ ] No hardcoded MSR values added (all in config)
- [ ] All `wrmsr` calls have read-back verification
- [ ] No `wrmsr -a` usage (per-core/package scope only)
- [ ] Thermal guard checked before writes
- [ ] Rollback path exists (signal handlers, uninstall)
- [ ] Backup/restore logic tested

## Screenshots / Logs
<!-- Paste relevant `xe-boost-apply.sh status` before/after, journalctl output -->

## Related Issues
Closes #<!-- issue number -->

---

**By submitting this PR, I confirm I've tested on non-critical hardware and understand the hardware safety implications.**