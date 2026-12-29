# Shortcuts for building and checking the game. Every command runs inside Docker (image from ./Dockerfile);
# nothing but Docker and make is needed on the host. CI runs the same targets.
# The name and id come from app.properties; the version from the latest release in CHANGELOG.md
# (override with APP_VERSION_NAME / APP_VERSION_CODE).

RUN ?= docker compose run --rm dev
# Run as the host user so files written to the project (dist/, .godot/) are yours.
export HOST_UID := $(shell id -u)
export HOST_GID := $(shell id -g)

ifndef STAMP
STAMP := $(shell date +%Y%m%d%H%M)
endif
DIST    ?= dist
H       := \#
prop     = $(shell sed -n 's/^$(1)=//p' app.properties)
# Apostrophes are dropped first: they would end the shell quoting.
slug     = $(shell printf '%s' '$(subst ',,$(1))' | sed 's/[^A-Za-z0-9]\+/-/g; s/^-//; s/-$$//' | tr 'A-Z' 'a-z')
VERSION  = $(or $(APP_VERSION_NAME),$(shell sed -n 's/^$(H)$(H) \[\([0-9][^]]*\)\].*/\1/p' CHANGELOG.md | head -n1),0.1.0)
SLUG     = $(call slug,$(call prop,APP_NAME))
FILE     = $(SLUG)-$(subst +,-,$(VERSION))
DEV_APK  = $(DIST)/$(FILE)-$(STAMP).apk
# Android dev builds (dev-android, emulator) carry versionName <version>-<stamp> and versionCode yyMMddHH (the full stamp does not
# fit Android's 32-bit versionCode). export.sh puts the normal version back in project.godot and the presets.
DEV_NAME = $(VERSION)-$(STAMP)
# (empty, so the release formula applies, when STAMP is not a 12-digit date).
DEV_CODE = $(shell printf '%s' '$(STAMP)' | grep -xE '[0-9]{12}' | cut -c3-10)
DEV_ENV  = APP_VERSION_NAME="$(DEV_NAME)" APP_VERSION_CODE=$(DEV_CODE)

.DEFAULT_GOAL := help
.PHONY: help linux-packages packs image shell import props icon check test smoke dev dev-android dev-linux dev-windows install emulator run release release-android release-linux release-windows keystore editor preview play clean ci tool tool-test model-test citygen-edit models models-review screenshots docs docs-serve docs-release

help: ## List the available targets
	@grep -E '^[a-zA-Z_-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-16s %s\n", $$1, $$2}'

image: ## Build the Docker images (once, and after Dockerfile changes)
	docker compose build

shell: ## Open a shell in the dev container
	$(RUN) bash

import: ## Import assets and refresh Godot's class cache (.godot/)
	$(RUN) scripts/import.sh

icon: ## Redraw the app icon (icon.svg, assets/icon/) after a name change
	$(RUN) python3 scripts/make_icon.py

props: ## Write app.properties and the CHANGELOG version into project.godot and export_presets.cfg
	$(RUN) python3 scripts/app_props.py --apply

check: ## Standard check: app.properties in sync, parse-check every script, unit tests, smoke test
	$(RUN) scripts/check.sh

test: ## Unit tests only (tests/unit/test_*.gd)
	$(RUN) scripts/godot_run.sh tests/run_tests.gd

smoke: ## Load the main scene headless for a few frames
	$(RUN) scripts/godot_run.sh tests/smoke.gd

dev: dev-android dev-linux dev-windows ## Debug builds for every platform in dist/

dev-android: ## Debug APK in dist/<game>-<version>-<YYYYMMDDHHmm>.apk (versionName <version>-<stamp>, versionCode yyMMddHH)
	$(DEV_ENV) $(RUN) scripts/export.sh Android "$(DEV_APK)" debug
	@echo "-> $(DEV_APK)"

dev-linux: ## Linux debug build in dist/
	$(RUN) scripts/export.sh Linux "$(DIST)/$(FILE)-linux.x86_64" debug

dev-windows: ## Windows debug build in dist/
	$(RUN) scripts/export.sh "Windows Desktop" "$(DIST)/$(FILE)-windows.exe" debug

packs: ## Zip every content pack of your local packs/ into dist/packs/ (docs/packs.md)
	$(RUN) python3 scripts/build_packs.py

install: ## Install the newest debug APK in dist/ on a phone (adb in the container)
	# Only dev builds (stamped names): the release and emulator APKs sit in the same folder.
	$(RUN) bash -c 'adb install -r "$$(ls -t $(DIST)/*.apk | grep -E -- "-[0-9]{12}\.apk$$" | head -n1)"'

emulator: ## Build the emulator APK (x86_64, OpenGL renderer) and install it on the running emulator
	$(DEV_ENV) $(RUN) scripts/export.sh "Android Emulator" "$(DIST)/$(FILE)-emulator.apk" debug
	$(RUN) adb install -r "$(DIST)/$(FILE)-emulator.apk"

