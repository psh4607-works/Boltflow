/*
 * Deskflow -- mouse and keyboard sharing utility
 * SPDX-License-Identifier: GPL-2.0-only WITH LicenseRef-OpenSSL-Exception
 */
#pragma once

#include "OSXAutoTypes.h"

#include <dispatch/dispatch.h>
#include <map>
#include <optional>
#include <pthread.h>
#include <string>

// TIS may rebuild its input source list and assert the main queue. Neither the
// event tap nor the server's input thread should enter TIS on a keystroke.
class OSXInputSource
{
public:
  static constexpr auto abc = "com.apple.keylayout.ABC";
  static constexpr auto korean = "com.apple.inputmethod.Korean.2SetKorean";

  struct Snapshot
  {
    std::shared_ptr<const __CFData> data;
    std::string inputId;
    std::string layoutId;
    std::string language;

    // An IME can translate keys through a layout that is not itself selectable.
    std::optional<int32_t> activeGroup(const std::map<std::string, int32_t> &groups) const
    {
      if (auto input = groups.find(inputId); input != groups.end())
        return input->second;
      if (auto layout = groups.find(layoutId); layout != groups.end())
        return layout->second;
      return std::nullopt;
    }
  };

  static Snapshot current()
  {
    auto &source = instance();
    std::scoped_lock lock(source.m_mutex);
    return source.m_snapshot;
  }

  // Resolve the current source at the time of the shortcut. Notifications can
  // lag behind a second press, and an IME's layout ID differs from its input ID.
  static bool toggleKorean()
  {
    bool switched = false;
    auto toggle = [](void *context) {
      const void *keys[] = {kTISPropertyInputSourceCategory, kTISPropertyInputSourceIsSelectCapable};
      const void *values[] = {kTISCategoryKeyboardInputSource, kCFBooleanTrue};
      AutoCFDictionary filter(CFDictionaryCreate(nullptr, keys, values, 2, nullptr, nullptr), CFRelease);
      if (!filter)
        return;
      AutoCFArray sources(TISCreateInputSourceList(filter.get(), false), CFRelease);
      AutoTISInputSourceRef current(TISCopyCurrentKeyboardInputSource(), CFRelease);
      if (!current || !sources || CFArrayGetCount(sources.get()) != 2)
        return;

      const auto currentId = sourceId(current.get());
      if (currentId != abc && currentId != korean)
        return;
      const auto desired = currentId == abc ? korean : abc;
      for (CFIndex i = 0; i < 2; ++i) {
        auto source = (TISInputSourceRef)CFArrayGetValueAtIndex(sources.get(), i);
        if (sourceId(source) == desired) {
          *static_cast<bool *>(context) = select(source);
          return;
        }
      }
    };
    if (pthread_main_np())
      toggle(&switched);
    else
      dispatch_sync_f(dispatch_get_main_queue(), &switched, toggle);
    return switched;
  }

  // Explicit layout changes must complete before the next injected key.
  static bool select(TISInputSourceRef layout)
  {
    struct Selection
    {
      TISInputSourceRef layout;
      bool success = false;
    } selection{layout};
    auto apply = [](void *context) {
      auto &request = *static_cast<Selection *>(context);
      request.success = TISSelectInputSource(request.layout) == noErr;
      if (request.success) {
        instance().refresh();
      }
    };
    if (pthread_main_np()) {
      apply(&selection);
    } else {
      dispatch_sync_f(dispatch_get_main_queue(), &selection, apply);
    }
    return selection.success;
  }

  static std::string stringValue(CFStringRef value)
  {
    char text[256] = {};
    if (value && CFStringGetCString(value, text, sizeof(text), kCFStringEncodingUTF8)) {
      return text;
    }
    return {};
  }

private:
  static std::string sourceId(TISInputSourceRef source)
  {
    return stringValue(static_cast<CFStringRef>(TISGetInputSourceProperty(source, kTISPropertyInputSourceID)));
  }

  static OSXInputSource &instance()
  {
    static OSXInputSource source;
    return source;
  }

  OSXInputSource()
  {
    CFNotificationCenterAddObserver(
        CFNotificationCenterGetDistributedCenter(), this, inputSourceChanged,
        kTISNotifySelectedKeyboardInputSourceChanged, nullptr, CFNotificationSuspensionBehaviorDeliverImmediately
    );
    refresh();
  }

  ~OSXInputSource()
  {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDistributedCenter(), this);
  }

  static void inputSourceChanged(CFNotificationCenterRef, void *context, CFStringRef, const void *, CFDictionaryRef)
  {
    static_cast<OSXInputSource *>(context)->refresh();
  }

  static Snapshot read()
  {
    std::scoped_lock lock(g_tisMutex);
    AutoTISInputSourceRef layout(TISCopyCurrentKeyboardLayoutInputSource(), CFRelease);
    AutoTISInputSourceRef input(TISCopyCurrentKeyboardInputSource(), CFRelease);
    Snapshot next;
    if (input) {
      next.inputId = sourceId(input.get());
      const auto languages =
          static_cast<CFArrayRef>(TISGetInputSourceProperty(input.get(), kTISPropertyInputSourceLanguages));
      if (languages && CFArrayGetCount(languages) > 0) {
        next.language = stringValue(static_cast<CFStringRef>(CFArrayGetValueAtIndex(languages, 0)));
      }
    }
    if (!layout) {
      return next;
    }
    next.layoutId = sourceId(layout.get());

    // Only key translation needs the ASCII fallback. Preserve both original IDs.
    const auto selectable =
        static_cast<CFBooleanRef>(TISGetInputSourceProperty(layout.get(), kTISPropertyInputSourceIsSelectCapable));
    if (input && !TISGetInputSourceProperty(input.get(), kTISPropertyUnicodeKeyLayoutData) &&
        (!selectable || !CFBooleanGetValue(selectable))) {
      AutoTISInputSourceRef ascii(TISCopyCurrentASCIICapableKeyboardLayoutInputSource(), CFRelease);
      if (ascii) {
        layout = std::move(ascii);
      }
    }
    const auto data = static_cast<CFDataRef>(TISGetInputSourceProperty(layout.get(), kTISPropertyUnicodeKeyLayoutData));
    if (data && CFDataGetLength(data) > 0) {
      next.data.reset(CFDataCreateCopy(nullptr, data), CFRelease);
    }
    return next;
  }

  void refresh()
  {
    if (!pthread_main_np()) {
      dispatch_async_f(dispatch_get_main_queue(), this, [](void *context) {
        static_cast<OSXInputSource *>(context)->refresh();
      });
      return;
    }
    auto next = read();
    std::scoped_lock lock(m_mutex);
    m_snapshot = std::move(next);
  }

  std::mutex m_mutex;
  Snapshot m_snapshot;
};
