#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
BIN="${TMPDIR:-/tmp}/p4hybrid-transport-test"
swiftc P4CANCompanion/Core/P4HybridTransport.swift Tests/HybridTransportSmoke/main.swift -o "$BIN"
"$BIN"
