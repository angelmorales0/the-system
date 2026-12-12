import Foundation

/// A daily quest: 20,000 steps in the quest day, read from Apple Health. The row shows `[8,234/20,000]` and
/// completes when Health holds 20,000 steps for the day. There is no hand check.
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
            verification: VerificationSpec(method: .healthkitSteps, params: ["minSteps": .number(Double(target))]),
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
        func data(_ steps: Double?, access: HealthAccess = .requested) -> DayIntegrationSnapshot {
            var integrations = DayIntegrationSnapshot.empty(dayKey: day.bundle.dayKey)
            integrations.health = HealthDaySummary(access: access, workouts: [], steps: steps)
            return integrations
        }
        func steps(_ snapshot: GameSnapshot) -> Quest? { snapshot.bundle.quests.first { $0.id == questId } }
        // Part of the steps: progress, with the thousands grouped.
        day.checkOpenRows(integrations: data(8_234), now: noon, skipping: [.manualConfirm, .timerSession])
        if steps(day)?.progress.bracketLabel != "[8,234/20,000]" || steps(day)?.status != .pending {
            errors.append("8,234 steps should read [8,234/20,000] and stay open, got \(String(describing: steps(day)?.progress.bracketLabel))")
        }
        // A failed read (a locked phone) and a lower count never take steps away.
        day.checkOpenRows(integrations: data(nil, access: .unreadable), now: noon, skipping: [.manualConfirm, .timerSession])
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
        return errors
    }
}

/// Moves the 20K Steps row from the day's Apple Health step count.
struct StepsVerifier: Verifier {
    var method: VerificationMethod { .healthkitSteps }

    func evaluate(quest: Quest, context: VerificationContext) -> VerificationResult {
        guard quest.verification.method == method else { return .unchanged }
        let health = context.integrations.health
        switch health.access {
        case .unavailable:
            return .incomplete(reason: "Apple Health is not available on this device.")
        case .notRequested:
            return .incomplete(reason: "Allow Apple Health access for steps.")
        case .unreadable:
            return .unchanged
        case .requested:
            break
        }
        guard let steps = health.steps, steps > 0 else { return .unchanged }
        let target = quest.verification.params["minSteps"]?.doubleValue ?? quest.progress.target
        guard steps + 0.001 >= target else {
            return .progress(current: min(steps.rounded(.down), quest.progress.target), evidence: evidence(steps, context: context))
        }
        return .completed(evidence: evidence(steps, context: context))
    }

    private func evidence(_ steps: Double, context: VerificationContext) -> Evidence {
        Evidence.make(
            source: "healthkit_steps",
            externalId: "healthkit:steps:\(context.dayKey)",
            payload: "healthkit|steps|\(context.dayKey)|\(Int(steps))",
            timestamp: context.now
        )
    }
}
