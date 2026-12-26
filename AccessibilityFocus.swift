import AppKit
import ApplicationServices

/// Finds and focuses the text input field that should receive dictated text, so a
/// voice-input shortcut lands in the right place without the user clicking first.
///
/// Pure macOS Accessibility API — no screen recording, no vision model. Works for any
/// app that exposes an accessibility tree (native AppKit/SwiftUI, Electron/Chromium,
/// browser web content). Apps that render entirely in a custom canvas/Metal surface
/// expose no editable elements and are simply skipped (focus is left untouched).
///
/// Selection is heuristic (see `score`): the remembered last-focused editable field
/// wins; otherwise visible, enabled, larger multiline fields in standard windows are
/// preferred. This is intentionally deterministic and local.
@MainActor
final class AccessibilityFocus {
    static let shared = AccessibilityFocus()

    private var rememberTimer: Timer?
    private var lastEditable: AXUIElement?

    private let editableRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    private let maxDepth = 32
    private let maxNodes = 6000

    private init() {}

    // MARK: - Lifecycle

    /// Begin remembering the last focused editable field so focus can be restored even
    /// after it drifts to the menu bar or another control while the user speaks.
    func start() {
        guard rememberTimer == nil else { return }
        rememberTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.rememberFocused() }
        }
    }

    func stop() {
        rememberTimer?.invalidate()
        rememberTimer = nil
        lastEditable = nil
    }

    // MARK: - Focus

    /// Focus the best input field in the frontmost application. Safe to call even when
    /// accessibility is unavailable or no field is found — it then does nothing.
    func focusBestInput() {
        guard AXIsProcessTrusted() else { return }
        let frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier

        // 1. Restore the remembered editable field if it belongs to the frontmost app
        //    and is still alive. This covers "I clicked the box, then focus drifted".
        if let last = lastEditable, let pid = pid(of: last), pid == frontPid, isAlive(last), focus(last) {
            return
        }

        // 2. Otherwise enumerate the frontmost app and pick the best candidate by rules.
        guard let pid = frontPid else { return }
        let appElement = AXUIElementCreateApplication(pid)
        enableEnhancedAccessibility(appElement)
        let candidates = collectEditable(appElement)
        guard let best = candidates.max(by: { score($0) < score($1) }) else { return }
        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
        _ = focus(best)
    }

    private func rememberFocused() {
        // Keep Chromium/Electron accessibility trees warm so editable fields stay exposed.
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            enableEnhancedAccessibility(AXUIElementCreateApplication(pid))
        }
        let system = AXUIElementCreateSystemWide()
        guard let value = attribute(system, kAXFocusedUIElementAttribute) else { return }
        let element = value as! AXUIElement
        if let role = role(element), editableRoles.contains(role) {
            lastEditable = element
        }
    }

    /// Chromium/Electron only expose their web accessibility tree when an assistive client
    /// requests it. Setting these attributes triggers that, so contenteditable inputs
    /// (exposed as AXTextArea) become visible. Idempotent and cheap.
    private func enableEnhancedAccessibility(_ appElement: AXUIElement) {
        AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    // MARK: - Candidate collection

    private func collectEditable(_ root: AXUIElement) -> [AXUIElement] {
        var result: [AXUIElement] = []
        var visited = 0
        // Breadth-first over windows and their descendants, depth/node bounded so a
        // pathological tree cannot stall the trigger.
        var queue: [(AXUIElement, Int)] = windows(root).map { ($0, 0) }
        if queue.isEmpty { queue = [(root, 0)] }
        while !queue.isEmpty {
            let (element, depth) = queue.removeFirst()
            visited += 1
            if visited > maxNodes { break }
            if let role = role(element), editableRoles.contains(role), isVisible(element), isEnabled(element) {
                result.append(element)
            }
            guard depth < maxDepth else { continue }
            for child in children(element) { queue.append((child, depth + 1)) }
        }
        return result
    }

    /// Heuristic score. Higher is a better dictation target. Deterministic, no model.
    private func score(_ element: AXUIElement) -> Double {
        var value = 0.0
        switch role(element) {
        case "AXTextArea": value += 100   // multiline chat/compose fields
        case "AXTextField": value += 80
        case "AXComboBox": value += 60
        case "AXSearchField": value += 35  // search boxes are rarely the dictation target
        default: value += 50
        }
        if isFocused(element) { value += 1000 }
        if isEnabled(element) { value += 20 }
        if let frame = frame(element) {
            // Prefer larger fields, with diminishing returns.
            value += min(Double(frame.width * frame.height) / 50_000.0, 40.0)
        }
        if let window = owningWindow(element), subrole(window) == "AXStandardWindow" {
            value += 30   // main document window over sheets/popovers/palettes
        }
        return value
    }

    // MARK: - AX helpers

    private func focus(_ element: AXUIElement) -> Bool {
        if AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success {
            return true
        }
        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private func role(_ element: AXUIElement) -> String? { attribute(element, kAXRoleAttribute) as? String }
    private func subrole(_ element: AXUIElement) -> String? { attribute(element, kAXSubroleAttribute) as? String }
    private func children(_ element: AXUIElement) -> [AXUIElement] {
        (attribute(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }
    private func windows(_ element: AXUIElement) -> [AXUIElement] {
        (attribute(element, kAXWindowsAttribute) as? [AXUIElement]) ?? []
    }
    private func isEnabled(_ element: AXUIElement) -> Bool {
        (attribute(element, kAXEnabledAttribute) as? Bool) ?? true
    }
    private func isFocused(_ element: AXUIElement) -> Bool {
        (attribute(element, kAXFocusedAttribute) as? Bool) ?? false
    }
    private func frame(_ element: AXUIElement) -> CGRect? {
        guard let posValue = attribute(element, kAXPositionAttribute),
              let sizeValue = attribute(element, kAXSizeAttribute) else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posValue as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }
    private func isVisible(_ element: AXUIElement) -> Bool {
        guard let rect = frame(element) else { return false }
        return rect.width > 1 && rect.height > 1
    }
    private func pid(of element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }
    private func isAlive(_ element: AXUIElement) -> Bool {
        attribute(element, kAXRoleAttribute) != nil
    }
    private func owningWindow(_ element: AXUIElement) -> AXUIElement? {
        attribute(element, kAXWindowAttribute) as! AXUIElement?
    }
}