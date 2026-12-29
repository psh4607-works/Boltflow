# Boltflow

**One cable. Two Macs. One workspace.** Share a keyboard and trackpad, then drag a window across the edge of one Mac to work with it on the other. The app and its documents stay on the original Mac.

Boltflow builds on [Deskflow](https://github.com/deskflow/deskflow) and its keyboard, mouse and clipboard sharing. The features below are specific to our macOS build, **Boltflow.app**. Official Deskflow downloads do not include these additions.

## What we added

| Feature | How it works |
| --- | --- |
| Thunderbolt pairing | Discover a paired Mac over Thunderbolt Bridge with Bonjour. If the direct IPv6 route disappears, the connection can fall back to direct IPv4. Manual connections remain available. |
| Per-display routing | Place each remote display independently. For example, put the other Mac’s laptop screen to your left and its external monitor above you. Move across the corresponding edge to reach either one. Layouts are saved for each display configuration. |
| Single-window sharing | Drag a title bar across a shared edge. The other Mac shows a live, interactive view of that window. Each Mac can share one window in each direction at a time. |
| Trackpad gestures | Swipe between Spaces on the active Mac using its gesture settings. The transition follows your fingers and can be reversed before release. |
| Display power | Configure display wake and idle sleep behavior for the Thunderbolt connection. |
| Input and diagnostics | Preserve Shift-scrolling in UTM on macOS and trace pointer transitions when diagnosing unexpected cursor movement. |

## Try window sharing

Use matching personal builds on two trusted Macs running macOS 15 or later. When configuring CMake, enable `-DMAC_PERSONAL_BUILD=ON` and set `CMAKE_OSX_DEPLOYMENT_TARGET` explicitly to 15.0 or later.

1. Connect the Macs over Thunderbolt, select **Thunderbolt automatic** on both and confirm the trusted pairing. Manual mode uses the computer grid and does not enable window sharing.
2. On the server, open **Server Configuration → Computers**. Arrange the displays to match your desk. Green segments mark the edges you can cross.
3. Allow Accessibility for remote input and Screen Recording on the sending Mac. Drag a window by its title bar to a green edge, then release. The original window moves out of the way while the viewer is active.
4. Press **⌘W** in the viewer to bring the window back, or choose **↩ 가져오기** on the source Mac. Clicking the red close button inside the shared image can close the original document.

Sharing ends on disconnect. Reconnecting requires a new drag. Full-screen windows, separate pop-ups and apps with custom title bars may behave differently.

See the [window sharing guide](../src/lib/window-share/README.md) for zoom controls, input limitations, separate control and video connections, and test instructions.

## Upgrading from DeskflowPersonal

Quit DeskflowPersonal before starting Boltflow. To keep existing pairings and layouts, Boltflow uses the same settings and certificate directory (`~/Library/DeskflowPersonal`) and display profiles (`~/Library/Application Support/DeskflowPersonal/Displays`). macOS may prompt again for Accessibility and Screen Recording because the bundle ID has changed to `io.github.psh4607-works.boltflow`.

## Finder file transfers

With clipboard sharing enabled, copy files and folders between paired Macs using ⌘C and ⌘V in Finder, or drag them across a connected display edge. Sharing a window alone leaves its files on the source Mac. See the [Finder guide](../src/lib/window-share/README.md#finder-file-transfers) for supported destinations and limits.

## Credits and license

Thanks to the [Deskflow contributors](https://github.com/deskflow/deskflow/graphs/contributors) and the original [Synergy project](https://github.com/deskflow/deskflow/wiki/History).

This project is licensed under [GPL-2.0](../LICENSE) with an [OpenSSL exception](../LICENSES/LicenseRef-OpenSSL-Exception.txt).
