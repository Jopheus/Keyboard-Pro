import SwiftUI

@main
struct KeyboardProApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

/// The app's home screen: the setup guide (SetupView), every keyboard setting
/// (the same ones as the gear on the keyboard), and a field to try it.
struct ContentView: View {
    @StateObject private var store = SettingsStore()
    @State private var text = ""
    @State private var confirmReset = false
    @State private var showSetup = false
    @State private var setup = SetupStatus.current()
    @State private var checkedFirstLaunch = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationView {
            // Settings come first: the gear on the keyboard opens the app here.
            Form {
                Section {
                    Button { showSetup = true } label: {
                        MenuRow(icon: "checklist", color: .blue, title: "Set Up Keyboard",
                                value: setup.allDone ? "Done"
                                    : setup.stepsLeft == 1 ? "1 step left" : "\(setup.stepsLeft) steps left")
                            .foregroundColor(.primary)
                    }
                }

                if !store.s.isShared {
                    Section {
                        Label("Settings can't reach the keyboard", systemImage: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                        Text("This copy of the app was installed without its App Group, so changes made here stay in the app. Reinstall with a tool that keeps App Groups.")
                            .font(.footnote)
                        Text(KBSettings.groupReport)
                            .font(.caption.monospaced())
                            .foregroundColor(.secondary)
                            .textSelection(.enabled)
                    }
                }

                Section(footer: Text("Changes show up the next time the keyboard opens. The keyboard needs Allow Full Access to read them, and for sound and vibration.")) {
                    NavigationLink(destination: AppearanceView()) {
                        MenuRow(icon: "textformat.size", color: .blue, title: "Appearance",
                                value: store.themeName)
                    }
                    NavigationLink(destination: LanguagesView()) {
                        MenuRow(icon: "globe", color: .green, title: "Languages",
                                value: store.languagesSummary)
                    }
                    NavigationLink(destination: TypingView()) {
                        MenuRow(icon: "keyboard", color: .gray, title: "Typing")
                    }
                    NavigationLink(destination: TacTileView()) {
                        MenuRow(icon: "speaker.wave.2.fill", color: .pink, title: "Tac Tile",
                                value: store.feelName)
                    }
                    NavigationLink(destination: ActionKeysView()) {
                        MenuRow(icon: "square.grid.2x2.fill", color: .orange, title: "Action Keys",
                                value: store.actionKeysSummary)
                    }
                }

                Section(footer: Text("Test switch until purchases are added.")) {
                    Toggle(isOn: store.binding(\.maxUnlocked)) {
                        HStack(spacing: 12) {
                            SettingsIcon(name: "star.fill", color: .purple)
                            Text("Max Unlocked")
                        }
                    }
                }

                Section(header: Text("Try It Here"),
                        footer: Text("Hold a letter to type its symbol.")) {
                    TextEditor(text: $text)
                        .frame(minHeight: 140)
                }

                Section(footer: Text(store.versionText).frame(maxWidth: .infinity)) {
                    Button("Reset All Settings", role: .destructive) { confirmReset = true }
                }
            }
            .navigationTitle("Keyboard Pro")
            .confirmationDialog("Reset all settings?", isPresented: $confirmReset,
                                titleVisibility: .visible) {
                Button("Reset All Settings", role: .destructive) {
                    store.update { $0.resetAll() }
                }
            } message: {
                Text("Your words and emoji combos are kept.")
            }
        }
        .navigationViewStyle(.stack)
        .environmentObject(store)
        .sheet(isPresented: $showSetup, onDismiss: { setup = SetupStatus.current() }) {
            SetupView()
        }
        .onAppear {
            // Until Keyboard Pro has been added, open the setup guide on launch.
            guard !checkedFirstLaunch else { return }
            checkedFirstLaunch = true
            if !SetupStatus.isKeyboardAdded { showSetup = true }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { setup = SetupStatus.current() }
        }
    }
}
