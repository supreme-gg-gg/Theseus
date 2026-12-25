# Theseus: build, run and test. `make` alone lists the targets.
# Needs macOS 27 and Xcode 27 or its Command Line Tools (xcode-select --install).

CONFIG ?= debug
# Named after the branch, e.g. "build/Theseus (my-branch).app", and plain "Theseus" on a clean main. Has spaces: quote it.
APP    := $(shell tools/build-label.sh path)
CLI    := .build/debug/Theseus
# Inputs for the targets below, e.g. make score RUN=runs/x REF=samples/reference/y.md
RUN    ?=
FILE   ?=
OUT    ?=
REF    ?=
ARGS   ?=
FEATURE ?=
NOTE   ?=
# Dev launches read the key from .env and skip the Keychain (a rebuilt app would be asked for access again).
ENVARG := $(if $(wildcard .env),--env-file "$(abspath .env)")

.DEFAULT_GOAL := help
.PHONY: help build test app apps release dmg run open library replay score ios ios-device test-ios test-replay test-live test-live-phone test-live-long test-report keep icon clean

help: ## List the targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*## "} {printf "  make %-15s %s\n", $$1, $$2}'
	@echo
	@echo "  Variables: CONFIG=debug|release  RUN=<run dir>  FILE=<replay input>  OUT=<dir>  REF=<reference.md>  ARGS=\"<extra flags>\""
	@echo "  Tests: FULL=1 adds the long scored benchmarks to test-replay; SPEED=1.5 for live tests. See DEVELOPER.md, Testing."

build: ## Compile (debug) and show errors; the CLI is .build/debug/Theseus
	swift build

test: ## Tier 0: free offline unit tests of the engine's rules (no model calls)
	swift test

app: ## Build the app into build/, named after the branch (CONFIG=debug by default)
	swift build -c $(CONFIG)
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp "$$(swift build -c $(CONFIG) --show-bin-path)/Theseus" "$(APP)/Contents/MacOS/Theseus"
	cp Resources/Info.plist "$(APP)/Contents/Info.plist"
	tools/build-label.sh stamp "$(APP)/Contents/Info.plist"
	cp Resources/AppIcon.icns "$(APP)/Contents/Resources/AppIcon.icns"
	@# Ad-hoc signature so macOS shows the microphone and speech prompts. It may ask again after a rebuild.
	codesign --force --sign - "$(APP)" >/dev/null
	@echo "Built $(APP)"

apps: ## List every copy of Theseus on this Mac and which are stale (ARGS=--trash moves the stale ones to the Trash)
	@python3 tools/app-copies.py $(ARGS)

release: ## Build the app optimised
	$(MAKE) app CONFIG=release

dmg: ## Pack a release DMG into dist/ as the Release workflow does: make dmg VERSION=0.6.0 (SIGN_IDENTITY=... to sign)
	tools/package-mac.sh $(or $(VERSION),0.0.0)

run: app ## Build the app and open it
	open "$(APP)" --args $(ENVARG)

open: app ## Open a run folder in the app: make open RUN=runs/<dir>
	@test -n "$(RUN)" || (echo "Usage: make open RUN=runs/<dir>"; exit 2)
	open "$(APP)" --args --open "$(abspath $(RUN))" $(ENVARG)

library: app ## Open the app with runs/ as the session library
	open "$(APP)" --args --library "$(abspath runs)" $(ENVARG)

replay: build ## Replay a transcript or recording: make replay FILE=... [OUT=...] [ARGS=...]
	@test -n "$(FILE)" || (echo "Usage: make replay FILE=samples/sample-discussion.txt [OUT=runs/name] [ARGS=\"--proactivity eager\"]"; exit 2)
	$(CLI) replay "$(FILE)" $(if $(OUT),--out "$(OUT)") $(ARGS)

score: build ## Score a run's map: make score RUN=runs/<dir> REF=samples/reference/<clip>.md
	@test -n "$(RUN)" -a -n "$(REF)" || (echo "Usage: make score RUN=runs/<dir> REF=samples/reference/<clip>.md"; exit 2)
	$(CLI) score "$(RUN)" --reference "$(REF)" $(ARGS)

# --- Testing tiers (DEVELOPER.md, "Testing"). Each writes one REPORT.md with pass/fail checks. ---
STAMP  := $(shell date +%Y%m%d-%H%M)
SPEED  ?= 1.5
FULL   ?=
IOS_DEVICE ?= iPhone 18 Pro
# Each test ends by copying its results to the shared media folder, if this Mac has one (see `make keep`).
KEEP := python3 tools/keep-media.py $(if $(FEATURE),--feature "$(FEATURE)")
SHORT_CLIP := samples/external/shapiro-destiny-israel-to-ukraine.txt

