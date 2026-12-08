SHELL := /bin/bash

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
	@if [ "$$(uname -s)" = Darwin ] && ! command -v brew >/dev/null 2>&1; then \
		echo "Homebrew not found; install it from https://brew.sh, then run make install again" >&2; \
		exit 1; \
	fi; \
	if ! command -v ansible-playbook >/dev/null 2>&1; then \
		echo "ansible-playbook not found; bootstrapping Python dependencies..."; \
		if [ "$$(uname -s)" = Darwin ] && ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))' 2>/dev/null; then \
			brew install python; \
			PATH="$$(brew --prefix)/bin:$$PATH"; \
		fi; \
		if ! python3 -m pip --version >/dev/null 2>&1; then \
			if command -v dnf >/dev/null 2>&1; then \
				$(SUDO) dnf install -y python3-pip; \
			elif command -v yum >/dev/null 2>&1; then \
				$(SUDO) yum install -y python3-pip; \
			elif command -v apt-get >/dev/null 2>&1; then \
				$(SUDO) apt-get update && $(SUDO) apt-get install -y python3-pip; \
			fi; \
		fi; \
		if [ -n "$$VIRTUAL_ENV" ]; then \
			python3 -m pip install -e .; \
		elif [ "$$(uname -s)" = Darwin ]; then \
			python3 -m pip install --user --break-system-packages -e .; \
			PATH="$$(python3 -m site --user-base)/bin:$$PATH"; \
		else \
			$(SUDO) python3 -m pip install -e .; \
		fi; \
	fi; \
	ansible-playbook playbooks/install.yml $(BECOME_FLAG) $(args)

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
	@$(CHECK_INVENTORY); \
	ansible-playbook main.yml -i "$(INVENTORY_FILE)" $(ANSIBLE_MAIN_ARGS) $(args)

build:
	@$(CHECK_INVENTORY); \
	ansible-playbook main.yml -i "$(INVENTORY_FILE)" $(ANSIBLE_MAIN_ARGS) $(args)

prep:
	@$(CHECK_INVENTORY); \
	ansible-playbook playbooks/prep.yml -i "$(INVENTORY_FILE)" $(ANSIBLE_COMMON_ARGS) $(args)

post:
	@$(CHECK_INVENTORY); \
	ansible-playbook playbooks/post.yml -i "$(INVENTORY_FILE)" $(ANSIBLE_COMMON_ARGS) $(args)

graph:
	@$(CHECK_INVENTORY); \
	ansible-inventory --graph -i "$(INVENTORY_FILE)" $(if $(limit),-l $(limit))

diagram:
	@$(CHECK_INVENTORY); \
	INV="$(INVENTORY)"; \
	if [ ! -f "diagrams/$$INV.drawio" ] || [ "$(state)" = "force" ]; then \
		./scripts/inv2drawio.py "$(INVENTORY_FILE)"; \
	fi; \
	if [ ! -f "diagrams/$$INV.png" ] || [ "$(state)" = "force" ]; then \
		./scripts/drawio2png.sh diagrams/$$INV.drawio; \
	fi

