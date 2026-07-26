import RaptureBoardCore
import RaptureBoardUI
import SwiftUI

/// The rules that change the board automatically. Purely additive: an empty
/// schedule means the board behaves exactly as it does without this feature.
struct ScheduleListView: View {

    @Bindable var model: ComposerViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var editorTarget: EditorTarget?

    /// What the editor sheet is presenting: a brand new rule, or an
    /// existing one to edit in place. A single `Identifiable` target keeps
    /// exactly one `.sheet` modifier in play, rather than two independently
    /// tracked presentations racing each other.
    private enum EditorTarget: Identifiable {
        case add
        case edit(ScheduleRule)

        var id: String {
            switch self {
            case .add: return "add"
            case .edit(let rule): return rule.id.uuidString
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    headerCard
                    errorBanner
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                if model.schedule.rules.isEmpty {
                    Section {
                        emptyState
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } else {
                    Section("Rules") {
                        ForEach(sortedRules) { rule in
                            ruleRow(rule)
                                .listRowBackground(BoardPalette.surface)
                                .swipeActions {
                                    Button(role: .destructive) {
                                        Task { await model.deleteRule(rule.id) }
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                        }
                    }
                }

                Section {
                    addRuleButton
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            .scrollContentBackground(.hidden)
            .background(BoardPalette.background.ignoresSafeArea())
            .navigationTitle("Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            // Open showing what's actually scheduled, including anything
            // changed on the TV itself.
            .task { await model.loadSchedule() }
            .sheet(item: $editorTarget) { target in
                switch target {
                case .add:
                    ScheduleRuleEditorView(model: model)
                case .edit(let rule):
                    ScheduleRuleEditorView(model: model, rule: rule)
                }
            }
        }
        .tint(BoardPalette.primaryAction)
    }

    // MARK: Header

    /// What the board is actually doing right now, and when that next
    /// changes — kept live so the user never has to reopen the screen to
    /// trust it.
    private var headerCard: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .font(.caption)
                        .foregroundStyle(BoardPalette.informational)
                    Text("On your board now")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(BoardPalette.glyph.opacity(0.6))
                    Spacer(minLength: 0)
                }

                Text(activeDescription(at: context.date))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(BoardPalette.glyph)
                    .lineLimit(2)

                if let next = nextDescription(at: context.date) {
                    Text(next)
                        .font(.caption)
                        .foregroundStyle(BoardPalette.glyph.opacity(0.5))
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(BoardPalette.surface)
            )
            .accessibilityElement(children: .combine)
        }
    }

    private func activeDescription(at now: Date) -> String {
        // No fired rule isn't an error state — it just means ordinary
        // behaviour, which is the whole point of scheduling being additive.
        model.schedule.activeRule(at: now)?.summary ?? "Ordinary behavior — no rule has taken effect"
    }

    private func nextDescription(at now: Date) -> String? {
        guard let next = model.schedule.nextTransition(after: now) else { return nil }
        return "Next: \(next.rule.summary) \(Self.relative(next.date, from: now))"
    }

    /// A failed save silently rolled the change back out of the list with no
    /// explanation — this is the explanation. Mirrors how `SyncError` is
    /// surfaced in `MessageComposerView`'s status row.
    @ViewBuilder
    private var errorBanner: some View {
        if let error = model.scheduleError {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(BoardPalette.primaryAction)
                Text(error.userGuidance)
                    .font(.footnote)
                    .foregroundStyle(BoardPalette.glyph.opacity(0.9))
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(BoardPalette.primaryAction.opacity(0.12))
            )
            .accessibilityElement(children: .combine)
        }
    }

    /// Local relative-time text. Schedule rules can sit days out, unlike
    /// ambient rotation, so this adds a calendar-date fallback that
    /// `BoardStatus`'s equivalent doesn't need.
    private static func relative(_ date: Date, from now: Date) -> String {
        let seconds = Int(date.timeIntervalSince(now).rounded())
        if seconds <= 0 { return "any moment" }
        if seconds < 60 { return "in \(seconds)s" }
        if seconds < 3600 { return "in \(seconds / 60)m" }
        if seconds < 86400 { return "in \(seconds / 3600)h \((seconds % 3600) / 60)m" }
        return "on \(date.formatted(date: .abbreviated, time: .shortened))"
    }

    // MARK: Empty state

    /// Not filler — a user landing here with no rules needs to know that is
    /// a safe, ordinary state, not something left unfinished.
    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "calendar.badge.clock")
                .font(.largeTitle)
                .foregroundStyle(BoardPalette.glyph.opacity(0.4))
            Text("No rules yet")
                .font(.headline)
                .foregroundStyle(BoardPalette.glyph)
            Text("With no rules, your board behaves exactly as it does today. Scheduling is purely additive — add a rule whenever you want the board to change itself.")
                .font(.subheadline)
                .foregroundStyle(BoardPalette.glyph.opacity(0.6))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 24)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(BoardPalette.surface)
        )
    }

    // MARK: Rules

    /// Sorted by time of day regardless of recurrence kind, so a one-off
    /// evening rule and a recurring morning rule interleave sensibly.
    private var sortedRules: [ScheduleRule] {
        model.schedule.rules.sorted { lhs, rhs in
            lhs.sortMinuteOfDay == rhs.sortMinuteOfDay
                ? lhs.id.uuidString < rhs.id.uuidString
                : lhs.sortMinuteOfDay < rhs.sortMinuteOfDay
        }
    }

    private func ruleRow(_ rule: ScheduleRule) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // Tap-to-edit is scoped to just this content, not the whole row —
            // an `.onTapGesture` spanning the Toggle too would steal its taps,
            // since the row's gesture and the Toggle's own control both want
            // the same touch.
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(rule.timeText)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Text(rule.dayText)
                        .font(.caption2)
                        .foregroundStyle(BoardPalette.glyph.opacity(0.5))
                }
                .frame(width: 84, alignment: .leading)

                Text(rule.summary)
                    .font(.subheadline)
                    .foregroundStyle(BoardPalette.glyph)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture { editorTarget = .edit(rule) }

            Toggle("", isOn: enabledBinding(for: rule))
                .labelsHidden()
                .tint(BoardPalette.connected)
        }
        .padding(.vertical, 4)
        .opacity(rule.isEnabled ? 1 : 0.5)
        .accessibilityElement(children: .combine)
    }

    private func enabledBinding(for rule: ScheduleRule) -> Binding<Bool> {
        Binding(
            get: { rule.isEnabled },
            set: { newValue in
                Task { await model.setRuleEnabled(rule.id, newValue) }
            }
        )
    }

    // MARK: Add

    private var addRuleButton: some View {
        Button {
            editorTarget = .add
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                Text("Add rule")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(BoardPalette.primaryAction)
            )
            .foregroundStyle(.white)
        }
        .accessibilityLabel("Add rule")
    }
}

/// Local, presentation-only time text for rows, plus a `dayText` that just
/// forwards to `DaySet.summary`.
private extension ScheduleRule {
    /// Minute-of-day used for sorting, independent of recurrence kind.
    var sortMinuteOfDay: Int {
        switch recurrence {
        case .once(let date):
            let components = Calendar.current.dateComponents([.hour, .minute], from: date)
            return (components.hour ?? 0) * 60 + (components.minute ?? 0)
        case .daily(_, let minuteOfDay):
            return minuteOfDay
        }
    }

    var timeText: String {
        switch recurrence {
        case .once(let date):
            return date.formatted(date: .abbreviated, time: .shortened)
        case .daily(_, let minuteOfDay):
            return Self.formattedTime(minuteOfDay: minuteOfDay)
        }
    }

    var dayText: String {
        switch recurrence {
        case .once:
            return "Once"
        case .daily(let days, _):
            return days.summary
        }
    }

    private static func formattedTime(minuteOfDay: Int) -> String {
        var components = DateComponents()
        components.hour = minuteOfDay / 60
        components.minute = minuteOfDay % 60
        let date = Calendar.current.date(from: components) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

#Preview {
    ScheduleListView(model: ComposerViewModel())
}
