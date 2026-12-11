import SwiftUI

struct SystemView: View {
    @EnvironmentObject private var store: GameStore
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The gym row starts collapsed each launch.
    @State private var liftsExpanded = false
    /// The stretching row starts collapsed each launch.
    @State private var stretchExpanded = false
    /// The gym split editor, opened from under the gym row.
    @State private var editingSplit = false
    /// The levels window, opened from the LV and HP area. It grows out of the header and shrinks back into it.
    @State private var showLevels = false

    var body: some View {
        ZStack {
            QuestBackdrop()
            GeometryReader { proxy in
                ScrollView(showsIndicators: false) {
                    QuestHologram {
                        questContent
                            .padding(.horizontal, 34)
                            .padding(.top, 36)
                            .padding(.bottom, 30)
                            .frame(minHeight: typeSize.isAccessibilitySize ? 900 : max(620, min(proxy.size.height * 0.87, 710)))
                    }
                    .frame(maxWidth: 460)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 28)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            if showLevels {
                ZStack {
                    QuestBackdrop()
                    LevelsWindow { setLevels(false) }
                }
                .transition(.scale(scale: 0.4, anchor: .top).combined(with: .opacity))
                .zIndex(1)
            }
            if let reveal = store.pendingHiddenReveal {
                HiddenQuestReveal(unlock: reveal) { store.acknowledgeHiddenReveal() }
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: store.pendingHiddenReveal?.id)
        // A penalty covers every page, and a new day replaces what the window was opened for.
        .onChange(of: store.openPenaltyQuest?.id) { _, penalty in
            if penalty != nil { showLevels = false }
        }
        .onChange(of: store.bundle.dayKey) { _, _ in showLevels = false }

        .sheet(isPresented: $editingSplit, onDismiss: { SystemSound.systemClose.play() }) {
            NavigationStack { SplitEditorSheet(dayId: GymSplit.day(named: store.bundle.headerLine)?.id) }
        }
    }

    private var questContent: some View {
        VStack(spacing: 0) {
            TacticalHeader { setLevels(true) }
            ConnectionBanner()
                .padding(.top, 14)
            morningAndRestLines

            Spacer(minLength: 16)
            TacticalQuestBox(done: goalsDone.done, total: goalsDone.total) { goalList }
            ScreenTimePanel(day: store.snapshot.screenTimeToday)
                .padding(.top, 14)
            questFooter
        }
    }

    /// The morning lock line and the Rest Day reason.
    @ViewBuilder private var morningAndRestLines: some View {
            // The morning lock holds until the first workout of the day.
            if store.snapshot.morningLockOn(now: store.clock) {
                Text("MORNING LOCK · apps open after your first workout")
                    .font(.caption2.weight(.semibold))
                    .tracking(0.8)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(QuestLight.penalty)
                    .padding(.top, 8)
                    .accessibilityIdentifier("morningLockLine")
            }
            // The Rest Day says why it rests: the planner's reason, or the app's own signals offline.
            if store.snapshot.isRestDay, !store.bundle.narrative.isEmpty {
                Text(store.bundle.narrative)
                    .font(.system(.footnote, design: .default).weight(.regular))
                    .lineSpacing(3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(QuestLight.ink.opacity(0.8))
                    .shadow(color: QuestLight.blue.opacity(0.5), radius: 4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                    .padding(.horizontal, 24)
                    .accessibilityIdentifier("restReason")
            }
    }

    /// Opens or closes the levels window with the System's open and close sounds.
    private func setLevels(_ open: Bool) {
        (open ? SystemSound.systemOpen : SystemSound.systemClose).play()
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { showLevels = open }
    }

    /// Finished and total goal rows, for the tactical box header. The folded lifts count as one row.
    private var goalsDone: (done: Int, total: Int) {
        let rows = goalRows
        let done = rows.filter { row in
            switch row {
            case .quest(let quest): shownDone(quest)
            case .lifts(let lifts): lifts.filter { $0.kind != .optional }.allSatisfy { $0.status == .completed }
            }
        }.count
        return (done, rows.count)
    }

    /// The goal rows, with the lifts and the stretches folded.
    private var goalList: some View {
            VStack(spacing: 1) {
                ForEach(Array(goalRows.enumerated()), id: \.element.id) { index, row in
                    VStack(spacing: 1) {
                    switch row {
                    case .quest(let quest):
                        if quest.id == DailyStretch.questId, let day = StretchSplit.day(of: quest) {
                            stretchGroupRow(quest, day: day)
                            if stretchExpanded {
                                Text(day.name)
                                    .font(.caption)
                                    .foregroundStyle(QuestLight.ink.opacity(0.75))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.leading, 16)
                                ForEach(day.stretches, id: \.name) { stretchRow($0) }
                            }
                        } else {
                            questRow(quest)
                        }
                        if quest.id == ScreenTime.questId {
                            ScreenTimeSplit(day: store.snapshot.screenTimeToday)
                        }
                    case .lifts(let lifts):
                        liftGroupRow(lifts)
                        if liftsExpanded {
                            ForEach(lifts) { quest in
                                questRow(quest)
                                    .padding(.leading, 16)
                            }
                            Button {
                                SystemSound.systemOpen.play()
                                editingSplit = true
                            } label: {
                                HStack(spacing: 6) {
                                    Text("EDIT SPLIT")
                                        .font(.caption2.weight(.semibold))
                                        .tracking(1)
                                    Image(systemName: "slider.horizontal.3")
                                        .font(.caption2)
                                }
                                .foregroundStyle(QuestLight.ink.opacity(0.8))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.leading, 16)
                            .accessibilityIdentifier("editSplitButton")
                            .accessibilityHint("Opens the gym split, where you change sets and mark exercises optional")
                            // Where the workout is ready: the routine the app wrote to Hevy.
                            if let note = store.hevyRoutineNote {
                                Text(note)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white.opacity(0.55))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.leading, 16)
                                    .padding(.top, 4)
                            }
                        }
                    }
                    }
                    .modifier(TacticalRowReveal(index: index))
                }
            }
    }

    /// The optional quests, the check note, the log button, the warning, the ring, and the timer.
    @ViewBuilder private var questFooter: some View {
            if !otherOptionalQuests.isEmpty {
                VStack(spacing: 1) {
                    ForEach(otherOptionalQuests) { questRow($0) }
                }
                .padding(.top, 14)
            }

            if let note = store.verificationNote, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(QuestLight.ink.opacity(0.8))
                    .padding(.top, 14)
            }


            Spacer(minLength: 38)
            TypewriterText(warning, delay: 1.8, speed: 0.03)
                .font(.system(.footnote, design: .default))
                .lineSpacing(9)
                .multilineTextAlignment(.center)
                .foregroundStyle(QuestLight.ink)
                .shadow(color: QuestLight.blue.opacity(0.7), radius: 6)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 22)
            QuestSignalRing(dayClock: store.dayClock, missesRequiredSet: store.snapshot.missesRequiredSet)
                .frame(width: 64, height: 64)
            QuestDayTimer(dayClock: store.dayClock)
                .padding(.top, 6)
            TacticalLog(lines: logLines)
                .padding(.top, 14)
    }

    /// The status log: the last finished quest, the open count, and the day penalties start while the hold lasts.
    private var logLines: [String] {
        var lines: [String] = []
        let goals = store.goalQuests
        if let last = goals.last(where: { $0.status == .completed }) {
            lines.append("> \(last.title.uppercased()) CLEAR")
        }
        let open = goalsDone.total - goalsDone.done
        lines.append(open == 0 ? "> ALL QUESTS CLEAR" : "> \(open) \(open == 1 ? "QUEST" : "QUESTS") REMAIN")
        if !PenaltyHold.active(on: store.bundle.dayKey) {
            // A fail on the hold's first day brings the first penalty quest the day after.
            lines.append("> PENALTIES START \(QuestDay.key(byAddingDays: 1, to: PenaltyHold.firstDay).dropFirst(5))")
        }
        return lines
    }

    /// The goal list with the day's lifts folded into one row at the place of the first lift.
    /// The optional lifts of the split fold in after the required ones.
    private var goalRows: [GoalRow] {
        let quests = store.goalQuests
        let lifts = quests.filter(isLift)
        guard lifts.count > 1 else { return quests.map(GoalRow.quest) }
        var rows: [GoalRow] = []
        for quest in quests {
            if !isLift(quest) {
                rows.append(.quest(quest))
            } else if quest.id == lifts[0].id {
                rows.append(.lifts(lifts + optionalLifts))
            }
        }
        return rows
    }

    /// A gym exercise from the split: a daily strength quest that is not the stretch.
    private func isLift(_ quest: Quest) -> Bool {
        quest.kind == .daily && quest.id != DailyStretch.questId && TrainingDay.isStrength(quest)
    }

    /// An optional gym exercise: the player may skip it. It asks no set, so its row reads `[0/0]`.
    private func isOptionalLift(_ quest: Quest) -> Bool {
        quest.kind == .optional && quest.id != DailyStretch.questId && TrainingDay.isStrength(quest)
    }

    /// The optional lifts that sit in the gym fold. With no fold, they stay in the optional list.
    private var optionalLifts: [Quest] {
        store.goalQuests.filter(isLift).count > 1 ? store.optionalQuests.filter(isOptionalLift) : []
    }

    /// The optional quests below the goal list: every optional quest that is not in the gym fold.
    private var otherOptionalQuests: [Quest] {
        let folded = Set(optionalLifts.map(\.id))
        return store.optionalQuests.filter { !folded.contains($0.id) }
    }

    /// "Bench Day" when the header names a split day, else "Gym".
    private var liftGroupTitle: String {
        GymSplit.day(named: store.bundle.headerLine)?.name ?? "Gym"
    }

    /// The gym row counts sets, not finished exercises: each set that Hevy holds shows at once, so a lift with
    /// 2 of its 3 sets done already moves the row. The box fills when every exercise is done.
    private func liftGroupRow(_ rows: [Quest]) -> some View {
        // Optional lifts ask no set: they add nothing to the count, and the box fills without them.
        let lifts = rows.filter { $0.kind != .optional }
        let done = lifts.filter { $0.status == .completed }.count
        let sets = lifts.map(\.liftSets)
        let setsDone = sets.reduce(0) { $0 + $1.done }, setsAsked = sets.reduce(0) { $0 + $1.total }
        return foldRow(title: liftGroupTitle, label: "[\(setsDone)/\(setsAsked)]", checked: done == lifts.count, expanded: liftsExpanded) {
            liftsExpanded.toggle()
        }
        .accessibilityValue("\(setsDone) of \(setsAsked) sets done, \(done) of \(lifts.count) exercises done, \(liftsExpanded ? "expanded" : "collapsed")")
        .accessibilityHint(liftsExpanded ? "Hides the exercises" : "Shows the exercises")
    }

    private func stretchGroupRow(_ quest: Quest, day: StretchSplit.Day) -> some View {
        foldRow(title: quest.title, label: store.rowLabel(for: quest), checked: quest.status == .completed, expanded: stretchExpanded) {
            stretchExpanded.toggle()
        }
        .accessibilityValue("\(day.name), \(store.accessibilityValue(for: quest)), \(stretchExpanded ? "expanded" : "collapsed")")
        .accessibilityHint(stretchExpanded ? "Hides the stretches" : "Shows the stretches")
    }

    /// One stretch with its sets and hold time. A tap checks it, and Hevy can fill it too.
    /// With every stretch done, the Stretching row above completes.
    /// A stretch fills itself from the Hevy log. Only a stretch Hevy has no exercise for takes a tap.
    private func stretchRow(_ stretch: StretchSplit.Stretch) -> some View {
        let done = store.stretchDone(stretch)
        let checkable = store.stretchCheckable(stretch)
        return Button {
            store.toggleStretch(stretch)
        } label: {
            HStack(spacing: 11) {
                Text(stretch.name)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(stretch.label(done: done ? stretch.sets : store.stretchSetsDone(stretch)))
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: false)
                QuestCheckbox(checked: done)
                    .frame(width: 16, height: 17)
            }
            .font(.subheadline)
            .foregroundStyle(QuestLight.ink)
            .shadow(color: QuestLight.cyan.opacity(0.6), radius: 5)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!checkable || done)
        .padding(.leading, 16)
        .accessibilityValue(done ? "Done" : "Not done")
        .accessibilityHint(checkable ? "Checks off this stretch" : "Log it in Hevy. It checks itself.")
    }

    /// A row that folds its nested rows in and out: the day's lifts, or the day's stretches.
    private func foldRow(title: String, label: String, checked: Bool, expanded: Bool, toggle: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { toggle() }
        } label: {
            HStack(spacing: 11) {
                HStack(spacing: 6) {
                    Text(title)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.medium))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .opacity(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(label)
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: false)
                QuestCheckbox(checked: checked)
                    .frame(width: 16, height: 17)
            }
            .font(.subheadline)
            .foregroundStyle(QuestLight.ink)
            .shadow(color: QuestLight.cyan.opacity(0.6), radius: 5)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func questRow(_ quest: Quest) -> some View {
        // Open penalty rows sit in the normal list, in red, with a PENALTY tag.
        let penalty = quest.kind == .penalty
        let optional = quest.kind == .optional
        let ink = penalty ? QuestLight.penalty : screenTimeInk(quest) ?? QuestLight.ink.opacity(optional ? 0.7 : 1)
        // Blue once this run unlocked Beyond the Limit: [15.2/10km].
        // The mark is for the row that holds the run: a row that gave that run to another row and was then
        // finished by a shorter one shows less than the unlock.
        let unlock = store.snapshot.beyondTheLimitToday
        let beyond = unlock?.questId == quest.id && quest.status == .completed && quest.progress.current + 0.05 >= (unlock?.achieved ?? 0)
        // The run's checkbox is its own button: a hand check for a bike day. The rest of the row still asks Strava.
        // A lift Hevy shows done that the app could not count takes a hand check too.
        let handCheck = quest.allowsCheckOff && quest.status == .pending
        return HStack(spacing: 11) {
        Button {
            store.handleQuestTap(id: quest.id)
        } label: {
            HStack(spacing: 11) {
                HStack(spacing: 6) {
                    if penalty || optional {
                        Text(penalty ? "PENALTY" : "OPTIONAL")
                            .font(.caption2.weight(.semibold))
                            .tracking(1)
                    }
                    Text(quest.title)
                    // The day's 10K Run and its 333 burpees swap with one icon, while nothing is logged on the row.
                    // It is its own button: a tap on it swaps and does not open the row.
                    if RunBurpees.canSwap(quest) || RunBurpees.canSwapBack(quest) {
                        RunSwapButton(quest: quest)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(isOptionalLift(quest) ? "[\(quest.liftSets.done)/0]" : store.rowLabel(for: quest))
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(beyond ? QuestLight.cyan : ink)
                    .shadow(color: beyond ? QuestLight.blue : .clear, radius: 6)
                if !handCheck {
                    QuestCheckbox(checked: shownDone(quest), failed: quest.id == DailyCalories.questId && quest.status == .failed)
                        .frame(width: 16, height: 17)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(penalty ? "Penalty: \(quest.title)" : quest.title)
        .accessibilityValue(store.accessibilityValue(for: quest))
        .accessibilityHint(questRowHint(quest))
        if handCheck {
            Button {
                store.checkOffByHand(id: quest.id)
            } label: {
                QuestCheckbox(checked: false)
                    .frame(width: 16, height: 17)
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // The tap area grows outward, so a tap on the label cannot check the run: a check has no undo.
            .padding(.trailing, -28)
            .accessibilityLabel("Check off \(quest.title) by hand")
            .accessibilityValue("Not done")
        }
        }
        .font(.subheadline)
        .foregroundStyle(ink)
        .shadow(color: (penalty ? QuestLight.penalty : screenTimeInk(quest) ?? QuestLight.cyan).opacity(0.6), radius: 5)
    }

    /// Screen Time is yellow from the 8 h 20 m cap through the grace, and red once it fails.
    /// Done on screen. The Calories row shows a check while it is under the limit, before the day ends.
    private func shownDone(_ quest: Quest) -> Bool {
        quest.status == .completed || (quest.id == DailyCalories.questId && quest.status == .pending)
    }

    private func screenTimeInk(_ quest: Quest) -> Color? {
        if quest.id == DailyCalories.questId { return quest.status == .failed ? QuestLight.penalty : nil }
        guard quest.id == ScreenTime.questId else { return nil }
        if quest.status == .failed { return QuestLight.penalty }
        return store.snapshot.screenTimeToday.atCap ? QuestLight.caution : nil
    }

    private var warning: AttributedString {
        var text = AttributedString("WARNING: " + store.bundle.warningCopy)
        if let range = text.range(of: "penalty", options: .caseInsensitive) {
            text[range].foregroundColor = QuestLight.penalty
        }
        return text
    }
}

/// One line of the goal list: a quest, or the day's lifts as one row.
private enum GoalRow: Identifiable {
    case quest(Quest)
    case lifts([Quest])

    var id: String {
        switch self {
        case .quest(let quest): quest.id
        case .lifts: "gym_lifts"
        }
    }
}

/// Today's screen time on the main screen: the phone against its 2 h line, then work and the day's total.
/// The phone bar and figure turn red past 2 h. Only the total limit can fail the hidden Screen Time quest.
private struct ScreenTimePanel: View {
    let day: ScreenTimeDay

    private var phoneCap: Int { ScreenTime.phoneCapMinutes }
    private var phoneTint: Color { day.phoneOver ? QuestLight.penalty : QuestLight.cyan }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("[ SCREEN TIME ]")
                Spacer()
                Text(day.phoneMeasured ? "\(ScreenTime.clock(day.phoneMinutes)) / \(ScreenTime.clock(phoneCap))" : "-- / \(ScreenTime.clock(phoneCap))")
                    .monospacedDigit()
                    .foregroundStyle(day.phoneOver ? QuestLight.penalty : SystemTheme.muted)
            }
            .font(TacticalIntro.mono)
            .tracking(2)
            .foregroundStyle(SystemTheme.muted)

            HStack(spacing: 10) {
                Text("Phone")
                    .foregroundStyle(day.phoneOver ? QuestLight.penalty : QuestLight.ink)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(QuestLight.ink.opacity(0.12))
                        Rectangle()
                            .fill(phoneTint)
                            .frame(width: proxy.size.width * min(Double(day.phoneMinutes) / Double(max(phoneCap, 1)), 1))
                            .shadow(color: phoneTint.opacity(0.7), radius: 4)
                    }
                }
                .frame(height: 4)
                if day.phoneOver {
                    Text("+\(ScreenTime.clock(day.phoneMinutes - phoneCap))")
                        .monospacedDigit()
                        .foregroundStyle(QuestLight.penalty)
                }
            }
            .font(.subheadline)
            .frame(minHeight: 24)

            HStack(spacing: 14) {
                figure("Work", day.workMinutes, day.workCap, over: day.workOver, measured: day.workMeasured)
                figure("Total", day.totalMinutes, day.cap, over: day.totalMinutes >= day.cap, measured: day.hasReading)
                Spacer(minLength: 0)
            }
            .font(.caption.monospacedDigit())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .overlay { Rectangle().stroke((day.phoneOver ? QuestLight.penalty : QuestLight.cyan).opacity(0.25), lineWidth: 0.5) }
        .shadow(color: (day.phoneOver ? QuestLight.penalty : QuestLight.cyan).opacity(0.5), radius: 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Screen time")
        .accessibilityValue(accessibilityText)
        .accessibilityIdentifier("screenTimePanel")
    }

    private func figure(_ name: String, _ minutes: Int, _ cap: Int, over: Bool, measured: Bool) -> some View {
        Text(measured ? "\(name) \(ScreenTime.clock(minutes))/\(ScreenTime.clock(cap))" : "\(name) --/\(ScreenTime.clock(cap))")
            .foregroundStyle(over ? QuestLight.penalty : QuestLight.ink.opacity(0.75))
    }

    private var accessibilityText: String {
        guard day.phoneMeasured else { return "Phone not measured yet. Limit \(phoneCap / 60) hours." }
        let phone = "Phone \(day.phoneMinutes) minutes of \(phoneCap)"
        return day.phoneOver ? "\(phone), over the 2 hour limit" : phone
    }
}

/// Work and phone under the Screen Time row. A line over its own cap turns red; only the total can fail the quest.
private struct ScreenTimeSplit: View {
    let day: ScreenTimeDay

    var body: some View {
        HStack(spacing: 14) {
            line(DayOff.isDayOff(day.dayKey) ? "Work (day off)" : "Work", day.workMinutes, day.workCap, over: day.workOver, measured: day.workMeasured)
            line("Phone", day.phoneMinutes, ScreenTime.phoneCapMinutes, over: day.phoneOver, measured: day.phoneMeasured)
            // Minutes on the phone while a Mac was counting too. The row's total counts them once.
            // Before the Macs report their minutes, the full possible overlap is taken out.
            if day.sharedMinutes > 0 {
                Text(day.overlapMeasured ? "Shared −\(ScreenTime.clock(day.sharedMinutes))" : "Shared up to −\(ScreenTime.clock(day.sharedMinutes))")
                    .foregroundStyle(QuestLight.ink.opacity(0.75))
                    .accessibilityLabel(day.overlapMeasured ? "\(day.sharedMinutes) shared minutes counted once" : "up to \(day.sharedMinutes) shared minutes counted once, overlap not measured yet")
            }
            Spacer(minLength: 0)
        }
        .font(.caption.monospacedDigit())
        .padding(.leading, 12)
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
    }

    private func line(_ name: String, _ minutes: Int, _ cap: Int, over: Bool, measured: Bool) -> some View {
        Text(measured ? "\(name) \(ScreenTime.clock(minutes))/\(ScreenTime.clock(cap))" : "\(name) --/\(ScreenTime.clock(cap))")
            .foregroundStyle(over ? QuestLight.penalty : QuestLight.ink.opacity(0.75))
            .shadow(color: (over ? QuestLight.penalty : QuestLight.cyan).opacity(0.5), radius: 4)
            .accessibilityLabel(over ? "\(name) over its cap" : name)
    }
}

private func questRowHint(_ quest: Quest) -> String {
    if quest.status == .completed { return "" }
    switch quest.verification.method {
    case .timerSession:
        return "Starts the in-app timer"
    case .manualConfirm:
        return "Confirms this quest"
    default:
        return "Checks this quest on this device"
    }
}

// This screen has its own holographic treatment; the shared panels retain their styling.
enum QuestLight {
    static let ink = Color(red: 0.87, green: 0.97, blue: 1)
    static let cyan = Color(red: 0.20, green: 0.80, blue: 1)
    static let blue = Color(red: 0.08, green: 0.42, blue: 1)
    static let penalty = Color(red: 1, green: 0.12, blue: 0.32)
    static let caution = Color(red: 1, green: 0.84, blue: 0.2)
}

struct QuestBackdrop: View {
    var body: some View {
        ZStack {
            Color(red: 0.008, green: 0.014, blue: 0.038)
            LinearGradient(colors: [Color(red: 0.01, green: 0.02, blue: 0.07),
                                    Color(red: 0.008, green: 0.014, blue: 0.038),
                                    Color(red: 0.015, green: 0.04, blue: 0.10)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color(red: 0.12, green: 0.70, blue: 1).opacity(0.26), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 330)
            RadialGradient(colors: [Color.indigo.opacity(0.34), .clear],
                           center: .bottomLeading, startRadius: 20, endRadius: 380)
            DriftingThreads()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct QuestInfoHeader: View {
    var title = "QUEST INFO"

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 29, weight: .light))
                .frame(width: 40, height: 40)
                .overlay { Rectangle().stroke(QuestLight.ink.opacity(0.48), lineWidth: 0.6) }
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 20, weight: .regular))
                .tracking(2.3)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .overlay { Rectangle().stroke(QuestLight.ink.opacity(0.43), lineWidth: 0.6) }
                .accessibilityAddTraits(.isHeader)
        }
        .foregroundStyle(QuestLight.ink)
        .background(QuestLight.cyan.opacity(0.025))
        .shadow(color: QuestLight.cyan.opacity(0.85), radius: 7)
    }
}

