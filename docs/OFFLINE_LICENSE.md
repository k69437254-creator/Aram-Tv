# Aram TV offline device licences

This implementation verifies signed licence codes locally. It does not call a licensing server.

## Licence rules

- One code is bound to the Android ID displayed on the activation screen.
- A trial code is valid for at most 7,200 seconds from its issue time, not from first activation.
- The admin tool records each device that has received a trial and refuses to issue another trial for the same device.
- A permanent code has no expiry.
- Codes are signed with Ed25519. The APK contains only the public key; the private key stays in the owner's Termux home directory.
- The code can be re-entered after reinstalling on the same device, but a trial's original expiry timestamp does not reset.

## Owner setup

The ZIP's `admin/setup_admin.sh` copies the signing key and code generator into:

`$HOME/.aramtv-license-admin/`

Keep `private_key.pem` and `issued_trials.json` backed up in a private place. Never commit them to GitHub or send them to customers. The ZIP itself contains the private key, so do not share or upload the ZIP.

## Issue a trial

1. Ask the customer to send the device ID shown on the activation screen.
2. Run:

   `python3 ~/.aramtv-license-admin/license_admin.py trial DEVICE_ID`

3. Send the complete value between `LICENSE_CODE_BEGIN` and `LICENSE_CODE_END` to the customer.

The two-hour countdown begins when the command creates the code. If the customer waits too long before entering it, the remaining time is reduced.

## Issue a permanent code

After payment, run:

`python3 ~/.aramtv-license-admin/license_admin.py permanent DEVICE_ID`

Send the generated code to the same customer. The permanent code is bound to that device.

## Important offline limitations

Without a trusted server or network time, the application cannot prove the real-world time on a device. A technically capable user may manipulate the device clock or patch the APK. The app detects ordinary clock rollback during an installed trial and the fixed signed expiry prevents a reinstall from resetting the original expiry when the clock is correct. This is deterrence against casual sharing and reinstall abuse, not absolute DRM.

Android documents `ANDROID_ID` on Android 8.0+ as scoped to the app-signing key, Android user and device. It can change after factory reset or when the APK signing key changes. Keep the same release signing key for all updates. A signing-key change may require issuing replacement licences.
