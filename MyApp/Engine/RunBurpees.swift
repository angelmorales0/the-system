import Foundation

/// The day's 10K Run can be done as burpees instead (200 until 2027-01-20, then 333, see `BurpeeTarget`), logged in Hevy. The player picks it under the run row.
///
/// The row keeps its id, so rebuilds, the day's record, and the no-gym rules still see one workout row. While it is
/// burpees it is a Hevy rep row ("Burpee", the day's reps in any number of sets), and the day's Hevy routine holds it as
/// one set of them. The swap icon on the row brings the run back while no burpee is logged.
/// Burpees count for one row only: a day whose penalty is burpees keeps its run, and the other way round.
/// The burpee count of a quest day, for the run swap, the burpee penalty, and the 5K streak:
/// 200 until 2027-01-20, then 333 from that day on.
enum BurpeeTarget {
    static let early = 200
    static let full = 333
    static let fullFromDayKey = "2027-01-20"

    static func reps(on dayKey: String) -> Int { dayKey >= fullFromDayKey ? full : early }

    static func check() -> [String] {
        var errors: [String] = []
        if reps(on: "2026-12-11") != 200 || reps(on: "2027-01-19") != 200 { errors.append("burpees should be 200 before 2027-01-20") }
        if reps(on: "2027-01-20") != 333 || reps(on: "2027-06-01") != 333 { errors.append("burpees should be 333 from 2027-01-20") }
        // The new count reaches the rows: a run swapped on 2027-01-20 asks for 333, a penalty too.
        let catalog = FallbackCatalog.bundled()
        guard let day = QuestDay.date(from: fullFromDayKey) else { return errors + ["could not build 2027-01-20"] }
        let bundle = GameSnapshot.fresh(catalog: catalog, now: day).bundle
        if let run = bundle.quests.first(where: { $0.kind == .daily && TrainingDay.isRaceRun($0) }) {
            let row = RunBurpees.burpees(from: run, dayKey: bundle.dayKey)
            if row.progress.target != 333 || row.title != "333 Burpees" { errors.append("a run swapped on 2027-01-20 should ask for 333, got \(row.title)") }
        }
        let penalty = PenaltyQuests.burpeeTemplate(dayKey: fullFromDayKey)
        if penalty.progress.target != 333 || penalty.title != "Penalty 333 Burpees" { errors.append("a burpee penalty on 2027-01-20 should ask for 333, got \(penalty.title)") }
        // A row saved at 200 the day before takes 333 when a 2027-01-20 day is built from it.
        var old = bundle
        if let index = old.quests.firstIndex(where: { $0.kind == .daily && TrainingDay.isRaceRun($0) }) {
            old.quests[index] = RunBurpees.burpees(from: old.quests[index], dayKey: "2027-01-19")
            let healed = GameSnapshot.fresh(catalog: catalog, now: day).keepingBurpeeSwaps(old).quests[index]
            if healed.progress.target != 333 { errors.append("an open 200-burpee row should take 333 on 2027-01-20, got \(healed.progress.target)") }
        }
        return errors
    }
}

struct BurpeeSwap: Codable, Equatable {
    var dayKey: String
    /// The run rows as they were before the swap, to give back on a switch back.
    var runs: [Quest]
    /// The run rows the player switched back to the 10K today, so a rebuild does not make them burpees again.
    var keptRunIds: [String]? = nil
}

enum RunBurpees {
    static func reps(on dayKey: String) -> Int { BurpeeTarget.reps(on: dayKey) }
    static func title(on dayKey: String) -> String { "\(reps(on: dayKey)) Burpees" }
    static let routineSets = 1
    /// Burpees are the default for the day's 10K (`GameSnapshot.defaultingToBurpees`). Self-checks that test the run
    /// itself turn this off. On in the app.
    static var byDefault = true
    /// The param that marks a burpee row made from a run.
    static let markKey = "replacesRun"

    static func isBurpeeRow(_ quest: Quest) -> Bool {
        quest.kind == .daily && quest.verification.method == .hevySets && quest.verification.params[markKey] != nil
    }

    /// An open 10K Run with no km logged yet.
    static func canSwap(_ quest: Quest) -> Bool {
        quest.kind == .daily && NoGymDay.isTenK(quest) && quest.status == .pending && quest.progress.current == 0
    }

    /// A burpee row with no burpee logged yet.
    static func canSwapBack(_ quest: Quest) -> Bool {
        isBurpeeRow(quest) && quest.status == .pending && quest.progress.current == 0
    }