/// The System's reveal window. Same glass, frame, and header as the quest window.
private struct HiddenQuestReveal: View {
    let unlock: HiddenQuestUnlock
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.8)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)
                .accessibilityHidden(true)
                // Once per reveal. The window has no inner state, so this does not re-fire.
                .onAppear { SystemSound.hiddenQuest.play() }
            // The quest glass is translucent; this backing keeps the rows underneath from showing through.
            QuestHologram {
                VStack(spacing: 0) {
                    QuestInfoHeader(title: "HIDDEN QUEST")
                    Text("[Hidden Quest: \(Text(unlock.title).bold().italic())\nhas been completed.]")
                        .font(.subheadline)
                        .lineSpacing(5)
                        .multilineTextAlignment(.center)
                        .padding(.top, 24)
                    sectionTitle("GOAL").padding(.top, 22)
                    HStack(spacing: 11) {
                        Text(unlock.questTitle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(unlock.bracketLabel)
                            .monospacedDigit()
                    }
                    .font(.subheadline)
                    .foregroundStyle(QuestLight.cyan)
                    .shadow(color: QuestLight.blue, radius: 6)
                    .padding(.top, 14)
                    Text("\(unlock.percentOver)% beyond the target.")
                        .font(.caption)
                        .foregroundStyle(QuestLight.ink.opacity(0.75))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 2)
                    Button(action: onClose) {
                        Text("OK")
                            .font(.subheadline)
                            .tracking(1.5)
                            .frame(width: 120, height: 38)
                            .overlay { Rectangle().stroke(QuestLight.ink.opacity(0.6), lineWidth: 0.8) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 26)
                }
                .foregroundStyle(QuestLight.ink)
                .shadow(color: QuestLight.blue.opacity(0.7), radius: 5)
                .padding(.horizontal, 30)
                .padding(.vertical, 32)
            }
            .background { Color(red: 0.012, green: 0.03, blue: 0.055).padding(.horizontal, 16).padding(.vertical, 10) }
            .frame(maxWidth: 380)
            .padding(.horizontal, 26)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        VStack(spacing: 3) {
            Text(text)
                .font(.system(.headline, design: .default).weight(.medium))
                .tracking(1.3)
                .shadow(color: QuestLight.cyan, radius: 7)
            Rectangle().fill(QuestLight.ink.opacity(0.85)).frame(width: 52, height: 1)
        }
        .accessibilityAddTraits(.isHeader)
    }
}

