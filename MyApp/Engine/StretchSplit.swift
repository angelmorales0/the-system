import Foundation

/// A 5-day stretching rotation for the AGI goals. Vertical jump is not a stretching goal, so it has no day here.
/// A week holds 5 to 7 stretching days: `RestDays` gives 2 rest days a week, and a spent rest day has no Stretching row.
/// So the whole rotation fits every week, and a longer week starts it again at the front splits.
/// Reviews of static stretching put the most gain at about 10 minutes a week per muscle, and find gains from 5.
/// The splits get 10 minutes a side each week. Shoulders, ankles, and hip rotation get 8.
/// Days run in order. A day moves on only after its row is done, so a missed day comes back next.
enum StretchSplit {
    struct Stretch: Equatable {
        /// Hevy name. `StretchTime.isStretchExercise` must match it, and `AgilityHevy` must not read it as a test.
        var name: String
        var sets: Int
        var perSide: Bool
        /// Seconds per set, on each side.
        var seconds = 60

        var minutes: Double { Double(sets * seconds * (perSide ? 2 : 1)) / 60 }
        /// `[2/5 × 60s/side]`, like the set counts on the lift rows.
        func label(done: Int) -> String { "[\(done)/\(sets) × \(seconds)s\(perSide ? "/side" : "")]" }
    }

    struct Day: Equatable {
        var id: String
        var name: String
        var stretches: [Stretch]

        /// The row's target for this day.
        var minutes: Double { stretches.reduce(0) { $0 + $1.minutes } }
    }

    /// One routine every day: 2 sets of 60 s of each stretch, per side where it applies. 32 minutes.
    static let everyDay = Day(id: "daily_all", name: "Full Stretch", stretches: [
        Stretch(name: "Couch Stretch", sets: 2, perSide: true),
        Stretch(name: "Hamstring Stretch", sets: 2, perSide: true),
        Stretch(name: "Frog Stretch", sets: 2, perSide: false),
        Stretch(name: "Pancake Stretch", sets: 2, perSide: false),
        Stretch(name: "Middle Split Stretch", sets: 2, perSide: false),
        Stretch(name: "Bent Knee Calf Stretch", sets: 2, perSide: true),
        Stretch(name: "Towel Shoulder Stretch", sets: 2, perSide: true),
        Stretch(name: "90/90 Hip Stretch", sets: 2, perSide: true),
        Stretch(name: "Pigeon Pose", sets: 2, perSide: true),
        Stretch(name: "Deep Squat", sets: 2, perSide: false),
    ])

    /// The days the app uses. Stretching is the same every day.
    static let rotation: [Day] = [everyDay]

    /// The old 5-day rotation, kept only so a row saved before the change still shows its stretches.
    private static let front = [
        Stretch(name: "Couch Stretch", sets: 5, perSide: true),
        Stretch(name: "Half Split Stretch", sets: 5, perSide: true),
    ]
    private static let retired: [Day] = [
        Day(id: "front_1", name: "Front Splits", stretches: front),
        Day(id: "side", name: "Side Splits + Ankles", stretches: [
            Stretch(name: "Frog Stretch", sets: 3, perSide: false),
            Stretch(name: "Pancake Stretch", sets: 3, perSide: false),
            Stretch(name: "Middle Split Stretch", sets: 4, perSide: false),
            Stretch(name: "Bent Knee Calf Stretch", sets: 5, perSide: true),
        ]),
        Day(id: "upper", name: "Shoulders + Hips", stretches: [
            Stretch(name: "Towel Shoulder Stretch", sets: 5, perSide: true),
            Stretch(name: "90/90 Hip Stretch", sets: 5, perSide: true),
        ]),
        Day(id: "front_2", name: "Front Splits", stretches: front),
        Day(id: "mix", name: "Shoulders, Ankles + Hips", stretches: [
            Stretch(name: "Towel Shoulder Stretch", sets: 3, perSide: true),
            Stretch(name: "Bent Knee Calf Stretch", sets: 3, perSide: true),
            Stretch(name: "Pigeon Pose", sets: 3, perSide: true),
        ]),
    ]

    /// Today's stretches: the same routine every day.
    static func today(history: [QuestDayRecord], dayKey: String) -> Day {
        _ = (history, dayKey)
        return everyDay
    }

