import RaptureBoardCore
import RaptureBoardUI
import SwiftUI

/// Create or edit a single `ScheduleRule`. `rule == nil` means create; a
/// non-nil rule pre-fills every field for editing in place.
///
/// Follows `ComposerViewModel` directly rather than an `onSave` closure,
/// matching how every other sheet in this app (`AmbientSettingsView`,
/// `BoardDrawingView`, `ScheduleListView`) is presented — the view owns its
/// own save/dismiss, the same shape the rest of the settings area already
/// uses.
struct ScheduleRuleEditorView: View {

    let model: ComposerViewModel
    var rule: ScheduleRule?

    @Environment(\.dismiss) private var dismiss

    private enum RepeatKind: String, CaseIterable {
        case daily = "Repeats"
        case once = "One time"
    }

    private enum ActionKind: String, CaseIterable {
        case show = "Show message"
        case ambient = "Ambient quotes"
        case blank = "Dark board"
    }

    @State private var repeatKind: RepeatKind = .daily
    @State private var selectedDays: DaySet = .everyday
    @State private var time: Date = Calendar.current.date(
        bySettingHour: 7, minute: 0, second: 0, of: .now
    ) ?? .now
    @State private var onceDate: Date = .now

    @State private var actionKind: ActionKind = .show
    @State private var showText: String = ""
    @State private var selectedCategories: Set<QuoteCategory> = []

    init(model: ComposerViewModel, rule: ScheduleRule? = nil) {
        self.model = model
        self.rule = rule
        guard let rule else { return }

        switch rule.recurrence {
        case .daily(let days, let minuteOfDay):
            _repeatKind = State(initialValue: .daily)
            _selectedDays = State(initialValue: days)
            _time = State(initialValue: Self.date(fromMinuteOfDay: minuteOfDay))
        case .once(let date):
            _repeatKind = State(initialValue: .once)
            _onceDate = State(initialValue: date)
        }

        switch rule.action {
        case .show(let text):
            _actionKind = State(initialValue: .show)
            _showText = State(initialValue: text)
        case .ambient(let categories):
            _actionKind = State(initialValue: .ambient)
            _selectedCategories = State(initialValue: categories ?? [])
        case .blank:
            _actionKind = State(initialValue: .blank)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    repeatSection
                    if repeatKind == .daily {
                        daysSection
                        timeRow
                    } else {
                        onceDateRow
                    }
                    actionSection
                    saveButton
                }
                .padding(20)
            }
            .background(BoardPalette.background.ignoresSafeArea())
            .navigationTitle(rule == nil ? "New Rule" : "Edit Rule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .tint(BoardPalette.primaryAction)
    }

    // MARK: Repeat

    private var repeatSection: some View {
        Picker("Repeat", selection: $repeatKind) {
            ForEach(RepeatKind.allCases, id: \.self) { kind in
                Text(kind.rawValue).tag(kind)
            }
        }
        .pickerStyle(.segmented)
    }

    // MARK: Daily — days + time

    private var daysSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Days")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(BoardPalette.glyph.opacity(0.75))

            HStack(spacing: 6) {
                ForEach(Self.orderedDays, id: \.0) { day, letter in
                    dayChip(day, letter)
                }
            }

            HStack(spacing: 8) {
                shortcutChip("Every day", .everyday)
                shortcutChip("Weekdays", .weekdays)
                shortcutChip("Weekends", .weekends)
            }

            if selectedDays.isEmpty {
                Text("Pick at least one day, or this rule can never fire.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(16)
        .background(card)
        .foregroundStyle(BoardPalette.glyph)
    }

    private static let orderedDays: [(DaySet, String)] = [
        (.sunday, "S"), (.monday, "M"), (.tuesday, "T"), (.wednesday, "W"),
        (.thursday, "T"), (.friday, "F"), (.saturday, "S"),
    ]

    private func dayChip(_ day: DaySet, _ letter: String) -> some View {
        let selected = selectedDays.contains(day)
        return Button {
            if selected { selectedDays.remove(day) } else { selectedDays.insert(day) }
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            Text(letter)
                .font(.subheadline.weight(.semibold))
                .frame(width: 34, height: 34)
                .background(
                    Circle().fill(selected ? BoardPalette.primaryAction : BoardPalette.surface)
                )
                .foregroundStyle(selected ? .white : BoardPalette.glyph.opacity(0.9))
        }
        .accessibilityLabel(Self.accessibilityName(for: day))
        .accessibilityValue(selected ? "Selected" : "Not selected")
    }

    private static func accessibilityName(for day: DaySet) -> String {
        switch day {
        case .sunday: return "Sunday"
        case .monday: return "Monday"
        case .tuesday: return "Tuesday"
        case .wednesday: return "Wednesday"
        case .thursday: return "Thursday"
        case .friday: return "Friday"
        case .saturday: return "Saturday"
        default: return ""
        }
    }

    private func shortcutChip(_ title: String, _ days: DaySet) -> some View {
        let selected = selectedDays == days
        return Button {
            selectedDays = days
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    Capsule().fill(selected ? BoardPalette.primaryAction : BoardPalette.surface)
                )
                .foregroundStyle(selected ? .white : BoardPalette.glyph.opacity(0.9))
        }
    }

