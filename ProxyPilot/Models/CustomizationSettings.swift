import AppKit
import SwiftUI
import ProxyPilotCore

enum AppAppearancePreference: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: Self { self }

    var title: String {
        switch self {
        case .system:
            return "System"
        case .light:
            return "Light"
        case .dark:
            return "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system:
            return nil
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }
}

enum HomeDashboardSection: String, CaseIterable, Identifiable {
    case sessionSummary
    case workflowControls
    case xcodeAgentRouting
    case sessionReportCard

    var id: Self { self }

    var title: String {
        switch self {
        case .sessionSummary:
            return "Current session"
        case .workflowControls:
            return "Workflow controls"
        case .xcodeAgentRouting:
            return "Xcode Agent routing"
        case .sessionReportCard:
            return "Session report card"
        }
    }

    var detail: String {
        switch self {
        case .sessionSummary:
            return "Provider, model, readiness, and session metrics."
        case .workflowControls:
            return "Start, stop, refresh, and keys shortcuts."
        case .xcodeAgentRouting:
            return "Agent model and config controls."
        case .sessionReportCard:
            return "CSV export, reset, and request history."
        }
    }
}

enum MenuBarSection: String, CaseIterable, Identifiable {
    case statusDetails
    case modelPicker
    case repoGPSRoute
    case sessionStats
    case quickActions
    case updates

    var id: Self { self }

    static let defaultOrder: [MenuBarSection] = [
        .statusDetails,
        .modelPicker,
        .repoGPSRoute,
        .sessionStats,
        .quickActions,
        .updates
    ]

    var title: String {
        switch self {
        case .statusDetails:
            return "Proxy status"
        case .modelPicker:
            return "Xcode model picker"
        case .repoGPSRoute:
            return "RepoGPS route"
        case .sessionStats:
            return "Session metrics"
        case .quickActions:
            return "Quick actions"
        case .updates:
            return "Software updates"
        }
    }

    var detail: String {
        switch self {
        case .statusDetails:
            return "Running or stopped state in the dropdown."
        case .modelPicker:
            return "Choose the Xcode Agent upstream model."
        case .repoGPSRoute:
            return "Choose the RepoGPS model. Applying restarts the proxy daemon."
        case .sessionStats:
            return "Requests, tokens, and latest model."
        case .quickActions:
            return "Start, stop, and restart controls."
        case .updates:
            return "Check for app updates."
        }
    }

    /// Returns the menu-bar order with feature-gated entries omitted from the
    /// reorderable surface. The omitted entries remain in their original
    /// positions when a visible entry is moved.
    static func visibleOrder(
        from order: [Self],
        excluding excluded: Set<Self> = []
    ) -> [Self] {
        order.filter { !excluded.contains($0) }
    }

    /// Moves an entry relative to its visible neighbors while preserving the
    /// position and identity of entries hidden by a feature gate.
    static func reordered(
        _ order: [Self],
        moving section: Self,
        up: Bool,
        excluding excluded: Set<Self> = []
    ) -> [Self] {
        let visibleEntries = order.enumerated().filter { !excluded.contains($0.element) }
        guard let source = visibleEntries.firstIndex(where: { $0.element == section }) else {
            return order
        }

        let destination = up ? source - 1 : source + 1
        guard visibleEntries.indices.contains(destination) else { return order }

        var result = order
        result.swapAt(visibleEntries[source].offset, visibleEntries[destination].offset)
        return result
    }
}

enum KeysProviderViewItem: String, CaseIterable, Identifiable {
    case zAI = "zai"
    case openRouter = "openrouter"
    case openAI = "openai"
    case xAI = "xai"
    case chutes = "chutes"
    case groq = "groq"
    case cerebras = "cerebras"
    case omlx = "omlx"
    case google = "google"
    case deepSeek = "deepseek"
    case moonshot = "moonshot"
    case meta = "meta"
    case mistral = "mistral"
    case miniMax = "minimax"
    case miniMaxCN = "minimax-cn"
    case qwen = "qwen"
    case nineRouter = "9router"
    case ollama = "ollama"
    case lmStudio = "lmstudio"
    case rapidMLX = "rapid-mlx"

