# Pair two Macs

[English](../README.md) · [한국어](../README.ko.md) · [Build instructions](building.md)

## Before connecting

Use two trusted Macs running macOS 15 or later, matching builds of Boltflow, and a Thunderbolt cable that supports data transfer. Check that both Macs have a Thunderbolt Bridge network service. A USB-C connector alone does not establish a Thunderbolt link.

| Permission | Where | Purpose |
| --- | --- | --- |
| Accessibility | Both Macs | Capture or deliver keyboard and pointer input. If the app exits on first launch, approve Boltflow in System Settings and reopen it. |
| Local Network | Both Macs, if prompted | Discover the peer over Bonjour. |
| Screen Recording | Each Mac that sends windows | Capture the selected window. Restart the app if macOS requests it. |

Only approve the copy of Boltflow you installed. A trusted peer can interact with a shared window, including closing documents.

## First connection

1. Start Boltflow on both Macs. On the Mac with the keyboard and pointing device, select the server role. On the other Mac, select the client role.
2. Plug in the cable. Select **Thunderbolt automatic** on both. Keep TLS and peer fingerprint checks enabled. Click **Start** if the core is stopped.
3. On the server, open **Server Configuration → Computers**. Use **Manage Computers** if available to open the computer grid. Add the client using the exact computer name displayed on its Mac and place it next to the server. Save the configuration.
4. When a trust prompt appears, compare the fingerprint with **View local fingerprint** on the opposite Mac. Accept only a match. Confirm that the server reports one connected client.
5. Return to **Computers**. Arrange the client displays around the server displays and save. Move across a green edge to test the pointer.

## Try it with a disposable document

Open a blank document. Drag the title bar across a green edge, release, type in the viewer and press **⌘W**. Check that the document returns to its original display. To test file copying, enable clipboard sharing in the intended direction and copy a small file between two Finder folders.

[More controls](features.md) · [Connection problems](troubleshooting.md)
