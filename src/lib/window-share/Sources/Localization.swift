// SPDX-License-Identifier: MIT
import Foundation

// Qt's lupdate extracts translate(context, source) calls from the Swift sources.
func translate(_ context: String, _ source: String) -> String {
  #if SWIFT_PACKAGE
    // Standalone tests have no Qt runtime.
    return source
  #else
    guard let text = boltflowTranslate(context, source) else { return source }
    return String(cString: text)
  #endif
}

extension Notification.Name {
  static let boltflowLanguageChanged = Notification.Name("BoltflowLanguageChanged")
}

@_cdecl("boltflowLanguageChanged")
public func boltflowLanguageChanged() {
  NotificationCenter.default.post(name: .boltflowLanguageChanged, object: nil)
}
