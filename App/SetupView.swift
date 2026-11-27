//
//  SetupView.swift
//  Step-by-step guide to turning on the keyboard, shown as a timeline:
//
//    Step 1  Go to App Settings      (Keyboards, Keyboard Pro, Allow Full Access)
//    Step 2  Switch to Keyboard Pro  (hold the globe, pick Keyboard Pro)
//
//  Each step ticks itself off: the app sees when Keyboard Pro has been added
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
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Steps to Turn On Keyboard Pro on Your iPhone")
                        .font(.title2.bold())
                        .padding(.leading, 60)
                        .padding(.bottom, 28)

                    TimelineStep(number: 1, title: "Go to App Settings",
                                 done: status.step1Done, isLast: false) {
                        SubStep(icon: "hand.tap", text: "Tap Keyboards",
                                done: status.keyboardAdded)
                        SubStep(icon: "switch.2", text: "Turn on Keyboard Pro",
                                done: status.keyboardAdded)
                        SubStep(icon: "switch.2", text: "Turn on Allow Full Access",
                                done: status.fullAccess == true)
                    }

                    TimelineStep(number: 2, title: "Switch to Keyboard Pro",
                                 done: status.step2Done, isLast: true) {
                        SubStep(icon: "globe", text: "Tap and hold the globe icon",
                                done: status.step2Done)
                        SubStep(icon: "hand.tap", text: "Select Keyboard Pro",
                                done: status.step2Done)
                        TextField("Tap here to try it", text: $tryText)
                            .textFieldStyle(.roundedBorder)
                            .padding(.top, 6)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: primaryAction) {
                    Text(status.step1Done ? "Done" : "Go to Settings")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Color(.systemBackground))
            }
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

/// One step: a circle on the timeline (green tick when done), the step's
/// number and title, and its sub-steps underneath.
private struct TimelineStep<Content: View>: View {
    let number: Int
    let title: String
    let done: Bool
    let isLast: Bool
    @ViewBuilder let content: () -> Content

    private static var circle: CGFloat { 44 }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 0) {
                marker
                if !isLast {
                    Rectangle()
                        .fill(done ? Color.green : Color(.systemGray4))
                        .frame(width: 4)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: Self.circle)

            VStack(alignment: .leading, spacing: 0) {
                Text("Step \(number)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.green)
                Text(title)
                    .font(.title3.bold())
                    .padding(.bottom, 8)
                content()
            }
            .padding(.top, 2)
            .padding(.bottom, isLast ? 0 : 32)
        }
        .fixedSize(horizontal: false, vertical: true)   // lets the line fill the step's height
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Step \(number), \(title)\(done ? ", done" : "")")
    }

    @ViewBuilder private var marker: some View {
        if done {
            ZStack {
                Circle().fill(Color.green.opacity(0.3))
                Circle().fill(Color.green).padding(4)
                Image(systemName: "checkmark")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
            }
            .frame(width: Self.circle, height: Self.circle)
        } else {
            Circle()
                .strokeBorder(Color(.systemGray3), lineWidth: 4)
                .frame(width: Self.circle, height: Self.circle)
        }
    }
}

/// A line under a step: an icon (a green tick once done) and what to do.
private struct SubStep: View {
    let icon: String
    let text: String
    let done: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : icon)
                .foregroundColor(done ? .green : .primary)
                .frame(width: 24)
            Text(text)
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "Done" : "")
    }
}
