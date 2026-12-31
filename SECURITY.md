# Security policy

## Reporting a vulnerability

Please report security and privacy issues privately to [mateusz.starzec@letsgodevops.pl](mailto:mateusz.starzec@letsgodevops.pl). Use “Skryba security” in the subject. Avoid posting details in public issues or pull requests until a fix is available.

Include the app and macOS versions, impact and reproduction steps using synthetic data. Do not send real meeting audio, transcripts, credentials or unredacted logs.

## Protecting meeting data

Skryba writes plain-text Markdown files to `~/Documents/skryba`. Check iCloud Drive and backup settings before capturing confidential conversations. The microphone can remain active while the meeting client is muted.

Download builds from the [GitHub releases page](https://github.com/letsgodevops/skryba/releases). Compare the ZIP with the checksum published for the same release. A checksum detects file changes but does not authenticate the publisher. Current builds use ad hoc signing and are not notarized by Apple.
