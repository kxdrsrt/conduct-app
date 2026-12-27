# Copilot instructions for Conduct

## Writing style (applies to all output: code comments, commit messages, changelogs, UI strings, docs)

- Never use long dashes (em dash or en dash). Use a comma, parentheses, or a plain hyphen `-` instead.
- Do not use AI buzzwords or filler. Avoid words like: seamless, leverage, robust, elevate, delve, unlock, empower, game-changer, "in today's fast-paced world". Write plainly and directly.
- Keep release notes, changelog entries, and commit messages concise and factual.

## Releasing (Sparkle appcast)

- NEVER sign a locally-built ZIP for the appcast. The CI release workflow builds its own binary; the bytes differ from any local build, so a locally-generated signature will be wrong and Sparkle will reject the update with "improperly signed".
- Always download the ZIP from the GitHub release after the workflow completes, sign that file with `./Frameworks/bin/sign_update <downloaded>.zip`, and put that signature in appcast.xml.
- Before tagging, make sure the Sparkle private key is at hand: it must belong to `SUPublicEDKey` in Info.plist. An app released with a public key whose private key is lost can never be updated automatically.
- The key changed with 1.1.0, the one of 1.0.0 is lost. Version 1.0.0 rejects every update signed with the new key. Every appcast item from 1.1.0 on therefore needs `<link>https://github.com/kxdrsrt/conduct-app/releases/latest</link>` and `<sparkle:informationalUpdate><sparkle:belowVersion>2</sparkle:belowVersion></sparkle:informationalUpdate>`: 1.0.0 then shows a link to the download instead of an error.
- The private key is in the login keychain ("Private key for signing Sparkle updates"). Export it once with `./Frameworks/bin/generate_keys -x <file>` and keep it outside the repository, for example in a password manager.
- Raise `CFBundleShortVersionString` and `CFBundleVersion` in Info.plist, Sparkle compares the latter. Add the item to appcast.xml only after the release exists, with its `minimumSystemVersion`.
- NEVER use `codesign --deep` when signing the app. It re-signs Sparkle's internal XPC helpers (`Installer.xpc`, `Downloader.xpc`, `Autoupdate`) with the wrong entitlements, which breaks in-app updates. Use `codesign --force --sign <identity> --entitlements ...` on the outer app bundle only.
- Every release is signed with the same certificate, otherwise macOS forgets the user's permissions with each update. Create it once, on your own Mac, in a folder of its own: `CONDUCT_SIGNING_DIR="$HOME/conduct-release-signing" Scripts/sign.sh --create`. Store two repository secrets: `SIGNING_CERTIFICATE_P12` (`base64 -i certificate.p12`) and `SIGNING_CERTIFICATE_PASSWORD` (content of `certificate-password`). Keep a backup of the folder, it cannot be recreated. Without the secrets the release workflow stops.
- A self-signed certificate keeps permissions, but macOS still warns at the first start. Only a Developer ID with notarization removes that.
- The first release with the certificate still loses the permission once, because 1.0.0 was signed ad hoc. Say so in the release notes.
