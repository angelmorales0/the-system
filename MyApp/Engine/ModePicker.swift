import Foundation

struct ModePickerInput: Equatable {
    var spendingFullRecovery: Bool
    var readinessBand: ReadinessBand
    var sleepPerformance: Int?
    /// True on a weekend rest day (`GameSnapshot.restDue`).
    var restDue = false
}

struct ModeDecision: Equatable {
    var selectedMode: QuestMode
    /// Band that sizes the Training day. WHOOP readiness, one step lower after a poor night.
    var trainingBand: ReadinessBand
    var reasonCodes: [String]
    var lockedByRules: Bool
}

/// Rules-only day mode. The LLM is not allowed to override this once it exists.
/// Every day is Performance Training unless the player spends a Full Recovery token or a free rest day
/// (`RestDays`). Readiness and sleep size the Training day through `trainingBand`; they never pick a different mode.
/// An open penalty does not pick a mode; `PenaltyQuests` adds its rows to the day.
enum ModePicker {
    /// Sleep performance under this drops the training band one step.
    static let lowSleepPerformance = 60
    /// The run window: today and the six quest days before it.
    static let restEveryDays = 7
    static let weeklyRestReason = "weekly_rest"

    static func decide(_ input: ModePickerInput) -> ModeDecision {
        let band = trainingBand(readiness: input.readinessBand, sleepPerformance: input.sleepPerformance)
        if input.spendingFullRecovery {
            return lock(.fullRecovery, band, ["full_recovery_spent"])
        }
        if input.restDue {
            return lock(.fullRecovery, band, [weeklyRestReason])
        }
        var reasons = ["readiness_\(input.readinessBand.rawValue)"]
        if band != input.readinessBand {
            reasons.append("sleep_low")
        }
        return lock(.performanceTraining, band, reasons)
    }

    /// Green, yellow, or red WHOOP readiness, one step lower when sleep performance is under 60%.
    static func trainingBand(readiness: ReadinessBand, sleepPerformance: Int?) -> ReadinessBand {
        guard let sleep = sleepPerformance, sleep < lowSleepPerformance else { return readiness }
        switch readiness {
        case .green: return .yellow
        case .yellow, .red: return .red
        }
    }

    static func checkFixtures() -> [String] {
        var errors: [String] = []
        func expect(_ input: ModePickerInput, _ mode: QuestMode, _ band: ReadinessBand, _ reasons: [String]) {
            let decision = decide(input)
            if decision.selectedMode != mode || decision.trainingBand != band || decision.reasonCodes != reasons || decision.lockedByRules != true {
                errors.append("expected \(mode.rawValue)/\(band.rawValue) \(reasons) got \(decision.selectedMode.rawValue)/\(decision.trainingBand.rawValue) \(decision.reasonCodes) locked=\(decision.lockedByRules)")
            }
        }

        expect(sample(spendingFullRecovery: true, readinessBand: .green), .fullRecovery, .green, ["full_recovery_spent"])
        expect(sample(readinessBand: .green, restDue: true), .fullRecovery, .green, [weeklyRestReason])
        expect(sample(readinessBand: .red, sleepPerformance: 40, restDue: true), .fullRecovery, .red, [weeklyRestReason])
        expect(sample(spendingFullRecovery: true, readinessBand: .green, restDue: true), .fullRecovery, .green, ["full_recovery_spent"])
        expect(sample(readinessBand: .green), .performanceTraining, .green, ["readiness_green"])
        expect(sample(readinessBand: .yellow), .performanceTraining, .yellow, ["readiness_yellow"])
        expect(sample(readinessBand: .red), .performanceTraining, .red, ["readiness_red"])
        expect(sample(readinessBand: .green, sleepPerformance: 59), .performanceTraining, .yellow, ["readiness_green", "sleep_low"])
        expect(sample(readinessBand: .yellow, sleepPerformance: 59), .performanceTraining, .red, ["readiness_yellow", "sleep_low"])
        expect(sample(readinessBand: .red, sleepPerformance: 40), .performanceTraining, .red, ["readiness_red"])
        expect(sample(readinessBand: .green, sleepPerformance: 60), .performanceTraining, .green, ["readiness_green"])
        expect(sample(readinessBand: .green, sleepPerformance: nil), .performanceTraining, .green, ["readiness_green"])
        return errors
    }

    private static func lock(_ mode: QuestMode, _ band: ReadinessBand, _ reasons: [String]) -> ModeDecision {
        ModeDecision(selectedMode: mode, trainingBand: band, reasonCodes: reasons, lockedByRules: true)
    }

