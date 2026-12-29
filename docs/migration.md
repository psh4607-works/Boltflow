# Upgrade from DeskflowPersonal

[Build](building.md) · [Pairing](getting-started.md)

1. Finish transfers, return shared windows and quit DeskflowPersonal on both Macs. Closing the window may leave the app running in the menu bar.
2. Keep the previous app and back up each Mac’s own settings locally. The first directory below contains pairing material. Keep it private and separate for each Mac.
3. Install matching Boltflow builds on both Macs. Open Boltflow and approve permissions for the new bundle ID, `io.github.psh4607-works.boltflow`.
4. Confirm the server and client roles, display arrangement and trusted peer. Test a window and a file before removing any backups.

| Existing location | What Boltflow reuses |
| --- | --- |
| `~/Library/DeskflowPersonal/` | Settings, server configuration and TLS material |
| `~/Library/Application Support/DeskflowPersonal/Displays/` | Saved display profiles on the server |

Keep these directory names unchanged. To roll back, quit Boltflow on both Macs and launch the previous matching pair. Restore each Mac’s backup only if needed, with both apps stopped.
