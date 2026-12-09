# xe-boost justfile - Modern command runner (alternative to Make)
# Install: cargo install just

default: help

# Shell settings
set shell := ["bash", "-cu"]

# Variables
SCRIPTS = "install-xe-boost.sh xe-boost-apply.sh xe-boost-common.sh xe-boost-watcher.sh xe-boost-uninstall.sh"

# Helpers
_root := `if test $EUID -ne 0; then echo "sudo"; else echo ""; fi`

# --- Development ---

help:
	@echo "xe-boost Commands:"
	@echo "  just lint              # Run ShellCheck on all scripts"
	@echo "  just test              # Run unit tests (bats)"
	@echo "  just dry-run           # Validate logic in dry-run mode"
	@echo "  just install           # Install to system (requires root)"
	@echo "  just uninstall         # Remove from system (requires root)"
	@echo "  just dev-setup         # Install dev dependencies"
	@echo "  just release-check     # Full pre-release validation"
	@echo "  just status            # Show current xe-boost status"
	@echo "  just logs              # Follow service logs"
	@echo "  just edit-config       # Edit /etc/xe-boost.conf"
	@echo "  just restart           # Restart xe-boost-watcher service"

lint:
	shellcheck --version
	shellcheck -x {{SCRIPTS}}

test:
	bats tests/

dry-run:
	export DRY_RUN=true
	source ./xe-boost-common.sh
	init_common
	echo "✅ Config loaded, CPU detected: family=$CPU_FAMILY model=$CPU_MODEL"

integration-test:
	{{_root}} ./xe-boost-apply.sh start --dry-run
	{{_root}} ./xe-boost-apply.sh end --dry-run
	{{_root}} ./xe-boost-apply.sh status
	echo "✅ Integration test passed (dry-run)"

install:
	{{_root}} ./install-xe-boost.sh

uninstall:
	{{_root}} ./xe-boost-uninstall.sh

dev-setup:
	if which pacman > /dev/null; then
		sudo pacman -S --needed shellcheck bats-core
	elif which apt > /dev/null; then
		sudo apt-get update && sudo apt-get install -y shellcheck bats
	elif which dnf > /dev/null; then
		sudo dnf install -y ShellCheck bats
	fi
	echo "✅ Dev dependencies installed"

release-check: lint test dry-run
	grep -q "## \[Unreleased\]" CHANGELOG.md
	echo "✅ All pre-release checks passed"

# --- Runtime ---

status:
	xe-boost-apply.sh status

logs:
	journalctl -u xe-boost-watcher -f

edit-config:
	sudoedit /etc/xe-boost.conf

restart:
	sudo systemctl restart xe-boost-watcher

# --- Testing shortcuts ---

test-apply:
	xe-boost-apply.sh start --dry-run
	xe-boost-apply.sh end --dry-run
	xe-boost-apply.sh status

test-watcher:
	DRY_RUN=true timeout 5 xe-boost-watcher.sh || true

# --- Cleanup ---

clean:
	rm -rf bats-* .test-results coverage/
	find . -name "*.bak" -delete
	find . -name "*.orig" -delete