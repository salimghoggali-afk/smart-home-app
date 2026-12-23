# My Home (smart home app)

Flutter 3 Android app that links at run time to a Firebase project (by QR code),
signs people in with email and password, and lets an installer configure the home
in the Realtime Database.

## Menu (v1.3)

- **Home**
- **Operator** (needs today's operator code): Configuration, Unlink the home
- **Settings** (needs the user's own password): Profile, Display
- **Sign out**

## Daily operator code (v2)

- One 8-digit code per day, the same in every home, valid only that day.
- Code = `HMAC-SHA256(master, "myhome-op-v2|<YYYY-MM-DD>")`, cut to 8 digits
  (RFC 4226 dynamic truncation). The day is the date in Algeria (UTC+1), from
  Firebase server time.
- The master key is **not** in this repository. The release build gets it as two
  random halves: `--dart-define-from-file=operator-key.json` (keys `OP_A`,
  `OP_B`, XOR gives the master). The file is kept with the signing key.
- A build without the file still runs, but the Operator menu says the app has
  no operator key.
- The operator reads the code on the private "Operator Daily Code" page.
- Changing the key: make a new `operator-key.json`, release an update, and
  give the new master key to the code page. Old app versions keep the old key.
- Code: `lib/core/admin_lock.dart`, tests: `test/admin_lock_test.dart`.

## Home data (v1.6, lights)

Everything is a list, so the board finds things by number. Items are never
deleted: "Remove" in the app sets `archived: true`, so numbers never move.

```
homes/{h}: name, createdAt, createdBy, archived?
  floors/{f}: name, archived?
    lamps/{l}: name, order, state, locked, lockstate, mode, archived?
    rooms/{r}: name, type, archived?
      lamps/{i}: position        (1-based number of a lamp in floors/{f}/lamps)
      rooms/{s}: name, type, lamps/{i}/position   (one level of sub-rooms)
```

Lamp fields:
- `order` (app): `"none"`, then a number 0 to 100.
- `state` (board): 0 to 100, shown in the app as the light level.
- `locked` (app): `"none"`, then `true` (board ignores the wall switch) or `false`.
- `lockstate` (board): `true` or `false`, the lock the board applied.
- `mode` (app): `"switch"` (On / Off) or `"dimmer"`.

Shutters (`volets`) are not in the app yet.

## Master boards (v2.0, APP_SPEC v1.1)

One ESP32-S3 master board per floor. The contract with the firmware is
APP_SPEC v1.1 (kept with the project files).

```
homes/{h}/simulatorOrder               app: "none", then true/false
homes/{h}/floors/{f}/simulatorState    the floor's board: true/false
boards/{boardId}                       home, floor, name, account (app, owner)
                                       fw, online, lastSeen, rssi, uptime,
                                       lamps, stmLink, cmdAck (board)
                                       cmd (app: "none" then reboot,
                                       factory_reset, identify, ota)
boardAccounts/{uid}                    home, floor (strings), boardId (owner)
```

- Each board has its own sign-in account, made by the app at setup
  (`<boardId>.<random>@board.invalid`, random password, never stored). The
  rules let that account read its own floor and write only `state`,
  `lockstate` and `simulatorState` there, plus its own status fields.
  Phones (members) cannot write those board answers.
- A board is offline when `lastSeen` is older than 3 minutes (server time).
- Bluetooth setup: Espressif unified provisioning, Security 2, user
  `wifiprov`. PoP = first 16 hex of `HMAC-SHA256(POP_SECRET,
  "shm-pop-v1|" + boardId)`. POP_SECRET is not in this repository: the build
  gets it as `POP_A` / `POP_B` halves from `board-pop-key.json`.
- Android side: `android/app/.../BoardBle.kt` (channel `myhome/board_ble`)
  over Espressif's library built from source in `android/esp_provisioning`.
- Console (APP_SPEC v1.6, section 8): Operator > Console shows the board's state
  as five chips with the fix for each problem (`status`, firmware 1.3.1), and
  its log and test commands under Details (firmware 1.3.0), on the `console`
  endpoint of the same Bluetooth session. Code: `lib/core/board_console.dart`,
  `lib/core/board_status.dart`.
- Screens: Operator > Boards (add, move, restart, identify, factory reset),
  Settings > Board Wi-Fi (Wi-Fi only).

## Database rules

Paste `database.rules.json` into Firebase console > Realtime Database > Rules.
`tool/rules-test` checks them on the Firebase emulator (`npm install`, then
`npm test`; firebase-tools 14 works with Java 21).

## Build

```
flutter pub get
flutter test
flutter build apk --release --obfuscate --split-debug-info=build/debug-info \
  --dart-define-from-file=/path/to/build-keys.json
```

`build-keys.json` = the keys of `operator-key.json` (`OP_A`, `OP_B`) and
`board-pop-key.json` (`POP_A`, `POP_B`) in one file.

Release signing needs `android/key.properties` and the keystore, which are kept
outside the repository.