    private var timeRow: some View {
        HStack {
            Label("Time", systemImage: "clock")
            Spacer()
            DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                .labelsHidden()
        }
        .padding(16)
        .background(card)
        .foregroundStyle(BoardPalette.glyph)
    }

    // MARK: Once

    private var onceDateRow: some View {
        HStack {
            Label("Date & time", systemImage: "calendar")
            Spacer()
            DatePicker("Date & time", selection: $onceDate)
                .labelsHidden()
        }
        .padding(16)
        .background(card)
        .foregroundStyle(BoardPalette.glyph)
    }

    // MARK: Action

    private var actionSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Action", selection: $actionKind) {
                ForEach(ActionKind.allCases, id: \.self) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            switch actionKind {
            case .show:
                showEditor
            case .ambient:
                ambientCategories
            case .blank:
                blankNotice
            }
        }
    }

    private var showEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Uppercase as typed, matching the composer's editor — the board
            // only has uppercase glyphs, so displaying lowercase would
            // misrepresent what the TV is going to do with it.
            TextEditor(text: Binding(
                get: { showText },
                set: { showText = $0.uppercased() }
            ))
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(BoardPalette.glyph)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 80)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(BoardPalette.surface)
                )
                .accessibilityLabel("Message")

            if showText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("Enter the message this rule shows, or it says nothing.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            // The exact 22×6 result, so a message that wraps badly is caught
            // here rather than discovered on the TV.
            BoardPreviewView(draft: MessageDraft(text: showText), coloring: previewColoring)
        }
    }

    /// Uses the composer's current tile settings so the preview matches what
    /// the composer itself would render for the same text.
    private var previewColoring: TileColoring {
        TileColoring(scheme: model.tileColorScheme, blankTileColor: model.blankTileColor)
    }

    private var ambientCategories: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Categories")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(BoardPalette.glyph.opacity(0.75))

            FlowLayout(spacing: 8) {
                ForEach(QuoteCategory.allCases, id: \.self) { category in
                    categoryChip(category)
                }
            }

            Text("None selected uses the board's configured pool.")
                .font(.caption)
                .foregroundStyle(BoardPalette.glyph.opacity(0.5))
        }
    }

    private func categoryChip(_ category: QuoteCategory) -> some View {
        let selected = selectedCategories.contains(category)
        return Button {
            if selected { selectedCategories.remove(category) } else { selectedCategories.insert(category) }
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            Text(category.displayName)
                .font(.subheadline)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    Capsule().fill(selected ? BoardPalette.primaryAction : BoardPalette.surface)
                )
                .foregroundStyle(selected ? .white : BoardPalette.glyph.opacity(0.9))
        }
        .accessibilityLabel(category.displayName)
        .accessibilityValue(selected ? "Selected" : "Not selected")
    }

    private var blankNotice: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle").foregroundStyle(BoardPalette.informational)
            Text("The board goes dark when this rule fires.")
                .font(.footnote)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(card)
        .foregroundStyle(BoardPalette.glyph.opacity(0.9))
        .accessibilityElement(children: .combine)
    }

    // MARK: Save

    /// A `.daily` rule with no days can never fire, and a `.show` rule with
    /// no text says nothing — both are dead rules that shouldn't reach
    /// CloudKit.
    private var canSave: Bool {
        if repeatKind == .daily && selectedDays.isEmpty { return false }
        if actionKind == .show && showText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }
        return true
    }

    private var saveButton: some View {
        Button {
            save()
        } label: {
            Text(rule == nil ? "Add Rule" : "Save Changes")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(BoardPalette.primaryAction.opacity(canSave ? 1 : 0.35))
                )
                .foregroundStyle(.white)
        }
        .disabled(!canSave)
    }

    private func save() {
        let recurrence: ScheduleRecurrence
        switch repeatKind {
        case .daily:
            recurrence = .daily(days: selectedDays, minuteOfDay: Self.minuteOfDay(from: time))
        case .once:
            recurrence = .once(onceDate)
        }

        let action: ScheduleAction
        switch actionKind {
        case .show:
            action = .show(showText)
        case .ambient:
            // Empty selection means "the board's configured pool" and must
            // encode as nil, never as an empty set — an empty set would
            // rotate through nothing and stall the board.
            action = .ambient(categories: selectedCategories.isEmpty ? nil : selectedCategories)
        case .blank:
            action = .blank
        }

        // Editing keeps the original id (and label); creating mints a new one.
        var newRule = rule ?? ScheduleRule(recurrence: recurrence, action: action)
        newRule.recurrence = recurrence
        newRule.action = action

        Task {
            if rule == nil {
                await model.addRule(newRule)
            } else {
                await model.updateRule(newRule)
            }
            dismiss()
        }
    }

    // MARK: Time helpers

    private static func minuteOfDay(from date: Date) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    private static func date(fromMinuteOfDay minuteOfDay: Int) -> Date {
        var components = DateComponents()
        components.hour = minuteOfDay / 60
        components.minute = minuteOfDay % 60
        return Calendar.current.date(from: components) ?? .now
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BoardPalette.surface)
    }
}

#Preview("Create") {
    ScheduleRuleEditorView(model: ComposerViewModel())
}

#Preview("Edit") {
    ScheduleRuleEditorView(
        model: ComposerViewModel(),
        rule: ScheduleRule(
            recurrence: .daily(days: .weekdays, minuteOfDay: 7 * 60),
            action: .show("TRASH DAY")
        )
    )
}
