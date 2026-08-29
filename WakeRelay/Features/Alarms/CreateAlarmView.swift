import SwiftUI

struct CreateAlarmView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var label = "Wake up"
    @State private var accountabilityMessage = AlarmCopy.defaultAccountabilityMessage
    @State private var scheduledAt = CreateAlarmView.defaultDate
    @State private var graceMinutes = 5
    @State private var selectedGuardianIDs: Set<String> = []

    private let suggestions = [
        "If this rings, call me until I answer.",
        "Start the group chat. I owe everyone coffee.",
        "Call twice, then send the embarrassing photo.",
        "Please make sure I’m actually out of bed."
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Wake-up") {
                    TextField("Alarm label", text: $label)
                    DatePicker(
                        "Wake time",
                        selection: $scheduledAt,
                        in: Date.now.addingTimeInterval(30)...,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    Stepper("Friends ring after \(graceMinutes) min", value: $graceMinutes, in: 1...30)
                }

                Section {
                    TextField(
                        "What should your friends see?",
                        text: $accountabilityMessage,
                        axis: .vertical
                    )
                    .lineLimit(2...4)
                    .onChange(of: accountabilityMessage) { _, newValue in
                        if newValue.count > 120 {
                            accountabilityMessage = String(newValue.prefix(120))
                        }
                    }

                    Menu {
                        ForEach(suggestions, id: \.self) { suggestion in
                            Button(suggestion) { accountabilityMessage = suggestion }
                        }
                    } label: {
                        Label("Choose a suggestion", systemImage: "text.bubble")
                    }

                    HStack(alignment: .top) {
                        Image(systemName: "alarm.fill")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.orange)
                            .frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Friend’s alarm preview")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(friendPreview)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } header: {
                    Text("Accountability message")
                } footer: {
                    Text("AlarmKit shows this as the system alarm title. Rouse shows the full message in Friends activity.")
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }

                Section {
                    ForEach(model.acceptedGuardians) { guardian in
                        Button {
                            toggle(guardian.id)
                        } label: {
                            HStack(alignment: .top) {
                                Image(systemName: "person.crop.circle.fill")
                                    .font(.system(size: 21, weight: .semibold))
                                    .foregroundStyle(RelayTheme.accent)
                                    .frame(width: 32, height: 32)
                                VStack(alignment: .leading) {
                                    Text(guardian.guardianName)
                                        .foregroundStyle(.primary)
                                    Text("Their alarm rings at \(escalationTime)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if !dynamicTypeSize.isAccessibilitySize {
                                    Image(systemName: selectedGuardianIDs.contains(guardian.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(selectedGuardianIDs.contains(guardian.id) ? .green : .secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Friends on backup")
                } footer: {
                    Text("Selected friends pre-arm an AlarmKit alarm on their own phones. Your check-in cancels it.")
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }

                Section {
                    Button {
                        Task {
                            let created = await model.createAlarm(
                                label: label,
                                accountabilityMessage: accountabilityMessage,
                                scheduledAt: scheduledAt,
                                graceMinutes: graceMinutes,
                                guardianIDs: selectedGuardianIDs
                            )
                            if created { dismiss() }
                        }
                    } label: {
                        Text("Arm for \(selectedGuardianIDs.count) \(selectedGuardianIDs.count == 1 ? "Friend" : "Friends")")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .multilineTextAlignment(.center)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(selectedGuardianIDs.isEmpty || accountabilityMessage.trimmed.isEmpty)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("New Alarm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                selectedGuardianIDs = Set(model.acceptedGuardians.map(\.id))
            }
        }
    }

    private var escalationTime: String {
        scheduledAt.addingTimeInterval(TimeInterval(graceMinutes * 60))
            .formatted(date: .omitted, time: .shortened)
    }

    private var friendPreview: String {
        let name = model.profile?.displayName.split(separator: " ").first.map(String.init) ?? "Your friend"
        return AlarmCopy.guardianTitle(ownerName: name, message: accountabilityMessage)
    }

    private func toggle(_ id: String) {
        if selectedGuardianIDs.contains(id) {
            selectedGuardianIDs.remove(id)
        } else {
            selectedGuardianIDs.insert(id)
        }
    }

    private static var defaultDate: Date {
        let calendar = Calendar.current
        let candidate = calendar.nextDate(
            after: .now,
            matching: DateComponents(hour: 7, minute: 0),
            matchingPolicy: .nextTime
        ) ?? Date.now.addingTimeInterval(3600)
        return candidate.timeIntervalSinceNow < 30 ? candidate.addingTimeInterval(86_400) : candidate
    }
}
