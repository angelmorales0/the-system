import Foundation

/// A daily quest: eat at most 2,000 kcal, read from Apple Health. MacroFactor has no API, so the app reads what
/// MacroFactor writes into Health. MacroFactor does not write its targets there, so the limit lives here.
/// The row stays open while the day's calories are at or under the limit, and the screen draws it checked.
/// It fails (a red X) once they go over, and completes as the day ends under the limit. A day with nothing logged
/// passes. Only a failed row misses the required set. It stays open, not done, during the day, so rules that ask
/// "was anything done today?" do not count it.
enum DailyCalories {
    static let questId = "daily_calories"
    /// Shown with no count: the screen and the widget draw only the check or the red X (`showsCount`).
    static let title = "Nutrition"

    /// The row's kcal count stays in the data, for the checks and the record, but no screen shows it.
    static func showsCount(_ quest: Quest) -> Bool { quest.id != questId }
    static let limit = 2_000
    static let unit = "kcal"

    static func quest(mode: QuestMode, now: Date) -> Quest {
        Quest(
            id: questId,
            title: title,
            kind: .daily,
            stat: .REC,
            verification: VerificationSpec(method: .healthkitCalories, params: ["maxKcal": .number(Double(limit))]),
            deadline: QuestDay.endOfDay(now),
            difficulty: .normal,
            mode: mode,
            progress: QuestProgress(current: 0, target: Double(limit), unit: unit),
            status: .pending,
            assignedAt: now
        )
    }

    /// Adds the row once, right after the 15K Steps row.
    static func ensure(in bundle: QuestBundle, now: Date) -> QuestBundle {
        var copy = bundle
        // A row saved as "Calories" takes the new name.
        if let index = copy.quests.firstIndex(where: { $0.id == questId }) {
            copy.quests[index].title = title
            return copy
        }
        guard !bundle.quests.isEmpty || bundle.mode == .fullRecovery else { return bundle }
        let insertAt = copy.quests.firstIndex(where: { $0.id == DailySteps.questId }).map { $0 + 1 }
            ?? copy.quests.firstIndex { $0.id == HomeBy.questId || $0.id == DailyStretch.questId }
            ?? copy.quests.lastIndex(where: { $0.kind != .optional }).map { $0 + 1 } ?? copy.quests.count
        copy.quests.insert(quest(mode: bundle.mode, now: now), at: insertAt)
        return copy
    }

