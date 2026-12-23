# Copyright © 2026 Michael Shields
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

.DEFAULT_GOAL := project

# package.json pins Bun as its platform builds. Recipes run this machine's as
# $(BUN) because GNU Make 3.81, which macOS ships, finds a recipe's command on
# the PATH it started with; the scripts that recipes run get the exported PATH.
BUN_BUILD := bun-$(shell uname -sm | LC_ALL=C tr 'A-Z ' 'a-z-' | sed 's/arm64/aarch64/; s/x86_64/x64/')
BUN := $(CURDIR)/node_modules/@oven/$(BUN_BUILD)/bin/bun
BUN_VERSION := $(or $(shell sed -n 's/.*"@oven\/$(BUN_BUILD)":[[:space:]]*"\([^"]*\)".*/\1/p' package.json),none)
export PATH := $(dir $(BUN)):$(PATH)

# Every target that runs Bun depends on bun-install, which runs on every make:
# bun install finds what is out of date and changes nothing otherwise. bun.lock
# is a prerequisite because, with no lockfile, bun install --frozen-lockfile
# installs whatever it resolves and succeeds. CI bootstraps from packageManager,
# so it must equal the pinned version. The install runs the pinned build when it
# is current and otherwise a Bun from outside node_modules, since the build it
# replaces may be broken or too old to read bun.lock. Its report goes to stderr
# so that stdout carries only the output of the targets that depend on it. bun
# install only warns when a download fails and keeps an older build, so the
# version is checked afterwards. The recipe deletes nothing in node_modules,
# since another make's install may be writing the build.
.PHONY: bun-install
bun-install: bun.lock
	@grep -q '"packageManager":[[:space:]]*"bun@$(BUN_VERSION)"' package.json || { echo "package.json must pin @oven/$(BUN_BUILD) and set packageManager to bun@ that version." >&2; exit 1; }
	@if test "$$($(BUN) --version 2>/dev/null)" = "$(BUN_VERSION)"; then $(BUN) install --frozen-lockfile >&2; else PATH='$(subst ','\'',$(subst $(dir $(BUN)):,,$(PATH)))' bun install --frozen-lockfile >&2; fi
	@test "$$($(BUN) --version 2>/dev/null)" = "$(BUN_VERSION)" || { echo "bun install did not install Bun $(BUN_VERSION) at $(BUN). Remove node_modules/@oven/$(BUN_BUILD)/package.json and run make again; if that fails, run bun pm cache rm first." >&2; exit 1; }

