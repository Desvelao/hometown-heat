# Help and licence

## Report a problem

Open an issue on the [project's repository]({{ app_url }}/issues). Include the version shown in the corner of the
title screen, your device, and what you did. See the [player manual](manual.md#problems) first.

**Security problems:** report them privately, through the repository's [Security tab]({{ app_url }}/security)
(**Report a vulnerability**), not in a public issue. Only the latest release is supported.

## Which file to download

Every [release]({{ app_url }}/releases) has these files:

| File | For |
|---|---|
| `.apk` | Android phones and tablets |
| `.aab` | app stores only: it cannot be installed by hand |
| `-linux.deb`, `-linux.rpm` | Debian, Ubuntu / Fedora, openSUSE |
| `-linux.tar.gz`, `-linux.x86_64` | other Linux |
| `-windows.exe` | Windows |
| `SHA256SUMS` | checksums of the files above |

## Check a download

On Linux, in the folder with the file and `SHA256SUMS`:

```bash
sha256sum -c SHA256SUMS --ignore-missing
```

On Windows, compare the output of `certutil -hashfile <file> SHA256` with the line for that file.

## Licence

The game's code and its own content are under the MIT licence (`LICENSE` in the repository). Fonts, libraries and
map data from others keep their own licences: see [third-party components](third_party.md). The same list is in the
game under **CREDITS**.