    /// A rest day has no gym and no planned run, but burpees hold every day: it gets one 10K row, which
    /// `defaultingToBurpees` makes the day's burpees. The swap can still pick the run.
    static func addingRestDayRow(_ bundle: QuestBundle, now: Date) -> QuestBundle {
        guard !bundle.quests.contains(where: { isBurpeeRow($0) || ($0.kind == .daily && NoGymDay.isTenK($0)) }) else { return bundle }
        var copy = bundle
        let row = Quest(
            id: "q_\(bundle.dayKey)_rest_burpees",
            title: TrainingDay.tenKTitle,
            kind: .daily,
            stat: .END,
            verification: VerificationSpec(method: .stravaActivity, params: [
                "types": .array([.string("Run")]),
                "minDistanceMeters": .number(TrainingDay.tenKMeters),
            ]),
            deadline: QuestDay.endOfDay(now),
            difficulty: .normal,
            mode: bundle.mode,
            progress: QuestProgress(current: 0, target: 10, unit: "km"),
            status: .pending,
            assignedAt: now
        )
        copy.quests.insert(row, at: min(copy.workoutInsertIndex, copy.quests.count))
        return copy
    }

    /// The 10K Run a burpee row came from, built again when no copy was saved (a row that was burpees by default).
    static func run(from row: Quest) -> Quest {
        var run = row
        run.title = TrainingDay.tenKTitle
        run.verification = VerificationSpec(method: .stravaActivity, params: [
            "types": .array([.string("Run")]),
            "minDistanceMeters": .number(TrainingDay.tenKMeters),
        ])
        run.progress = QuestProgress(current: 0, target: 10, unit: "km")
        run.status = .pending
        run.evidence = []
        return run
    }

    static func burpees(from run: Quest, dayKey: String) -> Quest {
        let reps = reps(on: dayKey)
        var row = run
        row.title = title(on: dayKey)
        row.verification = VerificationSpec(method: .hevySets, params: [
            "exercise": .string(PenaltyQuests.burpeeExercise),
            "totalReps": .number(Double(reps)),
            "sets": .number(Double(routineSets)),
            "reps": .number(Double(reps)),
            markKey: .bool(true),
        ])
        row.progress = QuestProgress(current: 0, target: Double(reps), unit: "reps")
        row.status = .pending
        row.evidence = []
        return row
    }

