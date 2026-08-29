import AlarmKit
import SwiftUI

struct ProfileView: View {
    @Bindable var model: AppModel

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(RelayTheme.accent.opacity(0.12))
                        Text(initials)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(RelayTheme.accent)
                    }
                    .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.profile?.displayName ?? "Rouse User")
                            .font(.title3.bold())
                        Text("\(model.currentStreak)-wake streak")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("System readiness") {
                readinessRow(
                    symbol: "icloud.fill",
                    title: "iCloud",
                    detail: model.cloudAvailability.title,
                    ready: model.cloudAvailability == .available
                )
                readinessRow(
                    symbol: "alarm.fill",
                    title: "Alarm access",
                    detail: alarmStatus,
                    ready: model.alarmAuthorization == .authorized
                )
                if model.alarmAuthorization != .authorized {
                    Button("Enable Alarm Access") {
                        Task { await model.requestAlarmAccessFromUI() }
                    }
                }
            }

            Section {
                Label("Backup alarms are scheduled in advance", systemImage: "checkmark.shield.fill")
                Text("A friend’s phone pre-arms its own AlarmKit alarm. When you tap I’m Awake, Rouse updates the assignment and their app cancels it.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Treat an alarm as protected only when it says everyone is armed. Cloud delivery can be delayed if a friend force-quits the app or loses connectivity.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            } header: {
                Text("How reliability works")
            }

            Section {
                Button {
                    Task { await model.refresh() }
                } label: {
                    Label("Refresh Rouse", systemImage: "arrow.clockwise")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("You")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var initials: String {
        let words = model.profile?.displayName.split(separator: " ") ?? []
        return words.prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    private var alarmStatus: String {
        switch model.alarmAuthorization {
        case .authorized: "Ready to schedule"
        case .denied: "Denied in Settings"
        case .notDetermined: "Permission not requested"
        @unknown default: "Unknown"
        }
    }

    private func readinessRow(symbol: String, title: String, detail: String, ready: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 28)
                .foregroundStyle(ready ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: ready ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(ready ? .green : .orange)
        }
        .accessibilityElement(children: .combine)
    }
}
