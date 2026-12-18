# Rouse HIG review

This review uses the local rubric at `/Users/piousvir/Developer/work/lattice/packages/design-intent/data/rubrics/apple-hig.yaml` and the current Apple Human Interface Guidelines fetched through Sosumi.

## Purpose

The Today screen prioritizes one outcome: confirm wakefulness before friends are disturbed. The next alarm, friend arming state, escalation time, personal message, and **I'm Awake** action receive the strongest hierarchy.

## Agency

- Alarm creation uses a dismissible sheet and familiar date, stepper, and selection controls.
- Destructive cancellation uses a confirmation dialog and cancels both owner and guardian assignments.
- Stopping the audible system alarm does not silently count as wake confirmation; the app explains that the explicit button controls escalation.

## Responsibility

- Friend consent is required before an owner can assign an alarm.
- The UI states exactly when a friend's phone will ring and previews the AlarmKit title they will see.
- The ringing surface remains system-owned. Its optional **Open Rouse** action uses AlarmKit and App Intents instead of imitating Apple's alarm UI in-app.
- An alarm isn't represented as protected until an arming receipt exists from the friend's device.
- The profile screen explains CloudKit delivery limitations and force-quit/connectivity risks.
- Rouse stores only names, opaque iCloud identifiers, pairing/invitation codes, alarm metadata, and arming state. It doesn't request Contacts access.
- Misses and streaks are visible to the participating circle, but the product avoids global leaderboards or public shaming.
- Public CloudKit data is limited to profile discovery and targeted invitation envelopes. Relationship roots, alarm details, custom messages, assignments, and receipts are stored in participant-scoped private/shared hierarchies.

## Familiarity and simplicity

- The app uses a three-tab SwiftUI hierarchy with noun-based destinations: Today, Friends, and You.
- Tab titles use compact inline navigation bars so content keeps visual priority on every supported phone size.
- Standard `NavigationStack`, `Form`, `DatePicker`, `Stepper`, `Menu`, `ShareLink`, alerts, and confirmation dialogs provide predictable behavior.
- Scan-heavy alarms, activity, friends, and readiness content use native inset-grouped lists and sections.
- Labels are concise, action-oriented, and paired with SF Symbols.

## Flexibility and accessibility

- Text uses Dynamic Type styles instead of fixed body text sizes. The next-alarm time is the sole expressive fixed-size display element and scales down to stay on one line.
- State isn't encoded by color alone; icons and text labels accompany every state color.
- Buttons retain text labels and practical touch targets.
- System semantic backgrounds, list rows, separators, navigation bars, and tab bars adapt automatically to appearance and accessibility settings.
- Liquid Glass is reserved for primary interactive controls; content itself doesn't imitate glass.
- The layout scrolls and changes metrics, status labels, and supporting rows structurally at Accessibility Dynamic Type sizes rather than clipping them.

## Craft and delight

One restrained vermilion accent and a two-color sunrise app icon support recognition without competing with system hierarchy. There are no gradients, ornamental glass cards, or custom shadows in the content surface. Friend state, activity outcomes, custom-message previews, failure disclosure, pluralized counts, date formatting, empty states, and busy/error feedback are all explicit.

## Simulator verification

- Verified standard text sizing in light and dark appearance on iPhone 17 Pro.
- Verified standard text sizing and alarm creation on the narrower iPhone 17e.
- Stress-tested Accessibility Extra Extra Large text and corrected header collisions, initials truncation, metric layout, multiline messages, and primary-action placement.

## Remaining physical-device checks

- Run Accessibility Inspector and VoiceOver through onboarding, alarm creation, invite acceptance, and confirmation.
- Test VoiceOver rotor order, Increase Contrast, and Reduce Motion on a physical device.
- Verify alarm audio behavior while locked, in silent mode, and under Focus.
- Validate localization before adding non-English languages.
