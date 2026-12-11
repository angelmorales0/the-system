import Foundation

/// A daily 5K Run that the player earns with burpees: 7 quest days in a row, each with at least that day's "Burpee" reps in
/// Hevy (200, or 333 from 2027-01-20, see `BurpeeTarget`), add a 5K Run to every day after the 7th. Any burpees count: the 10K swap row, a burpee penalty, or extra sets.
/// Once earned it stays, so the start day is saved (`GameSnapshot.fiveKStartDayKey`) and never cleared.
///
/// The row is a plain Strava 5K run with its own id. It sits after the day's other runs, so a real run fills the
/// day's planned run first. The two-workout cap, the full 50 km window, and "No gym today" never take it away.
/// A spent rest day has no 5K, as it has no Stretching.
enum DailyFiveK {
    static let questId = "daily_5k"
    static let streakDays = 7

    static func isRow(_ quest: Quest) -> Bool { quest.id == questId }

    static func quest(mode: QuestMode, now: Date) -> Quest {
        Quest(
            id: questId,
            title: TrainingDay.fiveKTitle,
            kind: .daily,
            stat: .END,
            verification: VerificationSpec(method: .stravaActivity, params: [
                "types": .array([.string("Run")]),
                "minDistanceMeters": .number(TrainingDay.fiveKMeters),
            ]),
            deadline: QuestDay.endOfDay(now),
            difficulty: .normal,
            mode: mode,
            progress: QuestProgress(current: 0, target: 5, unit: "km"),
            status: .pending,
            assignedAt: now
        )
    }

    /// Adds the row once on a day at or after `startDayKey`, after the day's last run, or where workouts go.
    static func ensure(in bundle: QuestBundle, startDayKey: String?, now: Date) -> QuestBundle {
        guard let startDayKey, bundle.dayKey >= startDayKey, !bundle.quests.contains(where: isRow) else { return bundle }
        var copy = bundle
        let insertAt = copy.quests.lastIndex(where: { $0.kind == .daily && TrainingDay.isRaceRun($0) }).map { $0 + 1 }
            ?? copy.workoutInsertIndex
        copy.quests.insert(quest(mode: bundle.mode, now: now), at: min(insertAt, copy.quests.count))
        return copy
    }

    /// The "Burpee" reps of each quest day in `workouts`. A workout counts once, even if two reads hold it.
    static func burpeeReps(_ workouts: [HevyWorkout]) -> [String: Int] {
        var seen = Set<String>()
        var days: [String: Int] = [:]
        let name = StrengthLevel.normalizedName(PenaltyQuests.burpeeExercise)
        for workout in workouts where seen.insert(workout.id).inserted {
            let reps = workout.exercises
                .filter { StrengthLevel.normalizedName($0.title) == name }
                .flatMap(\.sets)
                .reduce(0) { $0 + max(0, $1.reps ?? 0) }
            guard reps > 0 else { continue }
            days[QuestDay.key(for: workout.start), default: 0] += reps
        }
        return days
    }

    /// The day the 5K starts, when the 7 days that end on `todayKey` (or, while today has too few, on the day
    /// before) each hold their day's burpees. The 5K starts the day after the streak's last day. Nil when there is no streak.
    static func earnedStart(workouts: [HevyWorkout], todayKey: String) -> String? {
        let days = burpeeReps(workouts)
        let last = (days[todayKey] ?? 0) >= BurpeeTarget.reps(on: todayKey) ? todayKey : QuestDay.key(byAddingDays: -1, to: todayKey)
        let streak = (0..<streakDays).map { QuestDay.key(byAddingDays: -$0, to: last) }
        guard streak.allSatisfy({ (days[$0] ?? 0) >= BurpeeTarget.reps(on: $0) }) else { return nil }
        return QuestDay.key(byAddingDays: 1, to: last)
    }

