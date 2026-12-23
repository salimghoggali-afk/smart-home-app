# esp_provisioning (vendored)

Espressif's [esp-idf-provisioning-android](https://github.com/espressif/esp-idf-provisioning-android),
commit `dfd3ce489b0881f0a8cedbccc9a9b1ea6f9b8a90`, Apache License 2.0 (see `LICENSE`).

Built from source because its usual download site (JitPack) is not reachable from
our build machine, and to drop parts we do not need.

Changes from upstream:
- Kept: `ESPDevice`, `Session`, Security 0/1/2 (SRP6a), BLE and SoftAP transports,
  Wi-Fi scan / config helpers, listeners.
- Removed: `ESPProvisionManager`, QR code and camera scanning, device scanners
  (the app scans for boards itself), and their camera / ML Kit / JitPack dependencies.
- `ESPDevice`: no longer logs the PoP or Wi-Fi passwords.
- Protobuf classes in `src/main/java/espressif` are generated from `proto/` with
  `protoc 3.25.5 --java_out=lite:` (no protobuf Gradle plugin needed).
- `BLETransport`: asks for an MTU of 517 instead of 512 (APP_SPEC v1.5, 8.1).