    private static func sample(
        spendingFullRecovery: Bool = false,
        readinessBand: ReadinessBand = .green,
        sleepPerformance: Int? = 80,
        restDue: Bool = false
    ) -> ModePickerInput {
        ModePickerInput(
            spendingFullRecovery: spendingFullRecovery,
            readinessBand: readinessBand,
            sleepPerformance: sleepPerformance,
            restDue: restDue
        )
    }
}

/// Free rest days. Each Monday-to-Sunday quest week gives 2, and the player spends them on any day that week.
/// An unused rest day ends with its week.
enum RestDays {
    static let perWeek = 2
    /// Rest days kept on record, more than the longest lookup needs.
    static let keepDays = 40

    /// The Monday of the quest week that holds `dayKey`.
    static func weekKey(of dayKey: String) -> String {
        guard let date = QuestDay.date(from: dayKey) else { return dayKey }
        let weekday = QuestDay.calendar.component(.weekday, from: date)  // Sunday is 1.
        return QuestDay.key(byAddingDays: -((weekday + 5) % 7), to: dayKey)
    }

    /// Rest days the quest week that holds `dayKey` gives. Every week gives the same number.
    static func allowance(on dayKey: String) -> Int { perWeek }

    /// Self-checks of other rules turn this off, so a run of test days never lands on a weekend rest. On in the app.
    static var automaticWeekends = true

    /// Saturday and Sunday of the quest week that starts on the Monday `week`.
    static func weekendKeys(week: String) -> [String] {
        [QuestDay.key(byAddingDays: 5, to: week), QuestDay.key(byAddingDays: 6, to: week)]
    }

    /// Saturday and Sunday rest by themselves. A rest day a broken contract took (`forfeited`) makes that week's
    /// Sunday train first, then its Saturday, so a contract judged on a Saturday never ends the rest under way.
    static func weekendRest(on dayKey: String, forfeited: Int) -> Bool {
        guard automaticWeekends, let index = weekendKeys(week: weekKey(of: dayKey)).firstIndex(of: dayKey) else { return false }
        // Saturday ranks 1 and Sunday 0: a day rests while fewer rest days were taken than its rank allows.
        return (1 - index) >= forfeited
    }
}