    static func check() -> [String] {
        var errors: [String] = []
        let catalog = FallbackCatalog.bundled()
        guard let noon = QuestDay.date(from: "2026-12-10") else { return ["could not build the 5K day"] }
        let today = QuestDay.key(for: noon)
        func workout(_ dayKey: String, _ sets: [Int], title: String = "Burpee") -> HevyWorkout {
            let start = QuestDay.time(on: dayKey, minutes: 9 * 60) ?? noon
            return HevyWorkout(id: "w_\(dayKey)_\(title)", title: "Workout", start: start, end: start.addingTimeInterval(1800), exercises: [
                HevyExercise(title: title, templateId: nil, sets: sets.map { HevySet(type: "normal", reps: $0) }),
            ])
        }
        func week(endingDaysAgo ago: Int, sets: [Int] = [120, 80], to end: String? = nil) -> [HevyWorkout] {
            (0..<streakDays).map { workout(QuestDay.key(byAddingDays: -(ago + $0), to: end ?? today), sets) }
        }

        // 7 days of 200 (before 2027-01-20), in any sets, ending today: the 5K starts tomorrow.
        if earnedStart(workouts: week(endingDaysAgo: 0), todayKey: today) != QuestDay.key(byAddingDays: 1, to: today) {
            errors.append("7 days of 200 burpees ending today should start the 5K tomorrow")
        }
        // Ending yesterday, today not done yet: the 5K starts today.
        if earnedStart(workouts: week(endingDaysAgo: 1), todayKey: today) != today {
            errors.append("7 days of 200 burpees ending yesterday should start the 5K today")
        }
        // A short day, a missed day, or another exercise breaks the streak.
        var short = week(endingDaysAgo: 0)
        short[3] = workout(QuestDay.key(byAddingDays: -3, to: today), [150, 49])
        if earnedStart(workouts: short, todayKey: today) != nil { errors.append("a day of 199 burpees should break the streak") }
        // From 2027-01-20 a day needs 333: 200 a day then is not a streak, 333 is. A week across the switch needs both.
        let switchDay = BurpeeTarget.fullFromDayKey
        let lateEnd = QuestDay.key(byAddingDays: 7, to: switchDay)
        if earnedStart(workouts: week(endingDaysAgo: 0, to: lateEnd), todayKey: lateEnd) != nil { errors.append("200 a day after 2027-01-20 should not be a streak") }
        if earnedStart(workouts: week(endingDaysAgo: 0, sets: [333], to: lateEnd), todayKey: lateEnd) == nil { errors.append("333 a day after 2027-01-20 should be a streak") }
        let across = QuestDay.key(byAddingDays: 2, to: switchDay)
        let mixed = (0..<streakDays).map { ago -> HevyWorkout in
            let key = QuestDay.key(byAddingDays: -ago, to: across)
            return workout(key, [BurpeeTarget.reps(on: key)])
        }
        if earnedStart(workouts: mixed, todayKey: across) != QuestDay.key(byAddingDays: 1, to: across) { errors.append("200 before 2027-01-20 and 333 after should be a streak") }
        if earnedStart(workouts: Array(week(endingDaysAgo: 0).dropLast()), todayKey: today) != nil { errors.append("6 days should not be a streak") }
        if earnedStart(workouts: week(endingDaysAgo: 2), todayKey: today) != nil { errors.append("a streak that ended two days ago should not count now") }
        let squats = (0..<streakDays).map { workout(QuestDay.key(byAddingDays: -$0, to: today), [333], title: "Squat") }
        if earnedStart(workouts: squats, todayKey: today) != nil { errors.append("squats should not count as burpees") }
        // Two workouts on one day add up; the same workout read twice does not.
        var split = week(endingDaysAgo: 0, sets: [200])
        split.append(workout(today, [133], title: "Burpee (Bodyweight)"))
        if burpeeReps(split)[today] != 333 { errors.append("two burpee workouts on one day should add to 333, got \(String(describing: burpeeReps(split)[today]))") }
        if burpeeReps(week(endingDaysAgo: 0) + week(endingDaysAgo: 0))[today] != 200 { errors.append("a workout read twice should count once") }

        // Not earned: no row. Earned from today: one row, a Strava 5K, after the day's runs.
        var day = GameSnapshot.fresh(catalog: catalog, now: noon)
        if day.bundle.quests.contains(where: isRow) { errors.append("a day before the streak should have no 5K row") }
        day.fiveKStartDayKey = QuestDay.key(byAddingDays: 1, to: today)
        if day.finished(day.bundle, catalog: catalog, now: noon).quests.contains(where: isRow) { errors.append("the 5K should not start before its start day") }
        day.fiveKStartDayKey = today
        day.bundle = day.finished(day.bundle, catalog: catalog, now: noon)
        let rows = day.bundle.quests.filter(isRow)
        guard rows.count == 1, let row = rows.first else { return errors + ["an earned day should hold one 5K row, got \(rows.count)"] }
        if row.kind != .daily || row.title != "5K Run" || !TrainingDay.isRaceRun(row) || row.progress.bracketLabel != "[0/5km]" {
            errors.append("the 5K row should be a daily Strava 5K Run reading [0/5km], got \(row.title) \(row.progress.bracketLabel)")
        }
        if !day.bundle.openRequired.contains(where: isRow) { errors.append("an open 5K should be a required quest") }
        if let index = day.bundle.quests.firstIndex(where: isRow),
           let lastRun = day.bundle.quests.indices.filter({ !isRow(day.bundle.quests[$0]) && TrainingDay.isRaceRun(day.bundle.quests[$0]) && day.bundle.quests[$0].kind == .daily }).last,
           lastRun > index {
            errors.append("the 5K should come after the day's other runs")
        }
        // A rebuild keeps one row. The workout cap never takes it away, even with two 10Ks and lifts.
        if day.finished(day.bundle, catalog: catalog, now: noon).quests.filter(isRow).count != 1 { errors.append("a rebuilt day should keep one 5K row") }
        var full = day.bundle
        let tenK = NoGymDay.isTenK
        if let run = full.quests.first(where: { $0.kind == .daily && tenK($0) }) {
            var second = run
            second.id = "q_\(today)_run_10k_2"
            full.quests.insert(second, at: full.quests.firstIndex(where: isRow) ?? 0)
        }
        if !TrainingDay.cappingWorkouts(full).quests.contains(where: isRow) { errors.append("the workout cap should keep the 5K row") }
        if !day.withoutRunWhenWindowFull(day.bundle).quests.contains(where: isRow) && day.bundle.mode == .performanceTraining {
            errors.append("a full 50 km window should keep the 5K row")
        }
        // The start day is saved with the game.
        if let data = try? JSONEncoder().encode(day), let back = try? JSONDecoder().decode(GameSnapshot.self, from: data) {
            if back.fiveKStartDayKey != today { errors.append("the 5K start day should be saved") }
        } else {
            errors.append("the game with a 5K start day should save and load")
        }
        // Earning it once keeps it: a later check with no streak does not clear it.
        var kept = day
        kept.unlockFiveK(workouts: [], todayKey: QuestDay.key(byAddingDays: 30, to: today))
        if kept.fiveKStartDayKey != today { errors.append("an earned 5K should stay after the streak ends") }
        var fresh = GameSnapshot.fresh(catalog: catalog, now: noon)
        if !fresh.unlockFiveK(workouts: week(endingDaysAgo: 0), todayKey: today) || fresh.fiveKStartDayKey != QuestDay.key(byAddingDays: 1, to: today) {
            errors.append("a 7-day streak should save tomorrow as the 5K start day")
        }
        return errors
    }
}

extension GameSnapshot {
    /// Saves the 5K start day the first time the Hevy history shows the 7-day burpee streak. True when it changed.
    @discardableResult
    mutating func unlockFiveK(workouts: [HevyWorkout], todayKey: String) -> Bool {
        guard fiveKStartDayKey == nil, let start = DailyFiveK.earnedStart(workouts: workouts, todayKey: todayKey) else { return false }
        fiveKStartDayKey = start
        return true
    }
}
