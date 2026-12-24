import Foundation

public enum ToolkitModuleID: String, CaseIterable, Codable, Identifiable {
    case dynamicIsland
    case systemMonitor
    case audio
    case windowManager
    case input
    case productivity
    case capture
    case cacheCleaner

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .dynamicIsland: return "capsule.tophalf.filled"
        case .systemMonitor: return "waveform.path.ecg"
        case .audio: return "speaker.wave.3.fill"
        case .windowManager: return "uiwindow.split.2x1"
        case .input: return "computermouse.fill"
        case .productivity: return "doc.on.clipboard.fill"
        case .capture: return "viewfinder"
        case .cacheCleaner: return "sparkles"
        }
    }

    public var requiredPermissions: [PermissionKind] {
        switch self {
        case .dynamicIsland: return [.camera]
        case .systemMonitor: return []
        case .audio: return [.microphone]
        case .windowManager: return [.accessibility]
        case .input: return [.accessibility]
        case .productivity: return []
        case .capture: return [.screenRecording]
        case .cacheCleaner: return []
        }
    }

    public var nameKey: String { "module.\(rawValue).name" }
    public var descriptionKey: String { "module.\(rawValue).desc" }
}

public enum PermissionKind: String, CaseIterable, Identifiable {
    case accessibility
    case screenRecording
    case camera
    case microphone

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .accessibility: return "figure.roll"
        case .screenRecording: return "rectangle.dashed.badge.record"
        case .camera: return "camera.fill"
        case .microphone: return "mic.fill"
        }
    }

    public var nameKey: String { "perm.\(rawValue).name" }
    public var descriptionKey: String { "perm.\(rawValue).desc" }
}

public enum ModulePreset: String, CaseIterable, Identifiable {
    case fullSuite
    case minimal
    case developer
    case creator
    case islandOnly

    public var id: String { rawValue }
    public var nameKey: String { "preset.\(rawValue)" }

    public var modules: Set<ToolkitModuleID> {
        switch self {
        case .fullSuite:
            return Set(ToolkitModuleID.allCases)
        case .minimal:
            return [.dynamicIsland, .systemMonitor, .productivity]
        case .developer:
            return [.dynamicIsland, .systemMonitor, .windowManager, .input, .productivity, .capture, .cacheCleaner]
        case .creator:
            return [.dynamicIsland, .audio, .capture, .productivity]
        case .islandOnly:
            return [.dynamicIsland]
        }
    }
}

public struct ModuleDescriptor: Identifiable {
    public let id: ToolkitModuleID
    public let symbolName: String
    public let requiredPermissions: [PermissionKind]

    public var nameKey: String { id.nameKey }
    public var descriptionKey: String { id.descriptionKey }
}

public enum ModuleCatalog {
    public static let all: [ModuleDescriptor] = ToolkitModuleID.allCases.map {
        ModuleDescriptor(
            id: $0,
            symbolName: $0.symbolName,
            requiredPermissions: $0.requiredPermissions
        )
    }

    public static func descriptor(for id: ToolkitModuleID) -> ModuleDescriptor {
        ModuleDescriptor(
            id: id,
            symbolName: id.symbolName,
            requiredPermissions: id.requiredPermissions
        )
    }
}
