# Aram TV offline device licences — 8-digit local mode

## Licence formats

- New permanent codes contain exactly 8 digits and are tied to the Android ID of one device.
- New trial codes contain exactly 8 digits and are tied to the Android ID plus the issue minute. They expire no later than 120 minutes after the start of that minute.
- Both new code types are validated locally by the APK. No network request, Firebase Functions, Firestore lookup, or online activation is used.
- Existing long Ed25519 codes remain fully supported and continue to validate with the original bundled public key.
- After activation, the code is stored locally in the existing Hive setting, as before.

## Owner setup

Run the included `admin/setup_offline_codes.sh` from the extracted offline pack. It creates a 32-byte secret once, stores it with mode 600 in `~/.aramtv-license-admin/short_code_secret.txt`, copies the generator into the same private folder, and adds the secret to GitHub Actions as `ARAM_LICENSE_SHORT_SECRET` so release APKs can verify codes offline.

Do not delete or regenerate the secret after issuing codes. The same secret must be used by both the generator and the APK build.

## Issue a trial

```bash
python3 ~/.aramtv-license-admin/license_admin_8digit.py trial DEVICE_ID
```

A device receives only one trial. The tool checks and preserves the previous `issued_trials.json` history, then records new 8-digit trials in `issued_trials_8digit.json`.

## Issue a permanent code

```bash
python3 ~/.aramtv-license-admin/license_admin_8digit.py permanent DEVICE_ID
```

The generator prints an 8-digit code. Enter it directly on the target device.

## Security and offline limitation

An eight-digit numeric value cannot carry a full Ed25519 signature. The offline short-code mode therefore uses HMAC-SHA256 with a 32-byte secret injected into the release APK at build time. The secret is not committed to the repository, but it is necessarily present in the APK and could be extracted by a capable reverse engineer. This is weaker than the old long Ed25519 licence and is intended as device-bound deterrence against casual sharing, not strong DRM. Keep using long Ed25519 codes where stronger offline authenticity is required.

The permanent code is deterministic per device. Trial time is represented in one-minute buckets, so the actual trial duration is up to one minute shorter than two hours. The app checks the latest 24 hours of trial buckets to distinguish a recently expired code from an invalid code.
