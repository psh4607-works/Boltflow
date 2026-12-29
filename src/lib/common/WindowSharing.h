// SPDX-License-Identifier: GPL-2.0-only WITH LicenseRef-OpenSSL-Exception
#pragma once

#include <cstdint>

namespace deskflow {
class IStream;

// Installed before the core worker starts, only in Thunderbolt automatic mode.
enum class WindowEdge
{
  Client,
  Left,
  Right,
  Top,
  Bottom
};
inline void (*startWindowSharing)(IStream *, WindowEdge) = nullptr;
// Return -1 for the legacy layout, 0 for local motion or a WindowEdge value.
// The last four arguments are the clamped source and destination coordinates.
inline int32_t (*displayMove)(uintptr_t, int32_t, int32_t, int32_t, int32_t *, int32_t *, int32_t *, int32_t *) =
    nullptr;
inline void (*stopWindowSharing)(IStream *) = nullptr;
enum FileDragEvent : int32_t
{
  DragReady,
  DragCrossed,
  DragReleased,
  DragCancelled,
  DragClientLeaving,
  DragClientReturning
};
inline int32_t (*fileDrag)(int32_t, int32_t, int32_t, int32_t) = nullptr;
} // namespace deskflow
