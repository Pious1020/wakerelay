# Rouse native alarm behavior

Rouse uses AlarmKit on iOS 26 rather than local notifications. The system owns the alert that appears when an alarm fires.

## What is native

- The alarm breaks through Silent mode and the current Focus.
- iOS presents the alarm on the Lock Screen and in the Dynamic Island and StandBy.
- The system forwards the alert to a paired Apple Watch.
- iOS provides the primary Stop control and uses the default system alarm sound unless Rouse supplies a bundled sound.
- The alert displays the Rouse app name and the custom alarm title. For a friend's backup alarm, the title contains the owner name and their accountability message.
- Rouse adds Apple's supported custom secondary action, **Open Rouse**, using a `LiveActivityIntent`. This opens the app so the owner can use the explicit **I'm Awake** check-in.

## Platform limits

- A third-party alarm cannot be inserted into or managed by Apple's Clock app.
- AlarmKit doesn't expose Clock's private alarm-editing interface or let an app clone the exact Clock alert layout.
- The system alarm alert accepts a title, not an arbitrary custom body or fully custom view.
- A custom countdown/snooze presentation requires an AlarmKit Live Activity and widget extension. Rouse doesn't add one yet because the current product uses a separate accountability grace period rather than snoozing the wake alarm.
- Stopping the audible alarm is deliberately distinct from confirming wakefulness. A check-in must update CloudKit and cancel friends' pre-armed alarms, so the user still taps **I'm Awake** in Rouse.

## Sources

- [Wake up to the AlarmKit API — WWDC25](https://developer.apple.com/videos/play/wwdc2025/230/)
- [Scheduling an alarm with AlarmKit](https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit)
- [AlarmPresentation.Alert](https://developer.apple.com/documentation/alarmkit/alarmpresentation/alert-swift.struct)
- [AlarmButton](https://developer.apple.com/documentation/alarmkit/alarmbutton)
