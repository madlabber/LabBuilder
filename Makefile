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

install:
	@ansible-playbook playbooks/install.yml -K $(args)

# Forward goals after the target and inventory as Ansible options.
ANSIBLE_ARGS_START = $(if $(filter install,$(firstword $(MAKECMDGOALS))),2,3)
args ?= $(wordlist $(ANSIBLE_ARGS_START),$(words $(MAKECMDGOALS)),$(MAKECMDGOALS))
INVENTORY = $(patsubst %.yml,%,$(word 2, $(MAKECMDGOALS)))
# Prefer inventories/ and fall back to inventories/priv/.
INVENTORY_FILE = $(firstword $(wildcard inventories/$(INVENTORY).yml inventories/priv/$(INVENTORY).yml))
CHECK_INVENTORY = test -n "$(INVENTORY)" && test -n "$(INVENTORY_FILE)" || { printf '%s\n' 'Inventory not found; use make <target> INVENTORY[.yml] (searched inventories/ and inventories/priv/)' >&2; exit 2; }
ANSIBLE_LIMIT_ARGS = $(if $(limit),-l $(limit))
ANSIBLE_COMMON_ARGS = \
	$(if $(config),-e mainvars=$(config).yml) \
	$(if $(datastore),-e lab_vm_datastore=$(datastore)) \
	$(ANSIBLE_LIMIT_ARGS)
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
	ansible-inventory --graph -i "$(INVENTORY_FILE)" $(ANSIBLE_LIMIT_ARGS)

diagram:
	@$(CHECK_INVENTORY); \
	INV="$(INVENTORY)"; \
	if [ ! -f "diagrams/$$INV.drawio" ] || [ "$(state)" = "force" ]; then \
		./scripts/inv2drawio.py "$(INVENTORY_FILE)"; \
	fi; \
	if [ ! -f "diagrams/$$INV.png" ] || [ "$(state)" = "force" ]; then \
		./scripts/drawio2png.sh diagrams/$$INV.drawio; \
	fi