export CLANG_MODULE_CACHE_PATH := $(CURDIR)/.build/ModuleCache
export UV_PROJECT_ENVIRONMENT := $(CURDIR)/.build/language-tooling
SWIFT_FLAGS = --disable-sandbox --cache-path .build/cache --config-path .build/config --security-path .build/security
APP = .build/xcode/Build/Products/Debug/TypefaceOff.app
XCODE_COMMON_FLAGS = -quiet -project TypefaceOff.xcodeproj -configuration Debug -destination 'platform=macOS'
XCODE_FLAGS = $(XCODE_COMMON_FLAGS) -scheme TypefaceOff -derivedDataPath .build/xcode
PORTABLE_FLAGS = $(XCODE_COMMON_FLAGS) -scheme PortableTests -derivedDataPath .build/portable
PORTABLE_TESTS = .build/portable-tests.tar
PORTABLE_RUNTIME = .build/portable-runtime.tar
PORTABLE_SUPPORT = .build/support.tar
RUNTIME ?= none
RAW_FUZZ_TOOL = .build/fuzz-tool/debug/ui-fuzz
FUZZ_DRIVER_APP = .build/fuzz-driver/UIFuzzDriver.app
FUZZ_COVERAGE_APP = .build/fuzz-coverage/Build/Products/FuzzCoverage/TypefaceOff.app
FUZZ_BENCHMARK_APP = .build/fuzz-benchmark/FuzzBenchmark/TypefaceOff.app
FUZZ_SWIFT_FLAGS = $(SWIFT_FLAGS) --scratch-path .build/fuzz-tool
FUZZ_ARTIFACTS ?= $(CURDIR)/.build/ui-fuzz
VM_IMAGE = ghcr.io/cirruslabs/macos-golden-gate-vanilla:latest
FUZZ_VM = typefaceoff-fuzz
FUZZ_VM_DISK_GB ?= 100
FUZZ_VM_ARTIFACTS ?= $(CURDIR)/.build/ui-fuzz-vm
FUZZ_VM_FLAGS = $(FUZZ_VM) $(VM_IMAGE) $(FUZZ_VM_DISK_GB) "$(abspath $(FUZZ_VM_ARTIFACTS))" "$(FUZZ_DRIVER_APP)" "$(FUZZ_COVERAGE_APP)"
TEST_VM = typefaceoff-test
TEST_VM_DISK_GB ?= 50
TEST_VM_ARTIFACTS ?= $(CURDIR)/.build/test-vm-results
TEST_VM_PRODUCTS = .build/test-vm-products.tar
FREQUENCIES_BIN = .build/character-frequencies/character-frequencies
STARTUP_APP = .build/startup/Build/Products/StartupBenchmark/TypefaceOff.app
STARTUP_RUNS ?= 7
STARTUP_OUTPUT ?= $(CURDIR)/.build/startup-benchmark.json
STARTUP_PROFILE ?= $(CURDIR)/.build/startup-profile.txt
HIGHLIGHT_APP ?= $(FUZZ_BENCHMARK_APP)
HIGHLIGHT_RUNS ?= 7
HIGHLIGHT_OUTPUT ?= $(CURDIR)/.build/highlight-benchmark
DISTRIBUTION_DIR ?= .build/distribution
ARCHIVE = $(abspath $(DISTRIBUTION_DIR))/TypefaceOff.xcarchive
SBOM_DERIVED_DATA ?= $(DISTRIBUTION_DIR)/xcode
SBOM_OUTPUT = $(ARCHIVE)/TypefaceOff.spdx.json
ARCHIVE_FLAGS = -quiet -project TypefaceOff.xcodeproj -scheme TypefaceOff -configuration Release -destination 'generic/platform=macOS' -derivedDataPath "$(SBOM_DERIVED_DATA)" -archivePath "$(ARCHIVE)" LD_GENERATE_MAP_FILE=YES
GENERATE_SBOM = bash scripts/app-sbom.sh "$(ARCHIVE)" "$(SBOM_DERIVED_DATA)" "$(SBOM_OUTPUT)"

.PHONY: build project run test test-package test-app build-for-testing stage-support test-without-building test-vm smoke-launch coverage coverage-vm lint fmt setup review fuzz fuzz-build fuzz-vm-setup fuzz-vm fuzz-replay fuzz-minimize fuzz-benchmark frequencies benchmark startup-build benchmark-startup profile-startup
.PHONY: axpress-repro-build axpress-repro tab-picker-repro-build tab-picker-repro
.PHONY: benchmark-highlights test-fuzz-vm ci-reuse test-ci-reuse
.PHONY: archive ci-archive developer-id-archive dmg ci-dmg testflight sbom test-release store-screenshots
.PHONY: languages languages-check test-languages

project:
	xcodegen generate --spec project.yml

build: project
	xcodebuild $(XCODE_FLAGS) build

ci-archive: DISTRIBUTION_DIR = .build/ci-distribution
developer-id-archive dmg: DISTRIBUTION_DIR = .build/developer-id
archive ci-archive developer-id-archive: project
	bash scripts/release/archive.sh "$@" "$(ARCHIVE)" $(ARCHIVE_FLAGS)
	$(GENERATE_SBOM)

sbom:
	$(GENERATE_SBOM)

testflight: archive
	bash scripts/release/store-export.sh "$(ARCHIVE)" "$(abspath $(DISTRIBUTION_DIR))/upload"

dmg: developer-id-archive
	bash scripts/release/dmg.sh "$(ARCHIVE)" "$(abspath $(DISTRIBUTION_DIR))/assets"

ci-dmg: ci-archive
	bash scripts/release/dmg.sh --unsigned "$(abspath .build/ci-distribution)/TypefaceOff.xcarchive" "$(abspath .build/ci-distribution)/assets"

test-release:
	bash scripts/release/test.sh

run: build
	open "$(APP)"

test: test-package
	$(MAKE) test-app

test-package: test-fuzz-vm test-ci-reuse test-languages test-release
	# Font discovery shares macOS's font registry; serialize the package tests.
	swift test $(SWIFT_FLAGS) --enable-code-coverage --no-parallel

test-fuzz-vm:
	sh scripts/test-fuzz-vm.sh

ci-reuse:
	tree=$$(git rev-parse 'HEAD^{tree}') && sh scripts/ci-reuse.sh "$$tree"

test-ci-reuse:
	sh scripts/test-ci-reuse.sh

