/*
 * Deskflow -- mouse and keyboard sharing utility
 * SPDX-FileCopyrightText: (C) 2025 Chris Rizzitello <sithlord48@gmail.com>
 * SPDX-FileCopyrightText: (C) 2012 - 2016 Synergy App Ltd
 * SPDX-FileCopyrightText: (C) 2011 Nick Bolton
 * SPDX-License-Identifier: GPL-2.0-only WITH LicenseRef-OpenSSL-Exception
 */

#include "OSXKeyStateTests.h"

#include "base/EventQueue.h"
#include "platform/OSXInputSource.h"

#include <thread>

#define SHIFT_ID_L kKeyShift_L
#define SHIFT_ID_R kKeyShift_R
#define SHIFT_BUTTON 57
#define A_CHAR_ID 0x00000061
#define A_CHAR_BUTTON 001

void OSXKeyStateTests::initTestCase()
{
  m_arch.init();
  m_log.setFilter(LogLevel::Level::Verbose);
}

void OSXKeyStateTests::mapModifiersFromOSX_OSXMask()
{
  deskflow::KeyMap keyMap;
  EventQueue eventQueue;
  OSXKeyState keyState(&eventQueue, keyMap, {"en"}, true);

  KeyModifierMask outMask = 0;

  uint32_t shiftMask = 0 | kCGEventFlagMaskShift;
  outMask = keyState.mapModifiersFromOSX(shiftMask);
  QCOMPARE(outMask, KeyModifierShift);

  uint32_t ctrlMask = 0 | kCGEventFlagMaskControl;
  outMask = keyState.mapModifiersFromOSX(ctrlMask);
  QCOMPARE(outMask, KeyModifierControl);

  uint32_t altMask = 0 | kCGEventFlagMaskAlternate;
  outMask = keyState.mapModifiersFromOSX(altMask);
  QCOMPARE(outMask, KeyModifierAlt);

  uint32_t cmdMask = 0 | kCGEventFlagMaskCommand;
  outMask = keyState.mapModifiersFromOSX(cmdMask);
  QCOMPARE(outMask, KeyModifierSuper);

  uint32_t capsMask = 0 | kCGEventFlagMaskAlphaShift;
  outMask = keyState.mapModifiersFromOSX(capsMask);
  QCOMPARE(outMask, KeyModifierCapsLock);

  uint32_t numMask = 0 | kCGEventFlagMaskNumericPad;
  outMask = keyState.mapModifiersFromOSX(numMask);
  QCOMPARE(outMask, KeyModifierNumLock);
}

void OSXKeyStateTests::translateKeyOnEventTapThread()
{
  deskflow::KeyMap keyMap;
  EventQueue eventQueue;
  OSXKeyState keyState(&eventQueue, keyMap, {"en"}, true);
  auto event = CGEventCreateKeyboardEvent(nullptr, kVK_ANSI_A, true);
  QVERIFY(event);
  CGEventSetFlags(event, 0);
  KeyModifierMask mask = 0;
  OSXKeyState::KeyIDs expected;
  const auto button = keyState.mapKeyFromEvent(expected, &mask, event);
  OSXKeyState::KeyIDs actual;
  KeyButton translated = 0;
  const auto source = OSXInputSource::current();
  OSXInputSource::Snapshot copy;
  std::thread worker([&] {
    translated = keyState.mapKeyFromEvent(actual, &mask, event);
    copy = OSXInputSource::current();
  });
  worker.join();
  CFRelease(event);
  QVERIFY(button != 0);
  QCOMPARE(copy.language, source.language);
  QCOMPARE(copy.inputId, source.inputId);
  QCOMPARE(copy.layoutId, source.layoutId);
  QCOMPARE(translated, button);
  QCOMPARE(actual, expected);
}

