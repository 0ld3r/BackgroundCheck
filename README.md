<div align="center">

<img src="docs/icon.png" width="128" alt="Wardflare icon">

# Wardflare

**Know when something starts running by itself on your Mac.**

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-0A66FF?style=flat-square)
![Apple silicon and Intel](https://img.shields.io/badge/Apple%20silicon%20%26%20Intel-universal-2B323D?style=flat-square)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-00167F?style=flat-square)](LICENSE)

[Install](#install) · [Update](#update) · [Uninstall](#uninstall) · [What it watches](#what-it-watches) · [Priorities](#priorities) · [Reviewing](#reviewing) · [Removing things](#removing-things) · [Privacy](#privacy) · [Support](#support)

<img src="docs/screenshots/hero.png" width="860" alt="The menu bar view in front of the main window, listing startup items with their signers">

</div>

Wardflare sits in the menu bar and tells you when an app installs something that starts by itself, when a browser gets a new extension or an extension asks for more access, or when a security setting changes. If you don't want a startup item, you can move it to the Trash from the list.

> [!NOTE]
> This is not an antivirus. It doesn't scan files, block anything or decide what is malicious. It shows what is there and what changed, and the judgement is yours.

## Features

<table>
<tr><td><img src="docs/icons/startup.svg" width="40" alt=""></td><td><b>Startup items</b><br>New launch agents, daemons and helpers, most within seconds</td><td><img src="docs/icons/extensions.svg" width="40" alt=""></td><td><b>Browser extensions</b><br>Eight browsers, and updates that ask for more</td></tr>
<tr><td><img src="docs/icons/security.svg" width="40" alt=""></td><td><b>Security settings</b><br>FileVault, Firewall, Gatekeeper and seven more</td><td><img src="docs/icons/files.svg" width="40" alt=""></td><td><b>Sensitive files</b><br>Shell startup files, cron, SSH keys, hosts</td></tr>
<tr><td><img src="docs/icons/signer.svg" width="40" alt=""></td><td><b>Who made it</b><br>The developer who signed each program</td><td><img src="docs/icons/priority.svg" width="40" alt=""></td><td><b>Priorities</b><br>What matters most is listed first</td></tr>
<tr><td><img src="docs/icons/undo.svg" width="40" alt=""></td><td><b>Reversible</b><br>Removed items go to the Trash</td><td><img src="docs/icons/private.svg" width="40" alt=""></td><td><b>Stays on your Mac</b><br>No account, no analytics</td></tr>
</table>

## Install

**[Download the latest version](https://github.com/0ld3r/Wardflare/releases/latest)**, open it and drag Wardflare to Applications. It is signed with a Developer ID and notarized by Apple.

Or with [Homebrew](https://brew.sh):

```sh
brew install --cask 0ld3r/tap/wardflare
```

Requires macOS 13 or later. Tested on macOS 15, 26 and 27. In English, Finnish, French, German and Japanese. The same download works on Apple silicon and Intel.

## Update

Wardflare looks for a new version once a day and shows it in the menu. Your settings and history are kept.

**Downloaded from GitHub**

Click the new version in the menu. Wardflare shows what has changed, and installs it if you agree. Version 1.1.0 and older can't do this: quit the app, [download the latest version](https://github.com/0ld3r/Wardflare/releases/latest) and drag it to Applications.

**Installed with Homebrew**

```sh
brew update
brew upgrade --cask 0ld3r/tap/wardflare
```

## Uninstall

**Downloaded from GitHub**

1. In Settings, turn off **Open at login**.
2. Quit Wardflare with the power button in its menu.
3. Drag Wardflare from Applications to the Trash.

To remove your settings and history too, choose **Go → Go to Folder** in Finder and delete these:

```
~/Library/Application Support/Wardflare
~/Library/Caches/io.github.0ld3r.Wardflare
~/Library/HTTPStorages/io.github.0ld3r.Wardflare
~/Library/Preferences/io.github.0ld3r.Wardflare.plist
```

**Installed with Homebrew**

```sh
brew uninstall --cask wardflare
```

Add `--zap` to remove your settings and history too.

Uninstalling doesn't bring back startup items you removed. They stay in the Trash until you empty it.

## What it watches

<table>
<tr><td><b>Startup</b></td><td>Launch agents and daemons, startup items inside apps, privileged helpers, login plug-ins, kernel and system extensions</td></tr>
<tr><td><b>Extensions</b></td><td>Chrome, Brave, Edge, Arc, Vivaldi, Chromium, Firefox, Safari</td></tr>
<tr><td><b>Security</b></td><td>FileVault, Firewall, System Integrity Protection, Gatekeeper, automatic updates, Remote Login, Screen Sharing, File Sharing</td></tr>
<tr><td><b>Files</b></td><td>Shell startup files, crontab, SSH authorized keys, <code>/etc/hosts</code></td></tr>
<tr><td><b>Management</b></td><td>Configuration profiles and MDM enrolment</td></tr>
</table>

The first check records what is already on your Mac without raising alerts. After that you hear only about changes. Startup folders are watched all the time, everything else is checked on a schedule you choose (hourly by default).

<p align="center">
<img src="docs/screenshots/extensions.png" width="49%" alt="Browser extensions listed by browser and profile">
<img src="docs/screenshots/security.png" width="49%" alt="Security settings with their current state">
</p>

<details>
<summary><b>What it doesn't see</b></summary>
<br>

- Apps that open themselves at login through macOS's newer login item system, and apps outside the Applications folders or more than one folder deep in them. Wardflare sees the helpers and agents an app keeps inside itself, but not an app that registers itself as a whole. macOS lists them all in System Settings → General → Login Items & Extensions and notifies you about new ones itself.
- Browser extensions loaded unpacked in developer mode, and the parts Chrome and Edge install for themselves and hide from their own extension list.
- New versions of an extension that ask for nothing more, or of a program from the same developer.
- Permissions a browser extension asks for while it is running, and those of older Safari app extensions and content blockers.
- Anything that doesn't try to stay on your Mac, such as a program you run once.
- Changes made and undone between two checks.

It runs with your own user rights. Malware running as the same user could quit it or edit its records, so treat it as an early notice rather than a line of defence.

</details>

## Priorities

<table>
<tr><td>🔴 <b>High</b></td><td>A new startup item that is unsigned, tampered with, a script or system command, or can't be checked. A login plug-in, a new SSH key or a configuration profile. FileVault, Gatekeeper or System Integrity Protection turned off.</td></tr>
<tr><td>🟠 <b>Medium</b></td><td>A startup item from a developer who is new on this Mac, or one started with its own arguments. A new browser extension, or one whose update asks for more. Firewall off, or remote access opened.</td></tr>
<tr><td>⚪️ <b>Low</b></td><td>An update from a developer you already have. Something removed.</td></tr>
</table>

In Settings you choose which of these send a notification. The priority says how soon something deserves a look, not whether it is harmful.

## Reviewing

Whatever is new or needs attention is listed at the top of the window and in the menu. *Start review* goes through the list one item at a time: what it does, who signed it and which file it belongs to. Keep it, remove it or leave it for later. You are asked again if its startup file, its signer or the setting changes, if an extension asks for more, or if it goes away and comes back. What rates high stays on the list until you decide, the rest for a week.

<p align="center">
<img src="docs/screenshots/review.png" width="60%" alt="One new startup item with its program, signer and file, and buttons to keep or remove it">
</p>

## Removing things

**Startup items** go to the Trash, so you can put them back. A launch agent is also stopped. A daemon keeps running until the next restart.

For items outside your home folder, Finder does the move. macOS asks once whether Wardflare may control Finder, and Finder asks for your password. Wardflare never sees the password and has no helper running as root.

**Startup items inside apps** are switched off in the app itself or in System Settings, which the review opens for you.

**Browser extensions** are removed in the browser. In Chrome and its relatives the button opens the extension's page in the right profile. In Firefox and Safari it opens the browser.

Removing a startup item doesn't uninstall the app that created it, and the app may add it back the next time it runs. If it does, you get a notification.

## Privacy

Everything it records stays in `~/Library/Application Support/Wardflare`. There are no accounts, analytics or crash reports. Once a day the app asks GitHub for the list of versions, and you can turn that off. It downloads a new version from GitHub when you choose to install it. There are no other network requests. *Report a bug* in Settings opens a form in your browser with your app and macOS versions filled in. Nothing is sent until you submit it.

## Build from source

You need Xcode 15 or later.

```sh
git clone https://github.com/0ld3r/Wardflare.git
cd Wardflare
./scripts/build-app.sh
open build/Wardflare.app
```

[How it works](docs/ARCHITECTURE.md) describes the code and the security decisions behind it.

## Contributing

Found a bug? [CONTRIBUTING.md](CONTRIBUTING.md) tells how to report, build and send a change. Missing your language? [Translating](CONTRIBUTING.md#translating) takes one text file and no Mac. Report a vulnerability [in private](SECURITY.md). [CHANGELOG.md](CHANGELOG.md) lists what has changed.

## Support

Wardflare is free, with every feature included. If it is useful to you, you can sponsor its development.

<a href="https://github.com/sponsors/0ld3r"><img src="docs/icons/sponsor.svg" width="150" alt="Sponsor 0ld3r on GitHub"></a>

## See also

[KnockKnock and BlockBlock](https://objective-see.org/tools.html) by Objective-See cover similar ground in more depth. BlockBlock can stop an item before it is installed, which Wardflare can't.

## License

[GPL-3.0](LICENSE). Updates are installed by [Sparkle](https://sparkle-project.org), which has the MIT license.
