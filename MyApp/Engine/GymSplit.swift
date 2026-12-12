import Foundation

/// A 5-day split: upper, lower, upper, lower, then an arms day. The player's own split of 2026-12-11.
/// Sets: 2 for each exercise; 1 for the cable lateral raise and cable curl on Lower Day and the farmer's walk on Arms Day.
/// The player can change the sets and mark a row optional in the app (`SplitEdit`).
/// Each day leads with its heavy lift: bench press, squat, overhead press, deadlift, then max-effort pull-ups on Arms Day.
/// Pull-ups, the main goal (20 strict reps), come 3 times, each with its own job: volume on Bench Day,
/// weighted strength on Press Day, and a max-effort set on Arms Day.
/// Dumbbell lateral raises come on 4 days and curls on 3. Dead hangs come on Bench, Press, and Arms Day;
/// the farmer's walk on Squat, Press, Lower, and Arms Day. Hip adduction comes every day, abduction on the leg days.
/// Rows with one Hevy name and another equipment ("Lateral Raise (Cable)") carry `equipment`, so Hevy keeps them apart.
/// Handstand push-ups are an optional row, done at home on a good day: one per day at most.
/// Support exercises score no STR target; their `target` names the muscle.
/// Arms Day has no pressing, so it does not tire the chest before the next Bench Day.
/// Days run in order. A day moves on only after one of its lifts is done, so a missed day comes back next.
enum GymSplit {
    static let name = "5-day upper/lower + arms"

    enum Role: String, Codable, Equatable {
        /// The day's heavy lift: one top set at RPE 8, then back-off sets.
        case main
        /// A main lift on its light day: under 80% of the best e1RM, more than 6 reps.
        case light
        /// Double progression in its rep range.
        case accessory
    }

    struct Exercise: Codable, Equatable {
        /// Hevy name without equipment, as the Hevy check compares it.
        var exercise: String
        /// Other Hevy names that count as this exercise.
        var aliases: [String]
        var role: Role
        var sets: Int
        var minReps: Int
        var maxReps: Int
        /// Timed holds and carries: seconds per set instead of reps.
        var secondsPerSet: Double? = nil
        /// The STR target this exercise trains.
        var target: String
        /// An optional row: the player may skip it, and skipping it never misses the day.
        var optional = false
        /// How to run this exercise today, for the generator and the player. Nil when the role says enough.
        var note: String? = nil
        /// A support exercise: it trains what the running and the shoulders need, but no STR target.
        /// Its `target` names the muscle instead.
        var support = false
        /// A goal the player added (see `CustomStrengthGoal`). Its `target` is the goal's STR target.
        var custom = false
        /// Hevy's equipment in brackets ("Cable" for "Lateral Raise (Cable)"), when the row needs that one exercise.
        /// Two rows of one day can share a Hevy name ("Lateral Raise" and "Cable Lateral Raise"): this keeps them apart.
        var equipment: String? = nil

        /// The name the player sees and edits: "Cable Lateral Raise".
        var shownName: String { equipment.map { "\($0) \(exercise)" } ?? exercise }
        /// The row's Hevy key: "lateral raise", or "lateral raise (cable)" with an equipment.
        var key: String { GymSplit.rowKey(exercise: exercise, equipment: equipment) }

        /// The muscle group. Hevy sets of another split exercise of the same group count for this row (`standIn`).
        var muscle: String? { GymSplit.muscle(of: exercise) }

        /// The hip rows sit outside the day limit, so a goal never needs their place and never takes it.
        var isHipRow: Bool { support && GymSplit.hipRows.contains { $0.exercise == exercise } }
    }

    struct Day: Codable, Equatable {
        var id: String
        /// Shown in `[Daily Quest: {name} has arrived.]`.
        var name: String
        var focus: String
        var lowerBody: Bool
        var exercises: [Exercise]
    }

    private static func lift(_ exercise: String, _ role: Role, _ sets: Int, _ reps: ClosedRange<Int>, target: String, aliases: [String], optional: Bool = false, note: String? = nil) -> Exercise {
        Exercise(exercise: exercise, aliases: aliases, role: role, sets: sets, minReps: reps.lowerBound, maxReps: reps.upperBound, target: target, optional: optional, note: note)
    }

    /// A support exercise in double progression. The name is Hevy's, without equipment, so the Hevy check finds it.
    /// `equipment` is Hevy's word in brackets ("Cable" for "Lateral Raise (Cable)"), for a row that needs that one.
    private static func support(_ exercise: String, _ sets: Int, _ reps: ClosedRange<Int>, muscle: String, aliases: [String] = [], equipment: String? = nil, note: String? = nil) -> Exercise {
        Exercise(exercise: exercise, aliases: equipment == nil ? aliases : [], role: .accessory, sets: sets, minReps: reps.lowerBound, maxReps: reps.upperBound,
                 target: muscle, note: note, support: true, equipment: equipment)
    }

    /// Knee-flexion hamstring work, on both lower days.
    static let legCurl = support("Lying Leg Curl", 2, 8...12, muscle: "Hamstrings", aliases: ["lying leg curl", "leg curl", "nordic hamstring curl", "nordic curl"],
                                 note: "Knee-flexion hamstring work, which the hinge lifts miss. Runners need it to protect the hamstrings.")

    /// Inner and outer hip, after the rest of the leg work. Adduction comes every day.
    static let hipRows = [
        support("Hip Adduction", 2, 10...15, muscle: "Adductors", aliases: ["hip adduction"],
                note: "Inner hip. Light and controlled, 2-3 reps in reserve."),
        support("Hip Abduction", 2, 10...15, muscle: "Abductors", aliases: ["hip abduction"],
                note: "Outer hip, which keeps the knees and pelvis steady on the run. Light and controlled, 2-3 reps in reserve."),
    ]

    private static func hold(_ exercise: String, _ sets: Int, seconds: Double, target: String, aliases: [String]) -> Exercise {
        Exercise(exercise: exercise, aliases: aliases, role: .accessory, sets: sets, minReps: 0, maxReps: 0, secondsPerSet: seconds, target: target)
    }

    /// A timed support exercise: seconds per set, no STR target.
    private static func supportHold(_ exercise: String, _ sets: Int, seconds: Double, muscle: String, aliases: [String], note: String) -> Exercise {
        Exercise(exercise: exercise, aliases: aliases, role: .accessory, sets: sets, minReps: 0, maxReps: 0, secondsPerSet: seconds, target: muscle, note: note, support: true)
    }

    // The rows every day shares. Names are Hevy's, so the routine finds each exercise.
    private static let lateralRaise = lift("Lateral Raise", .accessory, 2, 8...12, target: "Lateral raise", aliases: StrengthLevel.lateralRaise.aliases)
    private static let cableLateral = { (sets: Int) in support("Lateral Raise", sets, 10...15, muscle: "Side delts", equipment: "Cable",
                                                               note: "Cable lateral raise. Constant tension at the bottom, where dumbbells go slack.") }
    private static let curl = lift("Bicep Curl", .accessory, 2, 8...12, target: "Dumbbell curl", aliases: StrengthLevel.curl.aliases)
    private static let cableCurl = { (sets: Int) in support("Bicep Curl", sets, 10...15, muscle: "Biceps", equipment: "Cable",
                                                            note: "Cable curl. Elbows still, a squeeze at the top.") }
    private static let deadHang = hold("Dead Hang", 2, seconds: 60, target: "Dead hang", aliases: StrengthLevel.hangAliases)
    // Hevy logs the walk as distance: each distance set fills one 60 s set.
    private static let farmersWalk = { (sets: Int) in hold("Farmers Walk", sets, seconds: 60, target: "Farmer's carry", aliases: StrengthLevel.farmerAliases) }

    static let bench = Day(id: "bench", name: "Bench Day", focus: "Upper body: chest, back, side delts, biceps, triceps", lowerBody: false, exercises: [
        lift("Bench Press", .main, 2, 5...8, target: "Bench press", aliases: StrengthLevel.bench.aliases,
             note: "One top set at about RPE 8, then a back-off set."),
        lift("Bent Over Row", .accessory, 2, 5...8, target: "Barbell row", aliases: StrengthLevel.row.aliases),
        lift("Pull Up", .accessory, 2, 3...10, target: "Pull-ups", aliases: StrengthLevel.pullUps.aliases, note: pullUpVolume),
        lateralRaise,
        cableLateral(2),
        curl,
        support("Seated Incline Curl", 2, 8...12, muscle: "Biceps", aliases: ["seated incline curl", "incline dumbbell curl", "incline curl"],
                note: "Incline dumbbell curl. The long head of the biceps, stretched at the bottom."),
        cableCurl(2),
        support("Triceps Pushdown", 2, 10...15, muscle: "Triceps", aliases: ["triceps pushdown", "tricep pushdown"]),
        support("Overhead Triceps Extension", 2, 10...15, muscle: "Triceps", aliases: ["overhead triceps extension", "overhead tricep extension"],
                note: "Cable, overhead. The long head of the triceps."),
        hipRows[0],
        deadHang,
    ])

