import Carbon
import Foundation

struct Layout {
    let id: String
    let languages: [String]

    private func supports(_ code: String) -> Bool {
        languages.contains { $0.split(separator: "-").first == code[...] }
    }

    static func next(from start: String, in layouts: [Layout], current: String? = nil) -> String? {
        guard current == nil || current == start,
              let source = layouts.first(where: { $0.id == start }) else { return nil }
        let target: String
        if source.supports("th") { target = "en" }
        else if source.supports("en") { target = "th" }
        else { return nil }
        return layouts.first { $0.id != start && $0.supports(target) }?.id
    }
}

enum InputSourceManager {
    private static func property(_ source: TISInputSource, _ key: CFString) -> AnyObject? {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue()
    }

    private static func available() -> [(layout: Layout, source: TISInputSource)] {
        let filter = [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
                      kTISPropertyInputSourceIsSelectCapable as String: true] as [String: Any]
        guard let list = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource]
            else { return [] }
        return list.compactMap { source in
            guard let id = property(source, kTISPropertyInputSourceID) as? String,
                  let languages = property(source, kTISPropertyInputSourceLanguages) as? [String]
                else { return nil }
            return (Layout(id: id, languages: languages), source)
        }
    }

    static var current: String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        return property(source, kTISPropertyInputSourceID) as? String
    }

    static var hasPair: Bool {
        let layouts = available().map(\.layout)
        return layouts.contains { Layout.next(from: $0.id, in: layouts) != nil }
    }

    static func completeTap(from start: String) -> Bool {
        let choices = available()
        guard let current = current else { return false }
        guard current == start else { return true }
        guard let id = Layout.next(from: start, in: choices.map(\.layout), current: current),
              let target = choices.first(where: { $0.layout.id == id }) else { return false }
        return TISSelectInputSource(target.source) == noErr && self.current == id
    }
}