void OSXKeyStateTests::activeGroupMatchesSelectedInputSource()
{
  EventQueue eventQueue;
  OSXKeyState client(&eventQueue, {"en", "ko"}, true);
  client.updateKeyMap();
  AutoTISInputSourceRef input(TISCopyCurrentKeyboardInputSource(), CFRelease);
  QVERIFY(input);
  const void *keys[] = {kTISPropertyInputSourceCategory};
  const void *values[] = {kTISCategoryKeyboardInputSource};
  AutoCFDictionary filter(CFDictionaryCreate(nullptr, keys, values, 1, nullptr, nullptr), CFRelease);
  AutoCFArray sources(TISCreateInputSourceList(filter.get(), false), CFRelease);
  QVERIFY(sources);
  const auto range = CFRangeMake(0, CFArrayGetCount(sources.get()));
  const auto selected = CFArrayGetFirstIndexOfValue(sources.get(), range, input.get());
  QVERIFY(selected != kCFNotFound);
  QCOMPARE(client.pollActiveGroup(), selected);
}

void OSXKeyStateTests::imeGroupPrefersInputSourceOverLayout()
{
  const std::map<std::string, int32_t> groups{
      {"com.apple.keylayout.ABC", 0}, {"com.apple.inputmethod.Korean.2SetKorean", 1}
  };
  OSXInputSource::Snapshot source;
  source.inputId = "com.apple.inputmethod.Korean.2SetKorean";
  source.layoutId = "com.apple.keylayout.2SetHangul";
  QCOMPARE(source.activeGroup(groups).value_or(-1), 1);
  source.layoutId = "com.apple.keylayout.ABC";
  QCOMPARE(source.activeGroup(groups).value_or(-1), 1);
  source.inputId.clear();
  QCOMPARE(source.activeGroup(groups).value_or(-1), 0);
  source.layoutId.clear();
  QVERIFY(!source.activeGroup(groups));
}

namespace {
// Inspect the generated sequence without injecting any system keys.
class RecordingKeyState : public OSXKeyState
{
public:
  using OSXKeyState::OSXKeyState;
  int32_t active = 0;
  std::vector<KeyButton> pressed;
  std::vector<int> groups;
  int32_t pollActiveGroup() const override
  {
    return active;
  }
  void fakeKey(const Keystroke &key) override
  {
    if (key.m_type == Keystroke::KeyType::Group) {
      groups.push_back(key.m_data.m_group.m_group);
    } else if (key.m_data.m_button.m_press) {
      pressed.push_back(key.m_data.m_button.m_button);
    }
  }
};

bool hasKoreanPair()
{
  const void *keys[] = {kTISPropertyInputSourceCategory};
  const void *values[] = {kTISCategoryKeyboardInputSource};
  AutoCFDictionary filter(CFDictionaryCreate(nullptr, keys, values, 1, nullptr, nullptr), CFRelease);
  AutoCFArray sources(TISCreateInputSourceList(filter.get(), false), CFRelease);
  const auto id = [&](int index) {
    auto source = (TISInputSourceRef)CFArrayGetValueAtIndex(sources.get(), index);
    return OSXInputSource::stringValue((CFStringRef)TISGetInputSourceProperty(source, kTISPropertyInputSourceID));
  };
  return sources && CFArrayGetCount(sources.get()) >= 2 && id(0) == OSXInputSource::abc &&
         id(1) == OSXInputSource::korean;
}
} // namespace