/// The weekly rest days and the run rest, played out over real quest days.
enum RestRules {
    static func check() -> [String] {
        var errors: [String] = []
        let catalog = FallbackCatalog.bundled()
        guard let dayOne = QuestDay.time(on: "2026-10-05", minutes: 60) else { return ["could not build rest dates"] }
        func day(_ offset: Int) -> Date { dayOne.addingTimeInterval(Double(offset) * 86_400) }
        func finishRequired(_ snapshot: inout GameSnapshot, now: Date) {
            for quest in snapshot.bundle.quests where quest.kind != .optional && quest.status != .completed {
                let evidence = Evidence.make(source: "rest_check", externalId: "rest:\(quest.id)", payload: "rest|\(quest.id)", timestamp: now)
                snapshot.apply(.completed(evidence: evidence), questId: quest.id, now: now)
            }
        }

        // Weeks run Monday to Sunday, and every week gives 2 rest days.
        if RestDays.weekKey(of: "2026-10-05") != "2026-10-05" || RestDays.weekKey(of: "2026-10-11") != "2026-10-05" || RestDays.weekKey(of: "2026-10-12") != "2026-10-12" {
            errors.append("a quest week should run Monday to Sunday")
        }
        let weeks = (0..<52).map { QuestDay.key(byAddingDays: $0 * 7, to: "2026-10-05") }
        if weeks.contains(where: { RestDays.allowance(on: $0) != 2 || RestDays.allowance(on: QuestDay.key(byAddingDays: 6, to: $0)) != 2 }) {
            errors.append("every week should give 2 rest days")
        }

        // Monday to Friday train. Saturday and Sunday rest by themselves: Full Recovery, "Rest Day", no token spent,
        // and no lifts. Burpees and Stretching hold every day, so the rest day keeps one burpee row and the Stretching row.
        var week = GameSnapshot.fresh(catalog: catalog, now: dayOne)
        let bank = week.player.fullRecoveryBank
        for offset in 0..<7 {
            let weekend = offset >= 5
            if weekend {
                if week.bundle.mode != .fullRecovery || week.bundle.headerLine != GameSnapshot.restDayHeader || !week.isRestDay || week.player.fullRecoveryBank != bank {
                    errors.append("day \(offset + 1) should be a free Rest Day, got \(week.bundle.mode) \(week.bundle.headerLine)")
                }
                if week.bundle.quests.contains(where: { TrainingDay.isRaceRun($0) || (TrainingDay.isStrength($0) && $0.id != DailyStretch.questId) })
                    || week.bundle.quests.filter(RunBurpees.isBurpeeRow).map(\.title) != ["200 Burpees"] {
                    errors.append("a Rest Day should hold one burpee row, no run, and no lifts, got \(week.bundle.quests.map(\.title))")
                }
                if !week.missesRequiredSet { errors.append("open burpees and Stretching on a Rest Day should still count as missed") }
                if !week.bundle.quests.contains(where: { $0.id == DailyStretch.questId }) {
                    errors.append("a Rest Day should keep the Stretching row, got \(week.bundle.quests.map(\.title))")
                }
            } else if week.bundle.mode != .performanceTraining || week.isRestDay {
                errors.append("day \(offset + 1) should train, got \(week.bundle.mode)")
            }
            if week.restDue(on: week.bundle.dayKey) != weekend { errors.append("only Saturday and Sunday should rest, day \(offset + 1)") }
            finishRequired(&week, now: day(offset))
            week.refreshIfNeeded(catalog: catalog, now: day(offset + 1))
        }
        if week.bundle.mode != .performanceTraining || week.player.penaltyOpen { errors.append("the Monday after the weekend should train with no penalty") }
        if week.restAvailable(on: week.bundle.dayKey) { errors.append("the planner should not make a day rest") }

        // A missed rest day opens a penalty, which waits for Monday. A token day still forgives every row.
        var skipped = GameSnapshot.fresh(catalog: catalog, now: day(5))
        skipped.refreshIfNeeded(catalog: catalog, now: day(6))
        if !skipped.player.penaltyOpen || !PenaltyQuests.rows(in: skipped.bundle).isEmpty || !skipped.isRestDay {
            errors.append("burpees missed on Saturday should open a penalty that waits through Sunday")
        }
        var tokenDay = GameSnapshot.fresh(catalog: catalog, now: dayOne)
        _ = tokenDay.spendFullRecovery(catalog: catalog, now: dayOne)
        if tokenDay.missesRequiredSet { errors.append("a token day should forgive every row") }
        // The rest day's burpees can still become the 10K, and the rebuild keeps the pick.
        var restRun = GameSnapshot.fresh(catalog: catalog, now: day(5))
        if let id = restRun.bundle.quests.first(where: RunBurpees.isBurpeeRow)?.id {
            if restRun.swapBurpeesToRun(id: id) != nil { errors.append("rest-day burpees should switch to the 10K") }
            restRun.rebuildBundle(catalog: catalog, now: day(5))
            if restRun.bundle.quests.contains(where: RunBurpees.isBurpeeRow) || !restRun.bundle.quests.contains(where: { $0.id == id && NoGymDay.isTenK($0) }) {
                errors.append("a rest day's run pick should stay after a rebuild, got \(restRun.bundle.quests.map(\.title))")
            }
        }

        // A token on a Rest Day stays in the bank.
        var saturday = GameSnapshot.fresh(catalog: catalog, now: day(5))
        if saturday.spendFullRecovery(catalog: catalog, now: day(5)).contains("tomorrow") || saturday.player.fullRecoveryBank != bank {
            errors.append("a token on a Rest Day should stay in the bank")
        }

        // A penalty that is open on a rest day waits for Monday, as on a token day. The rest day is not lost.
        var late = GameSnapshot.fresh(catalog: catalog, now: day(5))
        late.player.penaltyOpen = true
        late.rebuildBundle(catalog: catalog, now: day(5))
        if late.bundle.mode != .fullRecovery || !late.isRestDay || !PenaltyQuests.rows(in: late.bundle).isEmpty {
            errors.append("a penalty on a Rest Day should wait, got \(late.bundle.headerLine) \(late.bundle.quests.map(\.title))")
        }
        late.refreshIfNeeded(catalog: catalog, now: day(6))
        late.refreshIfNeeded(catalog: catalog, now: day(7))
        if late.bundle.mode != .performanceTraining || PenaltyQuests.rows(in: late.bundle).isEmpty {
            errors.append("the penalty should return on the Monday after the weekend")
        }

        // The app stayed open past the end of a missed day: a token judges that day first.
        var stale = GameSnapshot.fresh(catalog: catalog, now: dayOne)
        let today = stale.bundle.dayKey
        let message = stale.spendFullRecovery(catalog: catalog, now: day(1))
        if !stale.player.penaltyOpen || stale.questHistory.first?.dayKey != today || stale.questHistory.first?.missedRequired != true
            || stale.bundle.dayKey != QuestDay.key(for: day(1)) {
            errors.append("a token after a missed day ended should still open its penalty, got \(message)")
        }

        // "No gym today" ends when the day becomes a rest day, and the record does not keep it.
        var swapped = GameSnapshot.fresh(catalog: catalog, now: dayOne)
        _ = swapped.setNoGym(true, catalog: catalog, now: dayOne)
        _ = swapped.spendFullRecovery(catalog: catalog, now: dayOne)
        swapped.refreshIfNeeded(catalog: catalog, now: day(1))
        if swapped.noGymDayKey != nil || swapped.questHistory.first?.noGym != false {
            errors.append("a Full Recovery day should end No gym today")
        }

        // A rest day a broken contract took makes Sunday train, then Saturday. The next week rests again.
        var taken = GameSnapshot.fresh(catalog: catalog, now: dayOne)
        taken.habits.restDaysForfeited[RestDays.weekKey(of: today)] = 1
        let sat = QuestDay.key(for: day(5)), sun = QuestDay.key(for: day(6))
        if !taken.restDue(on: sat) || taken.restDue(on: sun) || taken.restDaysLeft(on: today) != RestDays.perWeek - 1 {
            errors.append("one taken rest day should make Sunday train and keep Saturday")
        }
        taken.habits.restDaysForfeited[RestDays.weekKey(of: today)] = 2
        if taken.restDue(on: sat) || taken.restDue(on: sun) || !taken.restDue(on: QuestDay.key(for: day(12))) {
            errors.append("two taken rest days should make the whole weekend train, and the next weekend rest")
        }

        // The run checks below test the run itself, not the burpees that are its default.
        RunBurpees.byDefault = false
        defer { RunBurpees.byDefault = true }
        // Run rest offline: 50 km in the last six quest days drops today's run rows and keeps the lifts.
        var ran = GameSnapshot.fresh(catalog: catalog, now: dayOne)
        let runRecord = QuestRecord(title: "10K Run", kind: .daily, stat: .END, method: .stravaActivity, params: [:], target: 10, done: 10, unit: "km", status: .completed)
        ran.questHistory = (1...5).map { daysAgo in
            QuestDayRecord(dayKey: QuestDay.key(byAddingDays: -daysAgo, to: ran.bundle.dayKey), mode: .performanceTraining, trainingBand: .green,
                           noGym: false, generatedBy: "fallback", missedRequired: false, quests: [runRecord])
        }
        ran.rebuildBundle(catalog: catalog, now: dayOne)
        if ran.bundle.quests.contains(where: { TrainingDay.isRaceRun($0) }) || !ran.bundle.quests.contains(where: { TrainingDay.isStrength($0) && $0.id != DailyStretch.questId }) {
            errors.append("50 km in six days should drop the run and keep the lifts, got \(ran.bundle.quests.map(\.title))")
        }
        // "No gym today" adds one 10K that never counts: one run on a full window, two when the window needs one.
        var noGym = ran
        _ = noGym.setNoGym(true, catalog: catalog, now: dayOne)
        if noGym.bundle.quests.filter({ TrainingDay.isRaceRun($0) }).count != 1 {
            errors.append("a no-gym day on a full window should run only the added 10K, got \(noGym.bundle.quests.map(\.title))")
        }
        ran.questHistory.removeLast()
        ran.rebuildBundle(catalog: catalog, now: dayOne)
        if !ran.bundle.quests.contains(where: { TrainingDay.isRaceRun($0) }) { errors.append("40 km in six days should keep the run") }
        var noGymShort = ran
        _ = noGymShort.setNoGym(true, catalog: catalog, now: dayOne)
        if noGymShort.bundle.quests.filter({ TrainingDay.isRaceRun($0) }).count != 2 {
            errors.append("a no-gym day with 40 km behind it should run the window's 10K plus the added one, got \(noGymShort.bundle.quests.map(\.title))")
        }
        // Offline, a past no-gym day's added 10K comes off the window too.
        var discounted = ran
        discounted.questHistory.append(QuestDayRecord(dayKey: QuestDay.key(byAddingDays: -5, to: ran.bundle.dayKey), mode: .performanceTraining, trainingBand: .green,
                                                      noGym: true, generatedBy: "fallback", missedRequired: false, quests: [runRecord]))
        if discounted.loggedRunKm(before: discounted.bundle.dayKey) != 40 {
            errors.append("a no-gym day's single 10K should give the window nothing, got \(discounted.loggedRunKm(before: discounted.bundle.dayKey))")
        }
        return errors
    }
}

