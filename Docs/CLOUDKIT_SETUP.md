# Rouse CloudKit setup

Rouse uses the development container `iCloud.com.piousvir.WakeRelay`. Profiles and targeted invitation envelopes use the public database. Relationships, alarms, friend assignments, accountability messages, and arming receipts use the owner's private `RouseData` custom zone and participant-specific `CKShare` hierarchies.

## Apple Developer setup

1. Select your Apple Developer team for the `WakeRelay` target in Xcode.
2. Register the bundle ID `com.piousvir.WakeRelay` and CloudKit container `iCloud.com.piousvir.WakeRelay`, or change both identifiers in `project.yml` and regenerate the project with `xcodegen generate`.
3. Keep the iCloud/CloudKit and Background Modes > Remote notifications capabilities enabled. `CKSharingSupported` must remain `true` in `Info.plist`.
4. Run a development build on two iOS 26 devices using different iCloud accounts. Create a profile, invitation, accepted relationship, and alarm once to create the development schema.

## Queryable fields

In CloudKit Dashboard, add query indexes for these record fields:

| Record type | Database | Queryable fields |
| --- | --- | --- |
| `WRInvite` | Public | `ownerID`, `guardianID` |
| `WRRelationship` | Private/shared | `ownerID`, `guardianID` |
| `WRAlarm` | Private | `ownerID` |
| `WRAssignment` | Private/shared | `guardianID`, `alarmID` |
| `WRReceipt` | Private/shared | `ownerID` |

`WRAlarm` and `WRAssignment` also store the optional `accountabilityMessage` string. It doesn't need a query index.

## Privacy model

- `WRProfile` is public so an eight-character pairing code can resolve a display name and opaque CloudKit user-record ID.
- `WRInvite` is public but addressed to one guardian ID. It contains the stable URL for a private share whose participant list already contains that guardian. CloudKit rejects acceptance from a different iCloud account.
- Each `WRRelationship` is a separate root hierarchy in the owner's private custom zone. Its `CKShare.publicPermission` is `none`, and the one approved guardian has read/write access.
- Each friend assignment and receipt is a child of exactly one relationship root. Sharing one friendship never exposes another friend's assignments or history.
- The owner's `WRAlarm` is private and isn't part of any share. A separate child assignment is written under each selected relationship.
- The owner subscribes to private-zone changes; a guardian subscribes to shared-database changes. The background push completion handler waits for refresh and AlarmKit reconciliation before returning.

The previous public-data prototype used `WRAcceptance`, public alarms, and public assignments. Those records are intentionally no longer read. During development, clear the CloudKit Development data and re-invite test accounts; a shipped migration would require a separate staged release.

Make `scheduledAt`, `createdAt`, `acceptedAt`, `escalationAt`, and `updatedAt` sortable if operational debugging in CloudKit Dashboard would be useful.

## Production promotion

After two-device testing succeeds in the Development environment, deploy the schema to Production from CloudKit Dashboard. Production schema is immutable in some respects, so verify the field names and indexes before promotion.

## Two-device acceptance test

1. Device A creates a profile and shares its pairing code.
2. Device B creates a profile. Device A invites B using B's pairing code.
3. Device B accepts the invitation. Verify CloudKit Dashboard shows the relationship hierarchy in A's private zone and the accepted zone in B's shared database. Device B grants AlarmKit access.
4. Device A creates an alarm at least ten minutes out, adds an accountability message, and chooses a five-minute backup delay.
5. Device B refreshes or receives the CloudKit push and displays the assignment as armed.
6. Device A shows `1 of 1 guardians armed`.
7. Confirming on Device A changes the private assignment state; Device B receives a shared-database push and cancels its backup alarm.
8. Repeat without confirming on Device A; Device B's AlarmKit alarm must fire at the escalation time and show Device A's custom message as its title.

Do not treat step 8 as verified on Simulator. Alarm delivery, silent-mode override, iCloud identity, and CloudKit subscription delivery need physical-device testing.
