import SwiftUI

/// The behavior log: one short note a day, "what I did that could be better", and the past notes.
/// Optional, never a penalty. The note saves when the sheet closes, or with SAVE.
struct BehaviorLogSheet: View {
    @EnvironmentObject private var store: GameStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var loaded = false

    private var past: [(day: String, note: String)] {
        store.snapshot.habits.log.filter { $0.key != store.snapshot.bundle.dayKey }
            .sorted { $0.key > $1.key }.prefix(30).map { ($0.key, $0.value) }
    }

    var body: some View {
        NavigationStack {
            QuestSheet(title: "Behavior log") {
                Text("What could you have done better today? Write it down, so you see the habit.")
                    .font(.footnote)
                    .foregroundStyle(SystemTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                TextField("Today…", text: $text, axis: .vertical)
                    .lineLimit(4...10)
                    .foregroundStyle(QuestLight.ink)
                    .padding(8)
                    .overlay { Rectangle().stroke(QuestLight.ink.opacity(0.4), lineWidth: 0.8) }
                    .accessibilityLabel("Today's note")
                    // Saved as you type, so the Log written row turns cyan at once.
                    .onChange(of: text) { _, value in if loaded { store.setLogNote(value) } }

                Button {
                    store.setLogNote(text)
                    dismiss()
                } label: {
                    Text("SAVE")
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(QuestLight.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .overlay { Rectangle().stroke(QuestLight.ink.opacity(0.6), lineWidth: 0.8) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !past.isEmpty {
                    QuestSectionTitle(text: "Past days")
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(past, id: \.day) { entry in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(Contract.dateText(entry.day))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(SystemTheme.muted)
                                Text(entry.note)
                                    .font(.footnote)
                                    .foregroundStyle(QuestLight.ink.opacity(0.9))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .font(.subheadline)
            .tint(SystemTheme.accent)
        }
        .onAppear {
            guard !loaded else { return }
            text = store.snapshot.habits.log[store.snapshot.bundle.dayKey] ?? ""
            loaded = true
        }
        .onDisappear { store.setLogNote(text) }
    }
}
