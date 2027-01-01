# SmartTube task runner. `just` lists recipes. Every recipe is safe to run from any cwd.
set shell := ["bash", "-euo", "pipefail", "-c"]

root      := justfile_directory()
workspace := root + "/SmartTube.xcworkspace"
package   := root + "/SmartTubeIOS"
derived   := env_var_or_default("SMARTTUBE_DERIVED_DATA", env_var("HOME") + "/DevTemp/smarttube/derived-data/xcode")
# The target simulator; scripts/qa/drive.sh has the same default and pr.yml sets its own.
# Override: `just sim="iPhone 17e" run`.
sim       := env_var_or_default("SMARTTUBE_SIM", "iPhone 17 Pro")
workers   := "3"   # 16 GB Mac Mini ceiling; 5 stalls clone boot

default:
    @just --list

# --- quality gates ---------------------------------------------------------
format:
    xcrun swift-format format --in-place --recursive --configuration {{root}}/.swift-format {{package}}/Sources {{package}}/Tests {{root}}/SmartTubeApp/Sources {{root}}/SmartTubeApp/UITests

format-check:
    swift format lint --strict --recursive --configuration {{root}}/.swift-format {{package}}/Sources {{package}}/Tests {{root}}/SmartTubeApp/Sources {{root}}/SmartTubeApp/UITests

lint:
    cd {{root}} && swiftlint lint --strict --baseline .swiftlint.baseline --config .swiftlint.yml

lint-baseline:
    cd {{root}} && swiftlint lint --write-baseline .swiftlint.baseline --config .swiftlint.yml || true

secrets-check:
    cd {{root}} && scripts/check-no-secrets.sh

doc-links:
    cd {{root}} && scripts/check-doc-links.sh

# --- build & test ------------------------------------------------------------
build:
    xcodebuild build -workspace {{workspace}} -scheme SmartTube -destination "platform=iOS Simulator,name={{sim}}" -destination-timeout 300 -derivedDataPath {{derived}} CODE_SIGNING_ALLOWED=NO -quiet

# Ad-hoc signed, so the keychain (sign-in) survives a relaunch.
# build, install and open the app; extra words are launch arguments: `just run --uitesting-tab=search`
run *args:
    xcrun simctl bootstatus "{{sim}}" -b >/dev/null
    xcodebuild build -workspace {{workspace}} -scheme SmartTube -destination "platform=iOS Simulator,name={{sim}}" -destination-timeout 300 -derivedDataPath {{derived}} CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY="-" -quiet
    xcrun simctl install "{{sim}}" "{{derived}}/Build/Products/Debug-iphonesimulator/SmartTube.app"
    xcrun simctl launch --terminate-running-process "{{sim}}" com.void.unctube.app {{args}}
    open "$(xcode-select -p)/../Applications/DeviceHub.app"

# package tests run on the iOS simulator (the package is iOS-only, so `swift test` on macOS can't build it)
test-unit:
    cd {{package}} && xcodebuild test -scheme SmartTubeIOS-Package -destination "platform=iOS Simulator,name={{sim}}" -destination-timeout 300 -derivedDataPath {{derived}} -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO -only-testing:SmartTubeIOSTests 2>&1 | grep -E "✘|error:|Test run with|TEST SUCCEEDED|TEST FAILED" | tail -30

# filter: `just test-unit-filter HLSManifestParserTests`
test-unit-filter name:
    cd {{package}} && xcodebuild test -scheme SmartTubeIOS-Package -destination "platform=iOS Simulator,name={{sim}}" -derivedDataPath {{derived}} -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO -only-testing:SmartTubeIOSTests/{{name}} 2>&1 | grep -E "✘|✔|error:|Test run with|TEST SUCCEEDED|TEST FAILED" | tail -40

# hermetic shell tests, no sign-in needed
test-smoke:
    xcodebuild test -workspace {{workspace}} -scheme SmartTube -destination "platform=iOS Simulator,name={{sim}}" -derivedDataPath {{derived}} -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO -only-testing:SmartTubeUITests/ClassicShellSmokeUITests 2>&1 | grep -E "Test Case|TEST SUCCEEDED|TEST FAILED|error:" | tail -40

# all UI tests, live (needs a signed-in simulator)
test-ui:
    mkdir -p "$HOME/DevTemp/smarttube/logs"
    xcodebuild test -workspace {{workspace}} -scheme SmartTube -destination "platform=iOS Simulator,name={{sim}}" -derivedDataPath {{derived}} -parallel-testing-enabled YES -maximum-parallel-testing-workers {{workers}} -only-testing:SmartTubeUITests 2>&1 | tee $HOME/DevTemp/smarttube/logs/smarttube-live.log | grep -E "Test Case|TEST SUCCEEDED|TEST FAILED|error:" | tail -60

# run one UI test: `just test-ui-one SmartTubeUITests/PlayerControlsUITests/testPlayPause`
test-ui-one id:
    xcodebuild test -workspace {{workspace}} -scheme SmartTube -destination "platform=iOS Simulator,name={{sim}}" -derivedDataPath {{derived}} -only-testing:{{id}} 2>&1 | grep -E "Test Case|TEST SUCCEEDED|TEST FAILED|error:" | tail -20

# probe every stream method x video (StreamMethodProbeUITests), prints `[probe-result]` lines.
# Device: `just probe "platform=iOS,id=<udid>"` (needs signing). Default: the simulator.
probe destination=("platform=iOS Simulator,name=" + sim):
    xcodebuild test -workspace {{workspace}} -scheme SmartTube -destination "{{destination}}" -derivedDataPath {{derived}} -only-testing:SmartTubeUITests/StreamMethodProbeUITests -parallel-testing-enabled NO 2>&1 | grep -E "Test Case|probe-result|TEST SUCCEEDED|TEST FAILED|error:" | tail -200

# Release IPA for AltStore in build/: `just ipa` or `just ipa 5.7 25`
ipa version="" build="":
    {{root}}/scripts/build-ipa.sh "{{version}}" "{{build}}"

# website dev server at http://localhost:5173/UncTube/
site:
    cd {{root}}/site && npm install && npm run dev

ci: secrets-check doc-links format-check lint test-unit
    @echo "CI gate passed"

# regenerate the Unreleased section of CHANGELOG.md from Conventional Commits since the last tag
changelog:
    git-cliff --config {{root}}/cliff.toml --unreleased --prepend {{root}}/CHANGELOG.md

# --- metrics (ratchet, see docs/adr/0001) -------------------------------------
metrics:
    @echo "largest files:"; find {{package}}/Sources -name '*.swift' -exec wc -l {} + | sort -rn | head -11
    @echo "CLAUDE.md bytes/lines:"; wc -c -l {{root}}/CLAUDE.md
    @echo "a11y literals:"; grep -rho 'accessibilityIdentifier("' --include='*.swift' {{package}}/Sources {{root}}/SmartTubeApp/Sources | wc -l
    @echo "sleep( in UITests:"; grep -rhoE '\bsleep\(' {{root}}/SmartTubeApp/UITests | wc -l
    @echo "XCTSkip:"; grep -rho 'XCTSkip' {{root}}/SmartTubeApp/UITests | wc -l
    @echo ".shared reads in Views:"; grep -rho '\.shared\b' --include='*.swift' {{package}}/Sources/SmartTubeIOS/Views | wc -l
    @echo "mirror tests:"; grep -rli 'mirror' {{package}}/Tests | wc -l