void OSXKeyStateTests::controlSpaceBeforeLanguageSync()
{
  if (!hasKoreanPair())
    QSKIP("Requires ABC and Korean Two-Set");

  EventQueue eventQueue;
  for (int active : {0, 1}) {
    for (const auto *language : {"ko", "en"}) {
      RecordingKeyState client(&eventQueue, {"en", "ko"}, true);
      client.active = active;
      int switches = 0;
      client.setInputSourceToggle([&] {
        ++switches;
        client.active = 1 - client.active;
        return true;
      });
      client.updateKeyMap();

      client.fakeKeyDown(kKeyControl_L, KeyModifierControl, kVK_Control + 1, language);
      client.fakeKeyDown(' ', KeyModifierControl, kVK_Space + 1, language);
      client.fakeKeyUp(kVK_Space + 1);
      client.fakeKeyUp(kVK_Control + 1);
      QCOMPARE(switches, 1);
      QVERIFY2(client.groups.empty(), "Control must not sync the layout before Space toggles it");
      QCOMPARE(client.pressed, std::vector<KeyButton>{kVK_Control + 1});

      client.fakeKeyDown('a', 0, 1, language);
      client.fakeKeyUp(1);
      QCOMPARE(client.pressed.back(), 1);
      QVERIFY2(client.groups.empty(), "Typing must preserve the manually selected language");
    }
  }
}

void OSXKeyStateTests::firstLetterSyncsKorean()
{
  if (!hasKoreanPair())
    QSKIP("Requires ABC and Korean Two-Set");

  EventQueue eventQueue;
  for (bool sync : {false, true}) {
    RecordingKeyState client(&eventQueue, {"en", "ko"}, sync);
    client.setInputSourceToggle([] { return true; });
    client.updateKeyMap();
    client.fakeKeyDown('a', 0, 1, "ko");
    client.fakeKeyUp(1);
    QCOMPARE(client.pressed, std::vector<KeyButton>{1});
    QCOMPARE(client.groups, sync ? std::vector<int>{1} : std::vector<int>{});
  }
}

void OSXKeyStateTests::controlSpaceFromExternalKeyboard()
{
  deskflow::KeyMap keyMap;
  EventQueue eventQueue;
  OSXKeyState keyState(&eventQueue, keyMap, {"en", "ko"}, false);
  // The modifier can already be held when the pointer enters the remote screen.
  auto event = CGEventCreateKeyboardEvent(nullptr, kVK_Space, true);
  QVERIFY(event);
  CGEventSetFlags(event, kCGEventFlagMaskControl);
  KeyModifierMask mask = 0;
  OSXKeyState::KeyIDs keys;
  const auto button = keyState.mapKeyFromEvent(keys, &mask, event);
  CFRelease(event);
  QCOMPARE(button, kVK_Space + 1);
  QCOMPARE(keys, OSXKeyState::KeyIDs{' '});
  QCOMPARE(mask, KeyModifierControl);

  RecordingKeyState client(&eventQueue, {"en", "ko"}, true);
  client.updateKeyMap();
  client.fakeKeyDown(' ', mask, button, "ko");
  client.fakeKeyUp(button);
  QVERIFY(client.pressed.size() >= 2);
  QCOMPARE(client.pressed.front(), kVK_Control + 1);
  QCOMPARE(client.pressed.back(), kVK_Space + 1);
  client.fakeKeyDown('a', 0, 1, "ko");
  client.fakeKeyUp(1);
  QVERIFY(client.groups.empty());

  auto plainSpace = CGEventCreateKeyboardEvent(nullptr, kVK_Space, true);
  QVERIFY(plainSpace);
  CGEventSetFlags(plainSpace, 0);
  keyState.mapKeyFromEvent(keys, &mask, plainSpace);
  CFRelease(plainSpace);
  QCOMPARE(keys, OSXKeyState::KeyIDs{' '});
  // OSXComputer strips the internal printable-key marker before transmission.
  QCOMPARE(mask & ~KeyModifierAltGr, 0);

  int switches = 0;
  client.setInputSourceToggle([&] {
    ++switches;
    return true;
  });
  client.pressed.clear();
  client.fakeKeyDown(' ', KeyModifierControl, button, "en");
  client.fakeKeyDown(' ', KeyModifierControl, button, "en");
  client.fakeKeyRepeat(' ', KeyModifierControl, 4, button, "en");
  client.fakeKeyUp(button);
  QCOMPARE(switches, 1);
  QVERIFY(client.pressed.empty());
  client.fakeKeyDown(' ', KeyModifierControl, button, "en");
  client.fakeAllKeysUp();
  client.fakeKeyDown(' ', KeyModifierControl, button, "en");
  client.fakeKeyUp(button);
  QCOMPARE(switches, 3);
  client.fakeKeyDown(' ', KeyModifierControl | KeyModifierShift, button, "en");
  client.fakeKeyUp(button);
  QCOMPARE(switches, 3);
  QVERIFY(!client.pressed.empty());
  client.setInputSourceToggle([] { return false; });
  client.pressed.clear();
  client.fakeKeyDown(' ', KeyModifierControl, button, "ko");
  client.fakeKeyUp(button);
  QVERIFY(client.pressed.size() >= 2);
}

