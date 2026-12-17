# Theseus: build, run and test. `make` alone lists the targets.
# Needs macOS 27 and Xcode 27 or its Command Line Tools (xcode-select --install).

CONFIG ?= debug
APP    := build/Theseus.app
CLI    := .build/debug/Theseus
# Inputs for the targets below, e.g. make score RUN=runs/x REF=samples/reference/y.md
RUN    ?=
FILE   ?=
OUT    ?=
REF    ?=
ARGS   ?=
# Dev launches read the key from .env and skip the Keychain (a rebuilt app would be asked for access again).
ENVARG := $(if $(wildcard .env),--env-file "$(abspath .env)")

.DEFAULT_GOAL := help
.PHONY: help build app release run open library replay score icon clean

help: ## List the targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*## "} {printf "  make %-8s %s\n", $$1, $$2}'
	@echo
	@echo "  Variables: CONFIG=debug|release  RUN=<run dir>  FILE=<replay input>  OUT=<dir>  REF=<reference.md>  ARGS=\"<extra flags>\""

build: ## Compile (debug) and show errors; the CLI is .build/debug/Theseus
	swift build

app: ## Build build/Theseus.app (CONFIG=debug by default)
	swift build -c $(CONFIG)
	rm -rf build/Theseus.app
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp "$$(swift build -c $(CONFIG) --show-bin-path)/Theseus" $(APP)/Contents/MacOS/Theseus
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	@# Ad-hoc signature so macOS shows the microphone and speech prompts. It may ask again after a rebuild.
	codesign --force --sign - $(APP) >/dev/null
	@echo "Built $(APP)"

release: ## Build the app optimised
	$(MAKE) app CONFIG=release

run: app ## Build the app and open it
	open $(APP) --args $(ENVARG)

open: app ## Open a run folder in the app: make open RUN=runs/<dir>
	@test -n "$(RUN)" || (echo "Usage: make open RUN=runs/<dir>"; exit 2)
	open $(APP) --args --open "$(abspath $(RUN))" $(ENVARG)

library: app ## Open the app with runs/ as the session library
	open $(APP) --args --library "$(abspath runs)" $(ENVARG)

replay: build ## Replay a transcript or recording: make replay FILE=... [OUT=...] [ARGS=...]
	@test -n "$(FILE)" || (echo "Usage: make replay FILE=samples/sample-discussion.txt [OUT=runs/name] [ARGS=\"--proactivity eager\"]"; exit 2)
	$(CLI) replay "$(FILE)" $(if $(OUT),--out "$(OUT)") $(ARGS)

score: build ## Score a run's map: make score RUN=runs/<dir> REF=samples/reference/<clip>.md
	@test -n "$(RUN)" -a -n "$(REF)" || (echo "Usage: make score RUN=runs/<dir> REF=samples/reference/<clip>.md"; exit 2)
	$(CLI) score "$(RUN)" --reference "$(REF)" $(ARGS)

icon: ## Rebuild Resources/AppIcon.icns from Resources/Icon/AppIcon-1024.png
	bash Resources/Icon/make-icon.sh

clean: ## Remove build outputs (keeps runs/)
	rm -rf .build build