    static let squat = Day(id: "squat", name: "Squat Day", focus: "Lower body: squat, quads, hamstrings, hips, side delts, grip, and core", lowerBody: true, exercises: [
        lift("Squat", .main, 2, 1...5, target: "Squat", aliases: StrengthLevel.squat.aliases),
        // Sets count both legs: 1 per leg.
        lift("Bulgarian Split Squat", .accessory, 2, 8...12, target: "Bulgarian split squat", aliases: StrengthLevel.bulgarianSplitSquat.aliases),
        support("Leg Extension", 2, 10...15, muscle: "Quads", aliases: ["leg extension"]),
        support("Romanian Deadlift", 2, 6...10, muscle: "Hamstrings", aliases: ["romanian deadlift", "rdl"],
                note: "Hinge with soft knees until the hamstrings stretch. 2 reps in reserve."),
        legCurl,
        support("Seated Leg Curl", 2, 8...12, muscle: "Hamstrings", aliases: ["seated leg curl"]),
    ] + hipRows + [
        lateralRaise,
        farmersWalk(2),
        support("Hanging Knee Raise", 2, 10...15, muscle: "Abs", aliases: ["hanging knee raise", "knee raise"]),
        supportHold("Plank", 2, seconds: 30, muscle: "Abs", aliases: ["plank", "weighted plank"],
                    note: "Weighted plank: a plate on your back. Hold each set to failure; 30 s or more fills the set."),
    ])

    static let press = Day(id: "press", name: "Press Day", focus: "Upper body: shoulders, back, biceps, triceps, grip, and core", lowerBody: false, exercises: [
        lift("Overhead Press", .main, 2, 1...5, target: "Overhead press", aliases: StrengthLevel.overheadPress.aliases),
        lift("Pull Up", .main, 2, 3...5, target: "Pull-ups", aliases: StrengthLevel.pullUps.aliases, note: pullUpStrength),
        support("Neutral Grip Pull Up", 2, 5...10, muscle: "Back", aliases: ["neutral grip pull up", "neutral grip pullup"],
                note: "Palms facing each other. Bodyweight, stop 2 reps short of failure."),
        support("Chest Supported Incline Row", 2, 8...12, muscle: "Back", aliases: ["chest supported incline row", "chest supported row"],
                note: "Chest on an incline bench, so the lower back rests."),
        lateralRaise,
        support("Single Arm Lateral Raise", 2, 10...15, muscle: "Side delts", aliases: ["single arm lateral raise", "lean away lateral raise"],
                note: "Lean-away cable lateral raise: hold the post and lean out, one arm at a time."),
        curl,
        support("Hammer Curl", 2, 8...12, muscle: "Biceps", aliases: ["hammer curl"]),
        support("Skullcrusher", 2, 8...12, muscle: "Triceps", aliases: ["skullcrusher", "skull crusher", "lying triceps extension"],
                note: "Triceps long head, the biggest part of the upper arm. EZ bar or dumbbells, elbows still."),
        support("Cross Body Cable Extension", 2, 10...15, muscle: "Triceps", aliases: ["cross body cable extension", "cross body triceps extension"],
                note: "One arm at a time, the cable across the body."),
        deadHang,
        farmersWalk(2),
        support("Ab Wheel", 2, 8...12, muscle: "Abs", aliases: ["ab wheel", "ab wheel rollout"]),
        // Optional and last: done at home if there is time.
        lift("Handstand Push Up", .accessory, 2, 1...5, target: "Handstand push-ups", aliases: StrengthLevel.handstandPushUps.aliases, optional: true,
             note: "Optional. Do them at home if you have time. Skipping them never misses the day."),
    ])

    /// Was Deadlift Day. The id stays "deadlift", so the saved days and goals still find it.
    static let deadlift = Day(id: "deadlift", name: "Lower Day", focus: "Lower body: deadlift, quads, hamstrings, hips, plus upper chest, side delts, and grip", lowerBody: true, exercises: [
        // The heavy hinge first, while fresh.
        lift("Deadlift", .main, 2, 3...5, target: StrengthLevel.deadlift.category, aliases: StrengthLevel.deadlift.aliases,
             note: "Conventional deadlift. One top set at about RPE 8, then a back-off set. Brace hard; stop before form breaks."),
        support("Incline Bench Press", 2, 8...12, muscle: "Chest", aliases: ["incline bench press", "incline dumbbell press"],
                note: "Dumbbells, 30-45° incline. Upper chest, which the flat bench misses. 1-2 reps in reserve."),
        support("Hack Squat", 2, 8...12, muscle: "Quads", aliases: ["hack squat"]),
        support("Leg Press", 2, 10...15, muscle: "Quads", aliases: ["leg press"]),
        support("Leg Extension", 2, 10...15, muscle: "Quads", aliases: ["leg extension"]),
        support("Walking Lunge", 2, 10...12, muscle: "Quads", aliases: ["walking lunge", "walking lunges"], note: "10-12 reps each leg."),
        legCurl,
    ] + hipRows + [
        lateralRaise,
        cableLateral(1),
        cableCurl(1),
        farmersWalk(2),
        support("Cable Crunch", 2, 10...15, muscle: "Abs", aliases: ["cable crunch"]),
    ])

    static let arms = Day(id: "arms", name: "Arms Day", focus: "Pull-ups first while fresh, then side delts, arms, grip, and core. No pressing", lowerBody: false, exercises: [
        lift("Pull Up", .accessory, 2, 3...20, target: "Pull-ups", aliases: StrengthLevel.pullUps.aliases, note: pullUpMax),
        support("Chin Up", 2, 5...12, muscle: "Back", aliases: ["chin up", "chin ups", "chinup"]),
        support("Lateral Raise", 2, 10...15, muscle: "Side delts", equipment: "Machine", note: "Machine lateral raise."),
        curl,
        support("Preacher Curl", 2, 8...12, muscle: "Biceps", aliases: ["preacher curl"]),
        support("Triceps Rope Pushdown", 2, 10...15, muscle: "Triceps", aliases: ["triceps rope pushdown", "rope pushdown"]),
        support("Single Arm Triceps Extension", 2, 10...15, muscle: "Triceps", aliases: ["single arm triceps extension", "single arm overhead extension"],
                note: "One dumbbell overhead, one arm at a time."),
        hipRows[0],
        deadHang,
        farmersWalk(1),
        lift("Toes To Bar", .accessory, 2, 5...10, target: "Toes-to-bar", aliases: StrengthLevel.toesToBar.aliases),
        supportHold("Suitcase Carry", 2, seconds: 60, muscle: "Abs", aliases: ["suitcase carry"],
                    note: "One heavy dumbbell, 30-40 s each side. One set is both sides."),
    ])

    // Three pull-up sessions, three jobs: volume, weighted strength, and a max-effort set.
    static let pullUpVolume = "Volume: strict sets, each stopped about 3 reps short of failure. Add 1 rep to every set each week. Never to failure today."
    static let pullUpStrength = "Weighted strength: add weight with a belt or a dumbbell so the top set of 5 is about RPE 8. Under 8 strict bodyweight reps, do bodyweight sets of 3-5 instead."
    static let pullUpMax = "Max effort: first set as many strict reps as you can, stopping 1 rep short of failure. Then 1 set at about 60% of that number. The first set shows your progress to 20."

    /// The most sets one lift holds in a day: 3 for every lift, 4 for pull-ups, the main goal.
    /// The split, the planner's plans, and a day that is already saved all keep to it.
    static let maxSetsPerLift = 3
    static let maxPullUpSets = 4

    static func maxSets(for exercise: String) -> Int {
        StrengthLevel.pullUps.aliases.contains(StrengthLevel.normalizedName(exercise)) ? maxPullUpSets : maxSetsPerLift
    }

    /// Cuts each open lift row that asks for more sets down to the limit: a plan the planner wrote, or a day saved
    /// before the limit. On a split day the limit is the split's own sets, with the player's edits. A finished row
    /// stays as it is. A timed row keeps its seconds per set. An open row of the split day also takes the split's
    /// optional mark, so a row the player marked optional never misses the day.
    static func cappingSets(_ bundle: QuestBundle, day: Day? = nil) -> QuestBundle {
        var copy = bundle
        for index in copy.quests.indices {
            let quest = copy.quests[index]
            // Burpees for the run are a rep total, not a lift: the set cap would cut the reps down.
            guard quest.verification.method == .hevySets, quest.id != DailyStretch.questId, quest.status != .completed,
                  !RunBurpees.isBurpeeRow(quest), let sets = quest.verification.params["sets"]?.doubleValue, sets > 0 else { continue }
            let planned = day.flatMap { exercise(of: quest, in: $0) }
            if let planned, quest.kind == .daily || quest.kind == .optional {
                copy.quests[index].kind = planned.optional ? .optional : .daily
            }
            let limit = Double(planned?.sets ?? maxSets(for: quest.verification.params["exercise"]?.stringValue ?? quest.title))
            guard sets > limit else { continue }
            copy.quests[index] = withSets(copy.quests[index], Int(limit))
        }
        return copy
    }

    /// The row with a new number of sets. The seconds of a timed row and the title follow.
    static func withSets(_ quest: Quest, _ count: Int) -> Quest {
        guard let sets = quest.verification.params["sets"]?.doubleValue, sets > 0 else { return quest }
        let limit = Double(count)
        var row = quest
        row.verification.params["sets"] = .number(limit)
        if let seconds = quest.verification.params["minDurationSec"]?.doubleValue {
            row.verification.params["minDurationSec"] = .number(seconds / sets * limit)
        }
        row.progress.target = quest.progress.target / sets * limit
        row.progress.current = min(quest.progress.current, row.progress.target)
        for mark in ["×", "x"] {
            if let range = row.title.range(of: "\(Int(sets))\(mark)") {
                row.title.replaceSubrange(range, with: "\(count)\(mark)")
                break
            }
        }
        return row
    }