    var id: Self { self }

    static let defaultOrder: [KeysProviderViewItem] = UpstreamProvider.allCases.compactMap(Self.init(provider:))

    init?(provider: UpstreamProvider) {
        self.init(rawValue: provider.rawValue)
    }

    var provider: UpstreamProvider {
        UpstreamProvider(rawValue: rawValue) ?? .zAI
    }

    var title: String {
        provider.title
    }

    var detail: String {
        switch provider {
        case .nineRouter:
            return "9Router local gateway setup row. No ProxyPilot API key required."
        case .omlx:
            return "Local inference with an optional oMLX API key and native Messages routing."
        case .ollama, .lmStudio, .rapidMLX:
            return "Local provider setup row. No ProxyPilot API key required."
        default:
            return "Provider API key row."
        }
    }
}

enum ProxyPilotAccentColor {
    static let defaultHex = "#BD5CFF"

    static func normalizedHex(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard raw.count == 6,
              raw.allSatisfy({ $0.isHexDigit }) else { return nil }
        return "#\(raw.uppercased())"
    }
}

extension Color {
    init(proxyPilotHex hex: String) {
        let normalized = ProxyPilotAccentColor.normalizedHex(hex) ?? ProxyPilotAccentColor.defaultHex
        let raw = String(normalized.dropFirst())
        let scanner = Scanner(string: raw)
        var value: UInt64 = 0
        scanner.scanHexInt64(&value)

        let red = Double((value & 0xFF0000) >> 16) / 255.0
        let green = Double((value & 0x00FF00) >> 8) / 255.0
        let blue = Double(value & 0x0000FF) / 255.0
        self.init(red: red, green: green, blue: blue)
    }
}

/// Decorative color looks washed out on white, so light mode gets 30% more of it.
enum LightModeVibrance {
    static let boost = 1.3

    static func saturation(_ saturation: CGFloat, for colorScheme: ColorScheme) -> CGFloat {
        colorScheme == .dark ? saturation : min(1, saturation * boost)
    }
}

extension Color {
    func vibrant(for colorScheme: ColorScheme) -> Color {
        guard colorScheme != .dark, let color = NSColor(self).usingColorSpace(.sRGB) else { return self }
        return Color(nsColor: NSColor(
            colorSpace: .sRGB,
            hue: color.hueComponent,
            saturation: LightModeVibrance.saturation(color.saturationComponent, for: colorScheme),
            brightness: color.brightnessComponent,
            alpha: color.alphaComponent
        ))
    }
}

/// Shared decorative palette. Semantic status colors keep their meaning.
enum ProxyPilotGradientPreset: String, CaseIterable, Identifiable {
    case violet, sunset, evergreen, gilded
    static let defaultsKey = "proxypilot.customization.gradientPreset"
    var id: Self { self }
    var title: String {
        switch self {
        case .violet: return "Violet & Indigo"
        case .sunset: return "Coral & Amber"
        case .evergreen: return "Red & Green"
        case .gilded: return "Gold with Black or White"
        }
    }
    /// The middle color is the accent. Evergreen leads with green and keeps red last,
    /// so highlights and the Dock activity ring never read as an error.
    var hexColors: [String] {
        switch self {
        case .violet: return ["#F678C0", "#B27DFB", "#7674FD"]
        case .sunset: return ["#F77791", "#ED7955", "#DDA33E"]
        case .evergreen: return ["#3DB56F", "#1F9457", "#D8434E"]
        case .gilded: return ["#E8C766", "#B8891F", "#D4AF37"]
        }
    }
    /// Window base color. Nil keeps the standard macOS window background.
    func baseHex(for colorScheme: ColorScheme) -> String? {
        guard self == .gilded else { return nil }
        return colorScheme == .dark ? "#0A0A0A" : "#FFFFFF"
    }
    var colors: [Color] { hexColors.map { Color(proxyPilotHex: $0) } }
    /// For the lights and fireworks.
    func decorationColors(for colorScheme: ColorScheme) -> [Color] {
        colors.map { $0.vibrant(for: colorScheme) }
    }
    var gradient: LinearGradient { LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing) }
}
