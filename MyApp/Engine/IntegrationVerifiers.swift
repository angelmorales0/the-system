import Foundation

struct HealthKitWorkoutVerifier: Verifier {
    var method: VerificationMethod { .healthkitWorkout }

    func evaluate(quest: Quest, context: VerificationContext) -> VerificationResult {
        guard quest.verification.method == method else { return .unchanged }
        switch context.integrations.health.access {
        case .unavailable:
            return .incomplete(reason: "TODO: HealthKit workouts are not available on this device.")
        case .notRequested:
            return .incomplete(reason: "TODO: Allow Health access for workouts.")
        case .unreadable:
            return .unchanged
        case .requested:
            break
        }
        let activity = quest.verification.params["activityType"]?.stringValue
        let minDistance = DistanceRule.minimumMeters(quest)
        let minimum = quest.verification.params["minDurationSec"]?.doubleValue
            ?? (quest.progress.unit == "min" ? quest.progress.target * 60 : (minDistance == nil ? quest.progress.target : 0))
        let candidates = context.integrations.workouts.filter { workout in
            workout.members.contains { $0.source == "healthkit" } && IntegrationMatch.matchesActivity(workout, activity: activity)
        }
        let matches = candidates.filter { $0.movingTimeSec + 0.001 >= minimum && DistanceRule.meets($0, minDistance) }
        // Every run long enough is used by another row: a shorter run that no row used still shows as progress.
        if minDistance != nil, matches.allSatisfy({ context.claimed.covers($0) }) {
            let shown = DistanceRule.progress(candidates, quest: quest, context: context, source: "healthkit")
            if shown != .unchanged || matches.isEmpty { return shown }
        }
        return workoutResult(matches, quest: quest, context: context, source: "healthkit")
    }
}

struct WhoopStrainVerifier: Verifier {
    var method: VerificationMethod { .whoopStrain }

    func evaluate(quest: Quest, context: VerificationContext) -> VerificationResult {
        guard quest.verification.method == method else { return .unchanged }
        let reading = context.integrations.whoop
        guard reading.configured, reading.available, reading.scored, let strain = reading.dayStrain else {
            return .incomplete(reason: reading.reason.isEmpty ? "TODO: WHOOP strain is not connected." : reading.reason)
        }
        let minimum = quest.verification.params["minStrain"]?.doubleValue ?? quest.progress.target
        return scalarResult(
            current: strain,
            minimum: minimum,
            quest: quest,
            context: context,
            source: "whoop",
            externalId: "whoop:strain:\(context.dayKey)"
        )
    }
}

struct StravaActivityVerifier: Verifier {
    var method: VerificationMethod { .stravaActivity }

    func evaluate(quest: Quest, context: VerificationContext) -> VerificationResult {
        guard quest.verification.method == method else { return .unchanged }
        let reading = context.integrations.strava
        let stravaReady = reading.configured && reading.available
        // An open penalty locks the apps, so it must not depend on one service: a run in Strava or Apple Health clears it.
        let anySource = quest.kind == .penalty
        if !stravaReady, !anySource || context.integrations.health.access != .requested {
            return .incomplete(reason: reading.reason.isEmpty ? "TODO: Strava is not connected." : reading.reason)
        }
        let types = IntegrationMatch.strings(quest.verification.params["types"])
        let minDistance = DistanceRule.minimumMeters(quest)
        let minimum = quest.verification.params["minMovingTimeSec"]?.doubleValue
            ?? (quest.progress.unit == "min" ? quest.progress.target * 60 : 0)
        let candidates = context.integrations.workouts.filter { workout in
            (anySource || workout.members.contains { $0.source == "strava" }) && IntegrationMatch.matches(workout, types: types)
        }
        let matches = candidates.filter { $0.movingTimeSec + 0.001 >= minimum && DistanceRule.meets($0, minDistance) }
        let source = candidates.contains { $0.members.contains { $0.source == "strava" } } || candidates.isEmpty ? "strava" : "healthkit"
        // Every run long enough is used by another row: a shorter run that no row used still shows as progress.
        if minDistance != nil, matches.allSatisfy({ context.claimed.covers($0) }) {
            let shown = DistanceRule.progress(candidates, quest: quest, context: context, source: source)
            if shown != .unchanged || matches.isEmpty { return shown }
        }
        return workoutResult(matches, quest: quest, context: context, source: source)
    }
}