/// Today's rest signals from the data the phone already holds, weighed into one rest-or-train answer.
/// `saysRest` decides, so a bad run of days rests. One bad night never
/// rests on its own; two red mornings, critical HP, or a full fatigue meter do.
enum RestScore {
    struct Input: Equatable {
        var readinessBand: ReadinessBand?
        /// The training band the app recorded for yesterday's quest day.
        var yesterdayBand: ReadinessBand?
        var sleepPerformance: Int?
        var hrv: Double?
        var hrvBaseline: Double?
        /// 0...100.
        var fatigue: Int = 0
        var hpCritical = false
    }

    struct Result: Equatable {
        var points: Int
        var signals: [String]
        var saysRest: Bool { points >= RestScore.restAt }
        /// The one-sentence reason the Rest Day shows when the app, not the planner, picks the rest.
        var reason: String {
            let lead = signals.first.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "The System calls a rest"
            return "\(lead). Rest to protect the next block."
        }
    }

    /// Points at or above this rest the day.
    static let restAt = 3
    /// A hard day peaks near 94 on the fatigue meter, so these sit at the top of it.
    static let highFatigue = 100
    static let raisedFatigue = 90
    /// HRV under this share of the running baseline counts as low.
    static let lowHrvShare = TrainingHistory.hrvDropShare

