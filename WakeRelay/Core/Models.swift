import Foundation

struct CloudRecordLocation: Codable, Hashable, Sendable {
    let zoneName: String
    let ownerName: String
    let rootRecordName: String
}

struct RelayProfile: Codable, Hashable, Identifiable, Sendable {
    var id: String { userID }
    let userID: String
    var displayName: String
    let pairingCode: String
}

struct RelayInvite: Codable, Hashable, Identifiable, Sendable {
    var id: String { code }
    let code: String
    let ownerID: String
    let ownerName: String
    let guardianID: String
    let guardianName: String
    let createdAt: Date
    var shareURL: URL? = nil
}

struct GuardianLink: Codable, Hashable, Identifiable, Sendable {
    var id: String { inviteCode }
    let inviteCode: String
    let ownerID: String
    let ownerName: String
    let guardianID: String
    let guardianName: String
    let acceptedAt: Date
    var cloudLocation: CloudRecordLocation? = nil
}

enum RelayAlarmState: String, Codable, CaseIterable, Sendable {
    case scheduled
    case confirmed
    case cancelled
}

struct RelayAlarm: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let ownerID: String
    var label: String
    var accountabilityMessage: String?
    let scheduledAt: Date
    let graceMinutes: Int
    let guardianCount: Int
    var state: RelayAlarmState
    let createdAt: Date
    var confirmedAt: Date?

    var escalationAt: Date {
        scheduledAt.addingTimeInterval(TimeInterval(graceMinutes * 60))
    }
}

struct GuardianAssignment: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let alarmID: UUID
    let guardianAlarmID: UUID
    let ownerID: String
    let ownerName: String
    let guardianID: String
    let label: String
    let accountabilityMessage: String?
    let wakeAt: Date
    let escalationAt: Date
    var state: RelayAlarmState
    var cloudLocation: CloudRecordLocation? = nil
}

enum AccountabilityOutcome: String, Codable, Sendable {
    case upcoming
    case checkedIn
    case missed
    case cancelled
}

enum ActivityTone: String, Sendable {
    case positive
    case warning
    case neutral
}

struct AccountabilityActivity: Hashable, Identifiable, Sendable {
    let id: String
    let title: String
    let detail: String
    let timestamp: Date
    let symbol: String
    let tone: ActivityTone
}

enum ArmingState: String, Codable, Sendable {
    case armed
    case cancelled
    case failed
}

struct ArmingReceipt: Codable, Hashable, Identifiable, Sendable {
    var id: String { assignmentID }
    let assignmentID: String
    let alarmID: UUID
    let ownerID: String
    let guardianID: String
    let state: ArmingState
    let updatedAt: Date
    let message: String?
    var cloudLocation: CloudRecordLocation? = nil
}

struct LocalSnapshot: Codable, Sendable {
    var profile: RelayProfile?
    var knownInviteCodes: Set<String>
    var cachedAlarms: [RelayAlarm]
    var cachedAssignments: [GuardianAssignment]

    static let empty = LocalSnapshot(
        profile: nil,
        knownInviteCodes: [],
        cachedAlarms: [],
        cachedAssignments: []
    )
}

enum CloudAvailability: Equatable, Sendable {
    case checking
    case available
    case noAccount
    case restricted
    case unavailable(String)

    var title: String {
        switch self {
        case .checking: "Checking iCloud"
        case .available: "iCloud connected"
        case .noAccount: "Sign in to iCloud"
        case .restricted: "iCloud is restricted"
        case .unavailable: "iCloud unavailable"
        }
    }
}

enum RelayError: LocalizedError {
    case iCloudAccountRequired
    case profileNotFound
    case guardianNotFound
    case cannotInviteSelf
    case inviteNotForCurrentUser
    case noGuardiansSelected
    case alarmInPast
    case alarmAuthorizationDenied
    case invalidInviteCode
    case relationshipNeedsUpgrade
    case shareParticipantUnavailable
    case partialCloudSave(String)

    var errorDescription: String? {
        switch self {
        case .iCloudAccountRequired:
            "Sign in to iCloud in Settings before using Rouse."
        case .profileNotFound:
            "Finish setting up your Rouse profile first."
        case .guardianNotFound:
            "No Rouse user has that pairing code."
        case .cannotInviteSelf:
            "Choose someone other than yourself."
        case .inviteNotForCurrentUser:
            "That invitation belongs to a different Rouse user."
        case .noGuardiansSelected:
            "Select at least one accepted friend."
        case .alarmInPast:
            "Choose a time in the future."
        case .alarmAuthorizationDenied:
            "Alarm access is off. Enable Rouse in Settings to schedule alarms."
        case .invalidInviteCode:
            "That invitation code is invalid or has expired."
        case .relationshipNeedsUpgrade:
            "Send this friend a new invitation to reconnect securely."
        case .shareParticipantUnavailable:
            "Rouse couldn’t create a private iCloud share for this friend. Ask them to confirm they’re signed into iCloud, then try again."
        case .partialCloudSave(let details):
            "Some accountability records could not be saved: \(details)"
        }
    }
}
