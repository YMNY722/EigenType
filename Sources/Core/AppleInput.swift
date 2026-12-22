import Carbon

enum AppleInput {
    /// Switch from EigenType to the system IME, including its own dictionaries and services.
    /// No keyboard mapping, default shortcuts, or Apple preference file is changed.
    @discardableResult static func selectPinyin() -> Bool {
        let property = [kTISPropertyInputSourceID as String: "com.apple.inputmethod.SCIM.ITABC"] as CFDictionary
        guard let items = TISCreateInputSourceList(property, false)?.takeRetainedValue() as? [TISInputSource],
              let item = items.first else { return false }
        return TISSelectInputSource(item) == noErr
    }
}
