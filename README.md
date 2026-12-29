<div align="center">

<img src="docs/icon.png" width="128" alt="BackgroundCheck icon">

# BackgroundCheck

**Know when something starts running by itself on your Mac.**

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-0A66FF?style=flat-square)
![Apple silicon and Intel](https://img.shields.io/badge/Apple%20silicon%20%26%20Intel-universal-2B323D?style=flat-square)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-00167F?style=flat-square)](LICENSE)

[Install](#install) · [What it watches](#what-it-watches) · [Priorities](#priorities) · [Reviewing](#reviewing) · [Removing things](#removing-things) · [Privacy](#privacy) · [Support](#support)

<img src="docs/screenshots/hero.png" width="860" alt="The menu bar view in front of the main window, listing startup items with their signers">

</div>

BackgroundCheck sits in the menu bar and tells you when an app installs something that starts by itself, when a browser gets a new extension, or when a security setting changes. If you don't want a startup item, you can move it to the Trash from the list.

> [!NOTE]
> This is not an antivirus. It doesn't scan files, block anything or decide what is malicious. It shows what is there and what changed, and the judgement is yours.

## Features

| | | | |
|:-:|---|:-:|---|
| <img src="docs/icons/startup.svg" width="40" alt=""> | **Startup items**<br>New launch agents, daemons and helpers, noticed within seconds | <img src="docs/icons/extensions.svg" width="40" alt=""> | **Browser extensions**<br>Eight browsers, listed by profile |
| <img src="docs/icons/security.svg" width="40" alt=""> | **Security settings**<br>FileVault, Firewall, Gatekeeper and seven more | <img src="docs/icons/files.svg" width="40" alt=""> | **Sensitive files**<br>Shell startup files, cron, SSH keys, hosts |
| <img src="docs/icons/signer.svg" width="40" alt=""> | **Who made it**<br>The developer who signed each program | <img src="docs/icons/priority.svg" width="40" alt=""> | **Priorities**<br>What matters most is listed first |
| <img src="docs/icons/undo.svg" width="40" alt=""> | **Reversible**<br>Removed items go to the Trash | <img src="docs/icons/private.svg" width="40" alt=""> | **Stays on your Mac**<br>No account, no analytics |

## Install

**[Download the latest version](https://github.com/0ld3r/BackgroundCheck/releases/latest)**, open it and drag BackgroundCheck to Applications. It is signed with a Developer ID and notarized by Apple.

Or with [Homebrew](https://brew.sh):

```sh
brew install --cask 0ld3r/tap/backgroundcheck
```

Requires macOS 13 or later. Tested on macOS 15, 26 and 27.

## What it watches

| | |
|---|---|
| **Startup** | Launch agents and daemons, privileged helpers, login plug-ins, kernel and system extensions |
| **Extensions** | Chrome, Brave, Edge, Arc, Vivaldi, Chromium, Firefox, Safari |
| **Security** | FileVault, Firewall, System Integrity Protection, Gatekeeper, automatic updates, Remote Login, Screen Sharing, File Sharing |
| **Files** | Shell startup files, crontab, SSH authorized keys, `/etc/hosts` |
| **Management** | Configuration profiles and MDM enrolment |

The first check records what is already on your Mac without raising alerts. After that you hear only about changes. Startup folders are watched all the time, everything else is checked on a schedule you choose (hourly by default).

<p align="center">
<img src="docs/screenshots/extensions.png" width="49%" alt="Browser extensions listed by browser and profile">
<img src="docs/screenshots/security.png" width="49%" alt="Security settings with their current state">
</p>

<details>
<summary><b>What it doesn't see</b></summary>
<br>

- Apps that use the newer "Open at Login" mechanism. macOS lists those in System Settings → General → Login Items & Extensions and notifies you about them itself.
- Browser extensions loaded unpacked in developer mode, and the parts Chrome and Edge install for themselves and hide from their own extension list.
- New versions of an extension, or of a program from the same developer.
- Anything that doesn't try to stay on your Mac, such as a program you run once.
- Changes made and undone between two checks.

It runs with your own user rights. Malware running as the same user could quit it or edit its records, so treat it as an early notice rather than a line of defence.

</details>

## Priorities

| | |
|---|---|
| 🔴 **High** | A new startup item that is unsigned, tampered with, a script or system command, or can't be checked. A login plug-in, a new SSH key or a configuration profile. FileVault, Gatekeeper or System Integrity Protection turned off. |
| 🟠 **Medium** | A startup item from a developer who is new on this Mac, or one started with its own arguments. A new browser extension. Firewall off, or remote access opened. |
| ⚪️ **Low** | An update from a developer you already have. Something removed. |

In Settings you choose which of these send a notification. The priority says how soon something deserves a look, not whether it is harmful.

## Reviewing

Whatever is new or needs attention is listed at the top of the window and in the menu. *Start review* goes through the list one item at a time: what it does, who signed it and which file it belongs to. Keep it, remove it or leave it for later. You are asked again if its startup file, its signer or the setting changes, or if it goes away and comes back. What rates high stays on the list until you decide, the rest for a week.

<p align="center">
<img src="docs/screenshots/review.png" width="60%" alt="One new startup item with its program, signer and file, and buttons to keep or remove it">
</p>

## Removing things

**Startup items** go to the Trash, so you can put them back. A launch agent is also stopped. A daemon keeps running until the next restart.

For items outside your home folder, Finder does the move. macOS asks once whether BackgroundCheck may control Finder, and Finder asks for your password. BackgroundCheck never sees the password and has no helper running as root.

**Browser extensions** are removed in the browser. In Chrome and its relatives the button opens the extension's page in the right profile. In Firefox and Safari it opens the browser.

Removing a startup item doesn't uninstall the app that created it, and the app may add it back the next time it runs. If it does, you get a notification.

## Privacy

Everything stays in `~/Library/Application Support/BackgroundCheck`. There are no accounts, analytics or crash reports. The app makes one kind of network request: once a day it asks GitHub for the latest version number, and you can turn that off.

## Build from source

You need Xcode 15 or later.

```sh
git clone https://github.com/0ld3r/BackgroundCheck.git
cd BackgroundCheck
./scripts/build-app.sh
open build/BackgroundCheck.app
```

`swift test` runs the tests.

The interface is in English and Finnish. To add a language, copy `Resources/fi.lproj` to a folder named after your language code, translate the right-hand side, and add the language to `Language.available` in `Localization.swift` and to `CFBundleLocalizations` in `Info.plist`.

## Support

BackgroundCheck is free, with every feature included. If it is useful to you, you can sponsor its development.

<a href="https://github.com/sponsors/0ld3r"><img src="docs/icons/sponsor.svg" width="150" alt="Sponsor 0ld3r on GitHub"></a>

## See also

[KnockKnock and BlockBlock](https://objective-see.org/tools.html) by Objective-See cover similar ground in more depth. BlockBlock can stop an item before it is installed, which BackgroundCheck can't.

## License

[GPL-3.0](LICENSE)