struct QuestCheckbox: View {
    let checked: Bool
    /// A red X: the Calories row over its limit.
    var failed = false
    var body: some View {
        ZStack {
            // The tiny break in the upper-right corner echoes the projected reference UI.
            Path { p in
                p.move(to: CGPoint(x: 11, y: 1))
                p.addLine(to: CGPoint(x: 1, y: 1))
                p.addLine(to: CGPoint(x: 1, y: 16))
                p.addLine(to: CGPoint(x: 15, y: 16))
                p.addLine(to: CGPoint(x: 15, y: 7))
            }.stroke(QuestLight.ink.opacity(0.85), lineWidth: 1)
            if checked {
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color(red: 0.22, green: 1, blue: 0.75))
                    .shadow(color: .cyan, radius: 4)
            } else if failed {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(QuestLight.penalty)
                    .shadow(color: QuestLight.penalty, radius: 4)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Counts down the quest day: full at midnight, one dash goes dark each 1/28 of the day, empty at the next midnight.
/// The dashes turn penalty red under 15% of the day left, and the whole ring lights red
/// once the deadline passes with the required set still open.
private struct QuestSignalRing: View {
    let dayClock: DayClock
    let missesRequiredSet: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let now = dayClock.displayDate(for: timeline.date)
            let lit = dayClock.remainingSegments(at: now)
            let failed = missesRequiredSet && now >= dayClock.deadline
            let urgent = failed || dayClock.isUrgent(at: now)
            let tint = urgent ? QuestLight.penalty : QuestLight.ink
            Canvas { context, size in
                for index in 0..<DayClock.segments {
                    var segment = context
                    segment.translateBy(x: size.width / 2, y: size.height / 2)
                    segment.rotate(by: .degrees(Double(index) * 360 / Double(DayClock.segments)))
                    // The dashes were drawn for a 43-point ring. They grow with the ring.
                    let scale = size.width / 43
                    let rect = CGRect(x: -1.15 * scale, y: -size.height / 2 + scale, width: 2.3 * scale, height: 5.3 * scale)
                    let path = Path(roundedRect: rect, cornerRadius: 0.8 * scale)
                    // Dash 0 is at 12 o'clock and the index runs clockwise. The dark part grows clockwise
                    // from 12 o'clock, so the last lit dashes sit just left of the top.
                    let isLit = failed || index >= DayClock.segments - lit
                    segment.fill(path, with: .color(tint.opacity(isLit ? 0.9 : 0.05)))
                    segment.stroke(path, with: .color(tint.opacity(isLit ? 1 : 0.4)), lineWidth: 0.5)
                }
            }
            .shadow(color: urgent ? QuestLight.penalty.opacity(0.8) : QuestLight.cyan.opacity(0.8), radius: 4)
            .accessibilityElement()
            .accessibilityLabel("Day timer")
            .accessibilityValue(accessibilityValue(at: now, failed: failed))
        }
        .allowsHitTesting(false)
    }

    private func accessibilityValue(at now: Date, failed: Bool) -> String {
        if failed { return "The day ended. Daily quest failed." }
        let minutes = max(0, Int(dayClock.deadline.timeIntervalSince(now) / 60))
        return "\(minutes / 60) hours \(minutes % 60) minutes until midnight"
    }
}

/// The time left in the quest day under the ring: hours, minutes, and seconds, counting down to 0:00 at midnight.
/// Red with the ring, under 15% of the day left.
private struct QuestDayTimer: View {
    let dayClock: DayClock

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let now = dayClock.displayDate(for: timeline.date)
            let urgent = dayClock.isUrgent(at: now)
            Text(timerInterval: min(now, dayClock.deadline)...dayClock.deadline, countsDown: true)
                .font(.system(.caption, design: .default).weight(.semibold).monospacedDigit())
                .tracking(1)
                .multilineTextAlignment(.center)
                .foregroundStyle(urgent ? QuestLight.penalty : QuestLight.ink.opacity(0.85))
                .shadow(color: urgent ? QuestLight.penalty.opacity(0.7) : QuestLight.blue.opacity(0.7), radius: 4)
                .accessibilityLabel("Time left in the quest day")
        }
        .allowsHitTesting(false)
    }
}

