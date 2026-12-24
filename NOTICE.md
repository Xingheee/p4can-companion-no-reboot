# Third-Party Notices

This repository contains or derives from the following projects:

## P4CAN Companion

- Upstream: https://github.com/Kaiser-DMr/p4can-companion
- License: GNU GPL v3.0
- This repository is a modified fork of the iOS app at companion version 3.91 (116).
  The application sources under `P4CANCompanion/` and `P4CANWidget/`, the project
  file, images and baseline docs remain under the upstream GPL-3.0 terms.
- No-Reboot Edition changes (2026-12): the new overview, controls, no-reboot,
  settings and connection surfaces; `Design/CompanionDesign.swift`;
  `Design/NoRebootTelemetry.swift`; the mock No-Reboot endpoints; the design
  documentation; and the telemetry smoke tests. These changes are also GPL-3.0.
- Upstream README is preserved verbatim as `UPSTREAM_README.md` for
  attribution and provenance.

## P4can-No-Reboot

- Upstream: https://github.com/baicyber/P4can-No-Reboot
- License of the repository's own additions: MIT (see the upstream `LICENSE`).
- Used as the firmware contract for `/api/feifan/*` and `/api/eap-nr/*`.
  No firmware binaries are bundled here. The mock endpoints are a local test
  fixture, not the firmware implementation.

## P4can-Bluetooth / original Bluetooth console

- Protocol reference: https://github.com/baicyber/P4can-Bluetooth
- License: MIT, Copyright (c) 2026 baicyber.
- `P4CANCompanion/Resources/BluetoothConsole.html` is the unmodified
  `index.html` from the P4-CAN v3.17.1 Bluetooth IPA supplied by the user
  (`P4-CAN-v3.17.1 (1).ipa`, CFBundleIdentifier `local.p4can.bluetooth`).
  The native bridge is a clean Swift reimplementation based on the author's
  published protocol and his Android `P4Link.java` (v4.0.07) behaviour.
- The BLE service UUIDs and HTTP-over-BLE framing follow the author's published
  P4can-Bluetooth protocol and the command strings embedded in firmware
  v3.29.3-v99 (OTA image, verified locally). No firmware source is bundled.

## Apple Design Skill

- Upstream: https://github.com/dickwu/apple-design-skill
- License: MIT, Copyright (c) 2026 Peilin Wu.
- Used as design methodology only; no source code from the skill is bundled.
  `docs/design/` cites the HIG snapshot that was read while doing the redesign.

## P4-CAN Universal Unlock

- Upstream: https://github.com/06066060606060/P4can-universal-unlock
- License: GNU GPL v3.0
- The firmware sources under `build/firmware-build/P4-CAN-Universal-*` are modified builds of this project. The strobe patches, Chinese dashboard build, and GPIO notes are documented in `build/firmware-build/3.35.3-爆闪移植.md`.

## T2CAN Universal Unlock

- Upstream: https://github.com/06066060606060/t2can-universal-unlock
- License: GNU GPL v3.0
- The app supports this firmware's two-bus layout (MCP2515 + TWAI) and its
  `/api/lab/fsd/*`, `/api/lab/service-mode/*` routes. No firmware source is
  bundled in this repository.

## SwiftPieces

- Components under `P4CANCompanion/SwiftPieces`
- License: MIT with Commons Clause (original copyright headers retained in each file).

## Vehicle imagery

- Tesla Model 3 / Model Y / Model X side-view renders: StickPNG
  (https://www.stickpng.com/cat/transport/cars/tesla), free for personal use.
- Tesla Model S side-view render: SeekPNG (https://www.seekpng.com/), personal use.
- Tesla Model Y L, new Model Y (Juniper) and new Model 3 (Highland) renders: provided by the project owner.
- Status page vehicle renders by trim, paint and wheel: loaded at runtime from Tesla's public configurator
  image service (static-assets.tesla.cn) and cached on the device; they are not bundled in this repository.
- Tesla, Model 3, Model Y, Model S and Model X are trademarks of Tesla, Inc.
  This project is not affiliated with, endorsed by, or sponsored by Tesla.
- These images are bundled for personal, non-commercial use only.
  Remove them before any commercial distribution.

## Tesla / vehicle disclaimer

This project is not affiliated with, endorsed by, or supported by Tesla, Inc.
