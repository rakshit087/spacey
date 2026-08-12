# Spacey

**A calm way to clear the clutter on your computer.**

Spacey finds caches, temporary files, and other safe-to-remove clutter, then lets you look through every item before anything is deleted. As you free space, your little plant grows too.

[Download the latest release](../../releases) · [Report a problem](../../issues)

![Spacey in day mode](./assets/Screenshot%202026-07-15%20at%2010.51.02%E2%80%AFAM.png)

## What Spacey cleans

Spacey focuses on clutter that apps can recreate. Depending on your system, that includes:

- User and application caches
- Browser caches
- Temporary and incomplete downloads
- Logs and developer-tool caches
- Cloud, office, and application-support caches
- Trash and common leftovers

Support is available for macOS, Linux, and Windows. On Windows, Spacey scans
user-owned temporary files, Explorer thumbnails, browser caches, developer-tool
caches, and common application caches. It does not touch browser history,
cookies, saved credentials, the registry, Defender quarantine, or Windows
Update files.

## Get started

- Open **Cleaner** and click **Scan…** to see what Spacey finds.
- Review the results and choose exactly what you want to clean.
- Watch your plant grow as you reclaim space.

## How to use Spacey

1. Open **Cleaner** and click **Scan…**. This first step is a preview only; it does not delete files.
2. Look through the results. Expand folders to see their contents.
3. Clear a checkbox to keep an item or folder. Selected items are the only ones Spacey will remove.
4. Click **Clean Up** when you are happy with the selection.
5. Visit **Activity** whenever you want to see your cleanup history and total space reclaimed.

When you choose **Clean Up**, Spacey uses the list you have just reviewed.

## Can't open Spacey?

On macOS, try opening Spacey once, then go to **System Settings → Privacy & Security** and choose **Open Anyway**. Enter your Mac password if prompted, then open Spacey again. Apple documents the full process in its [app-opening guide](https://support.apple.com/en-ie/102445).

## Keep a path out of future scans

You can permanently protect a folder or file by adding it to your whitelist. Create `~/.config/spacey/whitelist`, then put one path on each line:

```text
# Keep this application's cache
~/Library/Caches/com.example.app
```

Blank lines and lines starting with `#` are ignored. Spacey also protects sensitive locations by default, including SSH and GPG keys, Mail data, Messages attachments, and iOS device backups.

On Windows, `~` means your user-profile directory. You can use the same
whitelist file at `%USERPROFILE%\.config\spacey\whitelist`.

## Maintaining scan targets

The declarative scan targets for Windows, macOS, and Linux live in
`src-tauri/src/scan_config.rs`. Windows rules name their base directory, scan
behavior, and (for browsers) processes that must be closed; macOS and Linux
path sets are grouped there by category. Traversal, age checks, exclusions, and
deletion safety remain in the shared cleaner engine.

## License and credits

Spacey is free software under the [GPL-3.0-or-later license](./LICENSE). Its cleaner behavior builds on open-source work; see [ATTRIBUTION.md](./ATTRIBUTION.md) for the full provenance and acknowledgements.