/// Counts today's working sets of one exercise in Hevy, or their total hold time. Params:
/// `exercise` (title without the equipment in brackets, so "Bench Press" matches "Bench Press (Barbell)"
/// but not "Incline Bench Press (Dumbbell)"), or `templateId`.
/// Set mode: `sets` (else the quest target); `minReps` and `minWeightKg` are the row's targets, and a set under them counts.
/// Time mode: `minDurationSec` sums the timed sets, for stretches such as "Splits [0/3min]". When Hevy measures the
/// exercise another way (distance or reps), each logged set counts as one full set of the row's time.
/// Set mode counts a timed or distance set too: the row follows the measure Hevy logs.
/// Rep mode: `totalReps` sums the reps of the exercise itself (no stand-ins), for the burpee penalty.
/// Warm-up sets never count.
struct HevySetsVerifier: Verifier {
    var method: VerificationMethod { .hevySets }

    func evaluate(quest: Quest, context: VerificationContext) -> VerificationResult {
        guard quest.verification.method == method else { return .unchanged }
        if let minutes = quest.verification.params["stretchMinutes"]?.doubleValue {
            return StretchTime.evaluate(quest: quest, context: context, minutes: minutes)
        }
        let reading = context.integrations.hevy
        guard reading.configured, reading.available else {
            return .incomplete(reason: reading.reason.isEmpty ? "TODO: Hevy is not connected." : reading.reason)
        }
        let params = quest.verification.params
        let templateId = params["templateId"]?.stringValue
        // The same name rule as the STR level and the custom goals: "Hip-Thrust" and "Hip  Thrust" are "hip thrust".
        let exercise = StrengthLevel.normalizedName(params["exercise"]?.stringValue ?? quest.title)
        // "Cable" on a "Lateral Raise" row: only "Lateral Raise (Cable)" counts. A row with no equipment leaves out
        // the equipment that another row of today asks for, so the cable sets fill the cable row only.
        let equipment = params["equipment"]?.stringValue?.lowercased()
        let rowKey = GymSplit.rowKey(of: quest)
        // The reps of a row are a target, not a gate: a set that falls short of them is still a set that was done.
        // 4 reps on a row that asks for 6 count. A set with no rep does not.
        let minReps = 1.0
        // The plan's weight is a target too: a set with less weight was still done, and it counts.
        let minWeight: Double? = nil
        let minDuration = params["minDurationSec"]?.doubleValue
        let totalReps = minDuration == nil ? params["totalReps"]?.doubleValue : nil

        var total = 0.0
        var workoutIds: [String] = []
        var latest: Date?
        for workout in reading.workouts {
            let matching = workout.exercises.filter { entry in
                if let templateId { return entry.templateId == templateId }
                guard StrengthLevel.normalizedName(entry.title) == exercise else { return false }
                if let equipment { return Self.equipment(entry.title) == equipment }
                return !context.otherExercises.contains(Self.fullKey(entry.title))
            }
            // A gym without the bar or the rig: the stand-in counts for the quest. Its weight is a cable stack,
            // not comparable to a barbell or added weight, so only its reps are checked.
            // A stand-in that has its own row today (a custom goal such as Hammer Curl) counts for that row only.
            // Another split exercise of the same muscle group counts too, for the first row of that group today.
            let muscle = GymSplit.muscle(of: exercise)
            let firstOfMuscle = muscle != nil && !context.earlierExercises.contains { GymSplit.muscle(of: $0) == muscle }
            let standIns = workout.exercises.filter { entry in
                let name = StrengthLevel.normalizedName(entry.title)
                guard totalReps == nil, !matching.contains(entry), !context.otherExercises.contains(name), name != exercise else { return false }
                if minDuration == nil, Self.isStandIn(name, for: exercise) { return true }
                return firstOfMuscle && GymSplit.muscle(of: name) == muscle
            }
            func working(_ set: HevySet) -> Bool {
                guard set.isWorking else { return false }
                if totalReps != nil { return Double(set.reps ?? 0) + 0.001 >= minReps }
                // A timed row takes time, or distance when Hevy logs the exercise as distance (a farmer's walk).
                if minDuration != nil { return (set.durationSec ?? 0) > 0 || (set.distanceMeters ?? 0) > 0 }
                // A set row takes reps, time, or distance: whatever Hevy logs for the exercise.
                return Double(set.reps ?? 0) + 0.001 >= minReps || (set.durationSec ?? 0) > 0 || (set.distanceMeters ?? 0) > 0
            }
            // A distance set, on a timed row, counts as one full set of the row's time.
            let rowSets = max(params["sets"]?.doubleValue ?? 1, 1)
            let perSet = (minDuration ?? 0) / rowSets
            let sets = matching.flatMap(\.sets).filter { set in
                guard working(set) else { return false }
                guard let minWeight, minDuration == nil else { return true }
                return (set.weightKg ?? 0) + 0.001 >= minWeight
            } + standIns.flatMap(\.sets).filter(working)
            guard !sets.isEmpty else { continue }
            if minDuration != nil {
                total += sets.reduce(0) { $0 + (($1.durationSec ?? 0) > 0 ? ($1.durationSec ?? 0) : perSet) }
            } else if totalReps != nil {
                total += Double(sets.reduce(0) { $0 + ($1.reps ?? 0) })
            } else {
                total += Double(sets.count)
            }
            workoutIds.append(workout.id)
            latest = max(latest ?? workout.end, workout.end)
        }
        guard total > 0 else { return .unchanged }

        let key = templateId ?? rowKey
        let mode = minDuration != nil ? "time" : totalReps != nil ? "reps" : "sets"
        let evidence = Evidence.make(
            source: "hevy",
            externalId: "hevy:\(mode):\(context.dayKey):\(key)",
            payload: "hevy|\(mode)|\(key)|\(context.dayKey)|\(total)|\(workoutIds.sorted().joined(separator: ","))",
            timestamp: latest ?? context.now
        )
        if context.claimed.covers(evidence) {
            return .failed(reason: "Those sets were already used for another quest today.")
        }
        let target = minDuration ?? totalReps ?? params["sets"]?.doubleValue ?? quest.progress.target
        guard total + 0.001 >= target else {
            // Time mode shows minutes or seconds, matching the quest's unit.
            let shown = minDuration != nil && quest.progress.unit == "min" ? total / 60 : total
            return .progress(current: min(shown, quest.progress.target), evidence: evidence)
        }
        return .completed(evidence: evidence)
    }

