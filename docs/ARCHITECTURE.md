# How Wardflare works

Wardflare compares what is on the Mac now with what was there at the last check, and tells you about the difference. It is a Swift package without an Xcode project. The only dependency is [Sparkle](https://sparkle-project.org), which installs updates.

## The two halves

`Sources/WardflareCore` finds things, compares them and removes them. It has no interface and almost all of the tests.

| File | What it does |
|---|---|
| `Collectors.swift` | One collector per source: launch items, startup items inside apps, helpers, shell files, cron, profiles, browsers, security settings |
| `Access.swift` | What a browser extension may use, and what an update adds to it |
| `Signature.swift` | Reads who signed a program and whether the signature is intact |
| `Engine.swift` | Runs the collectors, compares the result with the last one, and decides what needs attention |
| `Severity.swift` | Rates a change high, medium or low |
| `Review.swift` | Keeps track of what you have decided about each finding |
| `Removal.swift` | Checks that an item may be removed, and moves it to the Trash |
| `Store.swift` | Reads and writes the files on disk |

`Sources/Wardflare` is the SwiftUI app: the menu, the window, notifications and updates. `AppModel.swift` connects it to the core, and `Updater.swift` to Sparkle. The icon and the README screenshots are drawn by the app itself, from made-up data in `Demo.swift`.

## A check

```mermaid
flowchart LR
    A[Launch, timer, wake<br>or changed folder] --> B[Collectors]
    B --> C[Compare with<br>last snapshot]
    C --> D[Rate changes]
    D --> E[Write change log]
    E --> F[Save snapshot]
    F --> G[Notify]
```

- The startup folders are watched all the time. A change there starts a check four seconds later, because installers write several files in a row.
- The first check is a silent baseline. So is the first successful run of a collector that a new version adds.
- A collector that fails keeps its previous items, and the window says what could not be checked. Otherwise one failed command would look like everything had been removed.
- Changes are written to the log before anyone is notified, so a failed notification can't lose one.

## What counts as a change

Each item has a fingerprint. For launch items and shell files it is a hash of the file, for a setting it is the value. A launch item also counts as changed when the program behind it gets a different signer.

A browser extension also counts as changed when it can use something it couldn't before: a named permission, or a site that the old ones don't cover. Sites are compared by host, and an extension that could only read http pages gains access when it can read https. The newest version on disk counts, even if the browser is still waiting for you to accept it.

Any other new version of an extension, or of a program from the same developer, is not a change. Reporting those would mean a notification for every update.

The signers a rating trusts come from the previous snapshot, not from the files as they are now. A program that has been replaced can't vouch for itself.

## Files on disk

Everything is in `~/Library/Application Support/Wardflare`.

| File | Contents |
|---|---|
| `snapshot.json` | What the last check found |
| `changes.jsonl` | One change per line, oldest first |
| `preferences.json` | Settings, muted items and review decisions |

A file that can't be read is moved aside as `*.damaged.json` instead of being overwritten.

## Security decisions

**Nothing runs as root.** Some things are therefore out of reach, such as macOS's own list of login items, and the app says so when a check fails. To remove an item from `/Library`, the app asks Finder to do it, and Finder asks for the password. If you can't write to the folder the app is in, Sparkle has macOS ask for an administrator's password to install an update.

**Names and paths are untrusted.** They come from files other software wrote. Text goes through `clean()` before it is shown, and commands get their arguments as a list, never through a shell.

**Removal checks the path again**, even though it comes from the app's own snapshot. Only a plain file name directly inside one of the known startup folders is accepted. Links are moved as links, never followed.

**A known signature doesn't excuse a command.** `/bin/sh` is signed by Apple, but what matters is the script it is given. Startup items that run a shell, an interpreter or a system tool always rate high.

**Network requests only for updates.** Once a day the app asks GitHub for the list of versions. A new version is downloaded when you choose to install it, and it has to be signed with the key whose public half is in the app.

The app runs with your user rights, so malware running as you could quit it or edit its files. That is a limit of the design. [SECURITY.md](../SECURITY.md) says what counts as a vulnerability.

## Tests

`swift test` runs everything. The core tests build a throwaway home folder and never read the real one. `ReviewTests` clicks through the real review window outside the screen.

`scripts/smoke-test.sh` starts the built app against an empty folder. GitHub Actions runs the tests, the build and the smoke test for every change on macOS 26 with Intel, and saves screenshots. Before a release the same is started by hand on Apple silicon with macOS 15, 26 and 27, because GitHub doesn't always have those machines free.

What the tests can't cover is the permission prompt for notifications, the password prompt in Finder and opening at login. Try those by hand when you change them.

## Releases

A release starts with `gh workflow run test.yml`, which tests the commit on every system. `scripts/release.sh` stops if that run hasn't passed. It then runs the tests here, builds for both architectures, signs the app, has it notarized by Apple and packs it into a disk image, which is signed and notarized too. It also writes `appcast.xml`, the list of versions that installed copies read from the latest release, with the signature of the disk image. It publishes nothing: at the end it prints the commands that do. `--dry-run` goes through the same steps without the certificate.

Version numbers follow [Semantic Versioning](https://semver.org). The release notes are the version's section in [CHANGELOG.md](../CHANGELOG.md).