    static func check() -> [String] {
        var errors: [String] = []
        let catalog = FallbackCatalog.bundled()
        guard let noon = QuestDay.date(from: "2026-11-24") else { return ["could not build the burpee day"] }
        var day = GameSnapshot.fresh(catalog: catalog, now: noon)
        day.bundle.quests.removeAll { $0.kind == .penalty }
        let run = { (quest: Quest) in NoGymDay.isTenK(quest) }
        guard let runId = day.bundle.quests.first(where: { $0.kind == .daily && run($0) })?.id ?? {
            // A day without a planned 10K: add one, as the planner writes it.
            var copy = day.bundle.quests.first { $0.kind == .daily } ?? day.bundle.quests[0]
            copy.id = "q_2026-11-24_run_10k_1"
            copy.title = TrainingDay.tenKTitle
            copy.kind = .daily
            copy.verification = VerificationSpec(method: .stravaActivity, params: ["types": .array([.string("Run")]), "minDistanceMeters": .number(TrainingDay.tenKMeters)])
            copy.progress = QuestProgress(current: 0, target: 10, unit: "km")
            copy.status = .pending
            day.bundle.quests.insert(copy, at: 0)
            return copy.id
        }() else { return ["no run row"] }

        // The swap: same id, a Hevy rep row of 200 burpees (before 2027-01-20), and the run is kept for a switch back.
        if day.swapRunToBurpees(id: runId) != nil { errors.append("an open 10K should become burpees") }
        guard let row = day.bundle.quests.first(where: { $0.id == runId }) else { return errors + ["the swapped row should keep its id"] }
        if !isBurpeeRow(row) || row.progress.target != 200 || row.verification.params["exercise"]?.stringValue != "Burpee" {
            errors.append("the swapped row should be 200 Hevy burpees, got \(row.title) \(row.verification.params)")
        }
        if TrainingDay.isStrength(row) || !TrainingDay.isExercise(row) {
            errors.append("a burpee row should stay an exercise row but not a lift")
        }
        // A rebuild of the day keeps the swap.
        let rebuilt = day.finished(day.bundle.replacing(runId, with: day.burpeeSwap?.runs.first), catalog: catalog, now: noon)
        if rebuilt.quests.first(where: { $0.id == runId }).map({ isBurpeeRow($0) }) != true { errors.append("a rebuilt day should keep the burpees") }
        let plan = HevyRoutine.plan(for: day.bundle, history: [], templates: ["burpee": "T1"])
        let burpee = plan?.exercises.first { $0.name == "Burpee" }
        if burpee?.templateId != "T1" || burpee?.sets.count != 1 || burpee?.sets.first?.repsLow != 200 {
            errors.append("the Hevy routine should hold one set of 200 burpees, got \(String(describing: burpee))")
        }
        // 200 reps or more in Hevy, in any sets, complete the row.
        var hevy = DayIntegrationSnapshot.empty(dayKey: day.bundle.dayKey)
        hevy.hevy = HevyDayReading(available: true, configured: true, reason: "", dayKey: day.bundle.dayKey, workouts: [
            HevyWorkout(id: "w1", title: "Workout", start: noon, end: noon.addingTimeInterval(1800), exercises: [
                HevyExercise(title: "Burpee", templateId: "T1", sets: [120, 100, 113].map { HevySet(type: "normal", reps: $0) }),
            ]),
        ])
        let context = VerificationContext(now: noon.addingTimeInterval(3600), dayKey: day.bundle.dayKey, assignedAt: noon, manualConfirmsToday: 0,
                                          timerElapsedSec: nil, userConfirmed: false, integrations: hevy)
        if case .completed = HevySetsVerifier().evaluate(quest: row, context: context) {} else {
            errors.append("333 burpees in Hevy should complete a 200 row")
        }
        // The switch back gives the run as it was.
        var back = day
        if back.swapBurpeesToRun(id: runId) != nil || back.bundle.quests.first(where: { $0.id == runId }).map(run) != true || back.burpeeSwap?.runs.isEmpty != true {
            errors.append("an untouched burpee row should switch back to the 10K")
        }
        // A started row stays as it is.
        var started = day
        if let index = started.bundle.quests.firstIndex(where: { $0.id == runId }) { started.bundle.quests[index].progress.current = 20 }
        if started.swapBurpeesToRun(id: runId) == nil { errors.append("a burpee row with reps logged should not switch back") }
        // A row saved by an older build as 10 sets of 30 gets the 200-rep target, and the lift set cap never cuts it to 90.
        var stale = day
        if let index = stale.bundle.quests.firstIndex(where: { $0.id == runId }) {
            stale.bundle.quests[index].verification.params["sets"] = .number(10)
            stale.bundle.quests[index].verification.params["reps"] = .number(30)
            stale.bundle.quests[index].progress.current = 40
        }
        let healed = stale.finished(stale.bundle, catalog: catalog, now: noon).quests.first { $0.id == runId }
        if healed?.progress.target != 200 || healed?.progress.current != 40 || healed?.progress.bracketLabel != "[40/200]" {
            errors.append("an old 10×30 burpee row should read [40/200] after a rebuild, got \(String(describing: healed?.progress.bracketLabel))")
        }
        var cut = stale.bundle
        if let index = cut.quests.firstIndex(where: { $0.id == runId }) { cut.quests[index].progress.target = 90 }
        if stale.finished(cut, catalog: catalog, now: noon).quests.first(where: { $0.id == runId })?.progress.target != 200 {
            errors.append("a burpee row already cut to 90 should get its 200 back")
        }
        // Burpees count for one row: a burpee penalty keeps the run a run.
        var owed = back
        PenaltyQuests.choiceOverride = .burpees
        owed.player.penaltyOpen = true
        owed.bundle = PenaltyQuests.ensure(in: owed.bundle, open: true, band: .green, catalog: catalog, now: noon)
        PenaltyQuests.choiceOverride = nil
        if owed.swapRunToBurpees(id: runId) == nil { errors.append("a day with burpee penalty should keep its run") }
        if !PenaltyQuests.swapToBurpees(in: day.bundle, now: noon).quests.filter({ PenaltyQuests.isBurpees($0) }).isEmpty {
            errors.append("a day with burpees for its run should keep a run penalty")
        }
        return errors
    }
}

