# Security

## Reporting a vulnerability

Please [report it in private](https://github.com/0ld3r/Wardflare/security/advisories/new) and not in a public issue. Only the maintainer sees the report.

Include the version, the steps, and what an attacker gains. A small example file helps a lot when the problem is in how something is read.

This is a one-person project, so an answer can take a few days. When a fix is out, the advisory is published and you are credited if you want to be.

## Supported versions

Only the [latest release](https://github.com/0ld3r/Wardflare/releases/latest) gets fixes.

## What counts

- removing or changing a file the user did not choose
- running code, or getting more rights, through a file the app reads
- hiding a new startup item, extension or setting from a check that should have found it
- a rating lower than the README promises
- sending anything from the Mac other than the daily version check and the download of an update you chose
- installing an update that wasn't signed by the maintainer

## What doesn't

Malware that already runs as the same user can quit Wardflare or edit its files. The app has no way to prevent that and doesn't claim to. The README lists other things it [doesn't see](README.md#what-it-watches).

## Checking a download

Releases are signed with a Developer ID and notarized by Apple. To check the app you installed:

```sh
spctl --assess --type execute --verbose /Applications/Wardflare.app
```

The answer should include `accepted` and `source=Notarized Developer ID`. Each release also has a `.sha256` file for the disk image.