    /// Lifts that stand in for a split lift when the gym lacks its equipment. Key: the quest's exercise (any alias).
    /// Value: Hevy name starts that count for it, so "Seated Cable Row - V Grip" and "Lat Pulldown - Close Grip" match.
    /// The stand-ins clear the quest only. They never feed the STR level: a cable stack is not a barbell or a pull-up.
    static let standIns: [(exercises: Set<String>, names: [String])] = [
        // Names as Hevy's exercise templates spell them (GET /v1/exercise_templates), lowercased, without the equipment.
        (Set(StrengthLevel.row.aliases), ["seated cable row", "seated row", "single arm cable row"]),
        (Set(StrengthLevel.pullUps.aliases), ["lat pulldown", "reverse grip lat pulldown", "single arm lat pulldown"]),
        // Heavy and light squat days alike.
        (Set(StrengthLevel.squat.aliases), ["hack squat", "leg press", "front squat"]),
        (["face pull"], ["rear delt reverse fly", "reverse fly single arm", "chest supported reverse fly"]),
        (Set(StrengthLevel.curl.aliases), ["hammer curl", "cross body hammer curl", "seated incline hammer curl", "ez bar biceps curl",
                                           "preacher curl", "seated incline curl", "rope cable curl", "single arm curl", "overhead curl",
                                           "behind the back curl"]),
        // Hevy's "Triceps Extension" is the overhead extension.
        (["skullcrusher", "skull crusher", "lying triceps extension"], ["triceps pushdown", "triceps rope pushdown", "single arm triceps pushdown",
                                                                        "reverse grip triceps pushdown", "triceps pressdown",
                                                                        "overhead triceps extension", "triceps extension"]),
    ]

