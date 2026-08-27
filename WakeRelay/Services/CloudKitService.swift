import CloudKit
import Foundation

final class CloudKitService: @unchecked Sendable {
    private enum RecordType {
        static let profile = "WRProfile"
        static let invite = "WRInvite"
        static let relationship = "WRRelationship"
        static let alarm = "WRAlarm"
        static let assignment = "WRAssignment"
        static let receipt = "WRReceipt"
    }

    private enum Field {
        static let userID = "userID"
        static let displayName = "displayName"
        static let pairingCode = "pairingCode"
        static let code = "code"
        static let ownerID = "ownerID"
        static let ownerName = "ownerName"
        static let guardianID = "guardianID"
        static let guardianName = "guardianName"
        static let createdAt = "createdAt"
        static let acceptedAt = "acceptedAt"
        static let shareURL = "shareURL"
        static let alarmID = "alarmID"
        static let guardianAlarmID = "guardianAlarmID"
        static let assignmentID = "assignmentID"
        static let label = "label"
        static let scheduledAt = "scheduledAt"
        static let wakeAt = "wakeAt"
        static let escalationAt = "escalationAt"
        static let graceMinutes = "graceMinutes"
        static let guardianCount = "guardianCount"
        static let state = "state"
        static let confirmedAt = "confirmedAt"
        static let updatedAt = "updatedAt"
        static let message = "message"
        static let accountabilityMessage = "accountabilityMessage"
    }

    private static let privateZoneName = "RouseData"

    private let containerIdentifier: String
    private lazy var container = CKContainer(identifier: containerIdentifier)
    private lazy var publicDatabase = container.publicCloudDatabase
    private lazy var privateDatabase = container.privateCloudDatabase
    private lazy var sharedDatabase = container.sharedCloudDatabase