    /// Puts an edit on today's open rows of that exercise: the sets the split now asks, and the optional mark.
    /// A finished row stays as it is.
    static func applyingEdit(_ bundle: QuestBundle, day: Day, exercise name: String) -> QuestBundle {
        guard let planned = day.exercises.first(where: { StrengthLevel.normalizedName($0.shownName) == StrengthLevel.normalizedName(name) }) else { return bundle }
        var copy = bundle
        for index in copy.quests.indices {
            let quest = copy.quests[index]
            guard quest.verification.method == .hevySets, quest.id != DailyStretch.questId, quest.status != .completed,
                  quest.kind == .daily || quest.kind == .optional, exercise(of: quest, in: day) == planned else { continue }
            var row = withSets(quest, planned.sets)
            row.kind = planned.optional ? .optional : .daily
            copy.quests[index] = row
        }
        return copy
    }

    /// The player's top focus right now. Each is trained 3 times a rotation, and is never dropped for time.
    /// Pull-ups lead: 20 strict reps is the main goal.
    static let focusTargets = ["Pull-ups", "Lateral raise", "Dumbbell curl"]
    /// At most this many lifts a day, not counting the hip rows, so a day with two 10Ks still fits the quest limits.
    /// Press Day is the fullest day: 13 lifts and the optional handstand push-ups.
    static let maxExercisesPerDay = 14
    private static func countedRows(_ exercises: [Exercise]) -> Int {
        exercises.filter { !$0.isHipRow }.count
    }

    /// Upper and lower alternate, so lifting on back-to-back days never puts two leg days together.
    /// Arms Day ends the rotation: it is upper body with no pressing, so the next Bench Day starts fresh.
    static let rotation = [bench, squat, press, deadlift, arms]

    /// A day saved before a rename still has its old name: Deadlift Day is Lower Day now.
    static let oldNames = ["Deadlift Day": "deadlift"]

    static func day(named name: String) -> Day? {
        rotation.first { $0.name == name } ?? oldNames[name].flatMap { day(id: $0) }
    }

    // MARK: - Muscle groups

    /// Each split exercise by muscle group, with its other names. Hevy sets of one exercise of a group count for a row
    /// of another exercise of the same group, when that exercise has no row of its own today (see `HevySetsVerifier`).
    static let muscleGroups: [(muscle: String, names: [String])] = [
        ("Chest", ["bench press", "incline bench press", "incline dumbbell press"] + StrengthLevel.dips.aliases),
        ("Back", StrengthLevel.row.aliases + StrengthLevel.pullUps.aliases
            + ["neutral grip pull up", "neutral grip pullup", "chest supported incline row", "chest supported row", "chin up", "chin ups", "chinup"]),
        ("Shoulders", StrengthLevel.overheadPress.aliases + StrengthLevel.lateralRaise.aliases + StrengthLevel.handstandPushUps.aliases
            + ["face pull", "single arm lateral raise", "lean away lateral raise"]),
        ("Biceps", StrengthLevel.curl.aliases + ["seated incline curl", "incline dumbbell curl", "incline curl", "hammer curl", "preacher curl"]),
        ("Triceps", ["skullcrusher", "skull crusher", "lying triceps extension", "triceps pushdown", "tricep pushdown", "overhead triceps extension",
                     "overhead tricep extension", "cross body cable extension", "cross body triceps extension", "triceps rope pushdown", "rope pushdown",
                     "single arm triceps extension", "single arm overhead extension"]),
        ("Quads", StrengthLevel.squat.aliases + StrengthLevel.bulgarianSplitSquat.aliases + StrengthLevel.pistolAliases
            + ["leg extension", "hack squat", "leg press", "walking lunge", "walking lunges"]),
        ("Posterior chain", StrengthLevel.deadlift.aliases),
        ("Hamstrings", ["romanian deadlift", "rdl", "lying leg curl", "seated leg curl", "leg curl", "nordic hamstring curl", "nordic curl"]),
        ("Calves", ["standing calf raise", "calf raise", "seated calf raise"]),
        ("Adductors", ["hip adduction"]),
        ("Abductors", ["hip abduction"]),
        ("Grip", StrengthLevel.hangAliases + StrengthLevel.farmerAliases),
        ("Abs", StrengthLevel.toesToBar.aliases + ["hanging knee raise", "knee raise", "plank", "weighted plank", "ab wheel", "ab wheel rollout",
                                                   "cable crunch", "suitcase carry"]),
    ]

    /// The muscle group of an exercise name, with or without the equipment. Nil for a name outside the split.
    static func muscle(of name: String) -> String? {
        let key = StrengthLevel.normalizedName(name)
        return muscleGroups.first { $0.names.contains(key) }?.muscle
    }

    // MARK: - The player's edits

    /// The player's change to one exercise of one day: its sets, and whether it is optional. Nil keeps the split's own.
    struct SplitEdit: Codable, Equatable {
        var sets: Int?
        var optional: Bool?
    }

    static func editKey(day: String, exercise: String) -> String { "\(day)|\(StrengthLevel.normalizedName(exercise))" }

    /// The Hevy key of a row: the name without equipment, then the equipment in brackets when the row asks one.
    static func rowKey(exercise: String, equipment: String?) -> String {
        StrengthLevel.normalizedName(exercise) + (equipment.map { " (\($0.lowercased()))" } ?? "")
    }

    static func rowKey(of quest: Quest) -> String {
        rowKey(exercise: quest.verification.params["exercise"]?.stringValue ?? quest.title, equipment: quest.verification.params["equipment"]?.stringValue)
    }

    /// The sets the editor offers for an exercise: 1 up to the set limit.
    static func setRange(for exercise: String) -> ClosedRange<Int> { 1...maxSets(for: exercise) }

    /// The day with the player's edits on its exercises. An edit of an exercise that left the day does nothing.
    static func editing(_ day: Day, _ edits: [String: SplitEdit]) -> Day {
        guard !edits.isEmpty else { return day }
        var copy = day
        for index in copy.exercises.indices {
            guard let edit = edits[editKey(day: day.id, exercise: copy.exercises[index].shownName)] else { continue }
            if let sets = edit.sets { copy.exercises[index].sets = min(max(sets, 1), maxSets(for: copy.exercises[index].exercise)) }
            if let optional = edit.optional { copy.exercises[index].optional = optional }
        }
        return copy
    }

    /// The split day of a bundle, with the player's goals and edits. Nil when the header names no split day.
    static func plannedDay(of bundle: QuestBundle, goals: [CustomStrengthGoal], edits: [String: SplitEdit]) -> Day? {
        day(named: bundle.headerLine).map { editing(adding(goals, to: $0), edits) }
    }

    /// The split exercise that a lift row trains, by the row's exercise name.
    static func exercise(of quest: Quest, in day: Day) -> Exercise? {
        let name = StrengthLevel.normalizedName(quest.verification.params["exercise"]?.stringValue ?? quest.title)
        let equipment = quest.verification.params["equipment"]?.stringValue?.lowercased()
        return day.exercises.first { $0.equipment?.lowercased() == equipment && names(of: $0).contains(name) }
    }

    static func day(id: String) -> Day? {
        rotation.first { $0.id == id }
    }

    /// The next day in the rotation after the newest past day whose lifts were started, with the player's own goals on it.
    /// A split day the player skipped counts like a done day here, so the split moves past it.
    /// `history` is newest first. With no lifting yet, the split starts at Bench Day.
    static func today(history: [QuestDayRecord], dayKey: String, goals: [CustomStrengthGoal] = [], edits: [String: SplitEdit] = [:]) -> Day {
        // A skip is written on the newest past record, after that record's own day, so it comes first.
        let last = history.lazy.filter { $0.dayKey < dayKey }.compactMap { $0.skippedSplitDay ?? doneSplitDay($0) }.first
        guard let last, let index = rotation.firstIndex(where: { $0.id == last }) else { return editing(adding(goals, to: rotation[0]), edits) }
        return editing(adding(goals, to: rotation[(index + 1) % rotation.count]), edits)
    }

    /// The split day this record trained: it has a split day and one of its lifts is done.
    private static func doneSplitDay(_ record: QuestDayRecord) -> String? {
        record.quests.contains { $0.stat == .STR && $0.status == .completed } ? record.splitDay : nil
    }

    // MARK: - Custom goals

    /// The rotation with the player's own goals on their days.
    static func rotation(with goals: [CustomStrengthGoal], edits: [String: SplitEdit] = [:]) -> [Day] {
        rotation.map { editing(adding(goals, to: $0), edits) }
    }

    /// Puts each custom goal of this day on it, oldest goal first, as a scored STR exercise.
    ///
    /// Full-day rule: a day holds at most `maxExercisesPerDay` exercises besides its hip rows, so the day fits the quest limits
    /// (`QuestSafety.maxQuests`, `MorningConstraints.maxRequiredQuests`). A goal takes a free place first, before
    /// the optional row. On a full day, it takes the place of a support exercise: the one with the same name, else the
    /// last support exercise still on the day. A goal never cuts a scored STR target, a focus target, an optional row,
    /// or another custom goal. A day with no free place and no support exercise left has no room:
    /// `StatTargets.add` refuses the goal and the sheet tells the player. Today every day is full, so the room is
    /// Squat Day 2, Lower Day 5, Arms Day 1, Bench Day 0, and Press Day 0.
    static func adding(_ goals: [CustomStrengthGoal], to day: Day) -> Day {
        var copy = day
        for goal in goals where goal.day == day.id {
            let row = exercise(for: goal)
            // A goal named like a support exercise of the day always takes its place, so the day never holds it twice.
            if let index = copy.exercises.firstIndex(where: { $0.support && names(of: $0).contains(goal.alias) }) {
                copy.exercises[index] = row
            } else if countedRows(copy.exercises) < maxExercisesPerDay {
                copy.exercises.insert(row, at: copy.exercises.firstIndex(where: \.optional) ?? copy.exercises.count)
            } else if let index = copy.exercises.lastIndex(where: { $0.support && !$0.isHipRow }) {
                copy.exercises[index] = row
            }
            // Else the day has no room. `StatTargets.add` never saves such a goal, so the day stays as it is.
        }
        return copy
    }

