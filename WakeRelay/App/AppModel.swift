import AlarmKit
import Foundation
import Observation
import UIKit
import UserNotifications

@MainActor
@Observable
final class AppModel {
    private let cloud: CloudKitService
    private let alarms: AlarmScheduler
    private let localStore: LocalSnapshotStore
    private var didStart = false

    private var isDemoMode: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("-WakeRelayDemo")
#else
        false
#endif
    }

    var profile: RelayProfile?
    var cloudAvailability: CloudAvailability = .checking
    var alarmAuthorization: AlarmManager.AuthorizationState = .notDetermined
    var ownedAlarms: [RelayAlarm] = []
    var guardianAssignments: [GuardianAssignment] = []
    var incomingInvites: [RelayInvite] = []
    var outgoingInvites: [RelayInvite] = []
    var links: [GuardianLink] = []
    var receipts: [ArmingReceipt] = []
    var isBusy = false
    var errorMessage: String?
    var statusMessage: String?

    init(
        cloud: CloudKitService = CloudKitService(),
        alarms: AlarmScheduler? = nil,
        localStore: LocalSnapshotStore = LocalSnapshotStore()
    ) {
        self.cloud = cloud
        self.alarms = alarms ?? AlarmScheduler()
        self.localStore = localStore
    }

    func retryConnection() async {
        if isDemoMode {
            statusMessage = "Demo data is already up to date."
            return
        }
        cloudAvailability = .checking
        cloudAvailability = await cloud.availability()
        guard cloudAvailability == .available else { return }
        do {
            if profile == nil {
                profile = try await cloud.loadCurrentProfile()
            }
            if let profile {
                try await prepareRemoteSync(for: profile)
                await refresh()
            }
        } catch {
            show(error)
        }
    }

    var acceptedGuardians: [GuardianLink] {
        guard let profile else { return [] }
        return links.filter { $0.ownerID == profile.userID }
    }

    var peopleIBackUp: [GuardianLink] {
        guard let profile else { return [] }
        return links.filter { $0.guardianID == profile.userID }
    }

    var nextOwnedAlarm: RelayAlarm? {
        ownedAlarms
            .filter { $0.state == .scheduled && $0.escalationAt > .now }
            .sorted { $0.scheduledAt < $1.scheduledAt }
            .first
    }

    var activeAssignments: [GuardianAssignment] {
        guardianAssignments.filter { $0.state == .scheduled && $0.escalationAt > .now }
    }

    var currentStreak: Int {
        AccountabilitySummary.currentStreak(in: ownedAlarms)
    }

    var activityFeed: [AccountabilityActivity] {
        var activity: [AccountabilityActivity] = []

        for alarm in ownedAlarms {
            switch AccountabilitySummary.outcome(for: alarm) {
            case .checkedIn:
                activity.append(AccountabilityActivity(
                    id: "owner-confirmed-\(alarm.id)",
                    title: "You checked in",
                    detail: "\(alarm.label) · \(alarm.guardianCount) \(alarm.guardianCount == 1 ? "friend" : "friends") stayed asleep",
                    timestamp: alarm.confirmedAt ?? alarm.scheduledAt,
                    symbol: "checkmark.circle.fill",
                    tone: .positive
                ))
            case .missed:
                activity.append(AccountabilityActivity(
                    id: "owner-missed-\(alarm.id)",
                    title: "You missed your check-in",
                    detail: "\(alarm.label) · \(alarm.guardianCount) \(alarm.guardianCount == 1 ? "friend was" : "friends were") woken",
                    timestamp: alarm.escalationAt,
                    symbol: "alarm.waves.left.and.right.fill",
                    tone: .warning
                ))
            case .upcoming, .cancelled:
                break
            }
        }

        for assignment in guardianAssignments {
            switch AccountabilitySummary.outcome(for: assignment) {
            case .checkedIn:
                activity.append(AccountabilityActivity(
                    id: "guardian-confirmed-\(assignment.id)",
                    title: "\(assignment.ownerName) checked in",
                    detail: "Your backup alarm was cancelled",
                    timestamp: assignment.wakeAt,
                    symbol: "moon.zzz.fill",
                    tone: .positive
                ))
            case .missed:
                activity.append(AccountabilityActivity(
                    id: "guardian-missed-\(assignment.id)",
                    title: "\(assignment.ownerName) missed it",
                    detail: assignment.accountabilityMessage ?? "Your backup alarm rang — time to check on them",
                    timestamp: assignment.escalationAt,
                    symbol: "bell.and.waves.left.and.right.fill",
                    tone: .warning
                ))
            case .upcoming, .cancelled:
                break
            }
        }

        for receipt in receipts where receipt.state == .armed {
            let name = acceptedGuardians.first(where: { $0.guardianID == receipt.guardianID })?.guardianName ?? "A friend"
            activity.append(AccountabilityActivity(
                id: "receipt-\(receipt.id)-\(receipt.updatedAt.timeIntervalSince1970)",
                title: "\(name) armed your backup",
                detail: "Their phone is ready to ring if you miss your check-in",
                timestamp: receipt.updatedAt,
                symbol: "checkmark.shield.fill",
                tone: .neutral
            ))
        }

        return activity.sorted { $0.timestamp > $1.timestamp }
    }

    func start() async {
        guard !didStart else { return }
        didStart = true
#if DEBUG
        if isDemoMode {
            loadDemoData()
            if ProcessInfo.processInfo.arguments.contains("-WakeRelayDemoRing") {
                await scheduleDemoAlarmPreview()
            }
            return
        }
#endif
        let snapshot = await localStore.load()
        profile = snapshot.profile
        ownedAlarms = snapshot.cachedAlarms
        guardianAssignments = snapshot.cachedAssignments
        alarmAuthorization = alarms.authorizationState
        cloudAvailability = await cloud.availability()

        guard cloudAvailability == .available else { return }
        do {
            if profile == nil {
                profile = try await cloud.loadCurrentProfile()
            }
            if let profile {
                try await prepareRemoteSync(for: profile)
                await refresh()
            }
        } catch {
            show(error)
        }
    }

    func createProfile(displayName: String) async {
        guard !displayName.trimmed.isEmpty else {
            errorMessage = "Enter the name your friends will recognize."
            return
        }
        await performBusy {
            let newProfile = try await cloud.createOrUpdateProfile(displayName: displayName)
            profile = newProfile
            try await prepareRemoteSync(for: newProfile)
            _ = try await requestAlarmAccess()
            await refresh()
            statusMessage = "Rouse is ready. Add a friend you trust next."
        }
    }

    @discardableResult
    func requestAlarmAccess() async throws -> AlarmManager.AuthorizationState {
        let state = try await alarms.requestAuthorization()
        alarmAuthorization = state
        return state
    }

    func requestAlarmAccessFromUI() async {
        await performBusy {
            let state = try await requestAlarmAccess()
            if state == .authorized {
                statusMessage = "Alarm access is on."
                await reconcileGuardianAssignments()
            }
        }
    }

    func refresh() async {
        if isDemoMode {
            statusMessage = "Demo data is already up to date."
            return
        }
        guard let profile, cloudAvailability == .available else { return }
        isBusy = true
        defer { isBusy = false }

        do {
            async let fetchedAlarms = cloud.fetchOwnedAlarms(ownerID: profile.userID)
            async let fetchedAssignments = cloud.fetchAssignments(guardianID: profile.userID)
            async let fetchedIncoming = cloud.fetchIncomingInvites(guardianID: profile.userID)
            async let fetchedOutgoing = cloud.fetchOutgoingInvites(ownerID: profile.userID)
            async let fetchedLinks = cloud.fetchLinks(userID: profile.userID)
            async let fetchedReceipts = cloud.fetchReceipts(ownerID: profile.userID)

            let values = try await (
                fetchedAlarms,
                fetchedAssignments,
                fetchedIncoming,
                fetchedOutgoing,
                fetchedLinks,
                fetchedReceipts
            )
            ownedAlarms = values.0
            guardianAssignments = values.1
            incomingInvites = values.2
            outgoingInvites = values.3
            links = values.4
            receipts = values.5
            await reconcileGuardianAssignments()
            await persistSnapshot()
        } catch {
            show(error)
        }
    }

    func inviteGuardian(pairingCode: String) async {
        guard let profile else { return }
        if isDemoMode {
            statusMessage = "Demo invitation sent. No iCloud account was contacted."
            return
        }
        await performBusy {
            let invite = try await cloud.createInvite(owner: profile, guardianPairingCode: pairingCode)
            outgoingInvites.insert(invite, at: 0)
            statusMessage = "Invitation sent to \(invite.guardianName)."
            await refresh()
        }
    }

    func acceptInvite(_ invite: RelayInvite) async {
        await acceptInvite(code: invite.code)
    }

    func acceptInvite(code: String) async {
        guard let profile else { return }
        if isDemoMode {
            statusMessage = "Demo invitation accepted locally."
            return
        }
        await performBusy {
            _ = try await cloud.acceptInvite(code: code, guardian: profile)
            statusMessage = "You are now backing up this person’s alarms."
            await refresh()
        }
    }

    func createAlarm(
        label: String,
        accountabilityMessage: String,
        scheduledAt: Date,
        graceMinutes: Int,
        guardianIDs: Set<String>
    ) async -> Bool {
        guard let profile else {
            show(RelayError.profileNotFound)
            return false
        }

        do {
            try AlarmValidation.validate(scheduledAt: scheduledAt)
            let selected = acceptedGuardians.filter { guardianIDs.contains($0.id) }
            guard !selected.isEmpty else { throw RelayError.noGuardiansSelected }
            let alarm = RelayAlarm(
                id: UUID(),
                ownerID: profile.userID,
                label: label.trimmed.isEmpty ? "Wake up" : label.trimmed,
                accountabilityMessage: AlarmCopy.cleanedMessage(accountabilityMessage),
                scheduledAt: scheduledAt,
                graceMinutes: graceMinutes,
                guardianCount: selected.count,
                state: .scheduled,
                createdAt: .now,
                confirmedAt: nil
            )

            isBusy = true
            try await alarms.scheduleOwnerAlarm(alarm)
            alarmAuthorization = alarms.authorizationState
            if !isDemoMode {
                do {
                    _ = try await cloud.createAlarm(alarm, owner: profile, guardians: selected)
                } catch {
                    alarms.cancel(id: alarm.id)
                    throw error
                }
            }
            ownedAlarms.append(alarm)
            if isDemoMode {
                receipts.append(contentsOf: selected.map { guardian in
                    ArmingReceipt(
                        assignmentID: "demo-\(alarm.id.uuidString)-\(guardian.id)",
                        alarmID: alarm.id,
                        ownerID: profile.userID,
                        guardianID: guardian.guardianID,
                        state: .armed,
                        updatedAt: .now,
                        message: nil
                    )
                })
                statusMessage = "Demo alarm set locally. Your friends are shown as armed."
            } else {
                await persistSnapshot()
                statusMessage = "Alarm set. Your friends will now arm their backup alarms."
            }
            isBusy = false
            if !isDemoMode {
                await refresh()
            }
            return true
        } catch {
            isBusy = false
            show(error)
            return false
        }
    }

    func confirmAwake(_ alarm: RelayAlarm) async {
        if isDemoMode {
            alarms.cancel(id: alarm.id)
            if let index = ownedAlarms.firstIndex(where: { $0.id == alarm.id }) {
                ownedAlarms[index].state = .confirmed
                ownedAlarms[index].confirmedAt = .now
            }
            statusMessage = "Checked in. Your friends’ demo alarms were cancelled."
            return
        }
        await performBusy {
            try await cloud.setAlarmState(alarmID: alarm.id, state: .confirmed)
            alarms.cancel(id: alarm.id)
            if let index = ownedAlarms.firstIndex(where: { $0.id == alarm.id }) {
                ownedAlarms[index].state = .confirmed
                ownedAlarms[index].confirmedAt = .now
            }
            await persistSnapshot()
            statusMessage = "Confirmed. Your friends’ alarms are being cancelled."
            await refresh()
        }
    }

    func cancelAlarm(_ alarm: RelayAlarm) async {
        if isDemoMode {
            alarms.cancel(id: alarm.id)
            if let index = ownedAlarms.firstIndex(where: { $0.id == alarm.id }) {
                ownedAlarms[index].state = .cancelled
            }
            statusMessage = "Demo alarm cancelled for everyone."
            return
        }
        await performBusy {
            try await cloud.setAlarmState(alarmID: alarm.id, state: .cancelled)
            alarms.cancel(id: alarm.id)
            if let index = ownedAlarms.firstIndex(where: { $0.id == alarm.id }) {
                ownedAlarms[index].state = .cancelled
            }
            await persistSnapshot()
            statusMessage = "Alarm cancelled for everyone."
            await refresh()
        }
    }

    func armedCount(for alarm: RelayAlarm) -> Int {
        receipts.filter { $0.alarmID == alarm.id && $0.state == .armed }.count
    }

    func streak(for ownerID: String) -> Int {
        AccountabilitySummary.currentStreak(
            in: guardianAssignments.filter { $0.ownerID == ownerID }
        )
    }

    func assignmentCount(for alarm: RelayAlarm) -> Int {
        let code = alarm.id.uuidString
        return receipts.filter { $0.alarmID.uuidString == code }.count
    }

    func clearMessages() {
        errorMessage = nil
        statusMessage = nil
    }

    private func prepareRemoteSync(for profile: RelayProfile) async throws {
        UIApplication.shared.registerForRemoteNotifications()
        try await cloud.ensureSubscriptions(userID: profile.userID)
    }

    private func reconcileGuardianAssignments() async {
        guard profile != nil else { return }
        let scheduledIDs = alarms.scheduledIDs()

        for assignment in guardianAssignments {
            let action = AssignmentReconciler.action(
                for: assignment,
                isLocallyScheduled: scheduledIDs.contains(assignment.guardianAlarmID)
            )
            switch action {
            case .schedule:
                do {
                    try await alarms.scheduleGuardianAlarm(assignment)
                    try await cloud.saveReceipt(receipt(for: assignment, state: .armed))
                } catch {
                    try? await cloud.saveReceipt(
                        receipt(for: assignment, state: .failed, message: error.localizedDescription)
                    )
                }
            case .cancel:
                alarms.cancel(id: assignment.guardianAlarmID)
                try? await cloud.saveReceipt(receipt(for: assignment, state: .cancelled))
            case .leaveAlerting, .none:
                break
            }
        }
        alarmAuthorization = alarms.authorizationState
    }

    private func receipt(
        for assignment: GuardianAssignment,
        state: ArmingState,
        message: String? = nil
    ) -> ArmingReceipt {
        ArmingReceipt(
            assignmentID: assignment.id,
            alarmID: assignment.alarmID,
            ownerID: assignment.ownerID,
            guardianID: assignment.guardianID,
            state: state,
            updatedAt: .now,
            message: message,
            cloudLocation: assignment.cloudLocation
        )
    }

    private func persistSnapshot() async {
        await localStore.save(
            LocalSnapshot(
                profile: profile,
                knownInviteCodes: Set(outgoingInvites.map(\.code)),
                cachedAlarms: ownedAlarms,
                cachedAssignments: guardianAssignments
            )
        )
    }

    private func performBusy(_ operation: () async throws -> Void) async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await operation()
        } catch {
            show(error)
        }
    }

    private func show(_ error: Error) {
        errorMessage = error.localizedDescription
    }

