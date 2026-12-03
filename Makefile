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
	@ansible-playbook playbooks/install-requirements.yml -K

lab:
	@INV="$(word 2, $(MAKECMDGOALS))"; \
	[ -z "$$INV" ] && INV="$(firstword $(MAKECMDGOALS))"; \
	[ "$$INV" = "lab" ] && INV="$(word 2, $(MAKECMDGOALS))"; \
	EXTRA_ARGS=""; \
	if [ -n "$(config)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -e mainvars=$(config).yml"; \
	fi; \
	if [ -n "$(datastore)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -e lab_vm_datastore=$(datastore)"; \
	fi; \
	if [ -n "$(limit)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -l $(limit)"; \
	fi; \
	if [ -n "$(state)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -e state=$(state)"; \
	fi; \
	ansible-playbook main.yml -i inventories/$$INV.yml $$EXTRA_ARGS

build:
	@INV="$(word 2, $(MAKECMDGOALS))"; \
	[ -z "$$INV" ] && INV="$(firstword $(MAKECMDGOALS))"; \
	[ "$$INV" = "lab" ] && INV="$(word 2, $(MAKECMDGOALS))"; \
	EXTRA_ARGS=""; \
	if [ -n "$(config)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -e mainvars=$(config).yml"; \
	fi; \
	if [ -n "$(datastore)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -e lab_vm_datastore=$(datastore)"; \
	fi; \
	if [ -n "$(limit)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -l $(limit)"; \
	fi; \
	if [ -n "$(state)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -e state=$(state)"; \
	fi; \
	ansible-playbook main.yml -i inventories/$$INV.yml $$EXTRA_ARGS

prep:
	@INV="$(word 2, $(MAKECMDGOALS))"; \
	[ -z "$$INV" ] && INV="$(firstword $(MAKECMDGOALS))"; \
	[ "$$INV" = "prep" ] && INV="$(word 2, $(MAKECMDGOALS))"; \
	EXTRA_ARGS=""; \
	if [ -n "$(config)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -e mainvars=$(config).yml"; \
	fi; \
	if [ -n "$(datastore)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -e lab_vm_datastore=$(datastore)"; \
	fi; \
	if [ -n "$(limit)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -l $(limit)"; \
	fi; \
	ansible-playbook playbooks/prep.yml -i inventories/$$INV.yml $$EXTRA_ARGS

post:
	@INV="$(word 2, $(MAKECMDGOALS))"; \
	[ -z "$$INV" ] && INV="$(firstword $(MAKECMDGOALS))"; \
	[ "$$INV" = "prep" ] && INV="$(word 2, $(MAKECMDGOALS))"; \
	EXTRA_ARGS=""; \
	if [ -n "$(config)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -e mainvars=$(config).yml"; \
	fi; \
	if [ -n "$(datastore)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -e lab_vm_datastore=$(datastore)"; \
	fi; \
	if [ -n "$(limit)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -l $(limit)"; \
	fi; \
	ansible-playbook playbooks/post.yml -i inventories/$$INV.yml $$EXTRA_ARGS

graph:
	@INV="$(word 2, $(MAKECMDGOALS))"; \
	[ -z "$$INV" ] && INV="$(firstword $(MAKECMDGOALS))"; \
	[ "$$INV" = "graph" ] && INV="$(word 2, $(MAKECMDGOALS))"; \
	EXTRA_ARGS=""; \
	if [ -n "$(limit)" ]; then \
		EXTRA_ARGS="$$EXTRA_ARGS -l $(limit)"; \
	fi; \
	ansible-inventory --graph -i inventories/$$INV.yml $$EXTRA_ARGS

diagram:
	@INV="$(word 2, $(MAKECMDGOALS))"; \
	[ -z "$$INV" ] && INV="$(firstword $(MAKECMDGOALS))"; \
	[ "$$INV" = "diagram" ] && INV="$(word 2, $(MAKECMDGOALS))"; \
	if [ ! -f "diagrams/$$INV.drawio" ] || [ "$(state)" = "force" ]; then \
		./scripts/inv2drawio.py inventories/$$INV.yml; \
	fi; \
	if [ ! -f "diagrams/$$INV.png" ] || [ "$(state)" = "force" ]; then \
		./scripts/drawio2png.sh diagrams/$$INV.drawio; \
	fi

