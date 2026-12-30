# Contributing

Bug reports, translations and fixes are welcome. For a new feature, open an issue before you write the code, so you don't spend an evening on something that doesn't fit.

Found a security problem? Don't open an issue. [SECURITY.md](SECURITY.md) tells how to report it in private.

## Reporting a bug

Use the [bug report form](https://github.com/0ld3r/Wardflare/issues/new/choose), one bug per report. A title such as "Remove in browser opens the wrong Edge profile" is easier to find later than "Extensions don't work". The most useful things are the steps that lead to the bug and your macOS version. Startup items and browser extensions tell a lot about a person, so check a screenshot before you attach it.

## Building

You need Xcode 15 or later.

```sh
swift test
./scripts/build-app.sh
open build/Wardflare.app
```

To try adding and removing startup items without touching your own, point the app at an empty folder:

```sh
mkdir -p /tmp/trial/home/Library/LaunchAgents /tmp/trial/root/Library
WARDFLARE_HOME=/tmp/trial/data WARDFLARE_SCAN_ROOT=/tmp/trial \
  build/Wardflare.app/Contents/MacOS/Wardflare
```

`--demo` opens the app with made-up data. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the code fits together.

## Sending a change

1. Start from an issue about that one thing. If there isn't one, open it.
2. Make a branch from `main`. One branch and one pull request per issue, as small as it can be.
3. A bug fix needs a test that fails without the fix.
4. If the interface changes, attach a picture. `build/Wardflare.app/Contents/MacOS/Wardflare --render screenshots` draws every view.
5. Add a line to the *Unreleased* section of [CHANGELOG.md](CHANGELOG.md) if someone using the app would notice the change.
6. Open a pull request with `Fixes #123` in the description. It is merged as a single commit once the tests pass.

Commit messages are one line that says what the commit does ("Keep hidden folders out of the disk image window"), with the reason below if it isn't obvious.

## What doesn't fit

- a helper that runs as root, or anything that handles passwords
- analytics, accounts or a new network request
- package dependencies. Sparkle is the one exception, because installing updates safely is hard to get right.
- blocking or judging software. The app shows what changed, and you decide.

## Translating

A translation is one text file, and you can do all of this on GitHub without a Mac or Xcode.

**To fix a wording**, open the file of your language in [Resources](Resources), such as `de.lproj/Localizable.strings`, and click the pencil.

**To add a language:**

1. Copy the text of an existing translation, such as [German](Resources/de.lproj/Localizable.strings).
2. In [Resources](Resources), choose *Add file → Create new file* and name it `<code>.lproj/Localizable.strings`. The code is the one Apple uses, such as `es` or `pt-BR`.
3. Paste the text and translate the right-hand side of each line. The English on the left stays as it is.
4. Open a pull request. You don't need an issue first.

The app finds the new file by itself. The tests tell if a line is broken, and the test run has pictures of every view in your language to download. The maintainer looks at every translation before it goes in.

- Keep `%@` and `%d`, which are replaced with a name or a number, in the same order.
- Use the words macOS uses in your language for things like Login Items, Firewall and Trash.
- Keep buttons short.
- Leave out a line you are unsure of. It is shown in English.
- `InfoPlist.strings` next to the other file is optional. It has one sentence, which macOS shows when it asks whether Wardflare may control Finder.

## License

Contributions are published under the same [GPL-3.0](LICENSE) license as the app.
