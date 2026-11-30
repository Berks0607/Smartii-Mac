import ApplicationServices
import Foundation

/// Accessibility (AX) helpers. Pure, no UI.
enum AX {
    /// Whether this process is currently trusted for the Accessibility API.
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Prompts the user to grant Accessibility trust (opens the system dialog
    /// directing them to System Settings if not yet trusted).
    static func promptForTrust() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func focusedElement() -> AXUIElement? {
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        return (focused as! AXUIElement)
    }

    // Insert at the selection only if the original field is still focused.
    // Never submit or overwrite the entire value.
    static func insert(_ text: String, into original: AXUIElement?) -> Bool {
        guard isTrusted, let original, let current = focusedElement(), CFEqual(original, current) else { return false }
        var role: CFTypeRef?
        if AXUIElementCopyAttributeValue(current, kAXSubroleAttribute as CFString, &role) == .success,
           (role as? String) == "AXSecureTextField" { return false }
        return AXUIElementSetAttributeValue(current, kAXSelectedTextAttribute as CFString, text as CFString) == .success
    }

    // Paste at the current caret only if the original accessible element remains
    // focused. Do not send Return or switch applications.
    static func pasteIntoOriginal(_ original: AXUIElement?) -> Bool {
        guard isTrusted, let original, let current = focusedElement(), CFEqual(original, current) else { return false }
        var role: CFTypeRef?
        if AXUIElementCopyAttributeValue(current, kAXSubroleAttribute as CFString, &role) == .success,
           (role as? String) == "AXSecureTextField" { return false }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false) else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    /// Sets the value of the system-wide focused UI element to `text`.
    ///
    /// Copies `kAXFocusedUIElementAttribute` from the system-wide element, then
    /// tries to set `kAXValueAttribute`. If that fails, falls back to
    /// `kAXSelectedTextAttribute`. Returns whether either write succeeded.
    @discardableResult
    static func fillFocusedField(_ text: String) -> Bool {
        let systemWide = AXUIElementCreateSystemWide()

        var focused: CFTypeRef?
        let copyResult = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focused
        )
        guard copyResult == .success, let focusedRef = focused else { return false }

        // CFTypeRef → AXUIElement (focused UI elements are AXUIElement values).
        guard CFGetTypeID(focusedRef) == AXUIElementGetTypeID() else { return false }
        let element = focusedRef as! AXUIElement

        let value = text as CFString

        if AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, value) == .success {
            return true
        }

        if AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, value) == .success {
            return true
        }

        return false
    }
}