#if DEBUG
    private func scheduleDemoAlarmPreview() async {
        do {
            alarms.cancelAll()
            let state = try await alarms.requestAuthorization()
            alarmAuthorization = state
            guard state == .authorized else {
                throw RelayError.alarmAuthorizationDenied
            }

            let preview = GuardianAssignment(
                id: "preview-\(UUID().uuidString)",
                alarmID: UUID(),
                guardianAlarmID: UUID(),
                ownerID: "demo-jordan",
                ownerName: "Jordan",
                guardianID: profile?.userID ?? "demo-me",
                label: "Jordan missed their check-in",
                accountabilityMessage: "Call me twice — then tell the group chat.",
                wakeAt: .now,
                escalationAt: .now.addingTimeInterval(12),
                state: .scheduled
            )
            try await alarms.scheduleGuardianAlarm(preview)
            guardianAssignments.insert(preview, at: 0)
            statusMessage = "AlarmKit preview armed. Jordan’s alarm rings in 12 seconds."
        } catch {
            show(error)
        }
    }

    private func loadDemoData() {
        let me = RelayProfile(userID: "demo-me", displayName: "Alex Morgan", pairingCode: "WAKEM8UP")
        let guardian = GuardianLink(
            inviteCode: "DEMO1234",
            ownerID: me.userID,
            ownerName: me.displayName,
            guardianID: "demo-sam",
            guardianName: "Sam",
            acceptedAt: .now
        )
        let jordanLink = GuardianLink(
            inviteCode: "JORDAN42",
            ownerID: "demo-jordan",
            ownerName: "Jordan",
            guardianID: me.userID,
            guardianName: me.displayName,
            acceptedAt: Date.now.addingTimeInterval(-8 * 86_400)
        )
        let wakeAt = Date.now.addingTimeInterval(8 * 60)
        let alarm = RelayAlarm(
            id: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!,
            ownerID: me.userID,
            label: "Morning run",
            accountabilityMessage: "If this rings, call me. I owe you coffee.",
            scheduledAt: wakeAt,
            graceMinutes: 5,
            guardianCount: 1,
            state: .scheduled,
            createdAt: .now,
            confirmedAt: nil
        )
        let checkedInAlarm = RelayAlarm(
            id: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            ownerID: me.userID,
            label: "Morning run",
            accountabilityMessage: "If this rings, call me. I owe you coffee.",
            scheduledAt: Date.now.addingTimeInterval(-86_400),
            graceMinutes: 5,
            guardianCount: 1,
            state: .confirmed,
            createdAt: Date.now.addingTimeInterval(-2 * 86_400),
            confirmedAt: Date.now.addingTimeInterval(-86_400 + 60)
        )
        let missedAlarm = RelayAlarm(
            id: UUID(uuidString: "99999999-8888-7777-6666-555555555555")!,
            ownerID: me.userID,
            label: "Gym class",
            accountabilityMessage: "Wake me or roast me in the group chat.",
            scheduledAt: Date.now.addingTimeInterval(-2 * 86_400),
            graceMinutes: 5,
            guardianCount: 1,
            state: .scheduled,
            createdAt: Date.now.addingTimeInterval(-3 * 86_400),
            confirmedAt: nil
        )
        let assignment = GuardianAssignment(
            id: "assignment-demo",
            alarmID: UUID(),
            guardianAlarmID: UUID(),
            ownerID: "demo-jordan",
            ownerName: "Jordan",
            guardianID: me.userID,
            label: "Early flight",
            accountabilityMessage: "Call twice, then start the group chat.",
            wakeAt: Date.now.addingTimeInterval(50 * 60),
            escalationAt: Date.now.addingTimeInterval(55 * 60),
            state: .scheduled
        )
        let missedAssignment = GuardianAssignment(
            id: "assignment-missed-demo",
            alarmID: UUID(),
            guardianAlarmID: UUID(),
            ownerID: "demo-jordan",
            ownerName: "Jordan",
            guardianID: me.userID,
            label: "Study session",
            accountabilityMessage: "Call me twice, then start the group chat.",
            wakeAt: Date.now.addingTimeInterval(-3_900),
            escalationAt: Date.now.addingTimeInterval(-3_600),
            state: .scheduled
        )
        profile = me
        cloudAvailability = .available
        alarmAuthorization = alarms.authorizationState
        links = [guardian, jordanLink]
        ownedAlarms = [alarm, checkedInAlarm, missedAlarm]
        guardianAssignments = [assignment, missedAssignment]
        receipts = [
            ArmingReceipt(
                assignmentID: "assignment-owner-demo",
                alarmID: alarm.id,
                ownerID: me.userID,
                guardianID: guardian.guardianID,
                state: .armed,
                updatedAt: .now,
                message: nil
            )
        ]
        incomingInvites = [
            RelayInvite(
                code: "INVITE42",
                ownerID: "demo-taylor",
                ownerName: "Taylor",
                guardianID: me.userID,
                guardianName: me.displayName,
                createdAt: .now
            )
        ]
    }
#endif
}
