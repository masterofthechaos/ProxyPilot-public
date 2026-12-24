import AppKit
import SwiftUI

enum SlicewriteStudioBrand {
    static let name = "Slicewrite Studio"
    static let attributionLeadIn = "a developer tool by "
    static let attributionText = attributionLeadIn + name
    static let websiteURL = URL(string: "https://slicewrite.dev")!
}

/// Hues sampled directly from the app icon's circuit trail (pink -> violet -> blue-violet).
/// Distinct from `vm.proxyPilotAccentColor`, which is user-customizable; these stay fixed
/// as the app's brand identity.
enum ProxyPilotBrandPalette {
    static let pink = Color(proxyPilotHex: "#F678C0")
    static let violet = Color(proxyPilotHex: "#B27DFB")
    static let blueViolet = Color(proxyPilotHex: "#7674FD")
}

/// Icon + wordmark, styled to echo the website nav brand. Text uses the system font
/// (not the website's bundled Inter) to stay native on macOS.
struct ProxyPilotBrandMark: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable()
                .interpolation(.high)
                .frame(width: 18, height: 18)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .shadow(color: ProxyPilotBrandPalette.violet.opacity(0.22), radius: 3, y: 1)

            Text(AppBuildBadge.currentAppDisplayName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.trailing, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(AppBuildBadge.currentAppDisplayName)
    }
}

/// Two soft radial washes anchored at opposite corners, tinted with the brand palette.
/// Light mode needs *more* of the wash, not less: a light tint over a white base has
/// far less contrast to work with than the same tint over a dark one, so it needs both
/// a higher opacity and a deeper hue to register at all. The pink reads as brand color
/// against the dark base but washes out to grey against white, so light mode swaps it
/// for the palette's violet.
private struct ProxyPilotAmbientBackground: ViewModifier {
    let showsHolidayDecorations: Bool
    let toolbarIsOpaque: Bool
    @EnvironmentObject private var vm: AppViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var washOpacity: Double {
        colorScheme == .dark ? 0.14 : 0.18 * LightModeVibrance.boost
    }

    private var topTrailingTint: Color {
        colorScheme == .dark ? vm.activeGradientPreset.colors[0] : vm.activeGradientPreset.colors[1]
    }

    private var bottomLeadingTint: Color {
        vm.activeGradientPreset.colors[2]
    }

    private var baseColor: Color {
        vm.activeGradientPreset.baseHex(for: colorScheme).map { Color(proxyPilotHex: $0) }
            ?? Color(nsColor: .windowBackgroundColor)
    }

    func body(content: Content) -> some View {
        content.background {
            if showsHolidayDecorations && vm.holidayDecorationsEnabled {
                GeometryReader { geometry in
                    HolidayDecorations(
                        preset: vm.activeGradientPreset,
                        lightsTopInset: toolbarIsOpaque ? geometry.safeAreaInsets.top : 0
                    )
                    .ignoresSafeArea()
                }
            }
        }
        .background {
            ZStack {
                baseColor

                RadialGradient(
                    colors: [topTrailingTint.opacity(washOpacity), .clear],
                    center: .topTrailing,
                    startRadius: 0,
                    endRadius: 480
                )

                RadialGradient(
                    colors: [bottomLeadingTint.opacity(washOpacity), .clear],
                    center: .bottomLeading,
                    startRadius: 0,
                    endRadius: 480
                )
            }
            .ignoresSafeArea()
        }
        .overlay {
            if showsHolidayDecorations && vm.holidayDecorationsEnabled {
                HolidayFireworks(preset: vm.activeGradientPreset)
            }
        }
    }
}

extension View {
    /// Only one background per window should show decorations; each one animates.
    /// Under an opaque toolbar the lights hang from its lower edge instead of the window's.
    func proxyPilotAmbientBackground(
        showsHolidayDecorations: Bool = false,
        toolbarIsOpaque: Bool = false
    ) -> some View {
        modifier(ProxyPilotAmbientBackground(
            showsHolidayDecorations: showsHolidayDecorations,
            toolbarIsOpaque: toolbarIsOpaque
        ))
    }

    @ViewBuilder
    func proxyPilotTransparentWindowToolbar() -> some View {
        if #available(macOS 26.0, *) {
            toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        } else {
            self
        }
    }
}
