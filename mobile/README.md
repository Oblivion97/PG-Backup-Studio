# PG Studio Mobile

The phone app of PG Backup Studio.

A PostgreSQL query console and table editor that runs on the phone itself. The phone connects
straight to the database; no computer is involved.

## Branches

| Branch | Holds |
|---|---|
| `pc` | The desktop app |
| `mobile` | The phone app for Android and iPhone |

The older branches `android` and `ios` ended when `mobile` joined them; work goes on in `mobile` only.
What is still missing on each phone is in [PENDING.md](PENDING.md).

## Layout

- `lib/pg`: the PostgreSQL protocol, SQL tools, the console session and the catalog
- `lib/core`: table edits, suggestions, storage, finding the table row behind a result
- `lib/ui`, `lib/app.dart`: the screens and their state
- `android`, `ios`: only what each phone does differently: passwords, sharing files, app lock, tilt, VPN

## Settings

The Settings tab holds the theme (System, Light, Dark, Black), text size, row and time limits, the
history, opening the last server at start, and the privacy switches. The app lock and the hidden
screen need `MainActivity.kt`, so they are shown on Android only (`Native.canProtect`).

Colours live in `Palette` in `lib/ui/kit.dart`; `test/look_test.dart` checks that text stays readable
in every theme. Never keep a `C.` colour in a constant: it would not follow the theme.

## VPN

The first screen offers a VPN; Next goes on without one. Only this app's traffic uses the
tunnel, unless Settings says "The whole phone".

- **SSL VPN (Fortinet)**: `lib/core/vpn.dart` signs in (password, token code or FortiToken push) and reads
  the routes; `FortiTunnel.kt` runs PPP over TLS. No single sign-on (SAML), host check or DTLS yet.
- **WireGuard**: the official library, `com.wireguard.android:tunnel`.
- `Vpn.kt` ends the VPN when the app is closed, and after the time in Settings (30 minutes unless changed)
  in the background. Android may let it run a few minutes longer while the phone sleeps.
- A certificate that no known authority signed must be accepted by the user first; after that only this
  exact certificate is accepted. No password is sent before.

## Safety

- A Production server opens read only, and the server itself enforces it (`BEGIN READ ONLY`).
- Changes stay open until Commit or Undo. Statements that PostgreSQL cannot undo, such as
  `VACUUM`, are saved at once, and the app says so first.
- A row in a query result can be edited when the result holds the whole primary key of its table. The
  row is read again first, and the change must hit exactly that one row.
- On Production every change asks for the database name. Risky statements ask everywhere.
- Passwords are kept in the Android key store or the iOS keychain.
- The app connects only to the database and VPN servers you add. It uses no AI or other online service.

## Build and test

    flutter build apk --release          # Android
    flutter build ipa                    # iOS, on a Mac with an Apple developer account

The tests that need a server read the usual `PG*` variables and only create and drop databases
named `pgbs_test_*`. Without the variables they are skipped. Set `SHOTS` to an existing folder to
keep a picture of every screen.

    PGHOST=127.0.0.1 PGPORT=5432 PGUSER=postgres PGPASSWORD=... flutter test -j 4

## Not in the phone app yet

SSH tunnels, IPsec and OpenVPN, backup and restore, editing users.
