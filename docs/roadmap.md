# Release checklist

[Build instructions](building.md) · [Manual verification](../src/lib/window-share/README.md#transport-and-verification)

These are validation targets for a release, not a list of supported configurations.

- [ ] Test a clean install and an upgrade from DeskflowPersonal on two Macs. Record both macOS versions, chip families and the Git commit.
- [ ] Check the oldest targeted macOS version with matching Qt and OpenSSL dependencies.
- [ ] Verify pointer routing with the laptop lid open and closed. Unplug and reconnect the external display.
- [ ] Share a disposable document in each direction. Check typing, selection, zoom, return and cable removal.
- [ ] Copy nested Finder folders in both directions. Compare file contents and test cancellation, duplicate names and a disconnect.
- [ ] Verify the packaged app on a Mac without Homebrew. Record the signature, permissions required and known limitations in the release notes.

For a local check of the Swift library, run from the repository root.

```sh
swift test --package-path src/lib/window-share --scratch-path build-boltflow/window-tests
```
