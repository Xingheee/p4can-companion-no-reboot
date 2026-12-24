#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
BIN="${TMPDIR:-/tmp}/p4ble-protocol-test"
swiftc P4CANCompanion/Features/BluetoothConsole/P4BLEProtocol.swift Tests/BLEProtocolSmoke/main.swift -o "$BIN"
"$BIN"
