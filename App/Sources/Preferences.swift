import AppKit

/// What the user chose in Settings, kept in the app's defaults.
@Observable final class Preferences {
    enum DictationKey: String, CaseIterable, Identifiable {
        case rightOption, rightCommand, function

        var id: Self { self }

        var name: String {
            switch self {
            case .rightOption: "Right Option ⌥"
            case .rightCommand: "Right Command ⌘"
            case .function: "Globe 🌐"
            }
        }

        var keyCode: UInt16 {
            switch self {
            case .rightOption: 61
            case .rightCommand: 54
            case .function: 63
            }
        }

        /// The flag that is set while this key is down. The left and right keys share the public flags, so use
        /// the device-specific ones.
        var flag: UInt {
            switch self {
            case .rightOption: UInt(NX_DEVICERALTKEYMASK)
            case .rightCommand: UInt(NX_DEVICERCMDKEYMASK)
            case .function: NSEvent.ModifierFlags.function.rawValue
            }
        }
    }

    private static let defaults = UserDefaults.standard

    var dictationEnabled = defaults.bool(forKey: "dictationEnabled") {
        didSet { Self.defaults.set(dictationEnabled, forKey: "dictationEnabled") }
    }
    var dictationKey = defaults.string(forKey: "dictationKey").flatMap(DictationKey.init) ?? .rightOption {
        didSet { Self.defaults.set(dictationKey.rawValue, forKey: "dictationKey") }
    }
    var removesFillerWords = defaults.object(forKey: "removesFillerWords") as? Bool ?? true {
        didSet { Self.defaults.set(removesFillerWords, forKey: "removesFillerWords") }
    }
}