run: ## Run the newest Linux build on the host
	"$$(ls -t $(DIST)/*-linux.x86_64 | head -n1)"

release: release-android release-linux release-windows ## Release builds for every platform in dist/ (Android needs signing, see README)

release-android: ## Signed release APK and AAB in dist/ (needs signing, see README)
	$(RUN) scripts/export.sh "Android Release" "$(DIST)/$(FILE).apk" release
	$(RUN) scripts/export.sh "Android AAB" "$(DIST)/$(FILE).aab" release

release-linux: ## Linux release build in dist/, plus its .tar.gz, .deb and .rpm
	$(RUN) scripts/export.sh Linux "$(DIST)/$(FILE)-linux.x86_64" release
	$(MAKE) linux-packages

linux-packages: ## .tar.gz, .deb and .rpm from the Linux build of this version in dist/
	$(RUN) scripts/package_linux.sh "$(DIST)/$(FILE)-linux.x86_64" "$(VERSION)"

release-windows: ## Windows release build in dist/
	$(RUN) scripts/export.sh "Windows Desktop" "$(DIST)/$(FILE)-windows.exe" release

keystore: ## Create release.keystore and keystore.env (both git-ignored; back them up)
	$(RUN) scripts/new_keystore.sh

editor: ## Open the Godot editor from the container on this X11 display (Linux)
	-xhost +SI:localuser:$$(id -un) >/dev/null
	docker compose run --rm editor

preview: ## Conversation preview tool (Godot window on this X11 display, Linux)
	-xhost +SI:localuser:$$(id -un) >/dev/null
	docker compose run --rm editor godot --path /workspace res://scenes/dialogue_preview.tscn

play: ## Play on the X11 display: make play ARGS="--mission=faro_1" (or --at=x,z; nothing is saved)
	-xhost +SI:localuser:$$(id -un) >/dev/null
	docker compose run --rm editor godot --path /workspace res://scenes/test_drive.tscn -- --city=$(or $(CITY),bruma) $(ARGS)

clean: ## Remove build outputs and Godot's cache
	rm -rf $(DIST) build .godot android

tool: ## Run the citygen tool: make tool ARGS="--help"
	docker compose run --rm tool python -m citygen $(ARGS)

citygen-edit: ## citygen editor on http://localhost:8765: make citygen-edit [CITY=bruma] [ROOT=packs/<pack>/cities] [MISSIONS=packs/<pack>/missions]
	docker compose run --rm --service-ports tool python -m citygen $(if $(ROOT),--root $(ROOT)) edit $(CITY) $(if $(MISSIONS),--missions $(MISSIONS)) --host 0.0.0.0

model-test: ## The model kit's own tests (Blender, its own image)
	$(MAKE) -C tools/modelkit test

tool-test: ## citygen tests (pytest)
	docker compose run --rm tool python -m pytest -q tools/citygen/tests

# Every model whose output is in the game's Comic 3D pack.
MODELS = $(shell grep -l 'models/comic3d' tools/modelkit/models/*/model.json | xargs -n1 dirname | xargs -n1 basename)

models: ## Build the Comic 3D model pack with Blender (tools/modelkit, its own image): models/comic3d/
	@for m in $(MODELS); do $(MAKE) -C tools/modelkit build MODEL=$$m || exit 1; done

models-review: ## Build it and render review sheets: Blender's in build/models/, the game's look in build/preview/
	@for m in $(MODELS); do $(MAKE) -C tools/modelkit review MODEL=$$m || exit 1; done
	$(RUN) scripts/model_preview.sh

screenshots: ## Retake the documentation's screenshots (docs/images/)
	$(RUN) scripts/screenshots.sh

# The documentation has its own image. release.yml installs tools/docs/requirements.txt instead: DOCS_RUN=
DOCS_RUN  ?= docker compose run --rm docs
DOCS_PORT ?= 8000
docs docs-serve docs-release: export APP_NAME := $(call prop,APP_NAME)

docs: ## Build the documentation site into build/docs-site, failing on broken links
	@mkdir -p build && touch build/.gdignore
	$(DOCS_RUN) mkdocs build --strict

docs-serve: ## Browse the documentation at http://127.0.0.1:8000, reloading on changes
	@mkdir -p build && touch build/.gdignore
	$(DOCS_RUN) mkdocs serve --dev-addr 127.0.0.1:$(DOCS_PORT)

docs-release: ## Publish the documentation of a release to gh-pages (CI does this): make docs-release VERSION=x.y.z
	$(DOCS_RUN) ./tools/docs/release.sh "$(VERSION)"

ci: check tool-test model-test dev linux-packages docs ## Everything CI runs
