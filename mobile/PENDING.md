# Pending tasks

Notes only. Nothing here is started. Both phones share this branch, `mobile`.

# Android

- [ ] IPsec (IKEv1), as in FortiClient's "IPsec VPN"
- [ ] IPsec IKEv2
- [ ] OpenVPN
- [ ] Single sign-on: sign in to the SSL VPN through a company web page (SAML)
- [ ] Certificate files: a client certificate (PKCS12, `.p12` or `.pfx`) for the SSL VPN

Built already: Fortinet SSL VPN with user name and password, and WireGuard.

# iPhone

Goal: the same app as Android, PG Studio Mobile 0.7.3. The shared code is here already; what is
missing is the Swift code and the check on a real iPhone.

| Part | What it needs |
|---|---|
| 1. Shared code | In this branch; a check on an iPhone |
| 2. Swift code | Written for iOS in `mobile/ios` |
| 3. VPN | Swift, a Network Extension and a paid Apple developer account |
| 4. iPhone differences | Decisions and small changes |
| 5. Test and release | A Mac with Xcode and a real iPhone |

## 1. Shared code

- [x] The shared code of both phones is in one branch

Check on an iPhone that each of these works. They are written in Dart and need no Swift.

**Queries and rows**

- [ ] "Ask in plain words" is gone; the app uses no AI or other online service
- [ ] Edit a row from a query result, when the result holds the whole primary key
- [ ] An input that suits each column: checkbox for true/false, calendar and clock for dates and times,
      number keys for numbers, choices for enums, a larger field for JSON, and a NULL button
- [ ] The server undoes forgotten changes after 15 idle minutes

**Settings tab**

- [ ] Theme: System, Light, Dark, Black. Text size, compact rows, the "Glass look" switch
- [ ] Row limit, time limit, rows loaded at a time, suggestions while typing, history on or off
- [ ] Open the last server at start; how long Production stays editable
- [ ] Forget all saved passwords, clear the history, open source licences

**Look**

- [ ] The name "PG Studio Mobile" and the splash screen with the author's name
- [ ] Glass on every screen: lens and blur on the bottom bar, sheets and messages; tinted cards, buttons
      and top bar. `shaders/lens.frag` must not appear upside down
- [ ] The app's own icons on every screen, some of which move (lock, eye, chevron)
- [ ] Floating bottom bar: tap or drag, dots for "connected" and "changes not committed"
- [ ] Bright rims and a soft glow that face one shared light. The background keeps still, there are no
      bands on the glass, and a trembling hand moves nothing
- [ ] Liquid motion: buttons swell and wobble, pages grow from the finger, tabs and sections flow
      aside, sheets stretch while they rise, messages pop in
- [ ] The eye button that shows a password

## 2. Needs Swift

The Dart side calls `pgbs/native`; see `Native` in `lib/core/store.dart`. `AppDelegate.swift` has
`filesDir`, `readSecret`, `writeSecret` and `share`. Missing:

- [ ] `hasScreenLock` and `confirmOwner`: app lock with Face ID, Touch ID or passcode
      (LocalAuthentication). `Info.plist` needs `NSFaceIDUsageDescription`
- [ ] `hideScreen`: cover the app in the app switcher. See part 4 for screenshots
- [ ] `pgbs/tilt`, an event channel: how the phone is tilted, from CoreMotion. It sends the same two
      numbers as `Tilt.kt`, only while the app is in front. Without it the light stands still
- [ ] `canProtect` in `store.dart` is true on Android only; turn it on for iOS when the above works
- [ ] `Info.plist`: `CFBundleDisplayName` is still "PG Studio" and `CFBundleName` "PG Backup Studio"
- [ ] App icon like the new Android one (night sky behind the mark), also dark and tinted
- [ ] `LaunchScreen.storyboard`: the dark background and the mark, so the splash screen follows smoothly

## 3. VPN (Swift, paid Apple developer account)

The screens and the FortiGate sign-in (`lib/core/vpn.dart`) are shared already.

- [ ] Network Extension target (packet tunnel), its entitlement, and an app group to share settings
- [ ] `vpnPrepare`, `vpnStart`, `vpnStop`, `vpnIdle`, and the message back when the VPN goes down
- [ ] Fortinet SSL VPN: PPP over TLS, as in `FortiTunnel.kt`
- [ ] WireGuard: the official library for Apple systems, with its licence in the list of licences
- [ ] `canVpn` in `store.dart`: turn it on for iOS

These must work as on Android:

- [ ] Offer the VPN at start, with Next to go on without it
- [ ] Several servers for one VPN, tried from the top, each with its own port if needed
- [ ] Save the login, or ask at every connect; token code, and approval in FortiToken
- [ ] An unknown certificate must be accepted first; no password is sent before
- [ ] Clear sign-in errors, and "Show the steps" of the last try, without names or addresses
- [ ] Ends when the app is closed, and after the chosen time in the background (30 minutes at first).
      The tunnel is a separate process on iOS, so it has to notice by itself that the app is gone

## 4. Different on an iPhone

- [ ] Swiping from the left edge to go back: `liquidRoute` in `lib/ui/liquid.dart` does not support it.
      iPhone users expect it, so it has to be added
- [ ] "Use the VPN for: This app only": Apple allows a VPN for single apps only on managed phones. Check
      this first; likely the choice is hidden, and only the routes of the office go through the VPN
- [ ] "Hide the screen": iOS offers no official way to block screenshots. Hide the app in the app
      switcher only, and say so in the text
- [ ] Texts that fit Android only: "fingerprint or PIN", "Blocks screenshots", "list of recent apps"
- [ ] Notch, Dynamic Island and home bar: nothing lies under them, also with the phone on its side
- [ ] "Reduce Motion" in the iPhone's settings stops the wobble and the moving light

## 5. Test and release

- [ ] The build check on a Mac passes (`.github/workflows/ios.yml`, runs when `mobile` is pushed). It is
      unsigned and cannot be installed
- [ ] Every screen on a real iPhone, small and large, in all four themes and with large text
- [ ] Speed of the glass, and battery use while the phone is moving
- [ ] A signed build: needs a Mac with Xcode; TestFlight and the App Store need the paid account
- [ ] For the App Store: privacy details, screenshots, and Apple's rules for apps with a VPN

## Later

- [ ] The VPN types in the Android list above
