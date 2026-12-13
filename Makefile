SHELL := /bin/bash
VENV := .venv
VENV_PYTHON := $(VENV)/bin/python
ANSIBLE_PLAYBOOK := $(VENV)/bin/ansible-playbook
ANSIBLE_INVENTORY := $(VENV)/bin/ansible-inventory
# The Python versions ansible-core 2.19 runs on (pyproject.toml)
PYTHON_OK := -c 'import sys; sys.exit(not (3, 11) <= sys.version_info[:2] <= (3, 13))'
CHECK_VENV = test -x "$(ANSIBLE_PLAYBOOK)" || { printf '%s\n' 'Project environment not found; run make install first' >&2; exit 2; }

# Prevent make from throwing errors on unknown targets/inventories
%::
	@:

.PHONY: configure install lab check prep graph build post diagram

configure:
	@mkdir -p vars; \
	NAME="$${config:-main}"; \
	if [ ! -f vars/secrets.yml ]; then cp vars/secrets.yml.example vars/secrets.yml; fi; \
	if [ ! -f vars/$$NAME.yml ];  then cp vars/main.yml.example    vars/$$NAME.yml; fi; \
	nano vars/$$NAME.yml

# Ask for the become password on non-root systems; a cached sudo credential can expire during setup.
# Never on macOS: Homebrew does not run under sudo
BECOME_FLAG := $(shell [ "$$(uname -s)" = Darwin ] || [ "$$(id -u)" -eq 0 ] || echo "-K")

install:
	@set -e; \
	PYTHON=python3; \
	if ! "$$PYTHON" $(PYTHON_OK) 2>/dev/null; then \
		if command -v python3.13 >/dev/null 2>&1; then \
			PYTHON=python3.13; \
		elif command -v python3.12 >/dev/null 2>&1; then \
			PYTHON=python3.12; \
		elif command -v python3.11 >/dev/null 2>&1; then \
			PYTHON=python3.11; \
		elif [ "$$(uname -s)" = Darwin ]; then \
			if ! command -v brew >/dev/null 2>&1; then \
				echo "Homebrew not found; install it from https://brew.sh, then run make install again" >&2; \
				exit 1; \
			fi; \
			brew install python@3.11; \
			PYTHON="$$(brew --prefix python@3.11)/bin/python3.11"; \
		elif command -v apt-get >/dev/null 2>&1; then \
			if [ "$$(id -u)" -eq 0 ]; then SUDO=; else SUDO=sudo; fi; \
			$$SUDO apt-get update; \
			$$SUDO apt-get install -y python3.11 python3.11-venv; \
			PYTHON=python3.11; \
		elif command -v dnf >/dev/null 2>&1 || command -v yum >/dev/null 2>&1; then \
			if [ "$$(id -u)" -eq 0 ]; then SUDO=; else SUDO=sudo; fi; \
			if command -v dnf >/dev/null 2>&1; then PKG_MANAGER=dnf; else PKG_MANAGER=yum; fi; \
			$$SUDO $$PKG_MANAGER install -y python3.11; \
			PYTHON=python3.11; \
		else \
			echo "Python 3.11 to 3.13 is required; install it with your system package manager and run make install again" >&2; \
			exit 1; \
		fi; \
	fi; \
	if ! "$$PYTHON" $(PYTHON_OK); then \
		echo "Python 3.11 to 3.13 is required; install it and run make install again" >&2; \
		exit 1; \
	fi; \
	if [ -x "$(VENV_PYTHON)" ] && ! "$(VENV_PYTHON)" $(PYTHON_OK) 2>/dev/null; then \
		echo "$(VENV) has a Python that ansible-core 2.19 does not run on; making it again with $$PYTHON"; \
		rm -rf "$(VENV)"; \
	fi; \
	"$$PYTHON" -m venv "$(VENV)"; \
	"$(VENV_PYTHON)" -m pip install -e .; \
	PATH="$(CURDIR)/$(VENV)/bin:$$PATH" "$(ANSIBLE_PLAYBOOK)" playbooks/install.yml $(BECOME_FLAG) $(args)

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
	if [ "$$(uname -s)" = Darwin ]; then \
	  export OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES;  \
	  export no_proxy="*"; \
	fi; \
	$(ANSIBLE_PLAYBOOK) main.yml -i "$(INVENTORY_FILE)" $(ANSIBLE_MAIN_ARGS) $(args)

build:
	@$(CHECK_VENV); \
	$(CHECK_INVENTORY); \
	if [ "$$(uname -s)" = Darwin ]; then \
	  export OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES;  \
	  export no_proxy="*"; \
	fi; \
	$(ANSIBLE_PLAYBOOK) main.yml -i "$(INVENTORY_FILE)" $(ANSIBLE_MAIN_ARGS) $(args)

check:
	@$(CHECK_VENV); \
	$(CHECK_INVENTORY); \
	if [ "$$(uname -s)" = Darwin ]; then \
	  export OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES;  \
	  export no_proxy="*"; \
	fi; \
	$(ANSIBLE_PLAYBOOK) check.yml -i "$(INVENTORY_FILE)" $(ANSIBLE_COMMON_ARGS) $(args)

prep:
	@$(CHECK_VENV); \
	$(CHECK_INVENTORY); \
	if [ "$$(uname -s)" = Darwin ]; then \
	  export OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES;  \
	  export no_proxy="*"; \
	fi; \
	$(ANSIBLE_PLAYBOOK) playbooks/prep.yml -i "$(INVENTORY_FILE)" $(ANSIBLE_COMMON_ARGS) $(args)

post:
	@$(CHECK_VENV); \
	$(CHECK_INVENTORY); \
	if [ "$$(uname -s)" = Darwin ]; then \
	  export OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES;  \
	  export no_proxy="*"; \
	fi; \
	$(ANSIBLE_PLAYBOOK) playbooks/post.yml -i "$(INVENTORY_FILE)" $(ANSIBLE_COMMON_ARGS) $(args)

graph:
	@$(CHECK_VENV); \
	$(CHECK_INVENTORY); \
	if [ "$$(uname -s)" = Darwin ]; then \
	  export OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES;  \
	  export no_proxy="*"; \
	fi; \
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

