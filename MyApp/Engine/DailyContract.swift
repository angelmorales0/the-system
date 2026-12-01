import Foundation

/// A daily quest the player checks by hand: "Rewrite the contract". The row reads `[0/1]` until the tap.
/// The check is kept in the evidence log, so a day that is built again keeps it.
enum DailyContract {
    static let questId = "daily_rewrite_contract"
    static let title = "Rewrite the contract"

    static func quest(mode: QuestMode, now: Date) -> Quest {
        Quest(
            id: questId,
            title: title,
            kind: .daily,
            stat: .FOC,
            verification: VerificationSpec(method: .manualConfirm, params: [:]),
            deadline: QuestDay.endOfDay(now),
            difficulty: .normal,
            mode: mode,
            progress: QuestProgress(current: 0, target: 1, unit: ""),
            status: .pending,
            assignedAt: now
        )
    }

    /// Adds the row once, before Home by and Stretching, after the other required rows.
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
        guard let noon = QuestDay.date(from: "2026-11-24") else { return ["could not build the contract day"] }
        var day = GameSnapshot.fresh(catalog: catalog, now: noon)
        func row(_ snapshot: GameSnapshot) -> Quest? { snapshot.bundle.quests.first { $0.id == questId } }
        guard let open = row(day) else { return ["a fresh day should hold the Rewrite the contract row"] }
        if open.kind != .daily || open.status != .pending || !open.allowsCheckOff || open.progress.bracketLabel != "[0/1]" {
            errors.append("the contract row should be a daily hand check that reads [0/1]")
        }
        // A data pass never checks it.
        day.checkOpenRows(integrations: .empty(dayKey: day.bundle.dayKey), now: noon, skipping: [.manualConfirm, .timerSession])
        if row(day)?.status != .pending { errors.append("a data pass should leave the contract row open") }
        // The tap checks it, at once.
        if day.applyLocalOverride(questId: questId, now: noon) != .completed || row(day)?.status != .completed {
            errors.append("a tap should check the contract row")
        }
        // A rebuild of the day keeps the check.
        day.rebuildBundle(catalog: catalog, now: noon.addingTimeInterval(60))
        if row(day)?.status != .completed || row(day)?.progress.bracketLabel != "[1/1]" {
            errors.append("a rebuilt day should keep the contract checked, got \(String(describing: row(day)?.status))")
        }
        return errors
    }
}
