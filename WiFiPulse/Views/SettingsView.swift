import SwiftUI

struct SettingsView: View {
    @AppStorage(SettingsKey.speedUnit) private var unit: SpeedUnit = .megabits
    @AppStorage(SettingsKey.pingTarget) private var pingTarget = SettingsKey.defaultPingTarget
    @State private var draft = ""

    var body: some View {
        Form {
            Section("Display") {
                Picker("Speed units", selection: $unit) {
                    Text("Megabits per second (Mbps)").tag(SpeedUnit.megabits)
                    Text("Megabytes per second (MB/s)").tag(SpeedUnit.megabytes)
                }
            }
            Section {
                TextField("Internet ping target", text: $draft)
                    .onSubmit(commit)
                    .font(.body.monospaced())
                if !draft.isEmpty && !LatencyService.isSafeHost(draft) {
                    Label("Enter a hostname or IPv4 address, such as 1.1.1.1", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Palette.fair)
                        .font(.caption)
                }
                HStack {
                    Button("Use 1.1.1.1") { draft = "1.1.1.1"; commit() }
                    Button("Use 8.8.8.8") { draft = "8.8.8.8"; commit() }
                    Spacer()
                    Button("Save", action: commit).disabled(!LatencyService.isSafeHost(draft) || draft == pingTarget)
                }
            } header: {
                Text("Latency")
            } footer: {
                Text("WiFi Pulse sends one small ping to your router and one to this address every 2 seconds, only while its window is visible.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .onAppear { draft = pingTarget }
    }

    private func commit() {
        guard LatencyService.isSafeHost(draft) else { return }
        pingTarget = draft
    }
}
