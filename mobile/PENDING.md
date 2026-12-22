# Pending tasks: iPhone

Notes only. Nothing here is started. The Android list is in `mobile/PENDING.md` on the `android` branch.

## Bring over from Android

This branch still holds the first phone version. `git switch ios && git merge android` brings the
shared code; the parts marked "Swift" also need code in `mobile/ios`.

- [ ] The name "PG Studio Mobile" and the splash screen. The name under the icon is in `Info.plist`.
- [ ] Settings tab with light and black themes
- [ ] Remove "Ask in plain words"
- [ ] Edit a row from a query result, with an input that suits each column
- [ ] App lock with Face ID, Touch ID or passcode, and hiding the screen (Swift)
- [ ] VPN: Fortinet SSL VPN and WireGuard (Swift). Needs a Network Extension target and a paid
      Apple developer account. Disconnecting in the background works differently on iOS.

## After that

- [ ] The VPN types that Android does not have yet either: IPsec, IPsec IKEv2, OpenVPN, single
      sign-on and certificate files
- [ ] A signed build on a real iPhone. So far only the unsigned build check on a Mac exists.
