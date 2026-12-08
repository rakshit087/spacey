# Releasing Spacey

Releases are made from the maintainer's Mac with `scripts/release-local.sh`:

1. Add the new version's section to `CHANGELOG.md`, with today's date.
2. Bump `VERSION` and commit both files to `main`.
3. Run the script:

   ```bash
   SIGN_IDENTITY="Developer ID Application: Rakshit Arora (RRWTFM5DY5)" NOTARY_PROFILE=cove \
     scripts/release-local.sh
   ```

   `NOTARY_PROFILE` defaults to `cove`, the profile shared with Cove (same team).

The script does four things:

- builds the universal app and DMG, then signs and notarizes both;
- creates the GitHub release `v<version>`, titled "Spacey: Cleaner for Mac <version>", with that version's changelog section as the notes;
- adds the update to the Sparkle appcast on `gh-pages`, signed with the EdDSA key in the login keychain (account `spacey`);
- updates `Casks/spacey.rb` in `rakshit087/homebrew-tap`.

To check the packaging without signing, notarizing or publishing anything: `DRY_RUN=1 scripts/release.sh`.

## Moving users of the old Tauri app (0.1.x)

The old app checks `https://github.com/rakshit087/spacey/releases/latest/download/latest.json` and only installs an update signed with the Tauri updater key (its public key is in the old `src-tauri/tauri.conf.json`). To move those users to the native app, give the release the Tauri key:

```bash
TAURI_SIGNING_PRIVATE_KEY_PATH=~/path/to/spacey.key TAURI_SIGNING_PRIVATE_KEY_PASSWORD=... \
SIGN_IDENTITY="Developer ID Application: Rakshit Arora (RRWTFM5DY5)" scripts/release-local.sh
```

`TAURI_SIGNING_PRIVATE_KEY` (the key text) works too. `scripts/release.sh` then signs `Spacey.app.tar.gz` and writes `latest.json` (Apple silicon and Intel both point at the universal app), and the release uploads all three. It needs Node.js for `npx`.

Do this at least for the first native release. Once that release is "latest", every 0.1.x Mac install that opens moves to the native app, and Sparkle takes over from there. Windows installs of 0.1.x find no update for their platform and stay as they are. If the key is lost, old installs keep working; their users need to download the new DMG once.

## One-time setup on the Mac

- **Developer ID Application certificate.** In Xcode, open Settings → Accounts, select the team and click Manage Certificates. Then choose + and Developer ID Application. Check it with `security find-identity -v -p codesigning`.
- **Notary profile.** Run `xcrun notarytool store-credentials <name>` and give it your Apple ID, your Team ID and an app-specific password from account.apple.com. The password stays in your keychain.
- **If notarization times out** (a new team's first submissions can take an hour or more), wait with `xcrun notarytool wait <id> --keychain-profile cove`, then run the script again with `REUSE_APP=1`. That staples the app that was already notarized instead of rebuilding it.
- **Sparkle key.** The EdDSA key is in the login keychain under the account `spacey`; its public half is `SU_PUBLIC_ED_KEY` in `scripts/bundle.sh`. Back it up with `.build/artifacts/sparkle/Sparkle/bin/generate_keys --account spacey -x <file>` and keep the file somewhere safe and private. If the key is lost, installed copies can no longer verify updates.

Without `SIGN_IDENTITY`, the script makes an ad hoc signed build that is not notarized. The release notes and the cask then explain the **Open Anyway** step.

## Releasing from CI instead

`.github/workflows/release.yml` does the same on a tag push (`git tag v0.2.0 && git push origin v0.2.0`). It is off until the repository variable `RELEASE_SIGNING` is `on`. It needs these secrets in the `release` environment:

- `DEVELOPER_ID_P12_BASE64`
- `DEVELOPER_ID_P12_PASSWORD`
- `KEYCHAIN_PASSWORD`
- `ASC_KEY_P8`
- `ASC_KEY_ID`
- `ASC_ISSUER_ID`
- `SPARKLE_ED_PRIVATE_KEY` (from `generate_keys --account spacey -x`)
- `HOMEBREW_TAP_TOKEN`
- `TAURI_SIGNING_PRIVATE_KEY` and `TAURI_SIGNING_PRIVATE_KEY_PASSWORD` (optional; the Tauri release used these names, so they may already be set as repository secrets)
