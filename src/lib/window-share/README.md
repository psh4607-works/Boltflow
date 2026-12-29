# Window sharing in Boltflow

This Swift library is linked into the existing macOS core. It uses the existing app and Thunderbolt pairing. Build the personal targets with an explicit macOS deployment target of 15.0 or later. SwiftPM is used for testing.

## Using the feature

1. Start Boltflow on both Macs in Thunderbolt automatic mode. Use an existing trusted pair of adjacent computers. Open **Server Configuration → Computers** to arrange displays. Drag each client display independently around the server displays. The server displays keep their macOS positions. The green segments show where the pointer or a window can cross between Macs. The **Manage Computers** button opens the original device grid.
2. Grab the title bar of a normal window and drag the pointer to the edge facing the other Mac. The receiver displays the window at the opposite edge. Once the receiver acknowledges its first frame and the native drag ends, Boltflow moves the source to the bottom-right corner behind a small **↩ 가져오기** button. It keeps the window open so ScreenCaptureKit can continue capturing it. Boltflow's normal pointer handoff still waits for the mouse button to be released.
3. If macOS requests Screen Recording for Boltflow, allow it on the sending Mac and retry the drag. Remote input requires Accessibility. A drag authorizes viewing and controlling that window by the paired peer. Only use this with a trusted peer and content approved for sharing.
4. On the source Mac, press **↩ 가져오기** or **Boltflow • Stop sharing**. On the receiver, move the pointer over the top 48 points and press **공유 종료**, press **⌘W** in the viewer, or drag its title area back to the boundary facing the source Mac. Release within eight points of the boundary after moving at least 21 points toward it.
5. Ending the transfer or losing the connection restores the parked window to its pre-drag size and position. When macOS tiles a window at the menu bar, it can briefly grow before Boltflow restores its size. The return button covers the visible corner, including taller Safari toolbars. Moving, resizing or unminimizing the original can also end sharing when the app reports the corresponding accessibility event. A new transfer replaces the outgoing window. Each direction has one independent slot. Reconnecting restores the channels and requires a fresh drag to share content.

The detector checks the top 48 points of the window, actual window movement and pointer proximity within eight points of the configured desktop boundary. It does not run a polling loop. Full-screen apps, macOS tiling, separate popups and nonstandard title bars may not behave like normal windows. A minimized source may stop producing frames. Boltflow keeps one point of the source inside the usable desktop and covers any exposed strip in the Dock area. Other windows of the same app stay in place. If Boltflow cannot identify a unique movable Accessibility window or confirm its position, it leaves the original visible. Use the menu bar to stop the stream in that case. A forced termination of the sending core may prevent automatic restoration. App-directed input uses geometry and focus checks and is not an OS-level sandbox.

## Display arrangement

The server and client exchange display IDs and frames on the authenticated window control connection. Coordinates use macOS points, including negative origins. For example, the external client display can sit above the server and the client laptop display to its left. Crossing the left boundary then places a shared window on the laptop display. The client’s own physical mouse still follows its native macOS arrangement.

The server saves a separate placement for each combination of displays and desktop geometry in `~/Library/Application Support/DeskflowPersonal/Displays`. Changes are delivered through file and screen notifications. Disconnecting a monitor selects the matching saved layout or automatically aligns a pair of outer displays using the direction in the computer grid. Only the paired Thunderbolt setup uses this layout. Manual connections retain the computer grid.

## Viewer controls

The viewer displays the source title bar inside the video. Drag the upper 36 points to move the viewer. Clicks on the captured window controls still go to the original app. Its red close button can close the actual document. Use **⌘W** to stop viewing while leaving the original open. This shortcut is handled locally even when the Korean input source is composing text.

Incoming frames use the source backing resolution up to 6,144 pixels per side and 21,233,664 pixels total. The capture follows source size changes. The viewer initially maps each image pixel to one display backing pixel and fits larger windows proportionally within the available desktop. JPEG compression can affect fine details.

- **⌘1** displays actual pixels. Option-drag pans a cropped image.
- **⌘0** restores the fitted view.
- Right-click the image for the size and stop commands.
- Left-drag in the image below the top 36 points to select text or move controls in the source window. Install matching builds on both Macs. Leaving the image clamps the drag to its visible edge. Losing focus or disconnecting releases the button. This sends window events only. Sites that check the physical mouse button state and cross-app file drops may behave differently.

Clicks and scrolling are addressed to the captured window using its current position, including while parked. This requires the private CoreGraphics function `CGEventSetWindowLocation`. If macOS does not provide it, Boltflow drops these events to avoid sending input to the wrong location. Keyboard input still requires an unambiguous focused source window.

## Finder file transfers

Install matching builds on both Macs and enable clipboard sharing for the desired direction. The existing Boltflow core opens a separate TLS connection on TCP 24862 over the paired Thunderbolt link. No Apple account or additional app is required.

- In Finder, select files or folders and press ⌘C. Focus the destination folder in Finder on the other Mac and press ⌘V. The copy offer contains an identifier and item count. File contents are read on request. A new clipboard selection or a disconnect invalidates the offer.
- With the server's pointing device, drag a Finder selection across a connected display edge in either direction. Release over a Finder folder, window or desktop to copy. Press Escape before dropping to cancel. The originals stay in place. Dropping into another app is unsupported.
- After crossing the edge, a green plus shows the copy operation and the total for multiple items. The destination receives up to four names and folder indicators for the preview. Parent paths stay on the source Mac.
- If Finder cannot identify the destination, Boltflow asks you to choose a folder. Enabling Finder's path bar with ⌥⌘P helps identify empty folders.
- Cancel an active transfer using the progress panel. Boltflow stages files in the destination and removes incomplete data on cancellation or disconnect. It adds a number to conflicting names. Each direction supports one active transfer.

Each selection supports up to 100,000 entries including directories and up to 128 levels. Use regular files and folders. Symbolic links and special files are rejected. Copies preserve file contents and folder structure. Permissions, timestamps and extended attributes are not transferred.

## Transport and verification

After Boltflow has accepted the peer and verified both certificates, the core uses an OpenSSL TLS exporter to derive a per-connection key in memory. The window control and JPEG video streams are separate TLS connections on TCP 24860 and 24861, bound to the current link-local address. The server supplies the opposite edge to the client. Channel retries use backoff and stop when the owning Boltflow connection ends. The feature is inactive in manual mode.

Run the following from the repository root in a logged-in macOS session. The opt-in test opens temporary fixture windows and captures only its own test window. Omit the environment variable for a nonvisual run.

```sh
DESKFLOW_CAPTURE_TEST=1 swift test --package-path src/lib/window-share --scratch-path build-personal/window-tests
```

On each Mac, check the Boltflow log for `window channel ready` and the expected edge. With file sharing enabled, verify that the same core process owns all four connections. Test both directions with disposable documents. Confirm that text selection alone does not send a window, a committed Korean character is delivered once, closing the viewer stops the stream and reattaching the cable never resumes a previously shared window.