    static func isStandIn(_ name: String, for exercise: String) -> Bool {
        standIns.contains { $0.exercises.contains(exercise) && $0.names.contains { name.hasPrefix($0) } }
    }

    /// "Lateral Raise (Cable)" → "cable". Nil when the title has no brackets.
    static func equipment(_ title: String) -> String? {
        guard let open = title.lastIndex(of: "("), title.hasSuffix(")") else { return nil }
        return title[title.index(after: open)..<title.index(before: title.endIndex)].trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// "Lateral Raise (Cable)" → "lateral raise (cable)", the key of a split row that asks for that equipment.
    static func fullKey(_ title: String) -> String {
        GymSplit.rowKey(exercise: title, equipment: equipment(title))
    }

    /// "Bench Press (Barbell)" → "bench press". Hevy puts the equipment in brackets at the end.
    static func baseName(_ title: String) -> String {
        var name = title
        if let open = name.lastIndex(of: "("), name.hasSuffix(")") {
            name = String(name[..<open])
        }
        return name.trimmingCharacters(in: .whitespaces).lowercased()
    }
}

/// Stretch mode (`stretchMinutes`): the day's stretching time from every auto-tracked source.
/// Hevy: timed working sets of stretch exercises, or any timed set in a stretch or mobility workout.
/// Apple Health: flexibility, yoga, cooldown, and mind-and-body workouts.
/// Hevy can also write its workouts to Apple Health, so the larger source counts, not the sum.
enum StretchTime {
    /// Matched as whole words in the exercise name, so "Bulgarian Split Squat" is not a stretch.
    static let exerciseWords: Set<String> = ["stretch", "stretches", "stretching", "splits", "pose", "yoga", "mobility",
                                             "pigeon", "cobra", "butterfly", "pancake", "frog", "flexibility"]
    static let splitNames: Set<String> = ["front split", "side split", "middle split", "split", "deep squat", "deep squat hold"]
    static let workoutWords: Set<String> = ["stretch", "stretching", "mobility", "yoga", "flexibility", "cooldown"]
    static let healthSports: Set<String> = ["flexibility"]

    static func isStretchExercise(_ title: String) -> Bool {
        let name = HevySetsVerifier.baseName(title).replacingOccurrences(of: "-", with: " ")
        if splitNames.contains(name) { return true }
        return !exerciseWords.isDisjoint(with: words(name))
    }

    static func isStretchWorkout(_ title: String) -> Bool {
        !workoutWords.isDisjoint(with: words(title.lowercased()))
    }

    static func hevySeconds(_ workouts: [HevyWorkout]) -> Double {
        workouts.reduce(0) { total, workout in
            let wholeWorkout = isStretchWorkout(workout.title)
            return total + workout.exercises
                .filter { wholeWorkout || isStretchExercise($0.title) }
                .flatMap(\.sets)
                .filter(\.isWorking)
                .reduce(0) { $0 + max(0, $1.durationSec ?? 0) }
        }
    }

    static func healthSeconds(_ workouts: [WorkoutEvent]) -> Double {
        workouts.filter { healthSports.contains($0.sport) }.reduce(0) { $0 + max(0, $1.movingTimeSec) }
    }

    static func evaluate(quest: Quest, context: VerificationContext, minutes: Double) -> VerificationResult {
        let hevy = context.integrations.hevy
        let hevyOn = hevy.configured && hevy.available
        let hevyTotal = hevyOn ? hevySeconds(hevy.workouts) : 0
        let healthTotal = healthSeconds(context.integrations.health.workouts)
        let total = max(hevyTotal, healthTotal)
        guard total > 0 else {
            return hevyOn || context.integrations.health.access == .requested
                ? .unchanged
                : .incomplete(reason: "Log stretches as timed sets in Hevy, or a Flexibility workout in Apple Health.")
        }
        let source = hevyTotal >= healthTotal ? "hevy" : "healthkit"
        let evidence = Evidence.make(
            source: source,
            externalId: "\(source):stretch:\(context.dayKey)",
            payload: "\(source)|stretch|\(context.dayKey)|\(total)",
            timestamp: context.now
        )
        guard total + 0.001 >= minutes * 60 else {
            return .progress(current: min((total / 60).rounded(.down), quest.progress.target), evidence: evidence)
        }
        return .completed(evidence: evidence)
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.split(whereSeparator: { !$0.isLetter }).map(String.init))
    }
}

