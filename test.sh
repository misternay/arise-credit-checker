#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
TEST_BUILD_DIR=".build/tests"
TEST_BINARY="$TEST_BUILD_DIR/ModelChecks"
mkdir -p "$TEST_BUILD_DIR"

xcrun swiftc \
    -parse-as-library \
    -target arm64-apple-macos12 \
    -sdk "$(xcrun --show-sdk-path)" \
    Sources/AriseCreditChecker/AppConfiguration.swift \
    Sources/AriseCreditChecker/Models.swift \
    Sources/AriseCreditChecker/SettingsStore.swift \
    Sources/AriseCreditChecker/Formatting.swift \
    Sources/AriseCreditChecker/CreditService.swift \
    Sources/AriseCreditChecker/CreditDashboardModel.swift \
    Sources/AriseCreditChecker/UsageBreakdown.swift \
    Sources/AriseCreditChecker/SkillUsage.swift \
    Tests/ModelChecks.swift \
    -o "$TEST_BINARY"

"$TEST_BINARY"
