import SwiftUI

/// Settings > HOME BY & SCREEN TIME: the Home by time and the Screen Time limit. A change starts tomorrow
/// (`HabitEditor.rules`). The hand-marked habit rows it also held were removed with the Habits page on 2026-12-14.
struct HabitsEditorSheet: View {
    @EnvironmentObject private var store: GameStore
    @State private var problem: String?
    /// The Home by time picked here, before it is saved. Nil shows tomorrow's time.
    @State private var homeByPick: Int?
    /// The Screen Time limit picked here, before it is saved. Nil shows tomorrow's limit.
    @State private var capPick: Int?

    private var today: String { store.snapshot.bundle.dayKey }
    private var tomorrow: String { QuestDay.key(byAddingDays: 1, to: today) }

    var body: some View {
        QuestSheet(title: "Home by & Screen Time") {
            Text(HabitEditor.rules)
                .font(.footnote)
                .foregroundStyle(SystemTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(QuestLight.penalty)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("habitProblem")
            }
            homeBySection
            SystemDivider()
            screenTimeSection
        }
    }

    /// Home by: the time the phone must be home. A new time starts tomorrow and starts a new streak.
    private var homeBySection: some View {
        let habits = store.snapshot.habits
        let now = habits.homeByMinutes(on: today)
        let next = habits.homeByMinutes(on: tomorrow)
        let pick = homeByPick ?? next
        return VStack(alignment: .leading, spacing: 10) {
            QuestSectionTitle(text: "Home by")
            Stepper(value: Binding(get: { pick }, set: { homeByPick = $0 }), in: HomeBy.minutesRange, step: HomeBy.step) {
                Text(HomeBy.timeText(pick))
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(QuestLight.ink)
            }
            .accessibilityLabel("Home by time")
            .accessibilityValue(HomeBy.timeText(pick))
            Text(now == next ? "Today: \(HomeBy.timeText(now)). A new time starts tomorrow, and the row's streak starts again."
                 : "Today: \(HomeBy.timeText(now)). From tomorrow: \(HomeBy.timeText(next)). The row's streak starts again then.")
                .font(.caption2)
                .foregroundStyle(SystemTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if pick != next {
                Button {
                    run { $0.setHomeByTime(pick) } done: { homeByPick = nil }
                } label: {
                    Text("SAVE \(HomeBy.timeText(pick).uppercased()) FROM TOMORROW")
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(QuestLight.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .overlay { Rectangle().stroke(QuestLight.ink.opacity(0.6), lineWidth: 0.8) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("saveHomeByButton")
            }
        }
    }

    /// Screen Time: the daily total limit. The app checks it; a new limit starts tomorrow.
    private var screenTimeSection: some View {
        let habits = store.snapshot.habits
        let now = habits.screenTimeCap(on: today)
        let next = habits.screenTimeCap(on: tomorrow)
        let pick = capPick ?? next
        return VStack(alignment: .leading, spacing: 10) {
            QuestSectionTitle(text: "Screen Time limit")
            Stepper(value: Binding(get: { pick }, set: { capPick = $0 }), in: ScreenTime.capRange, step: ScreenTime.capStep) {
                Text(ScreenTime.clock(pick))
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(QuestLight.ink)
            }
            .accessibilityLabel("Screen Time limit")
            .accessibilityValue(ScreenTime.clock(pick))
            Text((now == next ? "Today: \(ScreenTime.clock(now))." : "Today: \(ScreenTime.clock(now)). From tomorrow: \(ScreenTime.clock(next)).")
                 + " Phone and Mac minutes together. The row fails \(ScreenTime.graceMinutes) minutes past the limit."
                 + " Notices come at 50, 75, 90, 95, and 100% of it.")
                .font(.caption2)
                .foregroundStyle(SystemTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if pick != next {
                Button {
                    run { $0.setScreenTimeCap(pick) } done: { capPick = nil }
                } label: {
                    Text("SAVE \(ScreenTime.clock(pick).uppercased()) FROM TOMORROW")
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(QuestLight.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .overlay { Rectangle().stroke(QuestLight.ink.opacity(0.6), lineWidth: 0.8) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("saveScreenTimeLimitButton")
            }
        }
    }

    private func run(_ change: (inout GameSnapshot) -> String?, done: () -> Void = {}) {
        problem = store.editHabits(change)
        if problem == nil {
            SystemSound.systemOpen.play()
            done()
        } else {
            SystemSound.questFail.play()
        }
    }
}
