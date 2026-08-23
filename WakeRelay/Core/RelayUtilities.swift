import CryptoKit
import Foundation

enum RelayCode {
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    static func pairingCode(for userID: String) -> String {
        let digest = SHA256.hash(data: Data(userID.utf8))
        return digest.prefix(8).map { alphabet[Int($0) % alphabet.count] }.map(String.init).joined()
    }

    static func invitationCode() -> String {
        (0..<8).map { _ in String(alphabet.randomElement()!) }.joined()
    }

    static func normalized(_ input: String) -> String {
        input.uppercased().filter { alphabet.contains($0) }
    }
}

enum AlarmValidation {
    static func validate(scheduledAt: Date, now: Date = .now) throws {
        guard scheduledAt.timeIntervalSince(now) >= 30 else {
            throw RelayError.alarmInPast
        }
    }

    static func canConfirm(_ alarm: RelayAlarm, now: Date = .now) -> Bool {
        alarm.state == .scheduled
            && now >= alarm.scheduledAt.addingTimeInterval(-15 * 60)
            && now < alarm.escalationAt
    }
}

enum AccountabilitySummary {
    static func outcome(for alarm: RelayAlarm, now: Date = .now) -> AccountabilityOutcome {
        switch alarm.state {
        case .confirmed: .checkedIn
        case .cancelled: .cancelled
        case .scheduled: alarm.escalationAt <= now ? .missed : .upcoming
        }
    }

    static func outcome(for assignment: GuardianAssignment, now: Date = .now) -> AccountabilityOutcome {
        switch assignment.state {
        case .confirmed: .checkedIn
        case .cancelled: .cancelled
        case .scheduled: assignment.escalationAt <= now ? .missed : .upcoming
        }
    }

    static func currentStreak(in alarms: [RelayAlarm], now: Date = .now) -> Int {
        let completed = alarms
            .filter {
                let outcome = outcome(for: $0, now: now)
                return outcome == .checkedIn || outcome == .missed
            }
            .sorted { $0.scheduledAt > $1.scheduledAt }

        return completed.prefix { outcome(for: $0, now: now) == .checkedIn }.count
    }

    static func currentStreak(in assignments: [GuardianAssignment], now: Date = .now) -> Int {
        let completed = assignments
            .filter {
                let outcome = outcome(for: $0, now: now)
                return outcome == .checkedIn || outcome == .missed
            }
            .sorted { $0.wakeAt > $1.wakeAt }

        return completed.prefix { outcome(for: $0, now: now) == .checkedIn }.count
    }
}

enum AlarmCopy {
    static let defaultAccountabilityMessage = "If this rings, call me until I answer."
    private static let systemTitleLimit = 22

    static func cleanedMessage(_ message: String) -> String? {
        let cleaned = message.trimmed.replacingOccurrences(of: "\n", with: " ")
        guard !cleaned.isEmpty else { return nil }
        return String(cleaned.prefix(120))
    }

    static func ownerTitle(for alarm: RelayAlarm) -> String {
        compactTitle(label: alarm.label, message: alarm.accountabilityMessage)
    }

    static func guardianTitle(for assignment: GuardianAssignment) -> String {
        guardianTitle(
            ownerName: assignment.ownerName,
            message: assignment.accountabilityMessage
        )
    }

    static func guardianTitle(ownerName: String, message: String?) -> String {
        let message = cleanedMessage(message ?? "") ?? "Please check on me"
        return systemTitle("\(ownerName): \(message)")
    }

    private static func compactTitle(label: String, message: String?) -> String {
        guard let message = cleanedMessage(message ?? "") else {
            return systemTitle(label)
        }
        return systemTitle("\(label) — \(message)")
    }

    private static func systemTitle(_ title: String) -> String {
        guard title.count > systemTitleLimit else { return title }
        let endIndex = title.index(title.startIndex, offsetBy: systemTitleLimit - 1)
        let candidate = String(title[..<endIndex])
        let nextCharacter = title[endIndex]
        let shortened: String
        if nextCharacter.isWhitespace {
            shortened = candidate
        } else if let wordBoundary = candidate.lastIndex(of: " "),
                  candidate.distance(from: candidate.startIndex, to: wordBoundary) >= 10 {
            shortened = String(candidate[..<wordBoundary])
        } else {
            shortened = candidate
        }
        return shortened.trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}

enum AssignmentAction: Equatable {
    case schedule
    case cancel
    case leaveAlerting
    case none
}

enum AssignmentReconciler {
    static func action(
        for assignment: GuardianAssignment,
        isLocallyScheduled: Bool,
        now: Date = .now
    ) -> AssignmentAction {
        if assignment.state != .scheduled {
            return isLocallyScheduled ? .cancel : .none
        }

        if assignment.escalationAt <= now {
            return isLocallyScheduled ? .leaveAlerting : .none
        }

        return isLocallyScheduled ? .none : .schedule
    }
}

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