/// The longest matching workout that no other quest used today, so two 10K rows need two runs.
private func workoutResult(_ matches: [CanonicalWorkout], quest: Quest, context: VerificationContext, source: String) -> VerificationResult {
    guard !matches.isEmpty else { return .unchanged }
    for workout in matches.sorted(by: { $0.movingTimeSec > $1.movingTimeSec }) {
        let evidence = Evidence.make(
            source: source,
            externalId: "\(Evidence.workoutPrefix)\(workout.id)",
            payload: "\(source)|\(workout.id)|\(context.dayKey)|\(Int(workout.movingTimeSec))",
            timestamp: workout.end,
            recordings: workout.members.map(\.id),
            sessionStart: workout.start,
            family: workout.sportFamily.rawValue
        )
        // Already used under another source's id, or seen again through one source alone: still the same workout.
        if !context.claimed.covers(evidence) {
            return .completed(evidence: evidence)
        }
    }
    return .failed(reason: "That workout was already used for another quest today.")
}

private func scalarResult(
    current: Double,
    minimum: Double,
    quest: Quest,
    context: VerificationContext,
    source: String,
    externalId: String
) -> VerificationResult {
    let evidence = Evidence.make(
        source: source,
        externalId: externalId,
        payload: "\(source)|\(externalId)|\(context.dayKey)|\(current)",
        timestamp: context.now
    )
    if context.claimed.covers(evidence) {
        return .failed(reason: "That evidence was already used for another quest today.")
    }
    guard current + 0.001 >= minimum else {
        guard current > 0 else { return .unchanged }
        return .progress(current: min(current, quest.progress.target), evidence: evidence)
    }
    return .completed(evidence: evidence)
}

/// Distance targets for runs and walks. Param: `minDistanceMeters`; the quest shows km (`[6.2/10km]`).
enum DistanceRule {
    /// GPS tracks round. A run within 50 m of the target counts.
    static let toleranceMeters = 50.0

    static func minimumMeters(_ quest: Quest) -> Double? {
        quest.verification.params["minDistanceMeters"]?.doubleValue
    }

    static func meets(_ workout: CanonicalWorkout, _ minimum: Double?) -> Bool {
        guard let minimum else { return true }
        return (workout.distanceMeters ?? 0) + toleranceMeters >= minimum
    }

    /// Km rounded down to one decimal, so 9.99 km never shows as 10.
    static func kilometers(_ meters: Double) -> Double {
        (max(meters, 0) / 100).rounded(.down) / 10
    }

    /// The longest matching workout that has not reached the distance yet, as partial progress.
    static func progress(_ candidates: [CanonicalWorkout], quest: Quest, context: VerificationContext, source: String) -> VerificationResult {
        guard let workout = candidates.filter({ ($0.distanceMeters ?? 0) > 0 && !context.claimed.covers($0) }).max(by: { ($0.distanceMeters ?? 0) < ($1.distanceMeters ?? 0) }),
              let meters = workout.distanceMeters else { return .unchanged }
        let evidence = Evidence.make(
            source: source,
            externalId: "\(Evidence.workoutPrefix)\(workout.id)",
            payload: "\(source)|\(workout.id)|\(context.dayKey)|\(Int(meters))",
            timestamp: workout.end,
            recordings: workout.members.map(\.id),
            sessionStart: workout.start,
            family: workout.sportFamily.rawValue
        )
        return .progress(current: min(kilometers(meters), quest.progress.target), evidence: evidence)
    }
}

enum IntegrationMatch {
    static func strings(_ value: JSONValue?) -> [String] {
        guard case .array(let values)? = value else { return [] }
        return values.compactMap(\.stringValue)
    }

    static func matches(_ workout: CanonicalWorkout, types: [String]) -> Bool {
        if types.isEmpty { return true }
        return types.contains { type in
            let family = SportFamily.from(type)
            if family != .other && family == workout.sportFamily { return true }
            return workout.members.contains { $0.sport.lowercased() == type.lowercased() }
        }
    }

