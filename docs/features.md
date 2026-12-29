# Working across Macs

[Pairing](getting-started.md) · [Detailed window and Finder guide](../src/lib/window-share/README.md)

## Place each display

In **Server Configuration → Computers**, drag each client display next to a server display. The green segments show the parts of the edges that connect. In this example, moving left reaches the other laptop and moving up reaches the external display.

![Example display layout rendered by Boltflow with test displays](assets/displays.png)

Boltflow saves a layout for each display configuration. Reconnecting a monitor can restore its previous position. The client’s own mouse still follows its macOS arrangement. Manual connections use the computer grid.

## Control a window

Drag the title bar of a normal window to a shared edge. Once the first frame arrives, Boltflow parks the source window and displays a return button. Each Mac can send one window at a time. Sending another replaces the outgoing view.

| Action | Result |
| --- | --- |
| **⌘1** | Show actual pixels. Option-drag to pan a cropped view. |
| **⌘0** | Fit the image in the viewer. |
| Drag the viewer title area back to the source edge | Return the window. |
| **⌘W** in the viewer or **↩ 가져오기** on the sender | Stop sharing and leave the original open. |
| Click the red button in the captured title bar | The original app may close the document. |

## Copy files in Finder

Enable clipboard sharing for the desired direction. Select an item, press **⌘C**, focus the destination folder on the other Mac and press **⌘V**. Alternatively, use the server’s pointing device to drag a Finder selection across a shared edge. Drop it in Finder or on the desktop. Press **Esc** before dropping to cancel.

Files and folder structure are copied. Permissions, timestamps and extended attributes are omitted. Links and special files are unsupported. See [transfer limits and cancellation](../src/lib/window-share/README.md#finder-file-transfers).

## Gestures and power

Swipe horizontally to switch Spaces on the active Mac. Reverse direction before release to cancel the transition. Check that Mac’s trackpad settings if the gesture differs from what you expect. In UTM, holding Shift while scrolling preserves the modifier for the guest.

In Thunderbolt automatic mode, open **Power…** to choose when a cable connection or pointer transition wakes the display and whether the link should keep the Mac awake on AC power.