test-replay: build ## Tier 1: replay transcripts headless (~5 min, ~$0.30; FULL=1 adds scored benchmarks, ~45 min, ~$5)
	@test -f $(SHORT_CLIP) || (echo "Missing $(SHORT_CLIP): see DEVELOPER.md, Test inputs"; exit 2)
	$(CLI) replay samples/sample-discussion.txt --out runs/test-$(STAMP)/sample --quiet
	$(CLI) replay $(SHORT_CLIP) --out runs/test-$(STAMP)/shapiro-6min --quiet
ifneq ($(FULL),)
	$(CLI) replay samples/external/shapiro-destiny-35min.txt --out runs/test-$(STAMP)/shapiro-54min --quiet
	$(CLI) score runs/test-$(STAMP)/shapiro-54min --reference samples/reference/shapiro-destiny-35min.md
	$(CLI) replay samples/external/chomsky-foucault-full.txt --out runs/test-$(STAMP)/chomsky-full --quiet
	$(CLI) score runs/test-$(STAMP)/chomsky-full --reference samples/reference/chomsky-foucault-full.md
endif
	python3 tools/test-report.py runs/test-$(STAMP)/*/ --out runs/test-$(STAMP)/REPORT.md
	-@$(KEEP) runs/test-$(STAMP)

test-live: app ## Tier 2: 6-min clip at 1.5x through the mic path, recorded (~6 min, ~$0.20; needs BlackHole, sox)
	tools/fetch-clip.sh shapiro-6min 01:08:30 360
	tools/live-test.sh samples/external/audio/shapiro-6min.wav runs/test-live-$(STAMP) $(SPEED) 60
	-@$(KEEP) runs/test-live-$(STAMP)

test-live-phone: app ## Tier 2 with the iPhone's settings (short-chat profile) on the Mac's audio path (~6 min, ~$0.25)
	tools/fetch-clip.sh shapiro-6min 01:08:30 360
	PROFILE=short tools/live-test.sh samples/external/audio/shapiro-6min.wav runs/test-live-phone-$(STAMP) $(SPEED) 60
	-@$(KEEP) runs/test-live-phone-$(STAMP)

test-live-long: app ## Tier 3: 60-min clip at 1.5x through the mic path (~42 min, ~$1.50); before a release only
	tools/fetch-clip.sh shapiro-60min 00:20:00 3600
	tools/live-test.sh samples/external/audio/shapiro-60min.wav runs/test-live-long-$(STAMP) $(SPEED) 90
	-@$(KEEP) runs/test-live-long-$(STAMP)

ios: ## Build the iPhone app for the Simulator (iOS/Theseus.xcodeproj)
	xcodebuild -project iOS/Theseus.xcodeproj -scheme Theseus -destination "platform=iOS Simulator,name=$(IOS_DEVICE)" -derivedDataPath build/ios-dd $$(tools/build-label.sh xcode) build -quiet

ios-device: ## Build, install and open the app on an iPhone connected by cable (IPHONE=<UDID> if several)
	IPHONE="$(IPHONE)" DEVELOPMENT_TEAM="$(DEVELOPMENT_TEAM)" tools/ios-device.sh

test-ios: ## Tier 1b: replay a transcript through the iPhone app in the Simulator, with screenshots (~3 min, ~$0.20)
	tools/ios-sim.sh $(or $(FILE),samples/sample-discussion.txt) runs/test-ios-$(STAMP) $(or $(IOS_SPEED),2)
	-@$(KEEP) runs/test-ios-$(STAMP)

test-report: ## Rebuild a report: make test-report RUN=runs/<test dir>
	@test -n "$(RUN)" || (echo "Usage: make test-report RUN=runs/<dir>"; exit 2)
	python3 tools/test-report.py $(if $(wildcard $(RUN)/library),$(RUN),$(RUN)/*/) --out $(RUN)/REPORT.md

keep: ## Copy runs/ (or RUN=<dir>) to the shared media folder, which outlives the worktree: [FEATURE=<name>] [NOTE="..."]
	@$(KEEP) $(if $(NOTE),--note "$$NOTE") $(RUN)

icon: ## Rebuild Resources/AppIcon.icns from Resources/Icon/AppIcon-1024.png
	bash Resources/Icon/make-icon.sh

clean: ## Remove build outputs (keeps runs/)
	rm -rf .build build