void OSXKeyStateTests::fakePollShift()
{
  deskflow::KeyMap keyMap;
  EventQueue eventQueue;
  OSXKeyState keyState(&eventQueue, keyMap, {"en"}, true);
  keyState.updateKeyMap();

  keyState.fakeKeyDown(SHIFT_ID_L, 0, 1, "en");
  QVERIFY(isKeyPressed(keyState, SHIFT_BUTTON));

  keyState.fakeKeyUp(1);
  QVERIFY(!isKeyPressed(keyState, SHIFT_BUTTON));

  keyState.fakeKeyDown(SHIFT_ID_R, 0, 2, "en");
  QVERIFY(isKeyPressed(keyState, SHIFT_BUTTON));

  keyState.fakeKeyUp(2);
  QVERIFY(!isKeyPressed(keyState, SHIFT_BUTTON));
}

void OSXKeyStateTests::fakePollChar()
{
  deskflow::KeyMap keyMap;
  EventQueue eventQueue;
  OSXKeyState keyState(&eventQueue, keyMap, {"en"}, true);
  keyState.updateKeyMap();

  keyState.fakeKeyDown(A_CHAR_ID, 0, 1, "en");
  QVERIFY(isKeyPressed(keyState, A_CHAR_BUTTON));

  keyState.fakeKeyUp(1);
  QVERIFY(!isKeyPressed(keyState, A_CHAR_BUTTON));

  // HACK: delete the key in case it was typed into a text editor.
  // we should really set focus to an invisible window.
  keyState.fakeKeyDown(kKeyBackSpace, 0, 2, "en");
  keyState.fakeKeyUp(2);
}

void OSXKeyStateTests::fakePollCharWithModifier()
{
  deskflow::KeyMap keyMap;
  EventQueue eventQueue;
  OSXKeyState keyState(&eventQueue, keyMap, {"en"}, true);
  keyState.updateKeyMap();

  keyState.fakeKeyDown(A_CHAR_ID, KeyModifierShift, 1, "en");
  QVERIFY(isKeyPressed(keyState, A_CHAR_BUTTON));

  keyState.fakeKeyUp(1);
  QVERIFY(!isKeyPressed(keyState, A_CHAR_BUTTON));

  // HACK: delete the key in case it was typed into a text editor.
  // we should really set focus to an invisible window.
  keyState.fakeKeyDown(kKeyBackSpace, 0, 2, "en");
  keyState.fakeKeyUp(2);
}

bool OSXKeyStateTests::isKeyPressed(const OSXKeyState &keyState, KeyButton button)
{
  // HACK: allow os to realize key state changes.
  Arch::sleep(.2);

  IKeyState::KeyButtonSet pressed;
  keyState.pollPressedKeys(pressed);

  IKeyState::KeyButtonSet::const_iterator it;
  for (it = pressed.begin(); it != pressed.end(); ++it) {
    LOG_DEBUG("checking key %d", *it);
    if (*it == button) {
      return true;
    }
  }
  return false;
}

QTEST_MAIN(OSXKeyStateTests)