    static func score(_ input: Input) -> Result {
        var points = 0
        var signals: [String] = []
        func add(_ value: Int, _ text: String) {
            points += value
            signals.append(text)
        }
        if input.hpCritical { add(3, "HP is critical, under \(Int(HitPoints.criticalFraction * 100))% of max") }
        if input.fatigue >= highFatigue {
            add(3, "fatigue is at \(input.fatigue) of 100")
        } else if input.fatigue >= raisedFatigue {
            add(1, "fatigue is raised, \(input.fatigue) of 100")
        }
        switch input.readinessBand {
        case .red:
            if input.yesterdayBand == .red {
                add(3, "recovery in the red two mornings in a row")
            } else {
                add(2, "recovery in the red this morning")
            }
        case .yellow:
            add(1, "recovery in the yellow this morning")
        case .green, nil:
            break
        }
        if let sleep = input.sleepPerformance, sleep < ModePicker.lowSleepPerformance {
            add(1, "sleep performance \(sleep)%, under \(ModePicker.lowSleepPerformance)%")
        }
        if let hrv = input.hrv, let baseline = input.hrvBaseline, baseline > 0, hrv < baseline * lowHrvShare {
            add(1, "HRV \(Int(((1 - hrv / baseline) * 100).rounded()))% under its baseline")
        }
        return Result(points: points, signals: signals)
    }

    static func check() -> [String] {
        var errors: [String] = []
        func expect(_ input: Input, rest: Bool, _ label: String) {
            let result = score(input)
            if result.saysRest != rest { errors.append("\(label) should \(rest ? "rest" : "train"), got \(result.points) points \(result.signals)") }
        }
        expect(Input(), rest: false, "no data")
        expect(Input(readinessBand: .green, sleepPerformance: 45), rest: false, "one bad night")
        expect(Input(readinessBand: .red), rest: false, "one red morning")
        expect(Input(readinessBand: .red, yesterdayBand: .red), rest: true, "two red mornings")
        expect(Input(readinessBand: .red, sleepPerformance: 50), rest: true, "a red morning after a bad night")
        expect(Input(readinessBand: .yellow, sleepPerformance: 50), rest: false, "a yellow morning after a bad night")
        expect(Input(readinessBand: .yellow, sleepPerformance: 50, hrv: 40, hrvBaseline: 60), rest: true, "yellow, low sleep, and low HRV")
        expect(Input(readinessBand: .green, hrv: 59, hrvBaseline: 60), rest: false, "HRV just under baseline")
        expect(Input(fatigue: 100), rest: true, "fatigue at 100")
        expect(Input(fatigue: 99), rest: false, "fatigue at 99 alone")
        expect(Input(readinessBand: .red, fatigue: 90), rest: true, "a red morning with raised fatigue")
        expect(Input(hpCritical: true), rest: true, "critical HP")
        let two = score(Input(readinessBand: .red, yesterdayBand: .red))
        if two.reason != "Recovery in the red two mornings in a row. Rest to protect the next block." { errors.append("the reason should lead with the first signal, got \(two.reason)") }
        if score(Input()).reason != "The System calls a rest. Rest to protect the next block." { errors.append("a reason with no signals should still read, got \(score(Input()).reason)") }
        return errors
    }
}
