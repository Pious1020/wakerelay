import Foundation
import XCTest
@testable import WakeRelayCore

final class CoreLogicTests: XCTestCase {
    func testPairingCodeIsStableAndReadable() {
        let first = RelayCode.pairingCode(for: "_abc123")
        let second = RelayCode.pairingCode(for: "_abc123")
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.count, 8)
        XCTAssertFalse(first.contains("0"))
        XCTAssertFalse(first.contains("O"))
    }

    func testNormalizationRemovesSeparatorsAndAmbiguousCharacters() {
        XCTAssertEqual(RelayCode.normalized("ab-cd efgh"), "ABCDEFGH")
        XCTAssertEqual(RelayCode.normalized("ab01cd"), "ABCD")
    }

    func testAlarmValidationRequiresThirtySecondsLeadTime() throws {
        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertThrowsError(try AlarmValidation.validate(scheduledAt: now.addingTimeInterval(29), now: now))
        XCTAssertNoThrow(try AlarmValidation.validate(scheduledAt: now.addingTimeInterval(30), now: now))
    }

    func testConfirmationUnlocksFifteenMinutesBeforeWakeTime() {
        let now = Date(timeIntervalSince1970: 10_000)
        XCTAssertTrue(AlarmValidation.canConfirm(makeAlarm(at: now.addingTimeInterval(14 * 60)), now: now))
        XCTAssertFalse(AlarmValidation.canConfirm(makeAlarm(at: now.addingTimeInterval(16 * 60)), now: now))
        XCTAssertFalse(AlarmValidation.canConfirm(makeAlarm(at: now.addingTimeInterval(-6 * 60)), now: now))
    }

    func testStreakStopsAtMostRecentMiss() {
        let now = Date(timeIntervalSince1970: 100_000)
        var newest = makeAlarm(at: now.addingTimeInterval(-86_400))
        newest.state = .confirmed
        var previous = makeAlarm(at: now.addingTimeInterval(-2 * 86_400))
        previous.state = .confirmed
        let miss = makeAlarm(at: now.addingTimeInterval(-3 * 86_400))

        XCTAssertEqual(AccountabilitySummary.currentStreak(in: [miss, newest, previous], now: now), 2)
    }

    func testFriendCanSeeOwnersAssignmentStreak() {
        let now = Date(timeIntervalSince1970: 100_000)
        var recent = makeAssignment(state: .confirmed, at: now.addingTimeInterval(-60))
        var older = makeAssignment(state: .confirmed, at: now.addingTimeInterval(-3_600))
        recent = GuardianAssignment(
            id: "recent", alarmID: recent.alarmID, guardianAlarmID: recent.guardianAlarmID,
            ownerID: recent.ownerID, ownerName: recent.ownerName, guardianID: recent.guardianID,
            label: recent.label, accountabilityMessage: recent.accountabilityMessage,
            wakeAt: now.addingTimeInterval(-360), escalationAt: now.addingTimeInterval(-60), state: .confirmed
        )
        older = GuardianAssignment(
            id: "older", alarmID: older.alarmID, guardianAlarmID: older.guardianAlarmID,
            ownerID: older.ownerID, ownerName: older.ownerName, guardianID: older.guardianID,
            label: older.label, accountabilityMessage: older.accountabilityMessage,
            wakeAt: now.addingTimeInterval(-3_900), escalationAt: now.addingTimeInterval(-3_600), state: .confirmed
        )

        XCTAssertEqual(AccountabilitySummary.currentStreak(in: [older, recent], now: now), 2)
    }

    func testCustomAlarmCopyIsCleanedAndBounded() {
        let message = String(repeating: "wake ", count: 40) + "\nnow"
        let cleaned = AlarmCopy.cleanedMessage(message)

        XCTAssertNotNil(cleaned)
        XCTAssertLessThanOrEqual(cleaned?.count ?? 0, 120)
        XCTAssertFalse(cleaned?.contains("\n") ?? true)
    }

    func testSystemAlarmTitleIsShortAndEndsAtAWordBoundary() {
        let title = AlarmCopy.guardianTitle(
            ownerName: "Jordan",
            message: "Call me twice — then tell the group chat."
        )

        XCTAssertEqual(title, "Jordan: Call me twice…")
        XCTAssertLessThanOrEqual(title.count, 22)
    }

    func testAssignmentReconciliationCoversScheduleCancelAndAlerting() {
        let now = Date(timeIntervalSince1970: 5_000)
        let future = makeAssignment(state: .scheduled, at: now.addingTimeInterval(60))
        let confirmed = makeAssignment(state: .confirmed, at: now.addingTimeInterval(60))
        let alerting = makeAssignment(state: .scheduled, at: now.addingTimeInterval(-1))

        XCTAssertEqual(AssignmentReconciler.action(for: future, isLocallyScheduled: false, now: now), .schedule)
        XCTAssertEqual(AssignmentReconciler.action(for: confirmed, isLocallyScheduled: true, now: now), .cancel)
        XCTAssertEqual(AssignmentReconciler.action(for: alerting, isLocallyScheduled: true, now: now), .leaveAlerting)
    }

    func testSharedRecordLocationSurvivesSnapshotRoundTrip() throws {
        let location = CloudRecordLocation(
            zoneName: "RouseData",
            ownerName: "owner-record-name",
            rootRecordName: "relationship-ABCDEFGH"
        )
        let assignment = GuardianAssignment(
            id: "assignment",
            alarmID: UUID(),
            guardianAlarmID: UUID(),
            ownerID: "owner",
            ownerName: "Owner",
            guardianID: "guardian",
            label: "Wake up",
            accountabilityMessage: "Call me",
            wakeAt: Date(timeIntervalSince1970: 1_000),
            escalationAt: Date(timeIntervalSince1970: 1_300),
            state: .scheduled,
            cloudLocation: location
        )
        let snapshot = LocalSnapshot(
            profile: nil,
            knownInviteCodes: [],
            cachedAlarms: [],
            cachedAssignments: [assignment]
        )

        let encoded = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(LocalSnapshot.self, from: encoded)

        XCTAssertEqual(decoded.cachedAssignments.first?.cloudLocation, location)
    }

    func testLegacyAssignmentWithoutCloudLocationStillDecodes() throws {
        let legacy = """
        {
          "id": "assignment",
          "alarmID": "00000000-0000-0000-0000-000000000001",
          "guardianAlarmID": "00000000-0000-0000-0000-000000000002",
          "ownerID": "owner",
          "ownerName": "Owner",
          "guardianID": "guardian",
          "label": "Wake up",
          "wakeAt": 0,
          "escalationAt": 300,
          "state": "scheduled"
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(GuardianAssignment.self, from: legacy)
        XCTAssertNil(decoded.cloudLocation)
    }

    private func makeAlarm(at date: Date) -> RelayAlarm {
        RelayAlarm(
            id: UUID(),
            ownerID: "owner",
            label: "Wake up",
            accountabilityMessage: "Call me",
            scheduledAt: date,
            graceMinutes: 5,
            guardianCount: 1,
            state: .scheduled,
            createdAt: .now,
            confirmedAt: nil
        )
    }

    private func makeAssignment(state: RelayAlarmState, at date: Date) -> GuardianAssignment {
        GuardianAssignment(
            id: "assignment",
            alarmID: UUID(),
            guardianAlarmID: UUID(),
            ownerID: "owner",
            ownerName: "Owner",
            guardianID: "guardian",
            label: "Wake up",
            accountabilityMessage: "Call me",
            wakeAt: date.addingTimeInterval(-300),
            escalationAt: date,
            state: state
        )
    }
}
