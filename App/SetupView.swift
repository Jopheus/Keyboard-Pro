//
//  SetupView.swift
//  How to turn on the keyboard, laid out like an iOS Settings screen:
//
//    header         icon, title, one line of explanation
//    In Settings    Keyboard Pro  On/Off,  Allow Full Access  On/Off
//    On the Keyboard  Switch to Keyboard Pro  Done,  a field to try it
//    button         Open Settings / Done
//
//  The values update themselves: the app sees when Keyboard Pro has been added
//  to the iPhone's keyboards, and the keyboard reports (through the shared
//  settings) when it has been opened and whether Full Access is on.
//

import SwiftUI

/// Which setup steps are done.
struct SetupStatus: Equatable {
    var keyboardAdded = false
    var fullAccess: Bool?          // nil until the keyboard has been opened once
    var keyboardOpened = false

    static func current() -> SetupStatus {
        let s = KBSettings.shared
        return SetupStatus(keyboardAdded: isKeyboardAdded,
                           fullAccess: s.keyboardFullAccess,
                           keyboardOpened: s.keyboardOpened)
    }

    /// The iPhone lists the keyboards the user has added under "AppleKeyboards".
    /// Ours is named after the app's bundle ID plus ".keyboard".
    static var isKeyboardAdded: Bool {
        guard let appID = Bundle.main.bundleIdentifier else { return false }
        let list = UserDefaults.standard.object(forKey: "AppleKeyboards") as? [String] ?? []
        return list.contains { $0.hasPrefix(appID + ".") }
    }

    var step1Done: Bool { keyboardAdded && fullAccess != false }
    var step2Done: Bool { keyboardOpened }
    var allDone: Bool { step1Done && step2Done }
    var stepsLeft: Int { (step1Done ? 0 : 1) + (step2Done ? 0 : 1) }
}

struct SetupView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var status = SetupStatus.current()
    @State private var tryText = ""
    /// Re-checks the steps while the screen is open (the keyboard reports in
    /// from another process, so there is nothing to observe directly).
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationView {
            Form {
                Section {
                    header
                }
                .listRowBackground(Color.clear)

                Section(header: Text("In Settings"),
                        footer: Text("Tap Open Settings, then Keyboards. Turn on Keyboard Pro and Allow Full Access. Full Access is needed for sound, vibration and the settings you choose in this app.")) {
                    StatusRow(icon: "keyboard", color: .gray, title: "Keyboard Pro",
                              value: status.keyboardAdded ? "On" : "Off")
                    StatusRow(icon: "lock.open.fill", color: .blue, title: "Allow Full Access",
                              value: fullAccessText)
                }

                Section(header: Text("On the Keyboard"),
                        footer: Text("Tap the field, touch and hold the globe key, then choose Keyboard Pro.")) {
                    StatusRow(icon: "globe", color: .blue, title: "Switch to Keyboard Pro",
                              value: status.step2Done ? "Done" : "")
                    TextField("Try typing here", text: $tryText)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: primaryAction) {
                    Text(status.step1Done ? "Done" : "Open Settings")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Color(.systemGroupedBackground))
            }
            .navigationTitle("Set Up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onReceive(timer) { _ in
                let now = SetupStatus.current()
                if now != status { withAnimation { status = now } }
            }
        }
        .navigationViewStyle(.stack)
    }

    /// Big icon, title and a short line, centred like the top of an iOS
    /// Settings page (Apple ID, Screen Time).
    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: "keyboard.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.accentColor))
                .accessibilityHidden(true)
            Text("Set Up Keyboard Pro")
                .font(.title2.bold())
            Text("Turn it on in the Settings app, then pick it on the keyboard.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }

    /// Full Access is only known once the keyboard has been opened.
    private var fullAccessText: String {
        switch status.fullAccess {
        case true?:  return "On"
        case false?: return "Off"
        case nil:    return ""
        }
    }

    /// Step 1 not done: open this app's page in the Settings app (it has the
    /// Keyboards switch). Otherwise close the guide.
    private func primaryAction() {
        if status.step1Done {
            dismiss()
        } else if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

/// A Settings-style row: coloured icon, name, and its state in grey.
private struct StatusRow: View {
    let icon: String
    let color: Color
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(name: icon, color: color)
            Text(title)
            Spacer()
            Text(value)
                .foregroundColor(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
