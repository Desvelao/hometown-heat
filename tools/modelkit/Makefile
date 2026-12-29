# 3D models as code. Everything runs in Docker; only Docker and make are needed on the host.

RUN ?= docker compose run --rm blender
BLENDER = blender --background --factory-startup -noaudio --python-exit-code 1 --python
export HOST_UID := $(shell id -u)
export HOST_GID := $(shell id -g)

.DEFAULT_GOAL := help
.PHONY: help image shell new build review test need-model

help: ## List the available targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-8s %s\n", $$1, $$2}'

image: ## Build the Docker image (once, and after Dockerfile changes)
	docker compose build

shell: ## Open a shell in the container
	$(RUN) bash

need-model:
	@test -n "$(MODEL)" || { echo "usage: make <target> MODEL=<name>" >&2; exit 2; }

new: need-model ## New model from the example: make new MODEL=chair
	$(RUN) python3 kit/new.py "$(MODEL)"

build: need-model ## Build and check a model, export its .glb: make build MODEL=example
	$(RUN) $(BLENDER) kit/build.py -- "$(MODEL)"

review: build ## Build, then render the review sheets: make review MODEL=example
	$(RUN) bash -c '$(BLENDER) kit/render.py -- "$(MODEL)" && python3 kit/sheets.py "$(MODEL)"'

test: ## Build the example twice and check the kit's promises
	$(RUN) python3 tests/test_kit.py
