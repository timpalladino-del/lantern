import SwiftUI
import UIKit

/// The app's colours, repeated here because the widget does not share the app's asset catalog.
/// Amber is for bars only. Red is not used: it belongs to expired medicine inside the app.
extension Color {
    private static func pair(light: UInt32, dark: UInt32) -> Color {
        func ui(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
    }

    static let widgetInk = pair(light: 0x1A2232, dark: 0x8DA9D6)
    static let widgetGlow = pair(light: 0xD98E1F, dark: 0xF5B041)
    static let widgetMoss = pair(light: 0x3F7D57, dark: 0x5FA37A)
    static let widgetEmber = pair(light: 0xC4602F, dark: 0xE07A4C)
    static let widgetBackground = pair(light: 0xFFFFFF, dark: 0x1C2436)
    /// The dark navy from the app icon, for the Lock Screen clocks in either appearance.
    static let widgetNight = Color(red: 0x14 / 255, green: 0x1B / 255, blue: 0x2B / 255)
    static let widgetAmberOnNight = Color(red: 0xF5 / 255, green: 0xB0 / 255, blue: 0x41 / 255)
}
