import XCTest
@testable import WakeRelay

final class RelayCoreTests: XCTestCase {
    func testPairingCodeIsStableAndEightCharacters() {
        let first = RelayCode.pairingCode(for: "_abc123")
        let second = RelayCode.pairingCode(for: "_abc123")

        XCTAssertEqual(first, second)
        XCTAssertEqual(first.count, 8)
        XCTAssertFalse(first.contains("0"))
        XCTAssertFalse(first.contains("O"))
    }

    func testCodeNormalizationRemovesSeparatorsAndAmbiguousCharacters() {
        XCTAssertEqual(RelayCode.normalized("ab-cd efgh"), "ABCDEFGH")
        XCTAssertEqual(RelayCode.normalized("ab01cd"), "ABCD")
    }

    func testAlarmValidationRejectsPastAndNearImmediateDates() {
        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertThrowsError(try AlarmValidation.validate(scheduledAt: now.addingTimeInterval(29), now: now))
        XCTAssertNoThrow(try AlarmValidation.validate(scheduledAt: now.addingTimeInterval(30), now: now))
    }

    func testConfirmationUnlocksFifteenMinutesBeforeWakeTime() {
        let now = Date(timeIntervalSince1970: 10_000)
        let alarm = makeAlarm(scheduledAt: now.addingTimeInterval(14 * 60))
        let earlyAlarm = makeAlarm(scheduledAt: now.addingTimeInterval(16 * 60))

        XCTAssertTrue(AlarmValidation.canConfirm(alarm, now: now))
        XCTAssertFalse(AlarmValidation.canConfirm(earlyAlarm, now: now))
        XCTAssertFalse(AlarmValidation.canConfirm(makeAlarm(scheduledAt: now.addingTimeInterval(-6 * 60)), now: now))
    }

    func testStreakStopsAtMostRecentMiss() {
        let now = Date(timeIntervalSince1970: 100_000)
        var newest = makeAlarm(scheduledAt: now.addingTimeInterval(-86_400))
        newest.state = .confirmed
        var previous = makeAlarm(scheduledAt: now.addingTimeInterval(-2 * 86_400))
        previous.state = .confirmed
        let miss = makeAlarm(scheduledAt: now.addingTimeInterval(-3 * 86_400))

        XCTAssertEqual(AccountabilitySummary.currentStreak(in: [miss, newest, previous], now: now), 2)
    }

    func testCustomAlarmCopyIsCleanedAndBounded() {
        let cleaned = AlarmCopy.cleanedMessage(String(repeating: "wake ", count: 40) + "\nnow")
        XCTAssertNotNil(cleaned)
        XCTAssertLessThanOrEqual(cleaned?.count ?? 0, 120)
        XCTAssertFalse(cleaned?.contains("\n") ?? true)
    }

    func testSystemAlarmTitleFitsTheNativeAlertSurface() {
        let title = AlarmCopy.guardianTitle(
            ownerName: "Jordan",
            message: "Call me twice — then tell the group chat."
        )
        XCTAssertEqual(title, "Jordan: Call me twice…")
        XCTAssertLessThanOrEqual(title.count, 22)
    }

    func testActiveFutureAssignmentSchedulesWhenMissingLocally() {
        let now = Date(timeIntervalSince1970: 2_000)
        let assignment = makeAssignment(state: .scheduled, escalationAt: now.addingTimeInterval(60))

        XCTAssertEqual(
            AssignmentReconciler.action(for: assignment, isLocallyScheduled: false, now: now),
            .schedule
        )
    }

    func testConfirmedAssignmentCancelsExistingAlarm() {
        let assignment = makeAssignment(state: .confirmed, escalationAt: .distantFuture)

        XCTAssertEqual(
            AssignmentReconciler.action(for: assignment, isLocallyScheduled: true),
            .cancel
        )
    }

    func testPastActiveAssignmentIsNotCancelledWhileItMayBeAlerting() {
        let now = Date(timeIntervalSince1970: 5_000)
        let assignment = makeAssignment(state: .scheduled, escalationAt: now.addingTimeInterval(-1))

        XCTAssertEqual(
            AssignmentReconciler.action(for: assignment, isLocallyScheduled: true, now: now),
            .leaveAlerting
        )
    }

    func testSharedRecordLocationRoundTripsThroughCodable() throws {
        let location = CloudRecordLocation(
            zoneName: "RouseData",
            ownerName: "owner-record-name",
            rootRecordName: "relationship-ABCDEFGH"
        )
        let original = makeAssignment(state: .scheduled, escalationAt: .distantFuture)
        let located = GuardianAssignment(
            id: original.id,
            alarmID: original.alarmID,
            guardianAlarmID: original.guardianAlarmID,
            ownerID: original.ownerID,
            ownerName: original.ownerName,
            guardianID: original.guardianID,
            label: original.label,
            accountabilityMessage: original.accountabilityMessage,
            wakeAt: original.wakeAt,
            escalationAt: original.escalationAt,
            state: original.state,
            cloudLocation: location
        )

        let data = try JSONEncoder().encode(located)
        let decoded = try JSONDecoder().decode(GuardianAssignment.self, from: data)
        XCTAssertEqual(decoded.cloudLocation, location)
    }

    private func makeAlarm(scheduledAt: Date) -> RelayAlarm {
        RelayAlarm(
            id: UUID(),
            ownerID: "owner",
            label: "Wake up",
            accountabilityMessage: "Call me",
            scheduledAt: scheduledAt,
            graceMinutes: 5,
            guardianCount: 1,
            state: .scheduled,
            createdAt: .now,
            confirmedAt: nil
        )
    }

    private func makeAssignment(
        state: RelayAlarmState,
        escalationAt: Date
    ) -> GuardianAssignment {
        GuardianAssignment(
            id: "assignment",
            alarmID: UUID(),
            guardianAlarmID: UUID(),
            ownerID: "owner",
            ownerName: "Owner",
            guardianID: "guardian",
            label: "Wake up",
            accountabilityMessage: "Call me",
            wakeAt: escalationAt.addingTimeInterval(-300),
            escalationAt: escalationAt,
            state: state
        )
    }
}
