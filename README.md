<div align="center">
  <img src="Resources/Icon/icon.png" width="128" height="128" alt="Spacey app icon">
  <h1>Spacey: Cleaner for Mac</h1>
  <p><strong>A calm, careful way to free up space on your Mac.</strong><br>
  Spacey finds caches, logs and other clutter that apps can recreate, and shows you every item before anything is deleted.</p>
  <p><a href="https://rakshit087.github.io/spacey/">Website</a> · <a href="https://github.com/rakshit087/spacey/releases/latest">Download</a> · <a href="#install">Homebrew</a></p>

  <p>
    <a href="https://github.com/rakshit087/spacey/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/rakshit087/spacey?sort=semver&color=4E7A3B"></a>
    <a href="https://github.com/rakshit087/spacey/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/rakshit087/spacey/total?color=4E7A3B"></a>
    <a href="https://github.com/rakshit087/spacey/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/rakshit087/spacey/actions/workflows/ci.yml/badge.svg"></a>
    <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple">
    <a href="#install"><img alt="Homebrew" src="https://img.shields.io/badge/brew-rakshit087%2Ftap%2Fspacey-FBB040?logo=homebrew&logoColor=white"></a>
    <a href="LICENSE"><img alt="GPL-3.0-or-later licence" src="https://img.shields.io/github/license/rakshit087/spacey"></a>
  </p>
</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/cleaner-dark.png">
    <img alt="Spacey showing what it found, grouped by category, before cleaning" src="docs/screenshots/cleaner-light.png" width="900">
  </picture>
</p>

Spacey is free and open source. No account, no ads, no tracking.

## Install

With [Homebrew](https://brew.sh):

```bash
brew install --cask rakshit087/tap/spacey
```

Or download `Spacey-<version>.dmg` from the [latest release](https://github.com/rakshit087/spacey/releases/latest), open it and drag Spacey to Applications. Spacey runs on macOS 14 or later, on Apple silicon and Intel Macs.

Spacey is signed and notarized by Apple. It updates itself: it checks once a day, or choose **Spacey → Check for Updates…**. Updates are signed with Spacey's own key, so the app only installs updates that come from this project.

Using Spacey 0.1 (the older app)? It updates itself to the new native app. You can also download the new version and drag it over the old one; your cleanup history carries over.

## How it works

1. Click **Scan**. This is a preview only; nothing is deleted.
2. Look through what Spacey found, grouped by category. Open a group to see every file and folder.
3. Untick anything you want to keep. Only the ticked items are removed.
4. Click **Clean Up**. Spacey removes exactly the list you just reviewed, and keeps a history of the space you got back.

## What Spacey cleans

Clutter that apps can recreate on their own:

- User and app caches
- Browser caches (Safari, Chrome, Edge, Firefox, Arc, Brave and others); not your history, passwords or cookies
- Logs, and caches from developer tools such as Xcode, the iOS Simulator, Swift, npm, pip, Go and Cargo
- Cloud and office app caches (iCloud, Dropbox, Google Drive, Microsoft Office and others)
- Caches of apps such as Spotify, Slack, Discord, Figma and JetBrains IDEs
- Leftovers from virtualisation tools and old iPhone and iPad software downloads
- Recent-items lists and the Trash

## What Spacey never touches

Spacey protects sensitive places by default, whatever a scan finds:

- SSH and GPG keys (`~/.ssh`, `~/.gnupg`) and `~/.password-store`
- Your mail and Messages attachments
- iPhone and iPad backups
- Data of password managers, messaging apps, Photos, Notes, Calendar, Contacts and the keychain

Spacey never removes a top-level folder such as Documents, Desktop, Downloads or Library, never follows symbolic links, and leaves an app's cache alone while that app is running when clearing it could disturb it (browsers, Mail, OneDrive and others).

## Keep a path out of future scans

You can protect any folder or file for good by adding it to your whitelist. Create `~/.config/spacey/whitelist` and put one path on each line:

```text
# Keep this app's cache
~/Library/Caches/com.example.app
```

Blank lines and lines starting with `#` are ignored.

## Privacy

Spacey does its work on your Mac. The only thing it sends over the network is the daily update check to `rakshit087.github.io`. It sends no data about you, your files or your Mac.

## Build from source

Needs Xcode 26 or later (macOS 26 SDK) and Rust (via [rustup](https://rustup.rs)).

```bash
git clone https://github.com/rakshit087/spacey.git && cd spacey
swift test
scripts/bundle.sh && open build/Spacey.app
```

`scripts/bundle.sh` builds the Rust cleaning engine in `core/` and the SwiftUI app around it. See [CONTRIBUTING.md](CONTRIBUTING.md) for the dev loop and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for how the parts fit.

## Licence and credits

Spacey is free software under the [GPL-3.0-or-later licence](LICENSE). Its cleaning rules build on open-source work, mainly [Mole](https://github.com/tw93/Mole) by tw93; see [ATTRIBUTION.md](ATTRIBUTION.md).
