import Carbon
import Foundation

struct Layout {
    let id: String
    let languages: [String]
    let select: () -> Bool

    var primary: String? {
        languages.first?.split(separator: "-").first?.lowercased()
    }
}

final class InputSourceManager {
    private let current: () -> String?
    private var targets = [String: Layout]()
    var hasPair: Bool { !targets.isEmpty }
    var supportsCurrent: Bool { current().flatMap { targets[$0] } != nil }

    init(current: @escaping () -> String? = InputSourceManager.currentID) {
        self.current = current
    }

    func update(_ layouts: [Layout]) {
        targets.removeAll()
        guard let thai = layouts.first(where: { $0.primary == "th" }),
              let english = layouts.first(where: { $0.primary == "en" }),
              thai.id != english.id else { return }
        for layout in layouts {
            switch layout.primary {
            case "th": targets[layout.id] = english
            case "en": targets[layout.id] = thai
            default: break
            }
        }
    }

    func switchLanguage() -> Activity {
        guard hasPair else { return .missingPair }
        guard let id = current(), let target = targets[id] else { return .unsupported }
        guard target.select(), current() == target.id else { return .selectionFailed }
        return .ready
    }

    private static func property(_ source: TISInputSource, _ key: CFString) -> AnyObject? {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue()
    }

    private static func currentID() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              property(source, kTISPropertyInputSourceIsEnabled) as? Bool == true else { return nil }
        return property(source, kTISPropertyInputSourceID) as? String
    }

    func refresh() {
        let filter = [kTISPropertyInputSourceType as String: kTISTypeKeyboardLayout as String,
                      kTISPropertyInputSourceIsSelectCapable as String: true] as [String: Any]
        let list = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue()
        update((list as? [TISInputSource] ?? []).compactMap { source in
            guard let id = Self.property(source, kTISPropertyInputSourceID) as? String,
                  let languages = Self.property(source, kTISPropertyInputSourceLanguages) as? [String]
                else { return nil }
            return Layout(id: id, languages: languages) {
                Self.property(source, kTISPropertyInputSourceIsEnabled) as? Bool == true &&
                    TISSelectInputSource(source) == noErr
            }
        })
    }
}
