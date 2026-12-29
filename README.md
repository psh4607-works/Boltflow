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

## What crosses the edge?

| Drag or move | What happens on the other Mac |
| --- | --- |
| **Pointer** | The keyboard and trackpad follow the pointer. Swipe between Spaces using the active Mac’s gesture settings. |
| **Window title bar** | A live viewer opens. Click, type and scroll in the original app. Press **⌘W** in the viewer to return the window. |
| **Finder selection** | Drop files or folders into Finder to copy them. You can also use **⌘C** and **⌘V** with clipboard sharing enabled. |

> [!IMPORTANT]
> The red close button inside a shared window can close the original document. Use **⌘W** in the viewer to stop sharing.

## Connect two Macs

1. [Build the same revision](docs/building.md) on both Macs. Window sharing requires macOS 15 or later. Choose two Macs you trust and connect them with a Thunderbolt cable.
2. Open Boltflow and grant Accessibility access on both Macs. Choose **Server** on the Mac with your keyboard and **Client** on the other. Select **Thunderbolt automatic** on both.
3. Verify the certificate fingerprints before accepting the pairing. On the server, open **Server Configuration → Computers** and arrange the displays.
4. Drag a window by its title bar across a green edge. If prompted, allow Screen Recording on the sending Mac and try again.

### Arrange displays around your desk

Put the client laptop to your left and its external monitor above your main screen. Move left to reach the laptop or up to reach the monitor. Boltflow remembers each layout and leaves the macOS display arrangement intact.

<p align="center"><img src="docs/assets/displays.png" width="600" alt="Boltflow display settings with green crossing edges to the left and above the server"></p>

[Viewer shortcuts, gestures and power settings](docs/features.md) · [Finder transfer limits](src/lib/window-share/README.md#finder-file-transfers)

## Which setup fits your desk?

| Tool | Typical setup | What you can do |
| --- | --- | --- |
| [Universal Control](https://support.apple.com/en-us/102459) | Nearby Macs or iPads signed in to the same Apple Account | Control devices with one keyboard and pointer and drag content between them. |
| [Deskflow](https://github.com/deskflow/deskflow) | Computers on a network, including Windows, Linux and macOS | Share input and clipboard contents across operating systems. |
| **Boltflow** | Two Macs connected over Thunderbolt Bridge, even with different Apple Accounts | Control individual windows, copy Finder items and route the pointer to a specific display. |

## How it works

Bonjour finds the other Mac. Boltflow checks the peer’s TLS certificate and opens separate connections for input, window control, video and files. Disconnecting ends the shared view. You decide when to share again.

[Architecture and ports](docs/architecture.md) · [Testing and release checklist](docs/roadmap.md)

## Credits and license

Boltflow builds on [Deskflow](https://github.com/deskflow/deskflow) and the work of the [Synergy and Deskflow contributors](https://github.com/deskflow/deskflow/wiki/History).

Boltflow is licensed under the [GNU General Public License v2.0 only](LICENSE) with an [OpenSSL linking exception](LICENSES/LicenseRef-OpenSSL-Exception.txt). Individual files retain their own license notices.
