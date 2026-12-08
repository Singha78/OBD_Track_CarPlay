import SwiftUI

enum TrackTheme {
    static let background = Color(red: 0.047, green: 0.055, blue: 0.067)       // #0C0E11
    static let surface = Color(red: 0.086, green: 0.102, blue: 0.125)          // #161A20
    static let surfaceElevated = Color(red: 0.125, green: 0.145, blue: 0.180)  // #20252E
    static let border = Color.white.opacity(0.10)

    static let accentRed = Color(red: 0.988, green: 0.278, blue: 0.267)        // #FC4744
    static let deltaGreen = Color(red: 0.145, green: 0.863, blue: 0.451)       // #25DC73
    static let deltaRed = Color(red: 0.988, green: 0.278, blue: 0.267)         // #FC4744
    static let warningAmber = Color(red: 1.0, green: 0.72, blue: 0.15)         // #FFB826
    static let coldBlue = Color(red: 0.24, green: 0.65, blue: 1.0)             // #3DA6FF
    static let bestPurple = Color(red: 0.74, green: 0.35, blue: 1.0)           // #BD59FF
    static let textSecondary = Color(white: 0.62)

    static func formatLapTime(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds > 0, seconds.isFinite else { return "--:--.--" }
        let totalHundredths = Int((seconds * 100.0).rounded())
        let minutes = totalHundredths / 6000
        let secs = (totalHundredths % 6000) / 100
        let hundredths = totalHundredths % 100
        return String(format: "%02d:%02d.%02d", minutes, secs, hundredths)
    }

    static func formatSectorTime(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds > 0, seconds.isFinite else { return "--.--" }
        return String(format: "%.2f", seconds)
    }

    static func formatDelta(_ delta: TimeInterval?) -> String {
        guard let delta, delta.isFinite else { return "--.--" }
        let sign = delta <= 0 ? "-" : "+"
        return String(format: "%@%.2f", sign, abs(delta))
    }

    static func deltaColor(_ delta: TimeInterval?) -> Color {
        guard let delta else { return textSecondary }
        if delta < -0.02 { return deltaGreen }
        if delta > 0.02 { return deltaRed }
        return .white
    }

    static func coolantColor(_ tempC: Double?, settings: OBDAlertSettings) -> Color {
        guard let t = tempC else { return textSecondary }
        if t < 70 { return coldBlue }
        if t >= settings.coolantCriticalC { return accentRed }
        if t >= settings.coolantWarningC { return warningAmber }
        return .white
    }

    static func oilColor(_ tempC: Double?, settings: OBDAlertSettings) -> Color {
        guard let t = tempC else { return textSecondary }
        if t < 75 { return coldBlue }
        if t >= settings.oilCriticalC { return accentRed }
        if t >= settings.oilWarningC { return warningAmber }
        return .white
    }

    static func intakeColor(_ tempC: Double?, settings: OBDAlertSettings) -> Color {
        guard let t = tempC else { return textSecondary }
        if t >= settings.intakeWarningC { return warningAmber }
        return .white
    }

    static func formatTemp(_ tempC: Double?, useImperial: Bool) -> String {
        guard let c = tempC else { return "--" }
        if useImperial {
            let f = c * 9.0 / 5.0 + 32.0
            return String(format: "%.0f°F", f)
        }
        return String(format: "%.0f°C", c)
    }

    static func formatSpeed(_ kmh: Double, useImperial: Bool) -> String {
        let value = useImperial ? kmh * 0.621371 : kmh
        return String(format: "%.0f", value)
    }

    static func speedUnit(useImperial: Bool) -> String {
        useImperial ? "MPH" : "KM/H"
    }
}
