# Troubleshooting

[Setup](getting-started.md) · [Display and viewer controls](features.md) · [Ports](architecture.md)

| Symptom | First checks |
| --- | --- |
| Boltflow exits on launch | Grant Accessibility to the installed Boltflow app and reopen it. A previous DeskflowPersonal permission may still be listed separately. Check that the old app has quit. |
| The app works only on the build Mac | Build locally on each Mac. The development bundle references Homebrew Qt libraries. |
| Waiting for a Thunderbolt cable | Verify that the cable supports Thunderbolt and that Thunderbolt Bridge is active on both Macs. |
| Multiple servers found | Leave one server on the intended link. Manual mode can select a specific host but disables window sharing. |
| A fingerprint has changed | Stop and compare against the peer’s local fingerprint. Check whether the peer or its certificate was replaced before accepting. |
| The pointer crosses but the window stays put | Check automatic mode, both builds and Screen Recording on the sender. Drag a normal window by the title bar across a green segment. Full-screen apps, pop-ups and custom title bars can behave differently. |
| A viewer opens but clicks do nothing | Check Accessibility, focus and the source window. Some macOS versions may lack the private CoreGraphics function used for window-relative clicks. |
| A Finder paste does nothing | Check clipboard sharing in that direction, select a regular file and copy again. Focus the receiving Finder folder before pasting. A disconnect or new selection expires the previous offer. |

To inspect a connection, check the Boltflow log on both Macs for `window channel ready` and `Finder channel ready`. If the main connection works but one feature fails, check the corresponding channel before changing pairing settings.