    /// Sets of this stretch logged today, from the timed working sets of its Hevy exercise. A set per side needs both sides.
    /// Only the row's total minutes finish the day, so another stretch or Apple Health can still clear it.
    static func setsDone(_ stretch: Stretch, workouts: [HevyWorkout]) -> Int {
        let name = HevySetsVerifier.baseName(stretch.name)
        let seconds = workouts.flatMap(\.exercises)
            .filter { HevySetsVerifier.baseName($0.title) == name }
            .flatMap(\.sets)
            .filter(\.isWorking)
            .reduce(0) { $0 + max(0, $1.durationSec ?? 0) }
        let perSet = Double(stretch.seconds * (stretch.perSide ? 2 : 1))
        return min(Int((seconds + 0.001) / perSet), stretch.sets)
    }

    /// The day a Stretching row belongs to. Nil for a row saved before this split.
    static func day(of quest: Quest) -> Day? {
        let id = quest.verification.params[DailyStretch.dayParam]?.stringValue
        return (rotation + retired).first { $0.id == id }
    }

    // MARK: - Self-check (runs in DEBUG at launch)

    static func check() -> [String] {
        var errors: [String] = []
        if everyDay.minutes != 32 || everyDay.stretches.count != 10 || everyDay.stretches.contains(where: { $0.sets != 2 }) {
            errors.append("the daily stretch should hold 10 stretches of 2 sets in 32 minutes, got \(everyDay.stretches.count) in \(everyDay.minutes)")
        }
        // Every stretch of the old rotation, with the hamstring stretch in place of the half split.
        let names = Set(retired.flatMap(\.stretches).map(\.name)).subtracting(["Half Split Stretch"]).union(["Hamstring Stretch", "Deep Squat"])
        if names != Set(everyDay.stretches.map(\.name)) {
            errors.append("the daily stretch should hold every old stretch, with Hamstring Stretch for Half Split Stretch, and Deep Squat")
        }
        for stretch in rotation.flatMap(\.stretches) {
            if !StretchTime.isStretchExercise(stretch.name) { errors.append("\(stretch.name) should count as a stretch") }
            if AgilityHevy.test(named: stretch.name) != nil { errors.append("\(stretch.name) must not read as an AGI test") }
        }
        if Set(rotation.map(\.id)).count != rotation.count { errors.append("stretch day ids should be unique") }

        func timed(_ seconds: Double, type: String = "normal") -> HevySet {
            HevySet(type: type, reps: nil, weightKg: nil, rpe: nil, durationSec: seconds)
        }
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let couch = Stretch(name: "Couch Stretch", sets: 5, perSide: true)
        let frog = Stretch(name: "Frog Stretch", sets: 3, perSide: false)
        let session = HevyWorkout(id: "s", title: "Evening Stretch", start: now, end: now, exercises: [
            HevyExercise(title: "Couch Stretch (Bodyweight)", sets: [timed(60), timed(60), timed(60), timed(60), timed(60), timed(30, type: "warmup")]),
            HevyExercise(title: "Frog Stretch", sets: [timed(180), timed(60)]),
        ])
        if setsDone(couch, workouts: [session]) != 2 {
            errors.append("5 minutes of a per-side stretch should be 2 sets, without warm-ups")
        }
        if setsDone(frog, workouts: [session]) != 3 {
            errors.append("a stretch's sets should stop at its target")
        }
        if setsDone(couch, workouts: []) != 0 { errors.append("no workouts should be 0 sets") }
        if couch.label(done: 2) != "[2/5 × 60s/side]" || frog.label(done: 0) != "[0/3 × 60s]" {
            errors.append("stretch rows should show sets and time, got \(couch.label(done: 2))")
        }

        func record(_ dayKey: String, _ id: String, _ status: QuestStatus) -> QuestDayRecord {
            QuestDayRecord(dayKey: dayKey, mode: .performanceTraining, trainingBand: .green, noGym: false, splitDay: nil,
                           generatedBy: "mock", missedRequired: false, quests: [
                QuestRecord(title: DailyStretch.title, kind: .daily, stat: .AGI, method: .hevySets,
                            params: [DailyStretch.dayParam: .string(id)], target: 20, done: 20, unit: "min", status: status),
            ])
        }
        // The same routine every day, whatever was done or missed before.
        let days = [today(history: [], dayKey: "2026-11-05"), today(history: [record("2026-11-04", "daily_all", .completed)], dayKey: "2026-11-05"),
                    today(history: [record("2026-11-04", "daily_all", .failed)], dayKey: "2026-11-05")]
        if days.contains(where: { $0 != everyDay }) {
            errors.append("stretching should be the same routine every day")
        }
        return errors
    }
}
