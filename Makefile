SHELL := /bin/bash
VENV := .venv
VENV_PYTHON := $(VENV)/bin/python
ANSIBLE_PLAYBOOK := $(VENV)/bin/ansible-playbook
ANSIBLE_INVENTORY := $(VENV)/bin/ansible-inventory
CHECK_VENV = test -x "$(ANSIBLE_PLAYBOOK)" || { printf '%s\n' 'Project environment not found; run make install first' >&2; exit 2; }

# Prevent make from throwing errors on unknown targets/inventories
%::
	@:

.PHONY: configure install lab prep graph build post diagram

configure:
	@mkdir -p vars; \
	NAME="$${config:-main}"; \
	if [ ! -f vars/$$NAME.yml ]; then \
		cp vars/main.yml.example vars/$$NAME.yml; \
	fi; \
	nano vars/$$NAME.yml

# Only pass -K if we are not already root and sudo requires a password
# Never on macOS: Homebrew does not run under sudo
BECOME_FLAG := $(shell [ "$$(uname -s)" = Darwin ] || [ "$$(id -u)" -eq 0 ] || sudo -n true 2>/dev/null || echo "-K")

# On macOS the bootstrap installs Homebrew's Python when python3 is older than pyproject.toml asks for
# (the Xcode tools bring 3.9)
install:
	@set -e; \
	if [ "$$(uname -s)" = Darwin ] && ! command -v brew >/dev/null 2>&1; then \
		echo "Homebrew not found; install it from https://brew.sh, then run make install again" >&2; \
		exit 1; \
	fi; \
	if [ "$$(uname -s)" = Darwin ] && ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))' 2>/dev/null; then \
		brew install python; \
		PATH="$$(brew --prefix)/bin:$$PATH"; \
	fi; \
	if ! command -v python3 >/dev/null 2>&1; then \
		echo "Python 3.11 or newer is required; install it and run make install again" >&2; \
		exit 1; \
	fi; \
	if ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))'; then \
		echo "Python 3.11 or newer is required; install it and run make install again" >&2; \
		exit 1; \
	fi; \
	python3 -m venv "$(VENV)"; \
	"$(VENV_PYTHON)" -m pip install -e .; \
	"$(ANSIBLE_PLAYBOOK)" playbooks/install.yml $(BECOME_FLAG) $(args)

# Forward goals after the target and inventory as Ansible options.
ANSIBLE_ARGS_START = $(if $(filter install,$(firstword $(MAKECMDGOALS))),2,3)
args ?= $(wordlist $(ANSIBLE_ARGS_START),$(words $(MAKECMDGOALS)),$(MAKECMDGOALS))
INVENTORY = $(patsubst %.yml,%,$(word 2, $(MAKECMDGOALS)))
# Prefer inventories/ and fall back to inventories/priv/.
INVENTORY_FILE = $(firstword $(wildcard inventories/$(INVENTORY).yml inventories/priv/$(INVENTORY).yml))
CHECK_INVENTORY = test -n "$(INVENTORY)" && test -n "$(INVENTORY_FILE)" || { printf '%s\n' 'Inventory not found; use make <target> INVENTORY[.yml] (searched inventories/ and inventories/priv/)' >&2; exit 2; }
ANSIBLE_COMMON_ARGS = \
	$(if $(config),-e mainvars=$(config).yml) \
	$(if $(secrets),-e secrets=$(secrets).yml) \
	$(if $(datastore),-e lab_vm_datastore=$(datastore)) \
	$(if $(limit),-l $(limit))
ANSIBLE_MAIN_ARGS = $(ANSIBLE_COMMON_ARGS) \
	$(if $(state),-e state=$(state))

lab:
	@$(CHECK_VENV); \
	$(CHECK_INVENTORY); \
	$(ANSIBLE_PLAYBOOK) main.yml -i "$(INVENTORY_FILE)" $(ANSIBLE_MAIN_ARGS) $(args)

build:
	@$(CHECK_VENV); \
	$(CHECK_INVENTORY); \
	$(ANSIBLE_PLAYBOOK) main.yml -i "$(INVENTORY_FILE)" $(ANSIBLE_MAIN_ARGS) $(args)

prep:
	@$(CHECK_VENV); \
	$(CHECK_INVENTORY); \
	$(ANSIBLE_PLAYBOOK) playbooks/prep.yml -i "$(INVENTORY_FILE)" $(ANSIBLE_COMMON_ARGS) $(args)

post:
	@$(CHECK_VENV); \
	$(CHECK_INVENTORY); \
	$(ANSIBLE_PLAYBOOK) playbooks/post.yml -i "$(INVENTORY_FILE)" $(ANSIBLE_COMMON_ARGS) $(args)

graph:
	@$(CHECK_VENV); \
	$(CHECK_INVENTORY); \
	$(ANSIBLE_INVENTORY) --graph -i "$(INVENTORY_FILE)" $(if $(limit),-l $(limit))

diagram:
	@$(CHECK_VENV); \
	$(CHECK_INVENTORY); \
	INV="$(INVENTORY)"; \
	if [ ! -f "diagrams/$$INV.drawio" ] || [ "$(state)" = "force" ]; then \
		$(VENV_PYTHON) ./scripts/inv2drawio.py "$(INVENTORY_FILE)"; \
	fi; \
	if [ ! -f "diagrams/$$INV.png" ] || [ "$(state)" = "force" ]; then \
		./scripts/drawio2png.sh diagrams/$$INV.drawio; \
	fi

