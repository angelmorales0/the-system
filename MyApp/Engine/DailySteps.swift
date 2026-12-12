import Foundation

/// A daily quest: 20,000 steps in the quest day, read from WHOOP (the cycle that covers most of the day). The row shows `[8,234/20,000]` and
/// completes when WHOOP counts 20,000 steps for the day. There is no hand check.
enum DailySteps {
    static let questId = "daily_steps_15k"  // Kept: saved days use this id.
    static let target = 20_000
    static let title = "20K Steps"
    static let unit = "steps"

    static func quest(mode: QuestMode, now: Date) -> Quest {
        Quest(
            id: questId,
            title: title,
            kind: .daily,
            stat: .END,
            verification: VerificationSpec(method: .whoopSteps, params: ["minSteps": .number(Double(target))]),
            deadline: QuestDay.endOfDay(now),
            difficulty: .normal,
            mode: mode,
            progress: QuestProgress(current: 0, target: Double(target), unit: unit),
            status: .pending,
            assignedAt: now
        )
    }

    /// Adds the row once, after the last required quest (after Screen Time), so Home by and Stretching still follow it.
    static func ensure(in bundle: QuestBundle, now: Date) -> QuestBundle {
        guard !bundle.quests.isEmpty || bundle.mode == .fullRecovery, !bundle.quests.contains(where: { $0.id == questId }) else { return bundle }
        var copy = bundle
        let insertAt = copy.quests.firstIndex { $0.id == HomeBy.questId || $0.id == DailyStretch.questId }
            ?? copy.quests.lastIndex(where: { $0.kind != .optional }).map { $0 + 1 } ?? copy.quests.count
        copy.quests.insert(quest(mode: bundle.mode, now: now), at: insertAt)
        return copy
    }

    static func check() -> [String] {
        var errors: [String] = []
        let catalog = FallbackCatalog.bundled()
        guard let noon = QuestDay.date(from: "2026-11-24") else { return ["could not build the steps day"] }
        var day = GameSnapshot.fresh(catalog: catalog, now: noon)
        guard let row = day.bundle.quests.first(where: { $0.id == questId }) else { return ["a fresh day should hold the 20K Steps row"] }
        if row.kind != .daily || row.progress.bracketLabel != "[0/20,000]" {
            errors.append("the steps row should be daily and read [0/20,000], got \(row.kind) \(row.progress.bracketLabel)")
        }
        if day.finished(day.bundle, catalog: catalog, now: noon).quests.filter({ $0.id == questId }).count != 1 {
            errors.append("a rebuilt day should hold one steps row")
        }
        func data(_ steps: Double?, failed: Bool = false) -> DayIntegrationSnapshot {
            var integrations = DayIntegrationSnapshot.empty(dayKey: day.bundle.dayKey)
            var whoop = WhoopDayReading.disconnected(dayKey: day.bundle.dayKey, reason: "")
            whoop.configured = true
            whoop.available = !failed
            whoop.steps = steps
            integrations.whoop = whoop
            return integrations
        }
        func steps(_ snapshot: GameSnapshot) -> Quest? { snapshot.bundle.quests.first { $0.id == questId } }
        // Part of the steps: progress, with the thousands grouped.
        day.checkOpenRows(integrations: data(8_234), now: noon, skipping: [.manualConfirm, .timerSession])
        if steps(day)?.progress.bracketLabel != "[8,234/20,000]" || steps(day)?.status != .pending {
            errors.append("8,234 steps should read [8,234/20,000] and stay open, got \(String(describing: steps(day)?.progress.bracketLabel))")
        }
        // A failed WHOOP read and a lower count never take steps away.
        day.checkOpenRows(integrations: data(8_000, failed: true), now: noon, skipping: [.manualConfirm, .timerSession])
        day.checkOpenRows(integrations: data(100), now: noon, skipping: [.manualConfirm, .timerSession])
        if steps(day)?.progress.current != 8_234 { errors.append("a failed or lower read should keep 8,234 steps") }
        // 15,000 steps (the old goal) do not complete the row.
        day.checkOpenRows(integrations: data(15_000), now: noon.addingTimeInterval(1800), skipping: [.manualConfirm, .timerSession])
        if steps(day)?.status != .pending || steps(day)?.progress.bracketLabel != "[15,000/20,000]" {
            errors.append("15,000 steps should read [15,000/20,000] and stay open, got \(String(describing: steps(day)?.progress.bracketLabel))")
        }
        // 20,000 steps complete the row.
        day.checkOpenRows(integrations: data(20_020), now: noon.addingTimeInterval(3600), skipping: [.manualConfirm, .timerSession])
        if steps(day)?.status != .completed { errors.append("20,020 steps should complete the row") }
        if steps(day)?.allowsCheckOff == true { errors.append("the steps row should take no hand check") }
        // A WHOOP reading of another day never moves the row.
        var other = GameSnapshot.fresh(catalog: catalog, now: noon)
        var yesterday = data(25_000)
        yesterday.whoop.dayKey = "2026-11-23"
        other.checkOpenRows(integrations: yesterday, now: noon, skipping: [.manualConfirm, .timerSession])
        if steps(other)?.status != .pending || steps(other)?.progress.current != 0 { errors.append("a WHOOP reading of another day should not move the steps row") }
        // A row saved while steps came from Apple Health reads WHOOP now.
        let old = try? JSONDecoder().decode(VerificationMethod.self, from: Data(#""healthkit_steps""#.utf8))
        if old != .whoopSteps { errors.append("an old healthkit_steps row should read WHOOP, got \(String(describing: old))") }
        return errors
    }
}

/// Moves the 20K Steps row from WHOOP's step count for the quest day.
struct StepsVerifier: Verifier {
    var method: VerificationMethod { .whoopSteps }

    func evaluate(quest: Quest, context: VerificationContext) -> VerificationResult {
        guard quest.verification.method == method else { return .unchanged }
        let whoop = context.integrations.whoop
        guard whoop.configured else { return .incomplete(reason: "Sign in to WHOOP in Status → Connections for steps.") }
        // A failed read, or a reading of another day, never moves the row.
        guard whoop.available, whoop.dayKey == context.dayKey, let steps = whoop.steps, steps > 0 else { return .unchanged }
        let target = quest.verification.params["minSteps"]?.doubleValue ?? quest.progress.target
        guard steps + 0.001 >= target else {
            return .progress(current: min(steps.rounded(.down), quest.progress.target), evidence: evidence(steps, context: context))
        }
        return .completed(evidence: evidence(steps, context: context))
    }

    private func evidence(_ steps: Double, context: VerificationContext) -> Evidence {
        Evidence.make(
            source: "whoop_steps",
            externalId: "whoop:steps:\(context.dayKey)",
            payload: "whoop|steps|\(context.dayKey)|\(Int(steps))",
            timestamp: context.now
        )
    }
}