    /// The support exercise that a new goal would cut from its day. Nil when it takes a free place or the day has no room.
    static func replaced(by goal: CustomStrengthGoal, goals: [CustomStrengthGoal]) -> Exercise? {
        guard let splitDay = Self.day(id: goal.day) else { return nil }
        let before = adding(goals, to: splitDay).exercises
        let after = adding(goals + [goal], to: splitDay).exercises
        return before.first { old in old.support && !after.contains(old) }
    }

    /// How many more custom goals the day can take: free places plus support exercises still on it.
    static func room(on day: Day, goals: [CustomStrengthGoal]) -> Int {
        let adapted = adding(goals, to: day)
        return max(0, maxExercisesPerDay - countedRows(adapted.exercises)) + adapted.exercises.filter { $0.support && !$0.isHipRow }.count
    }

    /// "Auto": the upper-body or lower-body day with the most room, the first in the rotation on a tie. Nil when none has room.
    static func autoDay(lowerBody: Bool, goals: [CustomStrengthGoal]) -> Day? {
        rotation.enumerated()
            .filter { $0.element.lowerBody == lowerBody && room(on: $0.element, goals: goals) > 0 }
            .min { lhs, rhs in
                let left = room(on: lhs.element, goals: goals), right = room(on: rhs.element, goals: goals)
                return left != right ? left > right : lhs.offset < rhs.offset
            }?.element
    }

    /// The split row of a custom goal: an accessory that trains toward the goal.
    /// Weight × reps: 2 sets in double progression from the goal's reps up to 4 more.
    /// Reps: a max-effort set, then a set at about 60%. Holds: 2 holds at half the goal time.
    static func exercise(for goal: CustomStrengthGoal) -> Exercise {
        let name = goal.exercise
        switch goal.kind {
        case .weightReps:
            let low = min(max(goal.targetReps, 1), 20)
            return Exercise(exercise: name, aliases: [goal.alias], role: .accessory, sets: 2, minReps: low, maxReps: low + 4, target: goal.category,
                            note: "Your goal: \(goal.goal). Double progression: add reps until every set reaches \(low + 4), then add the smallest weight step and go back to \(low).",
                            custom: true)
        case .reps:
            let target = max(goal.targetReps, 1)
            return Exercise(exercise: name, aliases: [goal.alias], role: .accessory, sets: 2, minReps: max(1, target / 4), maxReps: target, target: goal.category,
                            note: "Your goal: \(goal.goal). First set as many strict reps as you can, stopping 1 rep short of failure. Then 1 set at about 60% of that number.",
                            custom: true)
        case .hold:
            let seconds = min(goal.targetSeconds, max(10, (goal.targetSeconds / 2).rounded()))
            return Exercise(exercise: name, aliases: [goal.alias], role: .accessory, sets: 2, minReps: 0, maxReps: 0, secondsPerSet: seconds, target: goal.category,
                            note: "Your goal: \(goal.goal). Hold 2 sets of \(Int(seconds)) sec. Add 5 sec to each set once both feel easy.",
                            custom: true)
        }
    }

    private static func names(of exercise: Exercise) -> Set<String> {
        Set(([exercise.exercise] + exercise.aliases).map { StrengthLevel.normalizedName($0) })
    }

    /// The newest day each split day was done, by name, so the generator sees how the rotation went.
    static func lastDone(history: [QuestDayRecord]) -> [String: String] {
        var dates: [String: String] = [:]
        for record in history.reversed() {
            guard let id = record.splitDay, let day = day(id: id),
                  record.quests.contains(where: { $0.stat == .STR && $0.status == .completed }) else { continue }
            dates[day.name] = record.dayKey
        }
        return dates
    }

    /// Swaps the catalog's strength rows for the split day's exercises, without loads.
    /// The generator writes the loads; this is the plan when it is offline. Yellow and red take one set off each main lift.
    static func apply(_ day: Day, to bundle: QuestBundle, now: Date) -> QuestBundle {
        // Optional lift rows (pistol squats) are the split's too, so a second pass does not repeat them.
        func isLift(_ quest: Quest) -> Bool {
            TrainingDay.isStrength(quest) && quest.id != DailyStretch.questId && (quest.kind == .daily || quest.kind == .optional)
        }
        guard bundle.mode == .performanceTraining, bundle.quests.contains(where: { isLift($0) && $0.kind == .daily }) else { return bundle }
        var copy = bundle
        copy.headerLine = day.name
        copy.quests.removeAll(where: isLift)
        let rows = day.exercises.map { quest(for: $0, dayKey: bundle.dayKey, now: now) }
        let insertAt = copy.quests.lastIndex { $0.kind == .daily }.map { $0 + 1 } ?? copy.quests.count
        copy.quests.insert(contentsOf: rows, at: insertAt)
        return copy
    }

    /// Takes a row the split no longer has off a day that was saved before the split changed.
    /// The light squat left Deadlift Day, which is Lower Day now; a saved day still had its row.
    /// A row with sets done stays. A saved day under the old name gets the new name.
    static func withoutOldRows(_ bundle: QuestBundle) -> QuestBundle {
        guard bundle.headerLine == deadlift.name || oldNames[bundle.headerLine] == deadlift.id else { return bundle }
        var copy = bundle
        copy.headerLine = deadlift.name
        // The planner writes its own ids and names ("Squat (Barbell)"), so the exercise decides, not the id.
        let gone = Set((StrengthLevel.squat.aliases + ["Squat"]).map(StrengthLevel.normalizedName))
        copy.quests.removeAll {
            guard $0.verification.method == .hevySets, !$0.id.hasSuffix("_goal"),
                  let exercise = $0.verification.params["exercise"]?.stringValue else { return false }
            return gone.contains(StrengthLevel.normalizedName(exercise)) && $0.status == .pending && $0.progress.current == 0 && $0.evidence.isEmpty
        }
        return copy
    }

    /// The split's sets and reps, with no weight: the player picks the weight in the gym. Readiness does not change it.
    static func quest(for exercise: Exercise, dayKey: String, now: Date) -> Quest {
        let sets = exercise.sets
        var params: [String: JSONValue] = ["exercise": .string(exercise.exercise), "sets": .number(Double(sets))]
        if let equipment = exercise.equipment { params["equipment"] = .string(equipment) }
        let title: String
        let progress: QuestProgress
        if let seconds = exercise.secondsPerSet {
            params["minDurationSec"] = .number(seconds * Double(sets))
            title = "\(exercise.shownName) \(sets)×\(Int(seconds))s"
            progress = QuestProgress(current: 0, target: seconds * Double(sets) / 60, unit: "min")
        } else {
            params["minReps"] = .number(Double(exercise.minReps))
            let reps = exercise.minReps == exercise.maxReps ? "\(exercise.minReps)" : "\(exercise.minReps)-\(exercise.maxReps)"
            title = "\(exercise.shownName) \(sets)×\(reps)"
            progress = QuestProgress(current: 0, target: Double(sets), unit: "sets")
        }
        let slug = exercise.shownName.lowercased().replacingOccurrences(of: " ", with: "_")
        return Quest(
            // A goal's row has its own ending: a goal named "Squat Light" would else share the light squat's id.
            id: "q_\(dayKey)_\(slug)\(exercise.role == .light ? "_light" : "")\(exercise.custom ? "_goal" : "")",
            title: title,
            kind: exercise.optional ? .optional : .daily,
            stat: .STR,
            verification: VerificationSpec(method: .hevySets, params: params),
            deadline: QuestDay.endOfDay(now),
            difficulty: exercise.role == .main ? .hard : .normal,
            mode: .performanceTraining,
            progress: progress,
            status: .pending,
            evidence: [],
            assignedAt: now
        )
    }

    // MARK: - Self-check (runs in DEBUG at launch)