    private var privateZoneID: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: Self.privateZoneName, ownerName: CKCurrentUserDefaultName)
    }

    init(containerIdentifier: String = "iCloud.com.piousvir.WakeRelay") {
        self.containerIdentifier = containerIdentifier
    }

    func availability() async -> CloudAvailability {
        await withCheckedContinuation { continuation in
            container.accountStatus { status, error in
                if let error {
                    continuation.resume(returning: .unavailable(error.localizedDescription))
                    return
                }
                switch status {
                case .available: continuation.resume(returning: .available)
                case .noAccount: continuation.resume(returning: .noAccount)
                case .restricted: continuation.resume(returning: .restricted)
                case .couldNotDetermine, .temporarilyUnavailable:
                    continuation.resume(returning: .unavailable("iCloud could not be reached."))
                @unknown default:
                    continuation.resume(returning: .unavailable("Unknown iCloud account state."))
                }
            }
        }
    }

    func currentUserID() async throws -> String {
        guard await availability() == .available else {
            throw RelayError.iCloudAccountRequired
        }
        return try await withCheckedThrowingContinuation { continuation in
            container.fetchUserRecordID { recordID, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let recordID {
                    continuation.resume(returning: recordID.recordName)
                } else {
                    continuation.resume(throwing: RelayError.iCloudAccountRequired)
                }
            }
        }
    }

    // MARK: - Public discovery

    func loadCurrentProfile() async throws -> RelayProfile? {
        let userID = try await currentUserID()
        return try await fetchProfile(pairingCode: RelayCode.pairingCode(for: userID))
    }

    func createOrUpdateProfile(displayName: String) async throws -> RelayProfile {
        let userID = try await currentUserID()
        let profile = RelayProfile(
            userID: userID,
            displayName: displayName.trimmed,
            pairingCode: RelayCode.pairingCode(for: userID)
        )
        let id = CKRecord.ID(recordName: profileRecordName(code: profile.pairingCode))
        let record = (try? await fetchRecord(id: id, from: publicDatabase))
            ?? CKRecord(recordType: RecordType.profile, recordID: id)
        record[Field.userID] = profile.userID as CKRecordValue
        record[Field.displayName] = profile.displayName as CKRecordValue
        record[Field.pairingCode] = profile.pairingCode as CKRecordValue
        _ = try await saveRecords([record], to: publicDatabase)
        try await ensurePrivateZone()
        return profile
    }

    func fetchProfile(pairingCode: String) async throws -> RelayProfile? {
        let normalized = RelayCode.normalized(pairingCode)
        guard normalized.count == 8 else { return nil }
        let id = CKRecord.ID(recordName: profileRecordName(code: normalized))
        do {
            return try profile(from: await fetchRecord(id: id, from: publicDatabase))
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    func createInvite(owner: RelayProfile, guardianPairingCode: String) async throws -> RelayInvite {
        guard let guardian = try await fetchProfile(pairingCode: guardianPairingCode) else {
            throw RelayError.guardianNotFound
        }
        guard guardian.userID != owner.userID else { throw RelayError.cannotInviteSelf }

        try await ensurePrivateZone()
        let code = RelayCode.invitationCode()
        let now = Date.now
        let rootID = CKRecord.ID(recordName: relationshipRecordName(code: code), zoneID: privateZoneID)
        let root = CKRecord(recordType: RecordType.relationship, recordID: rootID)
        writeRelationship(
            code: code,
            owner: owner,
            guardian: guardian,
            createdAt: now,
            to: root
        )

        let participantRecordID = CKRecord.ID(recordName: guardian.userID)
        let participantResults = try await container.shareParticipants(
            forUserRecordIDs: [participantRecordID]
        )
        guard let participantResult = participantResults[participantRecordID] else {
            throw RelayError.shareParticipantUnavailable
        }
        let participant: CKShare.Participant
        do {
            participant = try participantResult.get()
        } catch {
            throw RelayError.shareParticipantUnavailable
        }
        participant.permission = .readWrite

        let shareID = CKRecord.ID(recordName: "share-\(code)", zoneID: privateZoneID)
        let share = CKShare(rootRecord: root, shareID: shareID)
        share.publicPermission = .none
        share[CKShare.SystemFieldKey.title] = "\(owner.displayName) on Rouse" as CKRecordValue
        share.addParticipant(participant)

        let saved = try await saveRecords(
            [root, share],
            to: privateDatabase,
            savePolicy: .ifServerRecordUnchanged,
            atomically: true
        )
        guard let savedShare = saved[shareID] as? CKShare,
              let shareURL = savedShare.url else {
            throw RelayError.partialCloudSave("CloudKit didn't return an invitation URL.")
        }

        let invite = RelayInvite(
            code: code,
            ownerID: owner.userID,
            ownerName: owner.displayName,
            guardianID: guardian.userID,
            guardianName: guardian.displayName,
            createdAt: now,
            shareURL: shareURL
        )
        let inviteRecord = CKRecord(
            recordType: RecordType.invite,
            recordID: CKRecord.ID(recordName: "invite-\(code)")
        )
        write(invite, to: inviteRecord)
        _ = try await saveRecords([inviteRecord], to: publicDatabase)
        return invite
    }

    func acceptInvite(code: String, guardian: RelayProfile) async throws -> GuardianLink {
        let normalized = RelayCode.normalized(code)
        guard normalized.count == 8 else { throw RelayError.invalidInviteCode }

        if let existing = try await fetchLinks(userID: guardian.userID)
            .first(where: { $0.inviteCode == normalized && $0.guardianID == guardian.userID }) {
            return existing
        }

        let inviteID = CKRecord.ID(recordName: "invite-\(normalized)")
        let invite: RelayInvite
        do {
            invite = try self.invite(
                from: await fetchRecord(id: inviteID, from: publicDatabase)
            )
        } catch let error as CKError where error.code == .unknownItem {
            throw RelayError.invalidInviteCode
        }
        guard invite.guardianID == guardian.userID else {
            throw RelayError.inviteNotForCurrentUser
        }
        guard let shareURL = invite.shareURL else {
            throw RelayError.relationshipNeedsUpgrade
        }

        let metadataResults = try await container.shareMetadatas(for: [shareURL])
        guard let metadataResult = metadataResults[shareURL] else {
            throw RelayError.invalidInviteCode
        }
        let metadata = try metadataResult.get()
        if metadata.participantStatus == .pending {
            let acceptanceResults = try await container.accept([metadata])
            guard let acceptanceResult = acceptanceResults[metadata] else {
                throw RelayError.partialCloudSave("CloudKit didn't return a share acceptance result.")
            }
            _ = try acceptanceResult.get()
        }

        guard let rootID = metadata.hierarchicalRootRecordID else {
            throw RelayError.partialCloudSave("The invitation doesn't contain a relationship root.")
        }
        let root = try await fetchRecord(id: rootID, from: sharedDatabase)
        root[Field.guardianName] = guardian.displayName as CKRecordValue
        root[Field.acceptedAt] = Date.now as CKRecordValue
        _ = try await saveRecords([root], to: sharedDatabase)
        guard let link = try link(from: root) else {
            throw RelayError.partialCloudSave("The accepted relationship is incomplete.")
        }
        return link
    }

    func fetchIncomingInvites(guardianID: String) async throws -> [RelayInvite] {
        try await query(
            database: publicDatabase,
            recordType: RecordType.invite,
            predicate: NSPredicate(format: "%K == %@", Field.guardianID, guardianID)
        )
        .map(invite(from:))
        .sorted { $0.createdAt > $1.createdAt }
    }

    func fetchOutgoingInvites(ownerID: String) async throws -> [RelayInvite] {
        try await query(
            database: publicDatabase,
            recordType: RecordType.invite,
            predicate: NSPredicate(format: "%K == %@", Field.ownerID, ownerID)
        )
        .map(invite(from:))
        .sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: - Private and shared relationship data

    func fetchLinks(userID: String) async throws -> [GuardianLink] {
        try await ensurePrivateZone()
        async let ownedRecords = query(
            database: privateDatabase,
            recordType: RecordType.relationship,
            predicate: NSPredicate(format: "%K == %@", Field.ownerID, userID),
            zoneID: privateZoneID
        )
        async let sharedRecords = querySharedZones(
            recordType: RecordType.relationship,
            predicate: NSPredicate(format: "%K == %@", Field.guardianID, userID)
        )
        let records = try await ownedRecords + sharedRecords
        let links = try records.compactMap { try link(from: $0) }
        return Array(Dictionary(grouping: links, by: \.inviteCode).values.compactMap(\.first))
            .sorted { $0.acceptedAt > $1.acceptedAt }
    }

    func createAlarm(
        _ alarm: RelayAlarm,
        owner: RelayProfile,
        guardians: [GuardianLink]
    ) async throws -> [GuardianAssignment] {
        guard !guardians.isEmpty else { throw RelayError.noGuardiansSelected }
        guard guardians.allSatisfy({ $0.cloudLocation != nil }) else {
            throw RelayError.relationshipNeedsUpgrade
        }
        try await ensurePrivateZone()

        let alarmID = CKRecord.ID(
            recordName: alarmRecordName(id: alarm.id),
            zoneID: privateZoneID
        )
        let alarmRecord = CKRecord(recordType: RecordType.alarm, recordID: alarmID)
        write(alarm, to: alarmRecord)

        let assignments = guardians.map { guardian in
            GuardianAssignment(
                id: "assignment-\(alarm.id.uuidString)-\(guardian.inviteCode)",
                alarmID: alarm.id,
                guardianAlarmID: UUID(),
                ownerID: owner.userID,
                ownerName: owner.displayName,
                guardianID: guardian.guardianID,
                label: alarm.label,
                accountabilityMessage: alarm.accountabilityMessage,
                wakeAt: alarm.scheduledAt,
                escalationAt: alarm.escalationAt,
                state: .scheduled,
                cloudLocation: guardian.cloudLocation
            )
        }
        let assignmentRecords = try assignments.map { assignment -> CKRecord in
            guard let location = assignment.cloudLocation else {
                throw RelayError.relationshipNeedsUpgrade
            }
            let zoneID = zoneID(for: location)
            let record = CKRecord(
                recordType: RecordType.assignment,
                recordID: CKRecord.ID(recordName: assignment.id, zoneID: zoneID)
            )
            record.parent = CKRecord.Reference(
                recordID: CKRecord.ID(recordName: location.rootRecordName, zoneID: zoneID),
                action: .none
            )
            write(assignment, to: record)
            return record
        }
        _ = try await saveRecords(
            [alarmRecord] + assignmentRecords,
            to: privateDatabase,
            savePolicy: .ifServerRecordUnchanged,
            atomically: true
        )
        return assignments
    }

    func fetchOwnedAlarms(ownerID: String) async throws -> [RelayAlarm] {
        try await ensurePrivateZone()
        return try await query(
            database: privateDatabase,
            recordType: RecordType.alarm,
            predicate: NSPredicate(format: "%K == %@", Field.ownerID, ownerID),
            zoneID: privateZoneID
        )
        .map(alarm(from:))
        .sorted { $0.scheduledAt < $1.scheduledAt }
    }

    func fetchAssignments(guardianID: String) async throws -> [GuardianAssignment] {
        try await querySharedZones(
            recordType: RecordType.assignment,
            predicate: NSPredicate(format: "%K == %@", Field.guardianID, guardianID)
        )
        .map(assignment(from:))
        .sorted { $0.escalationAt < $1.escalationAt }
    }

    func setAlarmState(alarmID: UUID, state: RelayAlarmState) async throws {
        try await ensurePrivateZone()
        let recordID = CKRecord.ID(
            recordName: alarmRecordName(id: alarmID),
            zoneID: privateZoneID
        )
        let alarmRecord = try await fetchRecord(id: recordID, from: privateDatabase)
        alarmRecord[Field.state] = state.rawValue as CKRecordValue
        if state == .confirmed {
            alarmRecord[Field.confirmedAt] = Date.now as CKRecordValue
        }
        let assignmentRecords = try await query(
            database: privateDatabase,
            recordType: RecordType.assignment,
            predicate: NSPredicate(format: "%K == %@", Field.alarmID, alarmID.uuidString),
            zoneID: privateZoneID
        )
        assignmentRecords.forEach { $0[Field.state] = state.rawValue as CKRecordValue }
        _ = try await saveRecords(
            [alarmRecord] + assignmentRecords,
            to: privateDatabase,
            atomically: true
        )
    }

    func saveReceipt(_ receipt: ArmingReceipt) async throws {
        guard let location = receipt.cloudLocation else {
            throw RelayError.relationshipNeedsUpgrade
        }
        let zoneID = zoneID(for: location)
        let id = CKRecord.ID(recordName: "receipt-\(receipt.assignmentID)", zoneID: zoneID)
        let record = (try? await fetchRecord(id: id, from: sharedDatabase))
            ?? CKRecord(recordType: RecordType.receipt, recordID: id)
        record.parent = CKRecord.Reference(
            recordID: CKRecord.ID(recordName: location.rootRecordName, zoneID: zoneID),
            action: .none
        )
        write(receipt, to: record)
        _ = try await saveRecords([record], to: sharedDatabase)
    }

    func fetchReceipts(ownerID: String) async throws -> [ArmingReceipt] {
        try await ensurePrivateZone()
        return try await query(
            database: privateDatabase,
            recordType: RecordType.receipt,
            predicate: NSPredicate(format: "%K == %@", Field.ownerID, ownerID),
            zoneID: privateZoneID
        ).map(receipt(from:))
    }

    // MARK: - Push subscriptions

    func ensureSubscriptions(userID: String) async throws {
        try await ensurePrivateZone()

        let publicInviteID = "rouse-public-invites-\(RelayCode.pairingCode(for: userID))"
        let inviteSubscription = CKQuerySubscription(
            recordType: RecordType.invite,
            predicate: NSPredicate(format: "%K == %@", Field.guardianID, userID),
            subscriptionID: publicInviteID,
            options: [.firesOnRecordCreation, .firesOnRecordUpdate, .firesOnRecordDeletion]
        )
        inviteSubscription.notificationInfo = silentNotificationInfo()
        try await ensureSubscription(inviteSubscription, in: publicDatabase)

        let privateZoneSubscription = CKRecordZoneSubscription(
            zoneID: privateZoneID,
            subscriptionID: "rouse-private-zone-v2"
        )
        privateZoneSubscription.notificationInfo = silentNotificationInfo()
        try await ensureSubscription(privateZoneSubscription, in: privateDatabase)

        let sharedSubscription = CKDatabaseSubscription(subscriptionID: "rouse-shared-database-v2")
        sharedSubscription.notificationInfo = silentNotificationInfo()
        try await ensureSubscription(sharedSubscription, in: sharedDatabase)
    }

    // MARK: - CloudKit helpers

    private func ensurePrivateZone() async throws {
        let fetched = try await privateDatabase.recordZones(for: [privateZoneID])
        if let result = fetched[privateZoneID], case .success = result { return }

        let zone = CKRecordZone(zoneID: privateZoneID)
        let modified = try await privateDatabase.modifyRecordZones(
            saving: [zone],
            deleting: []
        )
        guard let result = modified.saveResults[privateZoneID] else {
            throw RelayError.partialCloudSave("CloudKit didn't return the private zone.")
        }
        _ = try result.get()
    }

    private func fetchRecord(id: CKRecord.ID, from database: CKDatabase) async throws -> CKRecord {
        let results = try await database.records(for: [id])
        guard let result = results[id] else { throw CKError(.unknownItem) }
        return try result.get()
    }

    private func querySharedZones(
        recordType: String,
        predicate: NSPredicate
    ) async throws -> [CKRecord] {
        let zones = try await sharedDatabase.allRecordZones()
        var records: [CKRecord] = []
        for zone in zones {
            records.append(contentsOf: try await query(
                database: sharedDatabase,
                recordType: recordType,
                predicate: predicate,
                zoneID: zone.zoneID
            ))
        }
        return records
    }

    private func query(
        database: CKDatabase,
        recordType: String,
        predicate: NSPredicate,
        zoneID: CKRecordZone.ID? = nil
    ) async throws -> [CKRecord] {
        let cloudQuery = CKQuery(recordType: recordType, predicate: predicate)
        var page = try await database.records(
            matching: cloudQuery,
            inZoneWith: zoneID,
            resultsLimit: CKQueryOperation.maximumResults
        )
        var records = try page.matchResults.map { try $0.1.get() }
        while let cursor = page.queryCursor {
            page = try await database.records(
                continuingMatchFrom: cursor,
                resultsLimit: CKQueryOperation.maximumResults
            )
            records.append(contentsOf: try page.matchResults.map { try $0.1.get() })
        }
        return records
    }

    @discardableResult
    private func saveRecords(
        _ records: [CKRecord],
        to database: CKDatabase,
        savePolicy: CKModifyRecordsOperation.RecordSavePolicy = .changedKeys,
        atomically: Bool = false
    ) async throws -> [CKRecord.ID: CKRecord] {
        guard !records.isEmpty else { return [:] }
        let result = try await database.modifyRecords(
            saving: records,
            deleting: [],
            savePolicy: savePolicy,
            atomically: atomically
        )
        var saved: [CKRecord.ID: CKRecord] = [:]
        var errors: [Error] = []
        for (id, value) in result.saveResults {
            switch value {
            case .success(let record): saved[id] = record
            case .failure(let error): errors.append(error)
            }
        }
        if let first = errors.first {
            throw RelayError.partialCloudSave(first.localizedDescription)
        }
        return saved
    }

    private func ensureSubscription(_ subscription: CKSubscription, in database: CKDatabase) async throws {
        let existing = try await database.subscriptions(for: [subscription.subscriptionID])
        if let result = existing[subscription.subscriptionID], case .success = result { return }
        let modified = try await database.modifySubscriptions(
            saving: [subscription],
            deleting: []
        )
        guard let result = modified.saveResults[subscription.subscriptionID] else {
            throw RelayError.partialCloudSave("CloudKit didn't return the subscription.")
        }
        _ = try result.get()
    }

    private func silentNotificationInfo() -> CKSubscription.NotificationInfo {
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        return info
    }

    private func profileRecordName(code: String) -> String { "profile-\(code)" }
    private func relationshipRecordName(code: String) -> String { "relationship-\(code)" }
    private func alarmRecordName(id: UUID) -> String { "alarm-\(id.uuidString)" }

    private func zoneID(for location: CloudRecordLocation) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: location.zoneName, ownerName: location.ownerName)
    }

    private func location(for record: CKRecord, rootRecordName: String) -> CloudRecordLocation {
        CloudRecordLocation(
            zoneName: record.recordID.zoneID.zoneName,
            ownerName: record.recordID.zoneID.ownerName,
            rootRecordName: rootRecordName
        )
    }

    // MARK: - Model decoding

    private func profile(from record: CKRecord) throws -> RelayProfile {
        RelayProfile(
            userID: try string(Field.userID, from: record),
            displayName: try string(Field.displayName, from: record),
            pairingCode: try string(Field.pairingCode, from: record)
        )
    }

    private func invite(from record: CKRecord) throws -> RelayInvite {
        RelayInvite(
            code: try string(Field.code, from: record),
            ownerID: try string(Field.ownerID, from: record),
            ownerName: try string(Field.ownerName, from: record),
            guardianID: try string(Field.guardianID, from: record),
            guardianName: try string(Field.guardianName, from: record),
            createdAt: try date(Field.createdAt, from: record),
            shareURL: (record[Field.shareURL] as? String).flatMap(URL.init(string:))
        )
    }

    private func link(from record: CKRecord) throws -> GuardianLink? {
        guard let acceptedAt = record[Field.acceptedAt] as? Date else { return nil }
        return GuardianLink(
            inviteCode: try string(Field.code, from: record),
            ownerID: try string(Field.ownerID, from: record),
            ownerName: try string(Field.ownerName, from: record),
            guardianID: try string(Field.guardianID, from: record),
            guardianName: try string(Field.guardianName, from: record),
            acceptedAt: acceptedAt,
            cloudLocation: location(for: record, rootRecordName: record.recordID.recordName)
        )
    }

    private func alarm(from record: CKRecord) throws -> RelayAlarm {
        guard let id = UUID(uuidString: try string(Field.alarmID, from: record)),
              let state = RelayAlarmState(rawValue: try string(Field.state, from: record)) else {
            throw CKError(.internalError)
        }
        return RelayAlarm(
            id: id,
            ownerID: try string(Field.ownerID, from: record),
            label: try string(Field.label, from: record),
            accountabilityMessage: record[Field.accountabilityMessage] as? String,
            scheduledAt: try date(Field.scheduledAt, from: record),
            graceMinutes: try integer(Field.graceMinutes, from: record),
            guardianCount: try integer(Field.guardianCount, from: record),
            state: state,
            createdAt: try date(Field.createdAt, from: record),
            confirmedAt: record[Field.confirmedAt] as? Date
        )
    }

    private func assignment(from record: CKRecord) throws -> GuardianAssignment {
        guard let alarmID = UUID(uuidString: try string(Field.alarmID, from: record)),
              let guardianAlarmID = UUID(uuidString: try string(Field.guardianAlarmID, from: record)),
              let state = RelayAlarmState(rawValue: try string(Field.state, from: record)),
              let parentID = record.parent?.recordID else {
            throw CKError(.internalError)
        }
        return GuardianAssignment(
            id: record.recordID.recordName,
            alarmID: alarmID,
            guardianAlarmID: guardianAlarmID,
            ownerID: try string(Field.ownerID, from: record),
            ownerName: try string(Field.ownerName, from: record),
            guardianID: try string(Field.guardianID, from: record),
            label: try string(Field.label, from: record),
            accountabilityMessage: record[Field.accountabilityMessage] as? String,
            wakeAt: try date(Field.wakeAt, from: record),
            escalationAt: try date(Field.escalationAt, from: record),
            state: state,
            cloudLocation: location(for: record, rootRecordName: parentID.recordName)
        )
    }

    private func receipt(from record: CKRecord) throws -> ArmingReceipt {
        guard let alarmID = UUID(uuidString: try string(Field.alarmID, from: record)),
              let state = ArmingState(rawValue: try string(Field.state, from: record)),
              let parentID = record.parent?.recordID else {
            throw CKError(.internalError)
        }
        return ArmingReceipt(
            assignmentID: try string(Field.assignmentID, from: record),
            alarmID: alarmID,
            ownerID: try string(Field.ownerID, from: record),
            guardianID: try string(Field.guardianID, from: record),
            state: state,
            updatedAt: try date(Field.updatedAt, from: record),
            message: record[Field.message] as? String,
            cloudLocation: location(for: record, rootRecordName: parentID.recordName)
        )
    }

    // MARK: - Model encoding

    private func writeRelationship(
        code: String,
        owner: RelayProfile,
        guardian: RelayProfile,
        createdAt: Date,
        to record: CKRecord
    ) {
        record[Field.code] = code as CKRecordValue
        record[Field.ownerID] = owner.userID as CKRecordValue
        record[Field.ownerName] = owner.displayName as CKRecordValue
        record[Field.guardianID] = guardian.userID as CKRecordValue
        record[Field.guardianName] = guardian.displayName as CKRecordValue
        record[Field.createdAt] = createdAt as CKRecordValue
    }

    private func write(_ invite: RelayInvite, to record: CKRecord) {
        record[Field.code] = invite.code as CKRecordValue
        record[Field.ownerID] = invite.ownerID as CKRecordValue
        record[Field.ownerName] = invite.ownerName as CKRecordValue
        record[Field.guardianID] = invite.guardianID as CKRecordValue
        record[Field.guardianName] = invite.guardianName as CKRecordValue
        record[Field.createdAt] = invite.createdAt as CKRecordValue
        if let shareURL = invite.shareURL {
            record[Field.shareURL] = shareURL.absoluteString as CKRecordValue
        }
    }

    private func write(_ alarm: RelayAlarm, to record: CKRecord) {
        record[Field.alarmID] = alarm.id.uuidString as CKRecordValue
        record[Field.ownerID] = alarm.ownerID as CKRecordValue
        record[Field.label] = alarm.label as CKRecordValue
        if let accountabilityMessage = alarm.accountabilityMessage {
            record[Field.accountabilityMessage] = accountabilityMessage as CKRecordValue
        } else {
            record[Field.accountabilityMessage] = nil
        }
        record[Field.scheduledAt] = alarm.scheduledAt as CKRecordValue
        record[Field.graceMinutes] = alarm.graceMinutes as CKRecordValue
        record[Field.guardianCount] = alarm.guardianCount as CKRecordValue
        record[Field.state] = alarm.state.rawValue as CKRecordValue
        record[Field.createdAt] = alarm.createdAt as CKRecordValue
        if let confirmedAt = alarm.confirmedAt {
            record[Field.confirmedAt] = confirmedAt as CKRecordValue
        } else {
            record[Field.confirmedAt] = nil
        }
    }

    private func write(_ assignment: GuardianAssignment, to record: CKRecord) {
        record[Field.alarmID] = assignment.alarmID.uuidString as CKRecordValue
        record[Field.guardianAlarmID] = assignment.guardianAlarmID.uuidString as CKRecordValue
        record[Field.ownerID] = assignment.ownerID as CKRecordValue
        record[Field.ownerName] = assignment.ownerName as CKRecordValue
        record[Field.guardianID] = assignment.guardianID as CKRecordValue
        record[Field.label] = assignment.label as CKRecordValue
        if let accountabilityMessage = assignment.accountabilityMessage {
            record[Field.accountabilityMessage] = accountabilityMessage as CKRecordValue
        } else {
            record[Field.accountabilityMessage] = nil
        }
        record[Field.wakeAt] = assignment.wakeAt as CKRecordValue
        record[Field.escalationAt] = assignment.escalationAt as CKRecordValue
        record[Field.state] = assignment.state.rawValue as CKRecordValue
    }

    private func write(_ receipt: ArmingReceipt, to record: CKRecord) {
        record[Field.assignmentID] = receipt.assignmentID as CKRecordValue
        record[Field.alarmID] = receipt.alarmID.uuidString as CKRecordValue
        record[Field.ownerID] = receipt.ownerID as CKRecordValue
        record[Field.guardianID] = receipt.guardianID as CKRecordValue
        record[Field.state] = receipt.state.rawValue as CKRecordValue
        record[Field.updatedAt] = receipt.updatedAt as CKRecordValue
        if let message = receipt.message {
            record[Field.message] = message as CKRecordValue
        } else {
            record[Field.message] = nil
        }
    }

    private func string(_ field: String, from record: CKRecord) throws -> String {
        guard let value = record[field] as? String else { throw CKError(.internalError) }
        return value
    }

    private func date(_ field: String, from record: CKRecord) throws -> Date {
        guard let value = record[field] as? Date else { throw CKError(.internalError) }
        return value
    }

    private func integer(_ field: String, from record: CKRecord) throws -> Int {
        if let value = record[field] as? Int { return value }
        if let value = record[field] as? NSNumber { return value.intValue }
        throw CKError(.internalError)
    }
}
