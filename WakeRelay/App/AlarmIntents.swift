import AppIntents

struct OpenRouseAlarmIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Open Rouse"
    static var description = IntentDescription("Opens Rouse from a system alarm.")
    static var supportedModes: IntentModes = [.foreground(.immediate)]

    @Parameter(title: "Alarm ID")
    var alarmID: String

    init(alarmID: String) {
        self.alarmID = alarmID
    }

    init() {
        alarmID = ""
    }

    func perform() async throws -> some IntentResult {
        .result()
    }
}