    static func check() -> [String] {
        var errors: [String] = []
        guard let now = QuestDay.date(from: "2026-10-05") else { return ["quest day failed to parse"] }
        // A Deadlift Day saved before the light squat left the split loses that row; a row with sets done stays.
        let deadliftDay = apply(deadlift, to: FallbackCatalog.bundled().makeBundle(mode: .performanceTraining, band: .green, dayKey: "2026-10-05", now: now), now: now)
        var oldRow = quest(for: lift("Squat", .light, 3, 8...8, target: "Squat", aliases: []), dayKey: "2026-10-05", now: now)
        var saved = deadliftDay
        saved.quests.append(oldRow)
        if withoutOldRows(saved).quests != deadliftDay.quests {
            errors.append("a saved Deadlift Day should lose the old light squat row")
        }
        var planned = oldRow
        planned.id = "q_2026-10-05_model_squat"
        planned.verification.params["exercise"] = .string("Squat (Barbell)")
        saved = deadliftDay
        saved.quests.append(planned)
        if withoutOldRows(saved).quests != deadliftDay.quests {
            errors.append("a saved Deadlift Day should lose a squat row the planner wrote")
        }
        oldRow.progress.current = 1
        saved = deadliftDay
        saved.quests.append(oldRow)
        if withoutOldRows(saved).quests != saved.quests {
            errors.append("a light squat row with a set done should stay")
        }
        let catalog = FallbackCatalog.bundled()

        // Every exercise trains a real STR target, and every STR target is in the split but three, which stay level
        // targets done off the split: the one-arm dead hang (added 2026-12-08), weighted dips (taken off Bench Day
        // on 2026-12-11), and pistol squats (taken off Squat Day on 2026-12-11). Bench press came back on 2026-12-11.
        let offSplit: Set<String> = [StrengthLevel.oneArmHangCategory, "Weighted dips", "Pistol squats"]
        let targets = Set(StrengthLevel.evaluate(workouts: [], now: now).requirements.map(\.category)).subtracting(offSplit)
        let trained = Set(rotation.flatMap { $0.exercises.filter { !$0.support }.map(\.target) })
        if !trained.isSubset(of: targets) || trained != targets {
            errors.append("the split should train exactly the STR targets, missing \(targets.subtracting(trained).sorted()), extra \(trained.subtracting(targets).sorted())")
        }
        if rotation.map(\.lowerBody) != [false, true, false, true, false] {
            errors.append("the split should run upper, lower, upper, lower, arms")
        }
        if arms.exercises.contains(where: { ["Bench press", "Overhead press", "Weighted dips", "Handstand push-ups"].contains($0.target) }) {
            errors.append("Arms Day must not press, so the next Bench Day starts fresh")
        }
        for day in rotation {
            for exercise in day.exercises where exercise.sets > maxSets(for: exercise.exercise) {
                errors.append("\(exercise.exercise) on \(day.name) should have at most \(maxSets(for: exercise.exercise)) sets, got \(exercise.sets)")
            }
        }
        if maxSets(for: "Pull Up (Weighted)") != 4 || maxSets(for: "Lateral Raise") != 3 {
            errors.append("the set limit should be 4 for pull-ups and 3 for every other lift")
        }
        for day in rotation where countedRows(day.exercises) > maxExercisesPerDay {
            errors.append("\(day.name) should have at most \(maxExercisesPerDay) exercises so the day fits the quest limits")
        }
        let fullDay = maxExercisesPerDay + hipRows.count + NoGymDay.runCount
        if fullDay > MorningConstraints.standard.maxRequiredQuests || fullDay + MorningConstraints.standard.maxOptionalQuests > QuestSafety.maxQuests {
            errors.append("a full split day with two 10Ks should fit the quest limits")
        }
        // Days a rotation that train each target. Dumbbell lateral raises come on 4 days, curls and pull-ups on 3,
        // the farmer's walk on 4; the hardest lifts once.
        let expectedDays: [String: Int] = [
            "Lateral raise": 4, "Dumbbell curl": 3, "Toes-to-bar": 1,
            "Pull-ups": 3, "Dead hang": 3, "Squat": 1, "Overhead press": 1, "Barbell row": 1, "Bench press": 1,
            "Handstand push-ups": 1,
            "Bulgarian split squat": 1, "Farmer's carry": 4, "Deadlift": 1,
        ]
        for target in targets {
            let count = rotation.filter { day in day.exercises.contains { $0.target == target } }.count
            let expected = expectedDays[target] ?? -1
            if count != expected {
                errors.append("\(target) should be trained \(expected) times a rotation, got \(count)")
            }
        }
        for day in rotation where day.exercises.contains(where: { StretchTime.isStretchExercise($0.exercise) }) {
            errors.append("\(day.name) must not hold a stretch; the Stretching row covers that")
        }

        // A fresh game starts at Bench Day, and the catalog day uses its exercises.
        var snapshot = GameSnapshot.fresh(catalog: catalog, now: now)
        if snapshot.bundle.headerLine != "Bench Day" || !snapshot.bundle.quests.contains(where: { $0.title == "Bent Over Row 2×5-8" }) {
            errors.append("a fresh game should start on Bench Day, got \(snapshot.bundle.headerLine) \(snapshot.bundle.quests.map(\.title))")
        }
        if !snapshot.bundle.quests.contains(where: { NoGymDay.isTenK($0) }) || snapshot.bundle.quests.last?.id != DailyStretch.questId {
            errors.append("a split day should keep the 10K and end with Stretching, got \(snapshot.bundle.quests.map(\.title))")
        }

        // The offline generator builds the same split day, so it does not undo the split.
        let mock = MockQuestGenerateClient(catalog: catalog).bundle(for: ContextBuilder.make(snapshot: snapshot, now: now), now: now)
        if mock.headerLine != "Bench Day" || TrainingDay.exerciseOnly(mock)?.headerLine != "Bench Day" {
            errors.append("the mock generator should build today's split day, got \(mock.headerLine)")
        }

        // A day with a lift done moves the split on; a day with none repeats it.
        func finishDay(_ snapshot: inout GameSnapshot, lift: Bool, dayOffset: Int) {
            if lift, let row = snapshot.bundle.quests.first(where: { $0.stat == .STR }) {
                let evidence = Evidence.make(source: "manual_confirm", externalId: "split-\(dayOffset)", payload: "split", timestamp: now)
                _ = snapshot.apply(.completed(evidence: evidence), questId: row.id, now: now)
            }
            snapshot.refreshIfNeeded(catalog: catalog, now: now.addingTimeInterval(Double(dayOffset) * 86_400))
        }
        finishDay(&snapshot, lift: true, dayOffset: 1)
        if snapshot.bundle.headerLine != "Squat Day" || snapshot.questHistory.first?.splitDay != "bench" {
            errors.append("after Bench Day the split should move to Squat Day, got \(snapshot.bundle.headerLine)")
        }
        finishDay(&snapshot, lift: false, dayOffset: 2)
        if snapshot.bundle.headerLine != "Squat Day" {
            errors.append("a missed Squat Day should come back the next day, got \(snapshot.bundle.headerLine)")
        }
        finishDay(&snapshot, lift: true, dayOffset: 3)
        finishDay(&snapshot, lift: true, dayOffset: 4)
        finishDay(&snapshot, lift: true, dayOffset: 5)
        if snapshot.bundle.headerLine != "Arms Day" {
            errors.append("after Lower Day the split should move to Arms Day, got \(snapshot.bundle.headerLine)")
        }
        finishDay(&snapshot, lift: true, dayOffset: 6)
        if snapshot.bundle.headerLine != "Bench Day" {
            errors.append("after Arms Day the split should start again at Bench Day, got \(snapshot.bundle.headerLine)")
        }
        if lastDone(history: snapshot.questHistory)["Squat Day"] != QuestDay.key(for: now.addingTimeInterval(2 * 86_400)) {
            errors.append("the last Squat Day should be the one that was done, got \(lastDone(history: snapshot.questHistory))")
        }

        // Press Day: handstand push-ups are an optional row, so the day is done without them. Squat Day has none.
        let squatDay = GymSplit.apply(press, to: catalog.makeBundle(mode: .performanceTraining, band: .green, dayKey: "2026-10-05", now: now), now: now)
        let pistolRows = squatDay.quests.filter { $0.title.hasPrefix("Handstand Push Up") }
        if pistolRows.count != 1 || pistolRows.first?.kind != .optional {
            errors.append("Press Day should have one optional Handstand Push Up row, got \(squatDay.quests.map { "\($0.title) \($0.kind)" })")
        }
        if apply(press, to: squatDay, now: now).quests.filter({ $0.title.hasPrefix("Handstand Push Up") }).count != 1 {
            errors.append("applying Press Day twice should not repeat the optional row")
        }
        var skipped = GameSnapshot.fresh(catalog: catalog, now: now)
        skipped.bundle = squatDay
        for index in skipped.bundle.quests.indices where skipped.bundle.quests[index].kind != .optional {
            skipped.bundle.quests[index].status = .completed
        }
        if skipped.missesRequiredSet {
            errors.append("skipping only the optional handstand push-ups should not miss the day")
        }

        // Support exercises: the split of 2026-12-11, in order.
        let supportDays = rotation.flatMap { day in day.exercises.filter(\.support).map { "\(day.id): \($0.shownName)" } }
        if supportDays != ["bench: Cable Lateral Raise", "bench: Seated Incline Curl", "bench: Cable Bicep Curl", "bench: Triceps Pushdown",
                           "bench: Overhead Triceps Extension", "bench: Hip Adduction",
                           "squat: Leg Extension", "squat: Romanian Deadlift", "squat: Lying Leg Curl", "squat: Seated Leg Curl", "squat: Hip Adduction",
                           "squat: Hip Abduction", "squat: Hanging Knee Raise", "squat: Plank",
                           "press: Neutral Grip Pull Up", "press: Chest Supported Incline Row", "press: Single Arm Lateral Raise", "press: Hammer Curl",
                           "press: Skullcrusher", "press: Cross Body Cable Extension", "press: Ab Wheel",
                           "deadlift: Incline Bench Press", "deadlift: Hack Squat", "deadlift: Leg Press", "deadlift: Leg Extension", "deadlift: Walking Lunge",
                           "deadlift: Lying Leg Curl", "deadlift: Hip Adduction", "deadlift: Hip Abduction", "deadlift: Cable Lateral Raise",
                           "deadlift: Cable Bicep Curl", "deadlift: Cable Crunch",
                           "arms: Chin Up", "arms: Machine Lateral Raise", "arms: Preacher Curl", "arms: Triceps Rope Pushdown",
                           "arms: Single Arm Triceps Extension", "arms: Hip Adduction", "arms: Suitcase Carry"] {
            errors.append("the support exercises should be the split of 2026-12-11, got \(supportDays)")
        }
        // Two rows of one day with one Hevy name ask for different equipment, so their ids, titles, and keys differ.
        for day in rotation {
            let keys = day.exercises.map(\.key), rows = day.exercises.map { quest(for: $0, dayKey: "2026-10-05", now: now) }
            if Set(keys).count != keys.count || Set(rows.map(\.id)).count != rows.count || Set(rows.map(\.title)).count != rows.count {
                errors.append("\(day.name) should hold each Hevy exercise once, got \(keys)")
            }
            for row in rows where exercise(of: row, in: day).map({ quest(for: $0, dayKey: "2026-10-05", now: now) }) != row {
                errors.append("\(row.title) on \(day.name) should find its own split exercise")
            }
        }
        if rotation.flatMap(\.exercises).contains(where: { $0.support && targets.contains($0.target) }) {
            errors.append("a support exercise must not claim an STR target")
        }

        // Optional rows: handstand push-ups only, last in their day, and one per day at most.
        let optionalTargets = rotation.flatMap { $0.exercises.filter(\.optional).map(\.target) }.sorted()
        if optionalTargets != ["Handstand push-ups"] {
            errors.append("only handstand push-ups should be optional, got \(optionalTargets)")
        }
        for day in rotation where day.exercises.filter(\.optional).count > MorningConstraints.standard.maxOptionalQuests
            || day.exercises.dropLast().contains(where: \.optional) {
            errors.append("\(day.name) should have at most \(MorningConstraints.standard.maxOptionalQuests) optional row, and only last")
        }

        // Pull-ups: three sessions, three jobs. Weighted strength is the only heavy one.
        let pullUps = rotation.compactMap { day in day.exercises.first { $0.target == "Pull-ups" }.map { (day.id, $0) } }
        if pullUps.map(\.0) != ["bench", "press", "arms"] || pullUps.map(\.1.role) != [.accessory, .main, .accessory]
            || pullUps.contains(where: { $0.1.note == nil }) || arms.exercises.first?.target != "Pull-ups" {
            errors.append("pull-ups should be volume on Bench, weighted on Press, and max effort first on Arms Day, got \(pullUps.map { "\($0.0) \($0.1.role)" })")
        }

        // A red or yellow day keeps every set: readiness does not cut the split.
        let yellow = apply(squat, to: catalog.makeBundle(mode: .performanceTraining, band: .yellow, dayKey: "2026-10-05", now: now), now: now)
        if yellow.quests.first(where: { $0.title.hasPrefix("Squat") })?.title != "Squat 2×1-5"
            || yellow.quests.contains(where: { $0.verification.params["minWeightKg"] != nil }) {
            errors.append("a yellow day should keep the split's sets and set no weight, got \(yellow.quests.map(\.title))")
        }
        let lower = apply(deadlift, to: catalog.makeBundle(mode: .performanceTraining, band: .green, dayKey: "2026-10-05", now: now), now: now)
        if lower.headerLine != "Lower Day" || lower.quests.filter({ $0.verification.params["exercise"]?.stringValue == "Deadlift" }).count != 1
            || lower.quests.contains(where: { ($0.verification.params["exercise"]?.stringValue ?? "").hasPrefix("Romanian") }) {
            errors.append("Lower Day should have one deadlift and no Romanian deadlift, got \(lower.quests.map(\.title))")
        }
        if lower.quests.first(where: { $0.title.hasPrefix("Farmers Walk") })?.verification.params["minDurationSec"]?.doubleValue != 120
            || lower.quests.contains(where: { $0.title.hasPrefix("Dead Hang") }) {
            errors.append("a timed exercise should check total seconds")
        }

        // No gym today: the lifts go, the header goes back to Training, and turning it off brings the day back.
        var noGym = GameSnapshot.fresh(catalog: catalog, now: now)
        _ = noGym.setNoGym(true, catalog: catalog, now: now)
        if noGym.bundle.headerLine != TrainingDay.header || noGym.bundle.quests.contains(where: { $0.stat == .STR }) {
            errors.append("a no-gym day should drop the split header and lifts, got \(noGym.bundle.headerLine)")
        }
        _ = noGym.setNoGym(false, catalog: catalog, now: now)
        if noGym.bundle.headerLine != "Bench Day" {
            errors.append("turning no gym off should bring back Bench Day, got \(noGym.bundle.headerLine)")
        }
        errors += customGoalChecks(catalog: catalog, now: now)
        errors += editChecks(catalog: catalog, now: now)
        return errors
    }