struct QuestHologram<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .background {
                // The clear notches reveal the existing blue scene beneath the glass.
                LinearGradient(colors: [Color(red: 0.026, green: 0.085, blue: 0.12).opacity(0.88),
                                        Color(red: 0.024, green: 0.063, blue: 0.088).opacity(0.81),
                                        Color(red: 0.020, green: 0.065, blue: 0.10).opacity(0.87)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(QuestGlassOutline())
                QuestCircuitry()
                    .clipShape(QuestGlassOutline())
                // The same drifting wisps, seen through the glass, so the window feels alive.
                DriftingThreads()
                    .opacity(0.7)
                    .clipShape(QuestGlassOutline())
            }
            .overlay { QuestFrame().allowsHitTesting(false).accessibilityHidden(true) }
    }
}

private struct QuestGlassOutline: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 8, y: 0))
            p.addLine(to: CGPoint(x: r.width - 8, y: 0))
            p.addLine(to: CGPoint(x: r.width - 3, y: 16))
            // Deliberately uneven interruptions, instead of a regular dashed border.
            for (fraction, inset) in [(0.13, 3.0), (0.15, 13.0), (0.21, 13.0), (0.23, 4.0),
                                      (0.43, 4.0), (0.45, 12.0), (0.48, 12.0), (0.50, 3.0),
                                      (0.74, 3.0), (0.76, 14.0), (0.83, 14.0), (0.85, 4.0)] {
                p.addLine(to: CGPoint(x: r.width - inset, y: r.height * fraction))
            }
            p.addLine(to: CGPoint(x: r.width - 5, y: r.height - 8))
            p.addLine(to: CGPoint(x: 8, y: r.height))
            for (fraction, inset) in [(0.97, 5.0), (0.87, 5.0), (0.85, 12.0), (0.80, 12.0),
                                      (0.78, 3.0), (0.56, 3.0), (0.54, 13.0), (0.50, 13.0),
                                      (0.48, 4.0), (0.25, 4.0), (0.23, 12.0), (0.19, 12.0), (0.17, 3.0)] {
                p.addLine(to: CGPoint(x: inset, y: r.height * fraction))
            }
            p.closeSubpath()
        }
    }
}

