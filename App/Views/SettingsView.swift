import SwiftUI

/// Profile, sound, and session preferences. Only reachable from Home (RF-408).
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        @Bindable var settings = model.settings
        let profile = model.profile

        NavigationStack {
            Form {
                Section {
                    TextField("Name (optional)", text: $name)
                        .textContentType(.givenName)
                        .onChange(of: name) { _, newValue in
                            if newValue.count > ProfileStore.nameLimit { name = String(newValue.prefix(ProfileStore.nameLimit)) }
                            // RF-1204: the greeting behind this sheet updates as you type or clear it.
                            profile.setName(name)
                        }
                    LabeledContent("Studied", value: Format.duration(profile.lifetimeFocusSeconds))
                    LabeledContent("Rainfalls", value: "\(profile.lifetimeRainfalls)")
                } header: {
                    Text("Profile")
                } footer: {
                    Text("Leave the name blank to go without one. Your name and totals stay on this iPhone. Deleting the app resets your profile.")
                }

                Section {
                    VolumeRow(title: "Music", symbol: "music.note", value: Binding(
                        get: { settings.musicVolume }, set: { model.setMusicVolume($0) }))
                    VolumeRow(title: "Rain", symbol: "cloud.rain", value: Binding(
                        get: { settings.rainVolume }, set: { model.setRainVolume($0) }))
                    Toggle("Bell when Focus ends", isOn: $settings.bellEnabled)
                    Toggle("Chime on block-end alerts", isOn: $settings.notificationSound)
                } header: {
                    Text("Sound")
                } footer: {
                    Text("While the bell is on, alerts stay silent so it never rings twice.")
                }

                Section {
                    Toggle("Longer break every 4 loops", isOn: $settings.longBreakEnabled)
                    Toggle("Keep screen awake", isOn: $settings.keepAwake)
                    Toggle("Time-sensitive alerts", isOn: $settings.timeSensitive)
                } header: {
                    Text("Session")
                } footer: {
                    Text("Time-sensitive alerts can break through a Focus mode.")
                }

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    Text("Placeholder tracks are synthesized for development and will be replaced by licensed music.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Palette.rainBlue.color)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .onAppear { name = profile.name ?? "" }
        .onDisappear { model.settingsDidChange() }
    }
}
