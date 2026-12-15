import SwiftUI
#if canImport(UIKit)
import UIKit
import MessageUI
#endif

extension Notification.Name {
    /// Posted when the device is shaken (opens the feedback sheet).
    static let deviceDidShake = Notification.Name("ArizonaFitDeviceDidShake")
}

#if canImport(UIKit)
extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            NotificationCenter.default.post(name: .deviceDidShake, object: nil)
        }
        super.motionEnded(motion, with: event)
    }
}
#endif

/// Shake the phone (or Settings > Send feedback) to report a problem, with recent app events attached.
/// Sent by email when an address is set (AZFeedbackEmail in Info.plist), otherwise through the share sheet.
struct FeedbackView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var includeEvents = true
    @State private var showingMail = false

    private static var recipient: String? {
        let value = Bundle.main.object(forInfoDictionaryKey: "AZFeedbackEmail") as? String
        return value?.isEmpty == false ? value : nil
    }

    private var reportText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        #if canImport(UIKit)
        let device = UIDevice.current.model
        let system = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        #else
        let device = "?", system = "?"
        #endif
        var log = DiagnosticLog.shared
        if !includeEvents { log.limit = 0 }
        let text = log.report(appVersion: version, build: build, device: device, system: system, note: note)
        return includeEvents ? text : text.components(separatedBy: "--- Recent events ---").first ?? text
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What happened? What did you expect?", text: $note, axis: .vertical)
                        .lineLimit(4...10)
                } footer: {
                    Text("Tip: mention the exercise and how many reps you did if rep counting was off.")
                }
                Section {
                    Toggle("Include recent activity", isOn: $includeEvents)
                } footer: {
                    Text("Recent app events: workouts started and finished, watch rep counts and heart-rate connection. No health readings, names or locations.")
                }
                Section {
                    #if canImport(MessageUI)
                    if Self.recipient != nil, MFMailComposeViewController.canSendMail() {
                        Button("Send by email") { showingMail = true }
                    }
                    #endif
                    ShareLink(item: reportText, subject: Text("Arizona Fit feedback")) {
                        Label("Send with…", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .navigationTitle("Send feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            #if canImport(MessageUI)
            .sheet(isPresented: $showingMail) {
                MailView(recipient: Self.recipient ?? "", subject: "Arizona Fit feedback", body: reportText) { sent in
                    showingMail = false
                    if sent { dismiss() }
                }
                .ignoresSafeArea()
            }
            #endif
        }
    }
}

#if canImport(MessageUI)
private struct MailView: UIViewControllerRepresentable {
    let recipient: String
    let subject: String
    let body: String
    let onFinish: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients([recipient])
        controller.setSubject(subject)
        controller.setMessageBody(body, isHTML: false)
        if let data = body.data(using: .utf8) {
            controller.addAttachmentData(data, mimeType: "text/plain", fileName: "arizona-fit-report.txt")
        }
        return controller
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: (Bool) -> Void
        init(onFinish: @escaping (Bool) -> Void) { self.onFinish = onFinish }

        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            onFinish(result == .sent)
        }
    }
}
#endif