    static func matchesActivity(_ workout: CanonicalWorkout, activity: String?) -> Bool {
        guard let activity, !activity.isEmpty else { return true }
        let family = SportFamily.from(activity)
        if family != .other && family == workout.sportFamily { return true }
        return workout.members.contains { $0.sport.lowercased().contains(activity.lowercased()) }
    }
}

/// One workout clears one quest, whichever source names it first.
enum WorkoutClaimRules {
    static func check() -> [String] {
        var errors: [String] = []
        let catalog = FallbackCatalog.bundled()
        guard let now = QuestDay.time(on: "2026-10-05", minutes: 60) else { return ["could not build claim dates"] }
        func recording(_ source: String, _ id: String, startsAfter seconds: TimeInterval) -> WorkoutEvent {
            let start = now.addingTimeInterval(3_600 + seconds)
            return WorkoutEvent(source: source, externalId: id, sport: source == "strava" ? "Run" : "running", start: start,
                                end: start.addingTimeInterval(3_300), movingTimeSec: 3_300, distanceMeters: 10_030)
        }
        func data(_ dayKey: String, strava: [WorkoutEvent], health: [WorkoutEvent]) -> DayIntegrationSnapshot {
            DayIntegrationSnapshot.make(
                whoop: .disconnected(dayKey: dayKey, reason: ""),
                strava: StravaDayReading(available: true, configured: true, reason: "", dayKey: dayKey, activities: strava),
                health: HealthDaySummary(access: .requested, workouts: health)
            )
        }
        func pass(_ snapshot: inout GameSnapshot, _ data: DayIntegrationSnapshot) {
            for quest in snapshot.bundle.quests where quest.status != .completed {
                let context = snapshot.verificationContext(for: quest, now: now, timerElapsed: nil, userConfirmed: false, integrations: data)
                if case .completed(let evidence) = VerifierRegistry.verifier(for: quest.verification.method).evaluate(quest: quest, context: context) {
                    _ = snapshot.apply(.completed(evidence: evidence), questId: quest.id, now: now)
                }
            }
        }
        func runsDone(_ snapshot: GameSnapshot) -> Int {
            snapshot.bundle.quests.filter { TrainingDay.isRaceRun($0) && $0.status == .completed }.count
        }
        let health = recording("healthkit", "claim-hk", startsAfter: 0), strava = recording("strava", "claim-strava", startsAfter: 20)

        // A penalty day holds a Penalty 10K and the day's 10K. Apple Health reports the one run first, Strava later.
        // The session then takes Strava's id. It is still the same run, so it clears one row only.
        var day = GameSnapshot.fresh(catalog: catalog, now: now)
        day.player.penaltyOpen = true
        day.rebuildBundle(catalog: catalog, now: now)
        let dayKey = day.bundle.dayKey
        pass(&day, data(dayKey, strava: [], health: [health]))
        if runsDone(day) != 1 || day.player.penaltyOpen { errors.append("a run in Apple Health should clear the penalty 10K") }
        pass(&day, data(dayKey, strava: [strava], health: [health]))
        if runsDone(day) != 1 { errors.append("the same run under its Strava id should not clear a second 10K, got \(runsDone(day)) runs done") }
        // Apple Health gives nothing on a later read (a locked phone): Strava's copy alone is still the same run.
        var locked = GameSnapshot.fresh(catalog: catalog, now: now)
        locked.player.penaltyOpen = true
        locked.rebuildBundle(catalog: catalog, now: now)
        pass(&locked, data(dayKey, strava: [], health: [health]))
        pass(&locked, data(dayKey, strava: [strava], health: []))
        if runsDone(locked) != 1 { errors.append("the Strava copy alone should not clear a second 10K, got \(runsDone(locked)) runs done") }
        // A second, real run still clears the day's 10K.
        let second = recording("strava", "claim-second", startsAfter: 20_000)
        pass(&day, data(dayKey, strava: [strava, second], health: [health]))
        if runsDone(day) != 2 { errors.append("a second run should clear the second 10K") }
        return errors
    }
}