extension RunBurpees {
    /// Burpees by default: a fresh Training day starts with burpees, the swap gives the 10K back for the day,
    /// and a rebuild keeps the player's run. A burpee penalty keeps the day's 10K a run.
    static func defaultCheck() -> [String] {
        var errors: [String] = []
        let catalog = FallbackCatalog.bundled()
        guard let noon = QuestDay.date(from: "2026-12-14") else { return ["could not build the default burpee day"] }
        var day = GameSnapshot.fresh(catalog: catalog, now: noon)
        day.bundle.quests.removeAll { $0.kind == .penalty }
        day.bundle = day.finished(day.bundle, catalog: catalog, now: noon)
        let rows = day.bundle.quests.filter(isBurpeeRow)
        guard rows.count == 1, let row = rows.first else {
            return ["a fresh Training day should start with one burpee row in place of the 10K, got \(day.bundle.quests.map(\.title))"]
        }
        if row.title != "200 Burpees" || day.bundle.quests.contains(where: { $0.kind == .daily && NoGymDay.isTenK($0) }) {
            errors.append("the default row should read 200 Burpees and leave no open 10K, got \(day.bundle.quests.map(\.title))")
        }
        // The swap gives the 10K back, and a rebuild keeps it for the day.
        if day.swapBurpeesToRun(id: row.id) != nil { errors.append("a default burpee row should switch to the 10K") }
        day.bundle = day.finished(day.bundle, catalog: catalog, now: noon)
        if day.bundle.quests.first(where: { $0.id == row.id }).map({ NoGymDay.isTenK($0) && $0.progress.bracketLabel == "[0/10km]" }) != true {
            errors.append("the run the player picked should stay a 10K Run [0/10km] after a rebuild, got \(day.bundle.quests.map(\.title))")
        }
        // Swapping to burpees again works, and the next day starts with burpees again.
        if day.swapRunToBurpees(id: row.id) != nil || day.bundle.quests.first(where: { $0.id == row.id }).map(isBurpeeRow) != true {
            errors.append("the run should switch back to burpees")
        }
        let tomorrow = noon.addingTimeInterval(86_400)
        var next = GameSnapshot.fresh(catalog: catalog, now: tomorrow)
        next.burpeeSwap = BurpeeSwap(dayKey: day.bundle.dayKey, runs: [], keptRunIds: [row.id])
        next.bundle.quests.removeAll { $0.kind == .penalty }
        next.bundle = next.finished(next.bundle, catalog: catalog, now: tomorrow)
        if next.bundle.quests.filter(isBurpeeRow).count != 1 { errors.append("yesterday's pick of the run should not carry over") }
        // A burpee penalty keeps the day's 10K a run: burpees count for one row.
        var owed = GameSnapshot.fresh(catalog: catalog, now: noon)
        PenaltyQuests.choiceOverride = .burpees
        owed.player.penaltyOpen = true
        owed.bundle = owed.finished(owed.bundle, catalog: catalog, now: noon)
        PenaltyQuests.choiceOverride = nil
        if owed.bundle.quests.contains(where: isBurpeeRow) || !owed.bundle.quests.contains(where: { $0.kind == .daily && NoGymDay.isTenK($0) }) {
            errors.append("a day with a burpee penalty should keep its 10K a run, got \(owed.bundle.quests.map(\.title))")
        }
        return errors
    }
}

private extension QuestBundle {
    func replacing(_ id: String, with quest: Quest?) -> QuestBundle {
        guard let quest, let index = quests.firstIndex(where: { $0.id == id }) else { return self }
        var copy = self
        copy.quests[index] = quest
        return copy
    }
}

extension GameSnapshot {
    /// Turns the open 10K Run `id` into the day's burpees. Nil when done, else the reason it did not change.
    mutating func swapRunToBurpees(id: String) -> String? {
        guard let index = bundle.quests.firstIndex(where: { $0.id == id }), RunBurpees.canSwap(bundle.quests[index]) else {
            return "Only an open 10K Run with no km logged can become burpees."
        }
        guard !bundle.quests.contains(where: { PenaltyQuests.isBurpees($0) }) else {
            return "Today's penalty is burpees. Burpees count for one quest only, so the run stays a run."
        }
        var swap = todaysSwap
        swap.runs.removeAll { $0.id == id }
        swap.runs.append(bundle.quests[index])
        swap.keptRunIds?.removeAll { $0 == id }
        burpeeSwap = swap
        bundle.quests[index] = RunBurpees.burpees(from: bundle.quests[index], dayKey: bundle.dayKey)
        return nil
    }