    /// The player's edits, the optional mark, the day saved under the old name, and the muscle groups.
    private static func editChecks(catalog: FallbackCatalog, now: Date) -> [String] {
        var errors: [String] = []
        // Sets: 2 for each exercise; 1 for the cable lateral raise and cable curl on Lower Day and the farmer's walk on Arms Day.
        for day in rotation {
            for exercise in day.exercises {
                let one = (day.id == "deadlift" && exercise.equipment == "Cable") || (day.id == "arms" && exercise.exercise == "Farmers Walk")
                let expected = one ? 1 : 2
                if exercise.sets != expected {
                    errors.append("\(exercise.exercise) on \(day.name) should have \(expected) sets, got \(exercise.sets)")
                }
            }
        }
        if rotation.flatMap(\.exercises).filter({ StrengthLevel.normalizedName($0.exercise) == "deadlift" }).count != 1
            || !deadlift.exercises.contains(where: { $0.exercise == "Deadlift" }) {
            errors.append("the split should have one deadlift, on Lower Day")
        }
        // An edit changes the sets inside the limit and marks a row optional; the day keeps its other rows.
        // A row with equipment is edited by its shown name, apart from the plain row of the same Hevy name.
        let edits = [editKey(day: "arms", exercise: "Preacher Curl"): SplitEdit(sets: 3, optional: true),
                     editKey(day: "arms", exercise: "Toes To Bar"): SplitEdit(sets: 9, optional: nil),
                     editKey(day: "deadlift", exercise: "Cable Lateral Raise"): SplitEdit(sets: 3, optional: nil)]
        let edited = editing(arms, edits)
        let preacher = edited.exercises.first { $0.exercise == "Preacher Curl" }
        if preacher?.sets != 3 || preacher?.optional != true || edited.exercises.first(where: { $0.exercise == "Toes To Bar" })?.sets != 3
            || edited.exercises.count != arms.exercises.count || editing(bench, edits) != bench {
            errors.append("an edit should set 3 sets and optional on Preacher Curl, cap Toes To Bar at 3, and change no other day")
        }
        let lowerEdited = editing(deadlift, edits)
        if lowerEdited.exercises.first(where: { $0.shownName == "Cable Lateral Raise" })?.sets != 3
            || lowerEdited.exercises.first(where: { $0.shownName == "Lateral Raise" })?.sets != 2 {
            errors.append("an edit of the cable lateral raise should not change the dumbbell lateral raise")
        }
        if setRange(for: "Pull Up") != 1...4 || setRange(for: "Face Pull") != 1...3 {
            errors.append("the editor should offer 1-4 sets for pull-ups and 1-3 for the rest")
        }
        // Today's open row takes the edit; a finished row stays; the optional row never misses the day.
        let armsDay = apply(arms, to: catalog.makeBundle(mode: .performanceTraining, band: .green, dayKey: "2026-10-05", now: now), now: now)
        var changed = applyingEdit(armsDay, day: edited, exercise: "Preacher Curl")
        let row = changed.quests.first { $0.title.hasPrefix("Preacher Curl") }
        if row?.kind != .optional || row?.title != "Preacher Curl 3×8-12" || row?.verification.params["sets"]?.doubleValue != 3 {
            errors.append("an edit should make today's Preacher Curl row optional with 3 sets, got \(String(describing: row))")
        }
        let capped = cappingSets(armsDay, day: edited)
        if capped.quests.first(where: { $0.title.hasPrefix("Preacher Curl") })?.kind != .optional {
            errors.append("a saved day should take the optional mark of the split")
        }
        var skippedPull = GameSnapshot.fresh(catalog: catalog, now: now)
        skippedPull.bundle = changed
        for index in skippedPull.bundle.quests.indices where skippedPull.bundle.quests[index].kind != .optional {
            skippedPull.bundle.quests[index].status = .completed
        }
        if skippedPull.missesRequiredSet {
            errors.append("skipping a row the player marked optional should not miss the day")
        }
        if let index = changed.quests.firstIndex(where: { $0.title.hasPrefix("Toes To Bar") }) {
            changed.quests[index].status = .completed
            let done = changed.quests[index]
            if applyingEdit(changed, day: editing(arms, [editKey(day: "arms", exercise: "Toes To Bar"): SplitEdit(sets: 1)]), exercise: "Toes To Bar")
                .quests[index] != done {
                errors.append("an edit should not change a finished row")
            }
        }
        // The edits reach today's day and the saved targets.
        var targets = StatTargets()
        targets.split = edits
        if let data = try? JSONEncoder().encode(targets), (try? JSONDecoder().decode(StatTargets.self, from: data))?.split != edits {
            errors.append("the split edits should survive a save")
        }
        if today(history: [], dayKey: "2026-10-05", edits: [editKey(day: "bench", exercise: "Bent Over Row"): SplitEdit(sets: 1)])
            .exercises.first(where: { $0.exercise == "Bent Over Row" })?.sets != 1 {
            errors.append("today's split day should carry the edits")
        }

        // A day saved as Deadlift Day: it is Lower Day now, and keeps its deadlift row.
        var saved = apply(deadlift, to: catalog.makeBundle(mode: .performanceTraining, band: .green, dayKey: "2026-10-05", now: now), now: now)
        let clean = saved
        saved.headerLine = "Deadlift Day"
        if withoutOldRows(saved) != clean || day(named: "Deadlift Day")?.id != "deadlift" {
            errors.append("a saved Deadlift Day should become Lower Day and keep its deadlift row")
        }

        // Hevy logs both lateral raises as "Lateral Raise", with the equipment in brackets. Cable sets fill only the
        // cable row, and dumbbell sets only the dumbbell row, each with its own evidence.
        var benchSnapshot = GameSnapshot.fresh(catalog: catalog, now: now)
        benchSnapshot.bundle = apply(bench, to: catalog.makeBundle(mode: .performanceTraining, band: .green, dayKey: QuestDay.key(for: now), now: now), now: now)
        var raised = DayIntegrationSnapshot.empty(dayKey: benchSnapshot.bundle.dayKey)
        let two = Array(repeating: StrengthLevel.workingSet(lb: 15, reps: 12), count: 2)
        raised.hevy = HevyDayReading(available: true, configured: true, reason: "", dayKey: benchSnapshot.bundle.dayKey,
                                     workouts: [StrengthLevel.workout([HevyExercise(title: "Lateral Raise (Cable)", sets: two)], daysAgo: 0, now: now)])
        func result(_ title: String, _ integrations: DayIntegrationSnapshot) -> VerificationResult? {
            guard let row = benchSnapshot.bundle.quests.first(where: { $0.title.hasPrefix(title) }) else { return nil }
            return HevySetsVerifier().evaluate(quest: row, context: benchSnapshot.verificationContext(for: row, now: now, timerElapsed: nil, userConfirmed: false, integrations: integrations))
        }
        if case .completed = result("Cable Lateral Raise", raised) {} else {
            errors.append("2 sets of Lateral Raise (Cable) should fill the Cable Lateral Raise row, got \(String(describing: result("Cable Lateral Raise", raised)))")
        }
        if result("Lateral Raise 2×", raised) != .unchanged {
            errors.append("cable sets should not fill the dumbbell Lateral Raise row, got \(String(describing: result("Lateral Raise 2×", raised)))")
        }
        raised.hevy.workouts = [StrengthLevel.workout([HevyExercise(title: "Lateral Raise (Dumbbell)", sets: two)], daysAgo: 0, now: now)]
        if case .completed = result("Lateral Raise 2×", raised) {} else {
            errors.append("2 sets of Lateral Raise (Dumbbell) should fill the Lateral Raise row")
        }
        if result("Cable Lateral Raise", raised) != .unchanged {
            errors.append("dumbbell sets should not fill the Cable Lateral Raise row")
        }

        // Muscle groups: every split exercise has one, and the same-group rows match.
        for exercise in rotation.flatMap(\.exercises) where exercise.muscle == nil {
            errors.append("\(exercise.exercise) should have a muscle group")
        }
        if muscle(of: "Incline Bench Press (Dumbbell)") != "Chest" || muscle(of: "Bench Press") != "Chest"
            || muscle(of: "Lateral Raise") != muscle(of: "Face Pull") || muscle(of: "Lat Pulldown") != nil
            || muscle(of: "Deadlift (Barbell)") != "Posterior chain" || muscle(of: "Romanian Deadlift") != "Hamstrings" {
            errors.append("the muscle groups should join incline and flat bench, lateral raises with face pulls, and keep the deadlift apart from the RDL")
        }
        return errors
    }