test-app: project
	rm -rf .build/xcode/Build/ProfileData
	./scripts/test-app.sh $(XCODE_FLAGS) test

# scripts/coverage.sh reads the guest's profile where test-app leaves its own.
test-vm: project
	rm -rf .build/xcode/Build/ProfileData .build/xcode/Build/Products/*.xctestrun
	xcodebuild $(XCODE_FLAGS) build-for-testing
	tar -cf $(TEST_VM_PRODUCTS) -C .build/xcode/Build Products
	./scripts/vm.sh test $(TEST_VM) $(VM_IMAGE) $(TEST_VM_DISK_GB) "$(abspath $(TEST_VM_ARTIFACTS))" $(TEST_VM_PRODUCTS)
	ditto "$(TEST_VM_ARTIFACTS)/ProfileData" .build/xcode/Build/ProfileData

# CI builds these once and runs them on other macOS versions, some too old for this Xcode.
build-for-testing: project
	rm -rf .build/portable/Build/Products .build/portable-runtime
	xcodebuild $(PORTABLE_FLAGS) build-for-testing
	tar -cf $(PORTABLE_TESTS) -C .build/portable/Build Products
	# The Xcode that built the bundles also stages its Swift Testing runtime.
	# Test processes search the products directory first, so
	# test-without-building can run the bundles against it instead of the older
	# Xcode's. Like xcodebuild, `xcode-select -p` reports DEVELOPER_DIR when it's
	# set.
	mkdir -p .build/portable-runtime/testing
	set -e; \
	shared="$$(xcode-select -p)/../SharedFrameworks"; \
	ditto "$$shared/Testing.framework" .build/portable-runtime/testing/Testing.framework; \
	ditto "$$shared/lib_TestingInterop.dylib" .build/portable-runtime/testing/lib_TestingInterop.dylib; \
	for overlay in "$$shared"/_Testing_*.framework; do \
		ditto "$$overlay" ".build/portable-runtime/testing/$$(basename "$$overlay")"; \
	done
	tar -cf $(PORTABLE_RUNTIME) -C .build portable-runtime

# Stages the running Xcode's XCTest support library and XCTestCore. An older
# Xcode's support library needs Testing symbols that the bundles' Testing lacks,
# and a newer one needs an XCTestCore that the older Xcode lacks, so a job with
# the older Xcode runs the bundles with RUNTIME=support and these from a newer
# Xcode.
stage-support:
	rm -rf .build/support
	mkdir -p .build/support
	set -e; \
	developer="$$(xcode-select -p)"; \
	ditto "$$developer/Platforms/MacOSX.platform/Developer/usr/lib/libXCTestSwiftSupport.dylib" .build/support/libXCTestSwiftSupport.dylib; \
	ditto "$$developer/../SharedFrameworks/XCTestCore.framework" .build/support/XCTestCore.framework
	tar -cf $(PORTABLE_SUPPORT) -C .build support

test-without-building:
	rm -rf .build/portable-run
	mkdir -p .build/portable-run
	tar -xf $(PORTABLE_TESTS) -C .build/portable-run
	set -e; \
	case "$(RUNTIME)" in \
		none) ;; \
		testing) \
			tar -xf $(PORTABLE_RUNTIME) -C .build/portable-run; \
			ditto .build/portable-run/portable-runtime/testing .build/portable-run/Products/Debug ;; \
		support) \
			tar -xf $(PORTABLE_RUNTIME) -C .build/portable-run; \
			tar -xf $(PORTABLE_SUPPORT) -C .build/portable-run; \
			ditto .build/portable-run/portable-runtime/testing .build/portable-run/Products/Debug; \
			ditto .build/portable-run/support .build/portable-run/Products/Debug ;; \
		*) echo "Unknown RUNTIME $(RUNTIME)" >&2; exit 1 ;; \
	esac
	./scripts/test-app.sh -quiet -destination 'platform=macOS' -parallel-testing-enabled NO -xctestrun .build/portable-run/Products/*.xctestrun test-without-building

# Launches the app from the portable tests and requires it to keep running, so
# an older macOS checks the binary itself without a test runner.
smoke-launch:
	rm -rf .build/portable-smoke
	mkdir -p .build/portable-smoke
	# bsdtar extracts everything under a directory that the command line names.
	tar -xf $(PORTABLE_TESTS) -C .build/portable-smoke Products/Debug/TypefaceOff.app
	./scripts/smoke-launch.sh .build/portable-smoke/Products/Debug/TypefaceOff.app

coverage: test
	./scripts/coverage.sh $(SWIFT_FLAGS)

coverage-vm: test-package
	$(MAKE) test-vm
	./scripts/coverage.sh $(SWIFT_FLAGS)

axpress-repro-build:
	$(MAKE) -C scripts/repros/axpress-25200 BUILD_DIR="$(CURDIR)/.build/apple-axpress-repro" build

axpress-repro:
	$(MAKE) -C scripts/repros/axpress-25200 BUILD_DIR="$(CURDIR)/.build/apple-axpress-repro" reproduce

tab-picker-repro-build:
	$(MAKE) -C scripts/repros/tab-picker BUILD_DIR="$(CURDIR)/.build/apple-tab-picker-repro" build

tab-picker-repro:
	$(MAKE) -C scripts/repros/tab-picker BUILD_DIR="$(CURDIR)/.build/apple-tab-picker-repro" reproduce

# Needs network access on first run; downloads are cached in .build.
frequencies:
	mkdir -p .build/character-frequencies
	swiftc -swift-version 6 -O scripts/character-frequencies.swift -o $(FREQUENCIES_BIN)
	$(FREQUENCIES_BIN)

languages: bun-install
	uv run --frozen python scripts/language_data.py --output Sources/TypefaceCore/Resources/languages.json
	$(BUN) fmt --no-script --no-config Sources/TypefaceCore/Resources/languages.json

languages-check:
	uv run --frozen python scripts/language_data.py --output Sources/TypefaceCore/Resources/languages.json --check

test-languages: languages-check
	uv run --frozen pytest

REVIEW_DIR ?= $(CURDIR)/.build/review

review: project
	xcodebuild $(XCODE_FLAGS) CODE_SIGN_ENTITLEMENTS= TYPEFACEOFF_REVIEW_DIR="$(abspath $(REVIEW_DIR))" -only-testing:TypefaceOffTests/ReviewScreens test

store-screenshots: project
	bash scripts/release/screenshots.sh "$(TEST_VM)" "$(VM_IMAGE)" "$(TEST_VM_DISK_GB)"

fuzz-build: project
	swift build $(FUZZ_SWIFT_FLAGS) --product ui-fuzz
	./scripts/build-fuzz-driver.sh "$(RAW_FUZZ_TOOL)" "$(FUZZ_DRIVER_APP)"
	xcodebuild -quiet -project TypefaceOff.xcodeproj -scheme TypefaceOff -configuration FuzzCoverage -derivedDataPath .build/fuzz-coverage -destination 'platform=macOS' CODE_SIGN_ENTITLEMENTS= ARCHS=$(shell uname -m) build
	xcodebuild -quiet -project TypefaceOff.xcodeproj -target TypefaceOff -configuration FuzzBenchmark SYMROOT="$(CURDIR)/.build/fuzz-benchmark" OBJROOT="$(CURDIR)/.build/fuzz-benchmark/obj" CODE_SIGN_ENTITLEMENTS= ARCHS=$(shell uname -m) build

# Campaigns run until SIGINT or SIGTERM unless FUZZ_ARGS includes --duration.
fuzz: fuzz-build
	./scripts/run-fuzz-driver.sh "$(FUZZ_DRIVER_APP)" run --app "$(CURDIR)/$(FUZZ_COVERAGE_APP)" --artifacts "$(abspath $(FUZZ_ARTIFACTS))" $(FUZZ_ARGS)

fuzz-vm-setup: fuzz-build
	./scripts/vm.sh setup $(FUZZ_VM_FLAGS)

fuzz-vm: fuzz-build
	./scripts/vm.sh run $(FUZZ_VM_FLAGS) $(FUZZ_ARGS)

fuzz-replay: fuzz-build
	test -n "$(CASE)"
	./scripts/run-fuzz-driver.sh "$(FUZZ_DRIVER_APP)" replay --app "$(CURDIR)/$(FUZZ_COVERAGE_APP)" --case "$(abspath $(CASE))" --artifacts "$(abspath $(FUZZ_ARTIFACTS))" $(FUZZ_ARGS)

fuzz-minimize: fuzz-build
	test -n "$(CASE)"
	./scripts/run-fuzz-driver.sh "$(FUZZ_DRIVER_APP)" minimize --app "$(CURDIR)/$(FUZZ_COVERAGE_APP)" --case "$(abspath $(CASE))" --artifacts "$(abspath $(FUZZ_ARTIFACTS))" $(FUZZ_ARGS)

fuzz-benchmark: fuzz-build
	./scripts/run-fuzz-driver.sh "$(FUZZ_DRIVER_APP)" benchmark --app "$(CURDIR)/$(FUZZ_BENCHMARK_APP)" $(if $(CASE),--case "$(abspath $(CASE))",--corpus "$(abspath $(or $(CORPUS),$(FUZZ_ARTIFACTS)/corpus))") --artifacts "$(abspath $(FUZZ_ARTIFACTS))" $(FUZZ_ARGS)

benchmark-highlights: fuzz-build
	rm -f "$(HIGHLIGHT_OUTPUT)/benchmark.json"
	./scripts/run-fuzz-driver.sh "$(FUZZ_DRIVER_APP)" benchmark --app "$(abspath $(HIGHLIGHT_APP))" --corpus "$(CURDIR)/scripts/benchmarks/highlights" --artifacts "$(abspath $(HIGHLIGHT_OUTPUT))" --repetitions "$(HIGHLIGHT_RUNS)"
	jq -e --argjson runs "$(HIGHLIGHT_RUNS)" 'length == 1 and all(.failedRepetitions == 0 and .successfulRepetitions == $$runs)' "$(HIGHLIGHT_OUTPUT)/benchmark.json" > /dev/null
	jq -r --slurpfile trace scripts/benchmarks/highlights/100k.json '.[0].actionMedianMilliseconds | to_entries[] | "\(.key): \($$trace[0].actions[.key].target // $$trace[0].actions[.key].kind)\t\(.value) ms"' "$(HIGHLIGHT_OUTPUT)/benchmark.json"

benchmark:
	TYPEFACEOFF_BENCHMARK_DIR="$(CURDIR)/.build/similarity-benchmark" swift test $(SWIFT_FLAGS) -c release --filter SimilarityBenchmark

startup-build: project
	xcodebuild -quiet -project TypefaceOff.xcodeproj -scheme TypefaceOff -configuration StartupBenchmark -derivedDataPath .build/startup -destination 'platform=macOS' build

benchmark-startup: startup-build
	swiftc -swift-version 6 -warnings-as-errors -O scripts/startup-benchmark.swift -o .build/startup/benchmark
	STARTUP_APP="$(abspath $(STARTUP_APP))" STARTUP_RUNS="$(STARTUP_RUNS)" STARTUP_OUTPUT="$(STARTUP_OUTPUT)" STARTUP_REVISION="$$(git rev-parse HEAD)" .build/startup/benchmark

profile-startup: startup-build
	./scripts/profile-startup.sh "$(abspath $(STARTUP_APP))" "$(abspath $(STARTUP_PROFILE))"

lint: bun-install actions-lock-verify-local
	uv run --frozen ruff check scripts/language_data.py Tests/LanguageDataTests
	uv run --frozen ruff format --check scripts/language_data.py Tests/LanguageDataTests
	uv run --frozen ty check scripts/language_data.py Tests/LanguageDataTests
	swift format lint --strict --recursive Sources Tests Package.swift scripts
	plutil -lint Config/TestFlight.plist Config/*.entitlements
	plutil -lint scripts/repros/axpress-25200/Info.plist
	plutil -lint scripts/repros/tab-picker/Info.plist
	$(BUN) fmt --no-script --no-config --check
	shellcheck scripts/*.sh scripts/release/*.sh tools/*.sh
	shfmt -i 4 -d scripts tools
	zizmor --persona pedantic .github/workflows

fmt: bun-install
	uv run --frozen ruff check --fix scripts/language_data.py Tests/LanguageDataTests
	uv run --frozen ruff format scripts/language_data.py Tests/LanguageDataTests
	swift format format --in-place --recursive Sources Tests Package.swift scripts
	$(BUN) fmt --no-script --no-config
	shfmt -i 4 -w scripts tools

setup: bun-install
	lefthook install

.PHONY: actions-lock-install actions-lock actions-lock-verify-local actions-lock-verify

# `gh extension install` leaves an installed extension unchanged, and `--force`
# upgrades an out-of-date one to the latest release, unpinned. Remove it first.
actions-lock-install:
	installed=$$(gh extension list) && \
		if printf '%s\n' "$$installed" | grep -q '^gh actions-lock[[:space:]]'; then gh extension remove actions-lock; fi
	gh extension install github/gh-actions-lock --pin v0.5.1

actions-lock:
	gh actions-lock --no-interactive

actions-lock-verify-local:
	gh actions-lock --verify-local

actions-lock-verify:
	gh actions-lock --verify
