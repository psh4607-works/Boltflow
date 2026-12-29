# Thunderbolt connections

[English](../README.md) · [한국어](../README.ko.md) · [Troubleshooting](troubleshooting.md)

The server owns the shared keyboard and pointing device. Either Mac can send a window or a Finder selection. The diagram shows the default TCP ports on the server. The client uses temporary local ports.

```mermaid
flowchart LR
    S["Server Mac"] <-->|"24800 · Input and clipboard"| C["Client Mac"]
    S <-->|"24860 · Window control"| C
    S <-->|"24861 · Window video"| C
    S <-->|"24862 · Finder files"| C
```

1. [Thunderbolt discovery](../src/lib/gui/core/ThunderboltLink.cpp) uses Bonjour to locate the server on the bridge. If the IPv6 route disappears, the connection can fall back to direct IPv4.
2. The main connection verifies peer certificates. Discovery alone does not establish trust. A TLS exporter derives a key for this session.
3. In automatic mode, [window sharing](../src/lib/window-share/README.md#transport-and-verification) uses separate control and JPEG video connections. A Finder copy advertises the selection first. The [file channel](../src/lib/window-share/Sources/FileChannel.swift) carries file data on request when sharing is enabled.
4. Disconnecting invalidates the file offer and stops the viewer. The source window normally returns to its previous position. Reconnecting restores channels. Sharing a window again requires another drag.

## Boundaries

A shared view is interactive. A click can change a document on the sending Mac. Focus and geometry checks help route events, but do not isolate the app. Only share content the peer is allowed to see and control.

A connected socket confirms transport only. Verify pointer movement, a window round trip and a file copy separately with test content.