private struct QuestCircuitry: View {
    var body: some View {
        Canvas { context, size in
            // Fine angular paths: a deterministic pattern so the glass never jumps on a redraw.
            for index in 0..<340 {
                let seed = index * 13
                let x = noise(seed) * size.width
                let y = noise(seed + 1) * size.height
                let length = 12 + noise(seed + 2) * 120
                let direction: CGFloat = index.isMultiple(of: 2) ? 1 : -1
                var circuit = Path()
                circuit.move(to: CGPoint(x: x, y: y))
                circuit.addLine(to: CGPoint(x: x + length * 0.42, y: y + length * 0.42 * direction))
                circuit.addLine(to: CGPoint(x: x + length * 0.42 + 7, y: y + length * 0.42 * direction))
                circuit.addLine(to: CGPoint(x: x + length * 0.66 + 7, y: y + length * 0.66 * direction))
                circuit.addLine(to: CGPoint(x: x + length * 0.66 + 14, y: y + length * 0.66 * direction))
                circuit.addLine(to: CGPoint(x: x + length + 14, y: y + length * direction))
                let opacity = 0.026 + noise(seed + 3) * 0.068
                context.stroke(circuit, with: .color(QuestLight.cyan.opacity(opacity)), lineWidth: index.isMultiple(of: 9) ? 0.85 : 0.4)
                if index.isMultiple(of: 3) {
                    let terminal = CGRect(x: x - 1.2, y: y - 1.2, width: 2.4, height: 2.4)
                    context.stroke(Path(terminal), with: .color(QuestLight.cyan.opacity(opacity * 1.4)), lineWidth: 0.4)
                }
            }
            // Interrupted, uneven filaments resemble interference rather than concentric rings.
            for bundle in 0..<18 {
                let center = CGPoint(x: noise(bundle * 9 + 71) * size.width,
                                     y: noise(bundle * 9 + 72) * size.height)
                for strand in 0..<7 {
                    var line = Path()
                    var continuing = false
                    for step in 0...70 {
                        let t = CGFloat(step) / 70
                        let angle = t * .pi * 1.5 + CGFloat(bundle)
                        let spread = CGFloat(strand) * (1.2 + sin(t * 9 + CGFloat(bundle)) * 0.8)
                        let radius = 24 + spread + sin(t * 13 + CGFloat(bundle)) * 12 + cos(t * 23) * 3
                        let x = center.x + cos(angle) * radius + sin(t * 9) * 24 + (t - 0.5) * 70
                        let y = center.y + sin(angle) * radius * 1.4 + (t - 0.5) * 135
                        if (step + bundle * 3 + strand) % 23 < 3 {
                            continuing = false
                        } else {
                            let point = CGPoint(x: x, y: y)
                            if continuing { line.addLine(to: point) } else { line.move(to: point) }
                            continuing = true
                        }
                    }
                    context.drawLayer { threads in
                        if strand.isMultiple(of: 3) { threads.addFilter(.blur(radius: 0.6)) }
                        threads.stroke(line, with: .color(QuestLight.cyan.opacity(0.055 + Double(strand % 3) * 0.019)), lineWidth: 0.45)
                    }
                }
            }
            for index in 0..<100 {
                let x = noise(index * 7 + 901) * size.width
                let y = noise(index * 7 + 902) * size.height
                let edge = x < 28 || x > size.width - 28
                context.fill(Path(CGRect(x: x, y: y, width: index % 4 == 0 ? 1.5 : 0.65, height: 0.7)),
                             with: .color(QuestLight.cyan.opacity(edge ? 0.6 : 0.17)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func noise(_ seed: Int) -> CGFloat {
        let n = sin(Double(seed) * 127.1 + 311.7) * 43758.5453
        return CGFloat(n - floor(n))
    }
}

private struct QuestFrame: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            // Separate, stepped side rails expose small pockets of the scene between fragments.
            let leftSections: [(CGFloat, CGFloat, CGFloat)] = [(0.025, 0.17, 0), (0.197, 0.245, 5),
                (0.258, 0.475, 1), (0.510, 0.548, 7), (0.567, 0.773, 0), (0.811, 0.853, 6), (0.880, 0.975, 1)]
            let rightSections: [(CGFloat, CGFloat, CGFloat)] = [(0.025, 0.135, 1), (0.164, 0.227, 7),
                (0.245, 0.427, 0), (0.455, 0.488, 5), (0.516, 0.726, 1), (0.759, 0.816, 6), (0.846, 0.974, 0)]
            for side in 0..<2 {
                let sections = side == 0 ? leftSections : rightSections
                for (index, section) in sections.enumerated() {
                    let (start, end, offset) = section
                    let x: CGFloat = side == 0 ? 5 + offset : w - 5 - offset
                    let sign: CGFloat = side == 0 ? 1 : -1
                    let y1 = h * start
                    let y2 = h * end
                    var rail = Path()
                    rail.move(to: CGPoint(x: x, y: y1))
                    rail.addLine(to: CGPoint(x: x, y: y2 - 8))
                    rail.addLine(to: CGPoint(x: x + 5 * sign, y: y2 - 3))
                    rail.addLine(to: CGPoint(x: x + 5 * sign, y: y2))
                    context.drawLayer { glow in
                        glow.addFilter(.blur(radius: 3))
                        glow.stroke(rail, with: .color(QuestLight.blue.opacity(0.43)), lineWidth: 4)
                    }
                    context.stroke(rail, with: .color(QuestLight.blue.opacity(0.53)), lineWidth: 2.5)
                    context.stroke(rail, with: .color(QuestLight.ink.opacity(index.isMultiple(of: 3) ? 0.85 : 0.45)), lineWidth: 0.7)
                    let parallel = rail.applying(CGAffineTransform(translationX: sign * 3.5, y: 2))
                    context.stroke(parallel, with: .color(QuestLight.cyan.opacity(0.42)), lineWidth: 0.6)
                    let fine = rail.applying(CGAffineTransform(translationX: -sign * 3, y: CGFloat(index % 3 * 3)))
                    context.stroke(fine, with: .color(QuestLight.ink.opacity(0.3)), lineWidth: 0.5)

                    // Pale glass fragments vary in width and opacity; the gaps remain fully clear.
                    let width: CGFloat = index.isMultiple(of: 3) ? 4.5 : 2.4
                    let startY = y1 + CGFloat(3 + index % 3 * 5)
                    let endY = y2 - CGFloat(13 + index % 2 * 8)
                    var glass = Path()
                    glass.move(to: CGPoint(x: x + sign * 1.5, y: startY))
                    glass.addLine(to: CGPoint(x: x + sign * (width + 1.5), y: startY + 2))
                    glass.addLine(to: CGPoint(x: x + sign * (width + 1.5), y: endY - 6))
                    glass.addLine(to: CGPoint(x: x + sign * (width + 4), y: endY - 2))
                    glass.addLine(to: CGPoint(x: x + sign * 3.5, y: endY + 3))
                    glass.addLine(to: CGPoint(x: x + sign * 1.5, y: endY - 3))
                    glass.closeSubpath()
                    context.fill(glass, with: .color(QuestLight.ink.opacity(index.isMultiple(of: 3) ? 0.36 : 0.17)))
                    // Detached slivers and horizontal offsets make the edge look imperfectly projected.
                    let chipY = y2 + 3
                    for chip in 0..<3 {
                        let chipRect = CGRect(x: x - CGFloat(chip) * sign * 1.4, y: chipY + CGFloat(chip * 2),
                                              width: CGFloat(2 + (index + chip) % 5), height: 0.9)
                        context.fill(Path(chipRect), with: .color(QuestLight.cyan.opacity(0.3 + Double(chip) * 0.15)))
                    }
                }
            }
            // Layered blue top and bottom beams with bright, localized bloom.
            for bottom in [false, true] {
                let y: CGFloat = bottom ? h - 4 : 4
                let sign: CGFloat = bottom ? -1 : 1
                var beam = Path()
                beam.move(to: CGPoint(x: 1, y: y))
                beam.addLine(to: CGPoint(x: 51, y: y))
                beam.addLine(to: CGPoint(x: 64, y: y + sign * 5))
                beam.addLine(to: CGPoint(x: w - 20, y: y + sign * 5))
                beam.addLine(to: CGPoint(x: w - 2, y: y - sign * 2))
                context.drawLayer { glow in
                    glow.addFilter(.blur(radius: 5))
                    glow.stroke(beam, with: .color(QuestLight.blue.opacity(0.9)), lineWidth: 7)
                }
                context.stroke(beam, with: .color(QuestLight.blue.opacity(0.8)), lineWidth: 4)
                context.stroke(beam, with: .color(QuestLight.cyan.opacity(0.95)), lineWidth: 1.3)
                let parallel = beam.applying(CGAffineTransform(translationX: 0, y: sign * 3))
                context.stroke(parallel, with: .color(QuestLight.ink.opacity(0.7)), lineWidth: 0.6)
                // Electrical interference is concentrated in three small, uneven clusters.
                for cluster in 0..<3 {
                    let centerX = w * (bottom ? [0.16, 0.53, 0.85][cluster] : [0.27, 0.61, 0.81][cluster])
                    var sparks = Path()
                    for strand in 0..<7 {
                        for step in 0...35 {
                            let t = CGFloat(step) / 35
                            let offset = CGFloat((strand * 11 + cluster * 7) % 19 - 9)
                            let length = CGFloat(9 + (strand * 7 + cluster * 13) % 31)
                            let x = centerX + offset + (t - 0.5) * length
                            let wave = sin(t * CGFloat(5 + strand) + CGFloat(strand * 3)) * 3.4
                                + sin(t * 37 + CGFloat(strand * 7)) * 0.8
                            let point = CGPoint(x: x, y: y + wave * sin(t * .pi) + CGFloat(strand - 3) * 0.6)
                            if step == 0 { sparks.move(to: point) } else { sparks.addLine(to: point) }
                        }
                    }
                    context.drawLayer { glow in
                        glow.addFilter(.blur(radius: 3))
                        glow.stroke(sparks, with: .color(QuestLight.cyan.opacity(0.8)), lineWidth: 1.3)
                    }
                    context.stroke(sparks, with: .color(QuestLight.cyan.opacity(0.75)), lineWidth: 0.45)
                }
                for index in 0..<21 {
                    let x = CGFloat(index) * (w - 30) / 21 + 12
                    let length = CGFloat((index * 7) % 15 + 2)
                    let fragment = CGRect(x: x, y: y + CGFloat(index % 3) * sign * 2 - 1, width: length, height: index % 5 == 0 ? 2 : 0.7)
                    context.fill(Path(fragment), with: .color(QuestLight.ink.opacity(index % 4 == 0 ? 0.75 : 0.28)))
                }
            }
            // Almost-white inner hairline, with small duplicated and displaced fragments.
            let inner = CGRect(x: 21, y: 22, width: w - 42, height: h - 44)
            context.stroke(Path(inner), with: .color(QuestLight.ink.opacity(0.40)), lineWidth: 0.55)
            for index in 0..<26 {
                let left = index.isMultiple(of: 2)
                let x = left ? inner.minX : inner.maxX
                let y = inner.minY + CGFloat(index) / 26 * inner.height
                let line = CGRect(x: x + (index % 3 == 0 ? 1.2 : -0.6), y: y, width: 0.7, height: CGFloat(4 + index % 5 * 3))
                context.fill(Path(line), with: .color(QuestLight.ink.opacity(index % 3 == 0 ? 0.75 : 0.35)))
            }
            for index in 0..<18 {
                let x = inner.minX + CGFloat(index) / 18 * inner.width
                let y = index.isMultiple(of: 2) ? inner.minY : inner.maxY
                context.fill(Path(CGRect(x: x, y: y - 1, width: CGFloat(3 + index % 4 * 4), height: 0.7)),
                             with: .color(QuestLight.ink.opacity(0.56)))
            }
        }
    }
}

#Preview {
    SystemView()
        .environmentObject(GameStore(persistence: .memory))
}