    /// Custom goals land on their split day, follow the full-day rule, and reach the offline day, the context,
    /// the generated bundle, and the Hevy check.
    private static func customGoalChecks(catalog: FallbackCatalog, now: Date) -> [String] {
        var errors: [String] = []
        let hipThrust = CustomStrengthGoal(exercise: "Hip Thrust", kind: .weightReps, targetLb: 225, targetReps: 5, day: "deadlift")
        let lSit = CustomStrengthGoal(exercise: "L-Sit", kind: .hold, targetSeconds: 30, day: "arms")

        // Lower Day has two free places: the first goal is added, and every exercise of the day stays.
        // The third goal takes the place of the last support exercise, the cable crunch.
        let withThrust = adding([hipThrust], to: deadlift)
        let names = withThrust.exercises.map(\.shownName)
        if names != deadlift.exercises.map(\.shownName) + ["Hip Thrust"] || withThrust.exercises.first(where: \.custom)?.target != "Hip Thrust" {
            errors.append("Hip Thrust should be added to Lower Day, got \(names)")
        }
        let second = CustomStrengthGoal(exercise: "Glute Bridge", kind: .reps, targetReps: 15, day: "deadlift")
        let third = CustomStrengthGoal(exercise: "Back Extension", kind: .reps, targetReps: 15, day: "deadlift")
        if replaced(by: hipThrust, goals: []) != nil || replaced(by: second, goals: [hipThrust]) != nil
            || replaced(by: third, goals: [hipThrust, second])?.exercise != "Cable Crunch" {
            errors.append("the sheet should say the first two goals replace nothing and the third replaces the Cable Crunch")
        }
        let row = exercise(for: hipThrust)
        if row.role != .accessory || row.minReps != 5 || row.maxReps != 9 || row.sets != 2 || row.note == nil || row.support {
            errors.append("a weight × reps goal should be a 2×5-9 accessory with a note, got \(row)")
        }
        let hold = exercise(for: lSit)
        if hold.secondsPerSet != 15 || hold.sets != 2 || hold.note == nil {
            errors.append("a 30 sec hold goal should train 2 holds of 15 sec, got \(hold)")
        }

        // Full-day rule: never more than the day limit, never a scored or focus target cut, and no room means refused.
        // Lower Day: 12 counted rows and 9 support rows besides the hips, so room for 11 goals.
        if room(on: deadlift, goals: []) != 11 || room(on: bench, goals: []) != 8 || room(on: press, goals: []) != 7
            || room(on: squat, goals: []) != 10 || room(on: arms, goals: []) != 9 {
            errors.append("room should be 11 on Lower Day, 8 on Bench Day, 7 on Press Day, 10 on Squat Day, and 9 on Arms Day")
        }
        let fill = ["Glute Bridge", "Back Extension", "Reverse Hyper", "Good Morning", "Sissy Squat", "Step Up", "Box Jump",
                    "Copenhagen Plank", "Tibialis Raise", "Sled Drag"].map {
            CustomStrengthGoal(exercise: $0, kind: .reps, targetReps: 15, day: "deadlift")
        }
        let packed = adding([hipThrust] + fill, to: deadlift)
        let scored = deadlift.exercises.filter { !$0.support }.map(\.target)
        if countedRows(packed.exercises) > maxExercisesPerDay || packed.exercises.filter(\.support) != hipRows
            || !Set(scored).isSubset(of: packed.exercises.map(\.target)) || packed.exercises.filter(\.custom).count != 11 {
            errors.append("Lower Day should take 11 goals, 2 in its free places and 9 in place of its support exercises, got \(packed.exercises.map(\.exercise))")
        }
        if room(on: deadlift, goals: [hipThrust] + fill) != 0 {
            errors.append("room should be 0 on a full Lower Day")
        }
        var targets = StatTargets()
        for goal in [hipThrust] + fill where targets.add(goal) != nil {
            errors.append("\(goal.exercise) should fit on Lower Day")
        }
        if targets.add(CustomStrengthGoal(exercise: "Nordic Curl", kind: .reps, targetReps: 15, day: "deadlift")) == nil || targets.custom.count != 11 {
            errors.append("a twelfth goal on a full Lower Day should be refused")
        }
        for day in rotation(with: targets.custom) {
            if countedRows(day.exercises) > maxExercisesPerDay {
                errors.append("\(day.name) should stay at \(maxExercisesPerDay) exercises or fewer")
            }
            for focus in focusTargets where (rotation.first { $0.id == day.id }?.exercises.contains { $0.target == focus } ?? false)
                && !day.exercises.contains(where: { $0.target == focus }) {
                errors.append("a goal must never cut the focus target \(focus) from \(day.name)")
            }
        }
        // A goal named like a support exercise takes that one's place.
        let extensions = CustomStrengthGoal(exercise: "Leg Extension", kind: .weightReps, targetLb: 200, targetReps: 10, day: "squat")
        if replaced(by: extensions, goals: [])?.exercise != "Leg Extension" {
            errors.append("a goal with a support exercise's name should replace that exercise")
        }

        // Auto picks the day of that body half with the most room: Lower Day for lower body, Arms Day for upper body.
        if autoDay(lowerBody: true, goals: [])?.id != "deadlift" || autoDay(lowerBody: false, goals: [])?.id != "arms"
            || autoDay(lowerBody: true, goals: targets.custom)?.id != "squat" || autoDay(lowerBody: false, goals: [lSit])?.id != "bench" {
            errors.append("auto should pick Lower Day, Arms Day, then Squat Day, and Bench Day on a tie with Arms Day")
        }

        // A skip counts today's split day as done yesterday and moves today to the next day, one time only.
        var skipped = GameSnapshot.fresh(catalog: catalog, now: now)
        let skipToday = QuestDay.key(for: now)
        let skipYesterday = QuestDay.key(byAddingDays: -1, to: skipToday)
        let benchDone = QuestRecord(title: "Bench Press 3×3-5", kind: .daily, stat: .STR, method: .hevySets, params: [:],
                                    target: 3, done: 3, unit: "sets", status: .completed)
        skipped.questHistory = [
            QuestDayRecord(dayKey: skipYesterday, mode: .fullRecovery, trainingBand: .green, noGym: false,
                           generatedBy: "mock", missedRequired: false, quests: []),
            QuestDayRecord(dayKey: QuestDay.key(byAddingDays: -4, to: skipToday), mode: .performanceTraining, trainingBand: .green, noGym: false,
                           splitDay: "bench", generatedBy: "mock", missedRequired: false, quests: [benchDone]),
        ]
        if skipped.skipSplitDay("press", catalog: catalog, now: now) == nil {
            errors.append("a skip should refuse a day that is not today's split day")
        }
        if skipped.skipSplitDay("squat", catalog: catalog, now: now) != nil || today(history: skipped.questHistory, dayKey: skipToday).id != "press"
            || skipped.bundle.headerLine != "Press Day" || skipped.generatedBundle != nil || skipped.generationAttemptDayKey != nil
            || skipped.questHistory.first?.mode != .fullRecovery || skipped.skipSplitDay("squat", catalog: catalog, now: now) == nil {
            errors.append("a skip should move today from Squat Day to Press Day, keep yesterday's mode, and run once")
        }
        // The skip changes no day that was done: the records keep their split days and quests, and Squat Day has no done date.
        if skipped.questHistory.first?.splitDay != nil || skipped.questHistory.first?.quests.isEmpty != true
            || lastDone(history: skipped.questHistory) != ["Bench Day": QuestDay.key(byAddingDays: -4, to: skipToday)] {
            errors.append("a skip should not change a past day or count as a done day, got \(lastDone(history: skipped.questHistory))")
        }
        // A real Bench Day yesterday stays a Bench Day after Squat Day is skipped.
        var afterBench = GameSnapshot.fresh(catalog: catalog, now: now)
        afterBench.questHistory = [QuestDayRecord(dayKey: skipYesterday, mode: .performanceTraining, trainingBand: .green, noGym: false,
                                                  splitDay: "bench", generatedBy: "mock", missedRequired: false, quests: [benchDone])]
        if afterBench.skipSplitDay("squat", catalog: catalog, now: now) != nil || afterBench.bundle.headerLine != "Press Day"
            || afterBench.questHistory.first?.splitDay != "bench" || afterBench.questHistory.first?.quests != [benchDone]
            || lastDone(history: afterBench.questHistory) != ["Bench Day": skipYesterday] {
            errors.append("a skip after a real Bench Day should keep that day as Bench Day")
        }
        // The app was closed yesterday: the skip goes on the newest past day. With no past day at all, it says why not.
        var gap = GameSnapshot.fresh(catalog: catalog, now: now)
        gap.questHistory = [QuestDayRecord(dayKey: QuestDay.key(byAddingDays: -3, to: skipToday), mode: .performanceTraining, trainingBand: .green,
                                           noGym: false, splitDay: "bench", generatedBy: "mock", missedRequired: false, quests: [benchDone])]
        var firstDay = GameSnapshot.fresh(catalog: catalog, now: now)
        if gap.skipSplitDay("squat", catalog: catalog, now: now) != nil || gap.bundle.headerLine != "Press Day"
            || firstDay.skipSplitDay("bench", catalog: catalog, now: now) == nil || firstDay.bundle.headerLine != "Bench Day" {
            errors.append("a skip should use the newest past day, and refuse with a reason when there is none")
        }
        // A day that became a rest day after its lifts still moves the split on.
        var rested = GameSnapshot.fresh(catalog: catalog, now: now)
        for quest in rested.bundle.quests where quest.stat == .STR && quest.kind == .daily {
            _ = rested.apply(.completed(evidence: Evidence.make(source: "manual_confirm", externalId: "rested-\(quest.id)", payload: quest.id, timestamp: now)),
                             questId: quest.id, now: now)
        }
        _ = rested.spendFullRecovery(catalog: catalog, now: now)
        rested.refreshIfNeeded(catalog: catalog, now: now.addingTimeInterval(86_400))
        if rested.questHistory.first?.mode != .fullRecovery || rested.questHistory.first?.splitDay != "bench" || rested.bundle.headerLine != "Squat Day" {
            errors.append("Bench Day lifts before a Full Recovery token should move the split to Squat Day, got \(rested.bundle.headerLine)")
        }

        // The offline day, the context, and the mock generator all carry the goal on Lower Day.
        var snapshot = GameSnapshot.fresh(catalog: catalog, now: now)
        let pressDone = QuestRecord(title: "Overhead Press 3×1-5", kind: .daily, stat: .STR, method: .hevySets, params: [:],
                                    target: 4, done: 4, unit: "sets", status: .completed)
        snapshot.questHistory = [QuestDayRecord(dayKey: "2026-10-04", mode: .performanceTraining, trainingBand: .green, noGym: false,
                                                splitDay: "press", generatedBy: "mock", missedRequired: false, quests: [pressDone])]
        var goalCatalog = catalog
        goalCatalog.strengthGoals = [hipThrust]
        snapshot.rebuildBundle(catalog: goalCatalog, now: now)
        let titles = snapshot.bundle.quests.map(\.title)
        if snapshot.bundle.headerLine != "Lower Day" || !titles.contains("Hip Thrust 2×5-9") || !titles.contains(where: { $0.hasPrefix("Lying Leg Curl") }) {
            errors.append("the offline Lower Day should train Hip Thrust next to its own exercises, got \(snapshot.bundle.headerLine) \(titles)")
        }
        var kept = StatTargets()
        _ = kept.add(hipThrust)
        let context = ContextBuilder.make(snapshot: snapshot, now: now, targets: kept)
        let target = context.goals?.strength.first { $0.category == "Hip Thrust" }
        if context.split?.today.exercises.contains(where: { $0.exercise == "Hip Thrust" && $0.custom }) != true
            || target?.targetLb != 225 || target?.targetReps != 5 || target?.custom != true || target?.aliases != ["hip thrust"]
            || target?.splitDay != "Lower Day" || target?.goal != "225 lb × 5" {
            errors.append("the context should carry Hip Thrust as a strength target and on today's split day, got \(String(describing: target))")
        }
        let mock = MockQuestGenerateClient(catalog: catalog).bundle(for: context, now: now)
        guard let thrustRow = mock.quests.first(where: { $0.verification.params["exercise"]?.stringValue == "Hip Thrust" }) else {
            errors.append("the generated bundle should keep the Hip Thrust row, got \(mock.quests.map(\.title))")
            return errors
        }

        // The Hevy check finds the goal's sets by name, with the equipment in brackets.
        var lifted = DayIntegrationSnapshot.empty(dayKey: mock.dayKey)
        let sets = Array(repeating: StrengthLevel.workingSet(lb: 185, reps: 6), count: 3)
        lifted.hevy = HevyDayReading(available: true, configured: true, reason: "", dayKey: mock.dayKey,
                                     workouts: [StrengthLevel.workout([HevyExercise(title: "Hip Thrust (Barbell)", sets: sets)], daysAgo: 0, now: now)])
        let verification = VerificationContext(now: now, dayKey: mock.dayKey, assignedAt: now, manualConfirmsToday: 0, timerElapsedSec: nil, userConfirmed: false, integrations: lifted)
        if case .completed = HevySetsVerifier().evaluate(quest: thrustRow, context: verification) {} else {
            errors.append("the Hevy check should complete Hip Thrust 2×5-9 from 3 sets of \"Hip Thrust (Barbell)\"")
        }
        return errors
    }
}

