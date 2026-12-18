# Rouse (WakeRelay)

An iOS shared-alarm prototype: you set a wake-up alarm, and friends you have paired with ("guardians") get a backup alarm that fires on their phones if you have not checked in as awake by a deadline.

Status: prototype. The project directory and Xcode targets are named WakeRelay; the user-facing app name is Rouse. Alarm delivery, Silent mode override, and CloudKit push delivery need physical-device testing and are not verifiable on Simulator (see `Docs/CLOUDKIT_SETUP.md`).

## Stack

- SwiftUI, iOS 26 deployment target
- AlarmKit for system alarms (no local notifications)
- App Intents: a `LiveActivityIntent` adds an **Open Rouse** secondary button to the system alarm alert
- CloudKit: public database for profiles and invitations, a private custom zone plus per-relationship `CKShare` hierarchies for alarms, assignments, and receipts
- XcodeGen (`project.yml`) generates `WakeRelay.xcodeproj`
- Swift Package `WakeRelayCore` (`Package.swift`) builds the platform-independent logic in `WakeRelay/Core` for macOS so it can be tested with `swift test`

## How it works

1. Each user creates a profile. A stable eight-character pairing code resolves to a display name and an opaque CloudKit user ID.
2. The owner invites a friend by pairing code. The invite is a public record addressed to one guardian ID and points to a private share that only that guardian can accept.
3. The owner creates an alarm with an optional accountability message and a backup delay. The alarm stays in the owner's private zone; one assignment is written under each selected relationship.
4. Each guardian's device receives a CloudKit push, schedules a backup AlarmKit alarm at the escalation time, and writes an arming receipt. The owner sees how many guardians are armed.
5. When the owner's alarm fires, stopping it does not count as waking up. The owner taps **I'm Awake** in Rouse, which updates the assignments; guardians receive a push and cancel their backup alarms. If the owner does not check in, the guardian's alarm fires with the owner's name and message as its title.

Code layout:

- `WakeRelay/App`: app entry, `AppModel` (app state and orchestration), root view, onboarding, app delegate (remote notifications), alarm intent
- `WakeRelay/Core`: models and pure logic (pairing codes, alarm validation, accountability summaries, assignment reconciliation)
- `WakeRelay/Services`: `AlarmScheduler` (AlarmKit), `CloudKitService`, `LocalSnapshotStore`
- `WakeRelay/Features`: Alarms, Circle (guardians and invites), Profile screens
- `Docs/`: AlarmKit behavior and limits, CloudKit setup and privacy model, an HIG review

## Build and run

Requirements: Xcode 26, an Apple Developer team, and two iOS 26 devices signed in to different iCloud accounts for end-to-end testing.

1. Install XcodeGen and run `xcodegen generate` if you change `project.yml` (the generated `WakeRelay.xcodeproj` is checked in).
2. Open `WakeRelay.xcodeproj`, select your development team for the `WakeRelay` target, and register the bundle ID and CloudKit container, or change both identifiers in `project.yml`.
3. Follow `Docs/CLOUDKIT_SETUP.md` for query indexes and the two-device acceptance test.

## Tests

- `swift test` runs `WakeRelayCoreTests` against the `WakeRelayCore` package on macOS.
- `WakeRelayTests` is the iOS unit-test target; run it from the `WakeRelay` scheme in Xcode.

## Limitations

- No custom countdown or snooze UI: that would need an AlarmKit Live Activity and widget extension, which are not included.
- Third-party alarms cannot appear in or be managed by Apple's Clock app.
- CloudKit schema is Development-only; it has not been promoted to Production.
