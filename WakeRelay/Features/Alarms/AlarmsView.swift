import SwiftUI

struct AlarmsView: View {
    @Bindable var model: AppModel
    @State private var showingNewAlarm: Bool

    init(model: AppModel) {
        self.model = model
#if DEBUG
        _showingNewAlarm = State(
            initialValue: ProcessInfo.processInfo.arguments.contains("-WakeRelayDemoCreate")
        )
#else
        _showingNewAlarm = State(initialValue: false)
#endif
    }

    var body: some View {
        List {
            Section {
                if let next = model.nextOwnedAlarm {
                    NextAlarmSummary(model: model, alarm: next)
                } else {
                    ContentUnavailableView {
                        Label("No alarm set", systemImage: "alarm")
                    } description: {
                        Text(model.acceptedGuardians.isEmpty
                             ? "Add a friend before setting your first accountability alarm."
                             : "Set a wake time and choose who gets woken if you miss it.")
                    } actions: {
                        Button("Set an Alarm") { showingNewAlarm = true }
                            .buttonStyle(.glassProminent)
                            .disabled(model.acceptedGuardians.isEmpty)
                    }
                }
            }

            if !model.activeAssignments.isEmpty {
                Section("You’re backing up") {
                    ForEach(model.activeAssignments) { assignment in
                        AssignmentRow(assignment: assignment)
                    }
                }
            }

            let earlier = model.ownedAlarms
                .filter { $0.id != model.nextOwnedAlarm?.id }
                .sorted { $0.scheduledAt > $1.scheduledAt }
            if !earlier.isEmpty {
                Section("Your alarm history") {
                    ForEach(earlier) { alarm in
                        AlarmHistoryRow(alarm: alarm)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Today")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingNewAlarm = true } label: {
                    Image(systemName: "plus")
                }
                .disabled(model.acceptedGuardians.isEmpty)
                .accessibilityLabel("New alarm")
            }
        }
        .refreshable { await model.refresh() }
        .sheet(isPresented: $showingNewAlarm) {
            CreateAlarmView(model: model)
        }
    }
}

private struct NextAlarmSummary: View {
    @Bindable var model: AppModel
    let alarm: RelayAlarm
    @State private var confirmingCancel = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Next alarm")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button("Cancel for everyone", role: .destructive) {
                        confirmingCancel = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel("Alarm options")
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(alarm.scheduledAt, format: .dateTime.hour().minute())
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.72)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(alarm.scheduledAt, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text(alarm.label)
                    .font(.title3.weight(.semibold))
                    .padding(.top, 4)
            }

            Button {
                Task { await model.confirmAwake(alarm) }
            } label: {
                Label("I’m Awake", systemImage: "sun.max.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .tint(RelayTheme.accent)
            .controlSize(.large)
            .disabled(!AlarmValidation.canConfirm(alarm))

            if let message = alarm.accountabilityMessage {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("\(model.armedCount(for: alarm)) of \(alarm.guardianCount) armed")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(model.armedCount(for: alarm) == alarm.guardianCount ? .green : .orange)
                Text("Rings friends at \(alarm.escalationAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !AlarmValidation.canConfirm(alarm) {
                Text("Check-in opens 15 minutes before the alarm.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(.vertical, 8)
        .confirmationDialog("Cancel this alarm for everyone?", isPresented: $confirmingCancel) {
            Button("Cancel Alarm", role: .destructive) {
                Task { await model.cancelAlarm(alarm) }
            }
        }
    }
}

private struct AssignmentRow: View {
    let assignment: GuardianAssignment
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "alarm.waves.left.and.right.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(assignment.ownerName)
                    .font(.headline)
                Text(assignment.accountabilityMessage ?? "Check on me if this rings")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Armed for \(assignment.escalationAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Spacer(minLength: 4)
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct AlarmHistoryRow: View {
    let alarm: RelayAlarm
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let outcome = AccountabilitySummary.outcome(for: alarm)
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol(for: outcome))
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(color(for: outcome))
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(alarm.label)
                    .font(.body.weight(.medium))
                Text(alarm.scheduledAt, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if dynamicTypeSize.isAccessibilitySize {
                    Text(label(for: outcome))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(color(for: outcome))
                }
            }
            Spacer()
            if !dynamicTypeSize.isAccessibilitySize {
                Text(label(for: outcome))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color(for: outcome))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func label(for outcome: AccountabilityOutcome) -> String {
        switch outcome {
        case .upcoming: "Scheduled"
        case .checkedIn: "Checked in"
        case .missed: "Missed"
        case .cancelled: "Cancelled"
        }
    }

    private func symbol(for outcome: AccountabilityOutcome) -> String {
        switch outcome {
        case .upcoming: "clock.fill"
        case .checkedIn: "checkmark.circle.fill"
        case .missed: "exclamationmark.circle.fill"
        case .cancelled: "xmark.circle.fill"
        }
    }

    private func color(for outcome: AccountabilityOutcome) -> Color {
        switch outcome {
        case .upcoming, .cancelled: .secondary
        case .checkedIn: .green
        case .missed: .orange
        }
    }
}
