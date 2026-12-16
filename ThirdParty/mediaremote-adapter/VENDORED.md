# MediaRemote Adapter

Source: https://github.com/ungive/mediaremote-adapter
Pinned commit: `14eed9389241d06e29f7326c19e9ebc6ec8a5f36`
Retrieved: 18 November 2026
License: BSD-3-Clause, reproduced in `LICENSE` and packaged with br0.

The source, include and bin directories are unmodified upstream files.
`script/build_media_adapter.sh` builds the framework from these sources with
the local Apple toolchain. No competitor app binary or GPL app implementation
is used.

The adapter reads the active macOS Now Playing session and sends media
commands through a private macOS interface. It invokes the system Perl host
because macOS 15.4 and later restrict direct access from third-party apps.
It does not disable SIP, change entitlements, record audio, scan browser tabs
or install a background service. This interface can change in future macOS
releases. Music and Spotify remain explicit fallback connections.
