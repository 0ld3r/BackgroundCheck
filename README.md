# BackgroundCheck

A small Mac menu bar app that tells you when something arranges to start by itself, when a browser gets a new extension, or when a security setting changes. Startup items you don't want can be moved to the Trash from the list.

<img src="docs/screenshots/menu.png" width="412" alt="The menu bar view: three things to review, counts of startup items, extensions and security settings, and recent changes">

BackgroundCheck is not an antivirus. It doesn't scan files, block anything or decide what is malicious. It shows what is there and what changed, and the judgement is yours.

## What it watches

| | |
|---|---|
| **Startup** | Launch agents and daemons, privileged helpers, login plug-ins, kernel and system extensions |
| **Extensions** | Chrome, Brave, Edge, Arc, Vivaldi, Chromium, Firefox and Safari, listed by browser profile |
| **Security** | FileVault, Firewall, System Integrity Protection, Gatekeeper, automatic updates, Remote Login, Screen Sharing, File Sharing |
| **Files** | Shell startup files, crontab, SSH authorized keys, `/etc/hosts` |
| **Management** | Configuration profiles and MDM enrolment |

The first check records what is already on your Mac without raising alerts. After that you hear only about changes. New files in the startup folders are noticed within seconds, everything else on a schedule you choose (hourly by default).

For each startup item you see the program it runs and who signed it. Unsigned programs and broken signatures are marked.

<img src="docs/screenshots/startup.png" width="612" alt="The Startup view: launch agents and daemons with their program paths, signers and a Remove button">

## What it doesn't see

- Apps that use the newer "Open at Login" mechanism. macOS lists those in System Settings → General → Login Items & Extensions and notifies you about them itself.
- Anything that doesn't try to stay on your Mac, such as a program you run once.
- Changes made and undone between two checks.

It also runs with your own user rights. Malware running as the same user could quit it or edit its records, so treat it as an early notice rather than a line of defence.

## Install

Requires macOS 13 or later, on Apple silicon or Intel. Developed and tested on macOS 26.

```sh
brew install --cask 0ld3r/tap/backgroundcheck
```

Or download the zip from [Releases](https://github.com/0ld3r/BackgroundCheck/releases/latest), unpack it and drag the app to Applications. Releases are signed with a Developer ID and notarized by Apple.

## How removing works

**Startup items** go to the Trash, so you can put them back. A launch agent is also stopped. A daemon keeps running until the next restart. For items outside your home folder, Finder does the move and asks for your password. BackgroundCheck never sees the password and has no helper running as root.

Only files directly inside the startup folders can be removed. Symbolic links in system folders are left alone, because Finder would delete the file they point to.

**Browser extensions** are removed in the browser. The button opens the extension's page in the right profile, and you remove it there. Deleting the files directly would leave the browser with a broken entry.

Removing a startup item doesn't uninstall the app that created it, and the app may add it back the next time it runs. If it does, you get a notification.

## Privacy

Everything stays on your Mac, in `~/Library/Application Support/BackgroundCheck`. There are no accounts, analytics or crash reports.

The app makes one kind of network request: once a day it asks GitHub for the latest version number. You can turn that off in Settings.

## Build from source

You need Xcode 15 or later.

```sh
swift test
./scripts/build-app.sh
open build/BackgroundCheck.app
```

To try it without touching your real data, point it at another folder:

```sh
BACKGROUNDCHECK_HOME=/tmp/trial build/BackgroundCheck.app/Contents/MacOS/BackgroundCheck --check
```

The screenshots use made-up data and are drawn by the app itself: `--render docs/screenshots --lang en`.

## Translations

The interface is in English and Finnish. To add a language, copy `Resources/fi.lproj/Localizable.strings` to a folder named after your language code, translate the right-hand side, and add the language to `Language.available` in `Localization.swift` and to `CFBundleLocalizations` in `Info.plist`.

## See also

[KnockKnock and BlockBlock](https://objective-see.org/tools.html) by Objective-See cover similar ground in more depth. BlockBlock can stop an item before it is installed, which BackgroundCheck can't.

## License

[GPL-3.0](LICENSE)
