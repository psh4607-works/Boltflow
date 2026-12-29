<p align="center"><img src="src/apps/res/Boltflow.png" width="96" alt=""></p>
<h1 align="center">Boltflow</h1>
<p align="center"><strong>One cable. Two Macs. One workspace.</strong></p>
<p align="center">
  <img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-24292f">
  <img alt="Thunderbolt" src="https://img.shields.io/badge/Thunderbolt-5c43ce">
  <a href="LICENSE"><img alt="GPL-2.0-only" src="https://img.shields.io/badge/license-GPL--2.0--only-11677a"></a>
</p>
<p align="center">English · <a href="README.ko.md">한국어</a></p>

Use one keyboard and trackpad across two Macs. Drag a window to the other screen and keep working in the same app. The app and its files stay on the Mac where you opened them.

![Illustration of a window crossing between two Macs connected by Thunderbolt](docs/assets/boltflow-banner.png)

[Build Boltflow](docs/building.md) · [Pair your Macs](docs/getting-started.md) · [Troubleshooting](docs/troubleshooting.md) · [Upgrading](docs/migration.md)

## What's new in Boltflow?

Boltflow builds on [Deskflow’s](https://github.com/deskflow/deskflow) keyboard, mouse, clipboard and TLS support. Connect two Macs over Thunderbolt to work with a **live window** on either display, **copy files** between machines and **switch Spaces** on the Mac under your pointer.

| Feature | Deskflow | Boltflow |
| --- | :---: | :---: |
| Keyboard and mouse sharing | ✅ | ✅ |
| Clipboard sharing | ✅ | ✅ |
| TLS encryption | ✅ | ✅ |
| Automatic discovery on Thunderbolt Bridge | — | ✅ |
| Single-window video streaming | — | ✅ |
| Interactive remote windows | — | ✅ |
| Pointer routing to individual displays across Macs | — | ✅ |
| Interactive Spaces swipes on the remote Mac | — | ✅ |
| Finder file drag and drop between Macs | — | ✅ |
| Thunderbolt display wake and sleep controls | — | ✅ |

This comparison covers [Deskflow for macOS at `df2e604`](https://github.com/deskflow/deskflow/tree/df2e604e7853a2d43d125d0e0d0216435cbb54a2) and two Macs running Boltflow in **Thunderbolt automatic** mode. A dash means the feature isn't built into that configuration.

## What crosses the screen edge?

| Cross a shared edge with… | What happens |
| --- | --- |
| The pointer | Keyboard and trackpad input follow you to the display you entered. |
| A window title bar | An interactive view opens on the other Mac. The original app keeps running where it started. |
| A Finder selection | Drop it in Finder to copy files or folders. The originals stay in place. |

### Connect directly over Thunderbolt

Select **Thunderbolt automatic** on both Macs. Bonjour finds the server on Thunderbolt Bridge without a manually entered IP address or a shared Apple Account. Boltflow retries discovery after a link interruption and can fall back to direct IPv4 if the IPv6 route disappears.

Manual mode keeps the original computer grid. Use automatic mode for per-display routing, live windows and Finder transfers.

### Work in a window from the other Mac

Drag a title bar across a green edge. Once the other Mac receives the first frame, Boltflow moves the original window out of the way. You can click controls, type, scroll and drag to select text in the viewer. **Each Mac can share one window at the same time.** Sending another replaces the window you were sharing in that direction.

Capture follows the source window’s size and Retina pixel density. Use **⌘1** for actual pixels, **Option-drag** to pan and **⌘0** to fit the viewer. JPEG compression and [capture limits](src/lib/window-share/README.md#viewer-controls) can affect fine detail.

Drag the viewer back across the edge or press **⌘W** to return the window. Disconnecting normally restores its previous size and position. Force-quitting the sender can prevent restoration. Reconnecting does not resume a shared view until you drag the window again.

> [!IMPORTANT]
> The red close button inside the viewer can close the original document. Use **⌘W** in the viewer to stop sharing.

### Arrange displays around your desk

Put the client laptop to your left and its external monitor above your main screen. Move left to reach the laptop or up to reach the monitor. Green segments show where pointers and windows can cross.

<p align="center"><img src="docs/assets/displays.png" width="600" alt="The client laptop sits left of the server and its external monitor sits above it. Green lines mark both crossing edges."></p>

Boltflow remembers layouts by display configuration and restores the matching one when you reconnect a monitor. The client’s physical mouse still follows its own macOS display arrangement.

### Swipe between Spaces

With **Trackpad shortcuts** enabled on the server, Boltflow follows the active Mac’s three- or four-finger swipe settings. Swipe horizontally and watch the remote desktop follow your fingers. Pause mid-swipe, reverse direction to cancel or release to finish. A disconnect cancels an interrupted gesture.

### Copy Finder items and control clipboard access

Enable clipboard sharing in the direction you need. You can block outgoing and incoming clipboard transfers independently on each Mac.

- **Copy and paste.** Select files or folders in Finder, press **⌘C**, then focus the destination folder on the other Mac and press **⌘V**. The receiving Mac requests the contents when you paste.
- **Drag and drop.** Use the server’s pointing device in either direction. Drop onto a Finder folder, window or desktop. Press **Esc** before dropping to cancel.
- **Track a copy.** Follow progress or cancel from the transfer panel. Boltflow numbers duplicate names and removes incomplete copies after cancellation or disconnect.

Each direction supports one active transfer. Copies preserve folder structure and contents, but omit permissions, timestamps and extended attributes. See [Finder transfer limits](src/lib/window-share/README.md#finder-file-transfers) for details.

### Choose when displays wake and Macs sleep

Open **Power…** on each Mac in automatic mode. Wake the display when you connect the cable, or wake the client display when the remote pointer enters. You can keep a connected Mac from sleeping while idle and limit that setting to AC power. The screen lock stays in effect.

### Fine-tune remote input

In **Edit → macOS**, the server can send **Control-Space** when you press Caps Lock on a remote screen. The client can move the pointer away from the Dock when you leave so an icon does not stay highlighted. Restart Boltflow after changing these options.

When UTM is frontmost on the client, Boltflow keeps vertical wheel events reaching the guest while Shift is held. The guest receives Shift separately.

## Architecture and security

Bonjour locates the peer. Verify its TLS certificate fingerprint before accepting it. The paired Macs use separate TCP connections for input, window control, video and files. The diagram shows the default server ports.

```mermaid
flowchart LR
    S["Server Mac"] <-->|"24800 · Input and clipboard"| C["Client Mac"]
    S <-->|"24860 · Window control"| C
    S <-->|"24861 · Window video"| C
    S <-->|"24862 · Finder files"| C
```

A shared window lets the other Mac act on the original document. Share only with a trusted peer. Disconnecting ends the session and invalidates pending Finder copy offers.

[Connection details](docs/architecture.md) · [Viewer controls and limitations](src/lib/window-share/README.md#viewer-controls)

## Connect two Macs

1. [Build the same revision](docs/building.md) on both Macs. Window sharing requires macOS 15 or later. Choose two Macs you trust and connect them with a Thunderbolt cable.
2. Open Boltflow and grant Accessibility access on both Macs. Choose **Server** on the Mac with your keyboard and **Client** on the other. Select **Thunderbolt automatic** on both.
3. Verify the certificate fingerprints before accepting the pairing. On the server, open **Server Configuration → Computers** and arrange the displays.
4. Drag a window by its title bar across a green edge. If prompted, allow Screen Recording on the sending Mac and try again.

## Which setup fits your desk?

| Tool | Typical setup | What you can do | |
| --- | --- | --- | --- |
| [Universal Control](https://support.apple.com/en-us/102459) | Nearby Macs or iPads signed in to the same Apple Account | Control devices with one keyboard and pointer and drag content between them. | |
| [Deskflow](https://github.com/deskflow/deskflow) | Computers on a network, including Windows, Linux and macOS | Share input and clipboard contents across operating systems. | |
| **Boltflow** | Two Macs connected over Thunderbolt Bridge, even with different Apple Accounts | Control individual windows, copy Finder items and route the pointer to a specific display. | |

## Documentation

[Feature guide](docs/features.md) · [Troubleshooting](docs/troubleshooting.md) · [Migration](docs/migration.md) · [Testing and release checklist](docs/roadmap.md)

## Credits and license

Boltflow builds on [Deskflow](https://github.com/deskflow/deskflow) and the work of the [Synergy and Deskflow contributors](https://github.com/deskflow/deskflow/wiki/History).

Boltflow is licensed under the [GNU General Public License v2.0 only](LICENSE) with an [OpenSSL linking exception](LICENSES/LicenseRef-OpenSSL-Exception.txt). Individual files retain their own license notices.