    /// Gives the 10K Run back for the burpee row `id`, while no burpee is logged. The run stays for the day.
    mutating func swapBurpeesToRun(id: String) -> String? {
        guard let index = bundle.quests.firstIndex(where: { $0.id == id }), RunBurpees.canSwapBack(bundle.quests[index]) else {
            return "Burpees are logged for this quest, so it stays burpees."
        }
        var swap = todaysSwap
        bundle.quests[index] = swap.runs.first(where: { $0.id == id }) ?? RunBurpees.run(from: bundle.quests[index])
        swap.runs.removeAll { $0.id == id }
        swap.keptRunIds = (swap.keptRunIds ?? []).filter { $0 != id } + [id]
        burpeeSwap = swap
        return nil
    }

    private var todaysSwap: BurpeeSwap {
        burpeeSwap?.dayKey == bundle.dayKey ? burpeeSwap ?? BurpeeSwap(dayKey: bundle.dayKey, runs: []) : BurpeeSwap(dayKey: bundle.dayKey, runs: [])
    }

    /// Burpees are the default: the day's first open 10K Run starts as burpees, unless the player switched it back to
    /// the run today, the day already holds a burpee row, or the penalty is burpees (burpees count for one row only).
    /// Only one row: a second 10K stays a run, so one set of burpees never fills two rows.
    func defaultingToBurpees(_ bundle: QuestBundle) -> QuestBundle {
        guard RunBurpees.byDefault else { return bundle }
        let picked = burpeeSwap?.dayKey == bundle.dayKey ? Set(burpeeSwap?.runs.map(\.id) ?? []) : []
        if bundle.quests.contains(where: { PenaltyQuests.isBurpees($0) }) {
            // A burpee penalty opened after the day began: an untouched default burpee row becomes the 10K again.
            // A row the player swapped by hand stays, as before.
            var copy = bundle
            for index in copy.quests.indices where RunBurpees.canSwapBack(copy.quests[index]) && !picked.contains(copy.quests[index].id) {
                copy.quests[index] = RunBurpees.run(from: copy.quests[index])
            }
            return copy
        }
        guard !bundle.quests.contains(where: { RunBurpees.isBurpeeRow($0) }) else { return bundle }
        let kept = burpeeSwap?.dayKey == bundle.dayKey ? burpeeSwap?.keptRunIds ?? [] : []
        guard let index = bundle.quests.firstIndex(where: { RunBurpees.canSwap($0) && !kept.contains($0.id) }) else { return bundle }
        var copy = bundle
        copy.quests[index] = RunBurpees.burpees(from: copy.quests[index], dayKey: copy.dayKey)
        return copy
    }

    /// A day that is built again keeps its burpee rows: the planner writes the runs again with the same ids.
    /// An open burpee row saved with another count (an older build, the day before 2027-01-20, or cut by the lift set cap) gets
    /// today's rep target and title, and keeps its logged reps.
    func keepingBurpeeSwaps(_ bundle: QuestBundle) -> QuestBundle {
        var copy = bundle
        for index in copy.quests.indices where RunBurpees.isBurpeeRow(copy.quests[index]) && copy.quests[index].status != .completed {
            let logged = copy.quests[index].progress.current
            let reps = Double(RunBurpees.reps(on: copy.dayKey))
            copy.quests[index].verification = RunBurpees.burpees(from: copy.quests[index], dayKey: copy.dayKey).verification
            copy.quests[index].title = RunBurpees.title(on: copy.dayKey)
            copy.quests[index].progress = QuestProgress(current: min(logged, reps), target: reps, unit: "reps")
        }
        // An open burpee penalty takes today's count too.
        for index in copy.quests.indices where PenaltyQuests.isBurpees(copy.quests[index]) && copy.quests[index].status != .completed {
            let target = Double(PenaltyQuests.burpeeReps(on: copy.dayKey))
            copy.quests[index].title = PenaltyQuests.burpeeTitle(on: copy.dayKey)
            copy.quests[index].verification.params["totalReps"] = .number(target)
            copy.quests[index].progress.target = target
            copy.quests[index].progress.current = min(copy.quests[index].progress.current, target)
        }
        guard let swap = burpeeSwap, swap.dayKey == bundle.dayKey else { return copy }
        for run in swap.runs {
            guard let index = copy.quests.firstIndex(where: { $0.id == run.id }), RunBurpees.canSwap(copy.quests[index]) else { continue }
            copy.quests[index] = RunBurpees.burpees(from: copy.quests[index], dayKey: copy.dayKey)
        }
        return copy
    }
}
