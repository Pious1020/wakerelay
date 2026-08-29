import SwiftUI

struct CircleView: View {
    @Bindable var model: AppModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showingInviteGuardian = false
    @State private var manualInviteCode = ""

    var body: some View {
        List {
            Section {
                metrics
            }

            if !model.activityFeed.isEmpty {
                Section("Activity") {
                    ForEach(model.activityFeed.prefix(12)) { item in
                        ActivityRow(item: item)
                    }
                }
            }

            if !unacceptedIncoming.isEmpty {
                Section("Needs your answer") {
                    ForEach(unacceptedIncoming) { invite in
                        VStack(alignment: .leading, spacing: 10) {
                            Label("\(invite.ownerName) wants you on backup", systemImage: "person.crop.circle.badge.questionmark.fill")
                                .font(.headline)
                            Text("Their backup alarms will ring on this phone if they miss a check-in.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button("Accept") {
                                Task { await model.acceptInvite(invite) }
                            }
                            .buttonStyle(.glassProminent)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section("Your accountability friends") {
                if model.acceptedGuardians.isEmpty {
                    ContentUnavailableView(
                        "No friends yet",
                        systemImage: "person.2",
                        description: Text("Invite someone you trust. They must accept before their phone can arm a backup alarm.")
                    )
                } else {
                    ForEach(model.acceptedGuardians) { link in
                        PersonRow(
                            name: link.guardianName,
                            detail: "Gets woken when you miss",
                            symbol: "person.crop.circle.fill",
                            color: RelayTheme.accent
                        )
                    }
                }
            }

            let pending = pendingOutgoing
            if !pending.isEmpty {
                Section("Waiting for acceptance") {
                    ForEach(pending) { invite in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(invite.guardianName).font(.body.weight(.medium))
                                Text("Invite \(invite.code)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            ShareLink(item: "Open Rouse and accept invitation code \(invite.code) from \(invite.ownerName).") {
                                Image(systemName: "square.and.arrow.up")
                            }
                            Text("Pending")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }

            if !model.peopleIBackUp.isEmpty {
                Section("People you back up") {
                    ForEach(model.peopleIBackUp) { link in
                        PersonRow(
                            name: link.ownerName,
                            detail: "\(model.streak(for: link.ownerID))-wake streak · misses ring here",
                            symbol: "alarm.waves.left.and.right.fill",
                            color: .orange
                        )
                    }
                }
            }

            Section {
                if let code = model.profile?.pairingCode {
                    LabeledContent("Your code") {
                        Text(code)
                            .font(.body.monospaced().weight(.semibold))
                            .textSelection(.enabled)
                    }
                    ShareLink(item: "Add me on Rouse with pairing code \(code)") {
                        Label("Share Your Pairing Code", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text("Connect")
            } footer: {
                Text("Only people you approve can participate in your accountability circle.")
            }

            Section("Accept an invitation") {
                TextField("8-character code", text: $manualInviteCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                Button("Accept Invitation") {
                    let code = manualInviteCode
                    Task {
                        await model.acceptInvite(code: code)
                        manualInviteCode = ""
                    }
                }
                .disabled(RelayCode.normalized(manualInviteCode).count != 8)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Friends")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingInviteGuardian = true } label: {
                    Image(systemName: "person.badge.plus")
                }
                .accessibilityLabel("Invite a friend")
            }
        }
        .refreshable { await model.refresh() }
        .sheet(isPresented: $showingInviteGuardian) {
            InviteGuardianView(model: model)
        }
    }

    private var unacceptedIncoming: [RelayInvite] {
        model.incomingInvites.filter { invite in
            !model.peopleIBackUp.contains(where: { $0.inviteCode == invite.code })
        }
    }

    private var pendingOutgoing: [RelayInvite] {
        model.outgoingInvites.filter { invite in
            !model.acceptedGuardians.contains(where: { $0.inviteCode == invite.code })
        }
    }

    private func metric(value: String, label: String, symbol: String) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                HStack(spacing: 12) {
                    Image(systemName: symbol)
                        .font(.system(size: 21, weight: .semibold))
                        .frame(width: 28)
                        .foregroundStyle(RelayTheme.accent)
                    Text(value).font(.headline.bold())
                    Text(label).foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                VStack(spacing: 5) {
                    Image(systemName: symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(RelayTheme.accent)
                        .frame(height: 24)
                    Text(value)
                        .font(.headline.bold())
                        .foregroundStyle(RelayTheme.accent)
                    Text(label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var metrics: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: 12) {
                metric(value: "\(model.currentStreak)", label: "Wake streak", symbol: "flame.fill")
                Divider()
                metric(value: "\(model.acceptedGuardians.count)", label: "Your backups", symbol: "person.2.fill")
                Divider()
                metric(value: "\(model.peopleIBackUp.count)", label: "You back up", symbol: "shield.fill")
            }
            .padding(.vertical, 6)
        } else {
            HStack(spacing: 0) {
                metric(value: "\(model.currentStreak)", label: "Wake streak", symbol: "flame.fill")
                Divider().frame(height: 48)
                metric(value: "\(model.acceptedGuardians.count)", label: "Your backups", symbol: "person.2.fill")
                Divider().frame(height: 48)
                metric(value: "\(model.peopleIBackUp.count)", label: "You back up", symbol: "shield.fill")
            }
            .padding(.vertical, 8)
        }
    }
}

private struct ActivityRow: View {
    let item: AccountabilityActivity

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: item.symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.body.weight(.medium))
                Text(item.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(item.timestamp, style: .relative)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch item.tone {
        case .positive: .green
        case .warning: .orange
        case .neutral: RelayTheme.accent
        }
    }
}

private struct PersonRow: View {
    let name: String
    let detail: String
    let symbol: String
    let color: Color
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
