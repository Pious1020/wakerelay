import AlarmKit
import Foundation
import SwiftUI

struct RelayAlarmMetadata: AlarmMetadata {
    let relayAlarmID: UUID
    let assignmentID: String?
    let ownerName: String?
}

@MainActor
final class AlarmScheduler {
    private let manager = AlarmManager.shared

    var authorizationState: AlarmManager.AuthorizationState {
        manager.authorizationState
    }

    func requestAuthorization() async throws -> AlarmManager.AuthorizationState {
        try await manager.requestAuthorization()
    }

    func scheduledIDs() -> Set<UUID> {
        guard let alarms = try? manager.alarms else { return [] }
        return Set(alarms.map(\.id))
    }

    func scheduleOwnerAlarm(_ alarm: RelayAlarm) async throws {
        try await ensureAuthorized()
        let metadata = RelayAlarmMetadata(
            relayAlarmID: alarm.id,
            assignmentID: nil,
            ownerName: nil
        )
        let attributes = attributes(
            title: AlarmCopy.ownerTitle(for: alarm),
            metadata: metadata,
            tint: Color(red: 0.965, green: 0.22, blue: 0.11)
        )
        let configuration = AlarmManager.AlarmConfiguration.alarm(
            schedule: .fixed(alarm.scheduledAt),
            attributes: attributes,
            secondaryIntent: OpenRouseAlarmIntent(alarmID: alarm.id.uuidString)
        )
        _ = try await manager.schedule(id: alarm.id, configuration: configuration)
    }

    func scheduleGuardianAlarm(_ assignment: GuardianAssignment) async throws {
        try await ensureAuthorized()
        let title = AlarmCopy.guardianTitle(for: assignment)
        let metadata = RelayAlarmMetadata(
            relayAlarmID: assignment.alarmID,
            assignmentID: assignment.id,
            ownerName: assignment.ownerName
        )
        let attributes = attributes(
            title: title,
            metadata: metadata,
            tint: Color(red: 0.965, green: 0.22, blue: 0.11)
        )
        let configuration = AlarmManager.AlarmConfiguration.alarm(
            schedule: .fixed(assignment.escalationAt),
            attributes: attributes,
            secondaryIntent: OpenRouseAlarmIntent(alarmID: assignment.alarmID.uuidString)
        )
        _ = try await manager.schedule(id: assignment.guardianAlarmID, configuration: configuration)
    }

    func cancel(id: UUID) {
        try? manager.cancel(id: id)
    }

    func cancelAll() {
        scheduledIDs().forEach(cancel(id:))
    }

    private func ensureAuthorized() async throws {
        let state: AlarmManager.AuthorizationState
        switch manager.authorizationState {
        case .notDetermined:
            state = try await manager.requestAuthorization()
        case .authorized:
            state = .authorized
        case .denied:
            state = .denied
        @unknown default:
            state = .denied
        }

        guard state == .authorized else {
            throw RelayError.alarmAuthorizationDenied
        }
    }

    private func attributes(
        title: String,
        metadata: RelayAlarmMetadata,
        tint: Color
    ) -> AlarmAttributes<RelayAlarmMetadata> {
        let titleResource = LocalizedStringResource(stringLiteral: title)
        let openButton = AlarmButton(
            text: "Open Rouse",
            textColor: .white,
            systemImageName: "arrow.up.forward.app.fill"
        )
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(
                title: titleResource,
                secondaryButton: openButton,
                secondaryButtonBehavior: .custom
            )
        } else {
            let stopButton = AlarmButton(
                text: "Stop",
                textColor: .white,
                systemImageName: "stop.fill"
            )
            alert = AlarmPresentation.Alert(
                title: titleResource,
                stopButton: stopButton,
                secondaryButton: openButton,
                secondaryButtonBehavior: .custom
            )
        }
        let presentation = AlarmPresentation(alert: alert)
        return AlarmAttributes(
            presentation: presentation,
            metadata: metadata,
            tintColor: tint
        )
    }
}