    static func check() -> [String] {
        var errors: [String] = []
        let catalog = FallbackCatalog.bundled()
        guard let noon = QuestDay.date(from: "2026-12-10") else { return ["could not build the calories day"] }
        var day = GameSnapshot.fresh(catalog: catalog, now: noon)
        let ids = day.bundle.quests.map(\.id)
        guard let steps = ids.firstIndex(of: DailySteps.questId), ids.count > steps + 1, ids[steps + 1] == questId else {
            return ["a fresh day should hold the Calories row after the steps row, got \(ids)"]
        }
        func row() -> Quest? { day.bundle.quests.first { $0.id == questId } }
        if row()?.title != "Nutrition" || row().map(showsCount) != false { errors.append("the row should read Nutrition with no count shown") }
        var renamed = day.bundle
        if let index = renamed.quests.firstIndex(where: { $0.id == questId }) { renamed.quests[index].title = "Calories" }
        if ensure(in: renamed, now: noon).quests.first(where: { $0.id == questId })?.title != "Nutrition" { errors.append("a saved Calories row should read Nutrition") }
        if row()?.kind != .daily || row()?.status != .pending || row()?.progress.bracketLabel != "[0/2,000 kcal]" || !day.bundle.openRequired.allSatisfy({ $0.id != questId }) {
            errors.append("a fresh Calories row should be daily, open, not a missed quest, and read [0/2,000 kcal], got \(String(describing: row()?.progress.bracketLabel))")
        }
        if day.finished(day.bundle, catalog: catalog, now: noon).quests.filter({ $0.id == questId }).count != 1 {
            errors.append("a rebuilt day should hold one Calories row")
        }
        func data(_ kcal: Double?, access: HealthAccess = .requested) -> DayIntegrationSnapshot {
            var integrations = DayIntegrationSnapshot.empty(dayKey: day.bundle.dayKey)
            integrations.health = HealthDaySummary(access: access, workouts: [], calories: kcal)
            return integrations
        }
        let skip: Set<VerificationMethod> = [.manualConfirm, .timerSession]
        // Under the limit: checked, with the count.
        day.checkOpenRows(integrations: data(1_234), now: noon, skipping: skip)
        if row()?.status != .pending || row()?.progress.bracketLabel != "[1,234/2,000 kcal]" {
            errors.append("1,234 kcal should stay open and read [1,234/2,000 kcal], got \(String(describing: row()?.progress.bracketLabel))")
        }
        // A failed read changes nothing. 2,000 is still under.
        day.checkOpenRows(integrations: data(nil, access: .unreadable), now: noon, skipping: skip)
        day.checkOpenRows(integrations: data(2_000), now: noon, skipping: skip)
        if row()?.status != .pending || row()?.progress.current != 2_000 { errors.append("2,000 kcal should stay open") }
        // Over: fails, shows the real count, and misses the required set.
        day.checkOpenRows(integrations: data(2_150), now: noon, skipping: skip)
        if row()?.status != .failed || row()?.progress.bracketLabel != "[2,150/2,000 kcal]" {
            errors.append("2,150 kcal should fail the row and read [2,150/2,000 kcal], got \(String(describing: row()?.status)) \(String(describing: row()?.progress.bracketLabel))")
        }
        if !day.bundle.openRequired.contains(where: { $0.id == questId }) { errors.append("a failed Calories row should miss the required set") }
        // A food entry fixed in MacroFactor brings it back under.
        day.checkOpenRows(integrations: data(1_950), now: noon, skipping: skip)
        if row()?.status != .pending { errors.append("a fixed log back under the limit should open the row again") }
        if row()?.allowsCheckOff == true { errors.append("the Calories row should take no hand check") }
        // The day ends under the limit: done. Over it: still failed.
        var under = day
        under.settleCalories()
        if under.bundle.quests.first(where: { $0.id == questId })?.status != .completed { errors.append("a day that ends under the limit should complete the row") }
        day.checkOpenRows(integrations: data(2_400), now: noon, skipping: skip)
        day.settleCalories()
        if row()?.status != .failed || !day.missesRequiredSet { errors.append("a day that ends over the limit should keep the row failed and miss the required set") }
        return errors
    }
}

extension GameSnapshot {
    /// Moves the Calories row from a Health read: checked at or under the limit, failed over it.
    /// A failed or missing read changes nothing.
    mutating func applyCalories(_ health: HealthDaySummary) {
        guard health.access == .requested, let kcal = health.calories,
              let index = bundle.quests.firstIndex(where: { $0.id == DailyCalories.questId }) else { return }
        let limit = bundle.quests[index].verification.params["maxKcal"]?.doubleValue ?? bundle.quests[index].progress.target
        bundle.quests[index].progress.current = kcal.rounded()
        guard bundle.quests[index].status != .completed else {
            // The day already ended under the limit. Food logged late for it can still fail it.
            if kcal.rounded() > limit { bundle.quests[index].status = .failed }
            return
        }
        bundle.quests[index].status = kcal.rounded() > limit ? .failed : .pending
    }

    /// The day ends: an open Calories row is under the limit, so it completes.
    mutating func settleCalories() {
        guard let index = bundle.quests.firstIndex(where: { $0.id == DailyCalories.questId && $0.status == .pending }) else { return }
        // Status only: the row keeps the day's real calories, not the limit.
        bundle.quests[index].status = .completed
    }
}
