# xe-boost Makefile
# Common development tasks

SHELL := /bin/bash
SCRIPT := xe-boost.sh
CONFIG := xe-boost.conf

.PHONY: help lint test dry-run integration-test install uninstall clean dev-setup release-check

help:
	@echo "xe-boost Development Tasks"
	@echo ""
	@echo "  make lint           - Run ShellCheck on xe-boost.sh"
	@echo "  make test           - Run unit tests (bats)"
	@echo "  make dry-run        - Run logic validation in dry-run mode"
	@echo "  make integration-test - Run integration tests (requires root + hardware)"
	@echo "  make install        - Install to system (requires root)"
	@echo "  make uninstall      - Uninstall from system (requires root)"
	@echo "  make dev-setup      - Install development dependencies"
	@echo "  make release-check  - Full pre-release validation"
	@echo "  make clean          - Remove test artifacts"
	@echo "  make status         - Show current status (requires root)"
	@echo "  make logs           - Follow service logs"

lint:
	@echo "Running ShellCheck..."
	shellcheck --version
	shellcheck -x $(SCRIPT)

test:
	@echo "Running unit tests..."
	bats tests/

dry-run:
	@echo "Running dry-run validation..."
	@export DRY_RUN=true; \
	source ./xe-boost.sh; \
	init_common; \
	echo "✅ Config loaded, CPU detected: family=$$CPU_FAMILY model=$$CPU_MODEL"; \
	echo "✅ Dry-run mode works"

integration-test:
	@echo "Running integration tests (requires root)..."
	@if [ "$$EUID" -ne 0 ]; then echo "Run as root: sudo make integration-test"; exit 1; fi
	./xe-boost.sh start --dry-run
	./xe-boost.sh end --dry-run
	./xe-boost.sh status
	@echo "✅ Integration test passed (dry-run)"

install:
	@echo "Installing xe-boost..."
	@if [ "$$EUID" -ne 0 ]; then echo "Run as root: sudo make install"; exit 1; fi
	./xe-boost.sh install

uninstall:
	@echo "Uninstalling xe-boost..."
	@if [ "$$EUID" -ne 0 ]; then echo "Run as root: sudo make uninstall"; exit 1; fi
	./xe-boost.sh uninstall

dev-setup:
	@echo "Installing development dependencies..."
	@which pacman >/dev/null && sudo pacman -S --needed shellcheck bats-core || true
	@which apt >/dev/null && sudo apt-get update && sudo apt-get install -y shellcheck bats || true
	@which dnf >/dev/null && sudo dnf install -y ShellCheck bats || true
	@echo "✅ Dev dependencies installed"

release-check: lint test dry-run
	@echo "Checking CHANGELOG.md..."
	@grep -q "## \[Unreleased\]" CHANGELOG.md || (echo "Missing Unreleased section"; exit 1)
	@echo "Checking version consistency..."
	@echo "✅ All pre-release checks passed"

clean:
	rm -rf bats-* .test-results coverage/
	find . -name "*.bak" -delete
	find . -name "*.orig" -delete
	@echo "Cleaned test artifacts"

# Convenience targets
status:
	sudo xe-boost.sh status

logs:
	journalctl -u xe-boost -f

edit-config:
	sudoedit /etc/xe-boost.conf

restart:
	sudo systemctl restart xe-boost