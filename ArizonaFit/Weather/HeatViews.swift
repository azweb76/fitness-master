import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// On walk and run days: how hot it feels, when it's cooler, and a way to move the session indoors.
struct HeatCard: View {
    @ObservedObject var heat: HeatService
    let units: UnitSystem
    /// Starts the same session with indoor stand-ins (treadmill, or walking / jogging in place).
    let onIndoors: () -> Void

    @State private var reminderSet: Date?
    @State private var notificationsOff = false

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Text("HEAT CHECK")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if heat.isEnabled {
                content
            } else {
                Label("Check the heat before you head out", systemImage: "thermometer.sun")
                    .font(.headline)
                Text("Arizona Fit looks up how hot it feels where you are, finds the cooler hours and reminds you to drink during the workout.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Check the heat") {
                    heat.isEnabled = true
                    Task { await heat.refresh(force: true) }
                }
                .buttonStyle(.bordered)
            }
        }
        .fmCard()
        .task { await heat.refresh() }
    }

    @ViewBuilder
    private var content: some View {
        switch heat.status {
        case .off, .loading:
            HStack(spacing: DesignTokens.spaceXS) {
                ProgressView()
                Text("Checking the heat…").foregroundStyle(.secondary)
            }
        case .noLocation:
            let message: LocalizedStringKey = heat.location.isDenied
                ? "Location is off for Arizona Fit, so it can't check the heat. Turn it on in Settings."
                : "Couldn't find where you are to check the heat."
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack {
                if heat.location.isDenied {
                    Button("Open Settings") { openSystemSettings() }
                        .buttonStyle(.bordered)
                } else {
                    Button("Try again") { Task { await heat.refresh(force: true) } }
                        .buttonStyle(.bordered)
                }
            }
        case .unavailable:
            Text("Couldn't get the weather right now.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Try again") { Task { await heat.refresh(force: true) } }
                .buttonStyle(.bordered)
        case .ready:
            if let advice = heat.advice {
                adviceView(advice)
            }
        }
    }

    @ViewBuilder
    private func adviceView(_ advice: HeatAdvice) -> some View {
        Label(LocalizedStringKey(advice.level.title), systemImage: advice.level.symbol)
            .font(.headline)
            .foregroundStyle(color(for: advice.level))
            .symbolRenderingMode(.hierarchical)
        Text("Feels like \(HeatAdvice.temperature(advice.apparentCelsius, units: units)) now.")
            .font(.subheadline)
        Text(suggestionText(advice))
            .font(.subheadline)
            .foregroundStyle(.secondary)
        if advice.uvIndex >= HeatAdvice.highUV {
            Label("UV index \(advice.uvIndex): wear sunscreen, a hat and sunglasses.", systemImage: "sun.max.trianglebadge.exclamationmark")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        if let window = advice.coolerWindow {
            coolerWindowView(window)
        }
        if advice.suggestion != .goNow {
            Button("Do it indoors", systemImage: "house") { onIndoors() }
                .buttonStyle(.bordered)
        }
        if let credit = heat.credit {
            WeatherCreditView(credit: credit)
        }
    }

    @ViewBuilder
    private func coolerWindowView(_ window: CoolerWindow) -> some View {
        let start = window.start.formatted(date: .omitted, time: .shortened)
        let end = window.end.formatted(date: .omitted, time: .shortened)
        let feels = HeatAdvice.temperature(window.apparentCelsius, units: units)
        let startsNow = window.start.timeIntervalSinceNow < 10 * 60
        let summary: LocalizedStringKey = startsNow
            ? "Cooler now until \(end), feels like \(feels)."
            : "Cooler from \(start) to \(end), feels like \(feels)."
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            Label(summary, systemImage: "clock")
                .font(.subheadline)
            if !startsNow {
                if let reminderSet {
                    Label("I'll remind you at \(reminderSet.formatted(date: .omitted, time: .shortened)).", systemImage: "bell")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Button("Remind me at \(start)", systemImage: "bell") {
                        Task { await remind(at: window.start) }
                    }
                    .buttonStyle(.bordered)
                }
                if notificationsOff {
                    Text("Notifications are off for Arizona Fit. Turn them on in Settings to get the reminder.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func suggestionText(_ advice: HeatAdvice) -> LocalizedStringKey {
        let minutes = advice.waterReminderMinutes ?? 20
        switch advice.suggestion {
        case .goNow:
            return advice.level == .comfortable
                ? "Good conditions for your walk or run."
                : "Take water and sip every \(minutes) minutes. I'll remind you during the workout."
        case .goCoolerOrIndoors:
            return "Go in the cooler hours, or do it indoors. Outside, take water and sip every \(minutes) minutes."
        case .moveIndoors:
            return "It's too hot to run or walk outside safely right now. Do it indoors, or wait for the cooler hours."
        }
    }

    private func color(for level: HeatLevel) -> Color {
        switch level {
        case .comfortable: return DesignTokens.complete
        case .caution: return DesignTokens.partial
        case .extremeCaution, .danger: return DesignTokens.missed
        }
    }

    private func remind(at date: Date) async {
        let ok = await ReminderScheduler.scheduleOnce(
            identifier: "heat-cooler-window", at: date,
            title: String(localized: "Cooler now"),
            body: String(localized: "It's a better time for your walk or run. Take water."))
        notificationsOff = !ok
        if ok { reminderSet = date }
    }

    private func openSystemSettings() {
        #if canImport(UIKit)
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        #endif
    }
}

/// The Apple Weather mark and a link to its data sources, as WeatherKit requires.
struct WeatherCreditView: View {
    let credit: WeatherCredit
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: DesignTokens.spaceXS) {
            AsyncImage(url: colorScheme == .dark ? credit.darkMark : credit.lightMark) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                Text(verbatim: " Weather").font(.caption2)
            }
            .frame(height: 12)
            Link("Other data sources", destination: credit.legalPage)
                .font(.caption2)
        }
        .foregroundStyle(.secondary)
    }
}

/// Settings: the heat check and route recording for outdoor walks and runs.
struct HeatSettingsSection: View {
    @ObservedObject var heat: HeatService

    var body: some View {
        Section {
            Toggle("Heat check for walks and runs", isOn: $heat.isEnabled)
            RouteSettingsToggle()
        } header: {
            Text("Outdoor cardio")
        } footer: {
            Text("On walk and run days, Today shows how hot it feels where you are (from Apple Weather), the cooler hours and an indoor option. Hot days add water reminders to the workout. Routes map your outdoor walks and runs, with distance, pace and splits, and save to Apple Health. Location is used only while you use the app or record a workout.")
        }
    }
}
