#!/usr/bin/env bash
# Runs the pure NoRebootTelemetry adapter smoke test without Xcode/Simulator.
set -euo pipefail
cd "$(dirname "$0")/.."
BIN="${TMPDIR:-/tmp}/p4can-nr-telemetry-test"
swiftc \
  P4CANCompanion/Core/P4JSON.swift \
  P4CANCompanion/Design/NoRebootTelemetry.swift \
  Tests/NoRebootTelemetrySmoke/L10nStub.swift \
  Tests/NoRebootTelemetrySmoke/main.swift \
  -o "$BIN"
"$BIN"