extension GameSnapshot {
    /// Skips today's split day: marks it as skipped on the newest past day, then plans today again from the next split day.
    /// That past day keeps its mode, its own split day, and its quests, so the rest count and the done dates do not change.
    /// It refuses a day with progress, so nothing done is lost. Returns why it was refused, or nil when the day was skipped.
    mutating func skipSplitDay(_ id: String, catalog: FallbackCatalog, now: Date) -> String? {
        let dayKey = QuestDay.key(for: now)
        guard let day = GymSplit.day(id: id) else {
            return "\"\(id)\" is not a split day. Use one of: \(GymSplit.rotation.map(\.id).joined(separator: ", "))."
        }
        guard bundle.dayKey == dayKey else { return "The quest day on screen is not today." }
        let planned = GymSplit.today(history: questHistory, dayKey: dayKey)
        guard planned.id == id else { return "Today's split day is \(planned.name), not \(day.name)." }
        guard !bundle.quests.contains(where: { $0.status == .completed }) else { return "A quest is already done today, so the day stays as it is." }
        guard runningTimers.isEmpty else { return "A timer is running, so the day stays as it is." }
        // Newest first, so this is the newest day that ended. `GymSplit.today` reads its skip before any done day.
        guard let index = questHistory.firstIndex(where: { $0.dayKey < dayKey }) else {
            return "No past quest day holds the skip yet. Skip from the second day on."
        }
        questHistory[index].skippedSplitDay = id
        generatedBundle = nil
        generationAttemptDayKey = nil
        rebuildBundle(catalog: catalog, now: now)
        return nil
    }
}

extension Quest {
    /// Sets done and sets asked of a lift row. The gym row adds them up, so each set found in Hevy shows at once,
    /// not only a lift with every set done. A timed row shows minutes; each of its sets is an equal share.
    var liftSets: (done: Int, total: Int) {
        let asked = verification.params["sets"]?.doubleValue ?? (progress.unit == "sets" ? progress.target : 1)
        let total = max(1, Int(asked.rounded()))
        if status == .completed { return (total, total) }
        guard progress.target > 0 else { return (0, total) }
        let share = progress.unit == "sets" ? progress.current : progress.current / progress.target * Double(total)
        return (min(total, max(0, Int(share + 0.001))), total)
    }
}
