import Foundation

/// The Home by and Screen Time settings (Settings > HOME BY & SCREEN TIME). The app holds the player to the rules,
/// so a change cannot help on a bad day:
/// - A new Home by time or Screen Time limit starts tomorrow. Today is judged by today's rules.
/// - While a penalty is open, the Home by time cannot change.
/// The hand-marked habit rows this editor also held were removed with the Habits page on 2026-12-14.
enum HabitEditor {
    static let rules = "A new Home by time or Screen Time limit starts tomorrow. While a penalty is open, the Home by time cannot change."

    static func check() -> [String] {
        var errors: [String] = []
        let catalog = FallbackCatalog.bundled()
        guard let monday = QuestDay.date(from: "2026-11-23") else { return ["could not build editor dates"] }
        let today = QuestDay.key(for: monday)
        let tomorrow = QuestDay.key(byAddingDays: 1, to: today)

        // Screen Time and Home by are not in the quest list and open no penalty.
        var background = GameSnapshot.fresh(catalog: catalog, now: monday)
        background.habits.homeSet = true
        background.rebuildBundle(catalog: catalog, now: monday)
        if background.bundle.openRequired.contains(where: \.isBackgroundRow) {
            errors.append("Screen Time and Home by should not be required quests")
        }

        // The Screen Time limit: a new one starts tomorrow and moves the fail point and the notices.
        var limit = GameSnapshot.fresh(catalog: catalog, now: monday)
        if limit.setScreenTimeCap(6 * 60) != nil || limit.habits.screenTimeCap(on: today) != ScreenTime.totalCapMinutes
            || limit.habits.screenTimeCap(on: tomorrow) != 360 {
            errors.append("a new Screen Time limit should start tomorrow")
        }
        if limit.setScreenTimeCap(9 * 60) == nil || limit.setScreenTimeCap(6 * 60 + 5) == nil {
            errors.append("a limit over 8 h 20 m or off the 15-minute steps should be refused")
        }
        var capped = ScreenTimeDay(dayKey: tomorrow, phoneMinutes: 395, workMinutes: 0, phoneMeasured: true)
        capped.capMinutes = 360
        if !capped.overTotal || ScreenTimeAlerts.due(totalMinutes: 180, sent: [], cap: 360) != 50 {
            errors.append("a 6 h limit should fail past 6 h 30 m and send the 50% notice at 3 h")
        }

        // Home by: a new time starts tomorrow, renames the row, and starts a new streak. A pick of today's time takes it back.
        var homeBy = GameSnapshot.fresh(catalog: catalog, now: monday)
        if homeBy.setHomeByTime(22 * 60 + 30) != nil || homeBy.habits.homeByMinutes(on: today) != HomeBy.defaultMinutes
            || homeBy.habits.homeByMinutes(on: tomorrow) != 22 * 60 + 30 {
            errors.append("a new Home by time should start tomorrow")
        }
        if HomeBy.title(22 * 60 + 30) != "Home by 10:30 pm" || HomeBy.title(HomeBy.defaultMinutes) != "Home by 9 pm" {
            errors.append("the Home by title should read the time, got \(HomeBy.title(22 * 60 + 30))")
        }
        if HomeBy.quest(mode: .performanceTraining, minutes: 22 * 60 + 30, now: monday).title != "Home by 10:30 pm"
            || HomeBy.deadline(tomorrow, minutes: 22 * 60 + 30).map({ QuestDay.calendar.dateComponents([.hour, .minute], from: $0) }) != DateComponents(hour: 22, minute: 30) {
            errors.append("the Home by row should be judged at its own time")
        }
        for clockChange in ["2026-03-08", "2026-11-01"] {
            let deadline = HomeBy.deadline(clockChange, minutes: 22 * 60 + 30)
            if deadline.map({ QuestDay.calendar.dateComponents([.hour, .minute], from: $0) }) != DateComponents(hour: 22, minute: 30)
                || deadline.map(QuestDay.key(for:)) != clockChange {
                errors.append("Home by 10:30 pm on \(clockChange), when the clocks change, should be 22:30 that day")
            }
        }
        if homeBy.habits.homeByStreakStart(on: tomorrow) != tomorrow || homeBy.habits.homeByStreakStart(on: today) != nil {
            errors.append("a new Home by time should start a new streak on its first day")
        }
        _ = homeBy.setHomeByTime(HomeBy.defaultMinutes)
        if !homeBy.habits.homeByTimes.isEmpty { errors.append("a pick of today's time should take back the change") }
        var lockedTime = homeBy
        lockedTime.player.penaltyOpen = true
        if lockedTime.setHomeByTime(23 * 60) == nil || homeBy.setHomeByTime(23 * 60 + 50) == nil {
            errors.append("a Home by change should be refused while a penalty is open, and off the 15-minute steps")
        }

        return errors
    }
}
