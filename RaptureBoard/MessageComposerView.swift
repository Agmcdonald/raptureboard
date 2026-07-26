import RaptureBoardCore
import RaptureBoardUI
import SwiftUI

/// The iPhone's job: compose a message, see exactly what the board will show,
/// and send it. Composer first, preview immediately after, one dominant action.
struct MessageComposerView: View {

    @State private var model = ComposerViewModel()
    @State private var presets = PresetStore()
    @State private var showSettings = false
    @State private var showDrawing = false
    @State private var showSchedule = false
    @FocusState private var editorFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    boardStatusCard
                    editor
                    noticeRows
                    BoardPreviewView(draft: model.draft, coloring: model.previewColoring)
                    actions
                    statusRow
                    presetsSection
                }
                .padding(20)
            }
            .background(BoardPalette.background.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showSettings) {
                AmbientSettingsView(model: model)
            }
            .sheet(isPresented: $showDrawing) {
                BoardDrawingView(model: model)
            }
            .sheet(isPresented: $showSchedule) {
                ScheduleListView(model: model)
            }
            .task { await model.refreshAccountStatus() }
            .task { await model.pollBoardStatus() }
        }
        .tint(BoardPalette.primaryAction)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("RaptureBoard")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(BoardPalette.glyph)
                HStack(spacing: 6) {
                    Circle()
                        .fill(model.isConnected ? BoardPalette.connectedIndicator : BoardPalette.primaryAction)
                        .frame(width: 8, height: 8)
                    Text(model.connectionLabel)
                        .font(.subheadline)
                        .foregroundStyle(BoardPalette.glyph.opacity(0.7))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Connection status: \(model.connectionLabel)")
            }
            Spacer()
            HStack(spacing: 10) {
                Button {
                    showSchedule = true
                } label: {
                    Image(systemName: "calendar")
                        .font(.title3)
                        .foregroundStyle(BoardPalette.glyph.opacity(0.8))
                        .padding(10)
                        .background(Circle().fill(BoardPalette.surface))
                }
                .accessibilityLabel("Schedule")

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.title3)
                        .foregroundStyle(BoardPalette.glyph.opacity(0.8))
                        .padding(10)
                        .background(Circle().fill(BoardPalette.surface))
                }
                .accessibilityLabel("Ambient mode settings")
            }
        }
    }

    // MARK: TV status

    /// What the TV is actually doing right now — what's on it, and what happens
    /// next. Without this the phone is sending into the dark.
    @ViewBuilder
    private var boardStatusCard: some View {
        if let status = model.boardStatus {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: status.isPinned ? "pin.fill" : "quote.opening")
                            .font(.caption)
                            .foregroundStyle(
                                status.isPinned ? BoardPalette.primaryAction : BoardPalette.informational
                            )
                        Text(status.isStale(now: context.date) ? "TV last seen a while ago" : "On your board now")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(BoardPalette.glyph.opacity(0.6))
                        Spacer(minLength: 0)
                    }

                    Text(status.displayedText.replacingOccurrences(of: "\n", with: " · "))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(BoardPalette.glyph)
                        .lineLimit(2)

                    if let next = status.nextChangeDescription(now: context.date) {
                        Text(next)
                            .font(.caption)
                            .foregroundStyle(BoardPalette.glyph.opacity(0.5))
                    }
                    if let last = status.lastRotationAt, !status.isPinned {
                        Text("Last changed \(last.formatted(date: .omitted, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(BoardPalette.glyph.opacity(0.35))
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(BoardPalette.surface)
                )
                .opacity(status.isStale(now: context.date) ? 0.6 : 1)
                .accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: Editor

    private var editor: some View {
        VStack(alignment: .trailing, spacing: 6) {
            // The board only has uppercase glyphs, so the editor shows
            // uppercase too. Displaying lowercase would misrepresent what the
            // TV is going to do with it.
            TextEditor(text: Binding(
                get: { model.text },
                set: { model.text = $0.uppercased() }
            ))
                .focused($editorFocused)
                .font(.system(.title3, design: .monospaced))
                .foregroundStyle(BoardPalette.glyph)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 110)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .accessibilityLabel("Message")

            // Capacity guidance stays quiet until it matters.
            Text("\(model.draft.usedCells) / \(model.draft.capacity)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(capacityColor)
                .accessibilityLabel("\(model.draft.usedCells) of \(model.draft.capacity) cells used")
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(BoardPalette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    editorFocused ? BoardPalette.primaryAction.opacity(0.55) : Color.clear,
                    lineWidth: 1.5
                )
        )
    }

    private var capacityColor: Color {
        if model.draft.isTruncated { return .orange }
        if model.draft.remainingCells < 20 { return .orange.opacity(0.85) }
        return BoardPalette.glyph.opacity(0.45)
    }

    // MARK: Notices

    /// Inline, specific, and never a modal. The user must be able to see that
    /// characters were changed before they send.
    @ViewBuilder
    private var noticeRows: some View {
        let replaced = model.draft.replacedCharacters
        if !replaced.isEmpty {
            noticeRow(
                icon: "exclamationmark.triangle.fill",
                tint: .orange,
                title: "\(replaced.count) character\(replaced.count == 1 ? "" : "s") can't be shown",
                detail: "\(String(replaced.map { $0 }).map(String.init).joined(separator: " ")) will appear as ?"
            )
        }
        if model.draft.isTruncated {
            noticeRow(
                icon: "scissors",
                tint: .orange,
                title: "Message is too long",
                detail: "Anything past the preview won't be sent."
            )
        }
        if model.draft.notices.contains(.normalizedTypography) {
            noticeRow(
                icon: "wand.and.stars",
                tint: BoardPalette.informational,
                title: "Some characters were adjusted",
                detail: "Curly quotes, dashes and accents become board-safe equivalents."
            )
        }
    }

    private func noticeRow(icon: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BoardPalette.surface)
        )
        .foregroundStyle(BoardPalette.glyph)
        .accessibilityElement(children: .combine)
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: 12) {
            Button {
                editorFocused = false
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                Task { await model.send() }
            } label: {
                HStack(spacing: 8) {
                    if model.sendState.isBusy {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "paperplane.fill")
                    }
                    Text(model.sendState.isBusy ? "Sending…" : "Send to Board")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(BoardPalette.primaryAction.opacity(model.canSend ? 1 : 0.35))
                )
                .foregroundStyle(.white)
            }
            .disabled(!model.canSend)

            HStack(spacing: 12) {
                Button {
                    editorFocused = false
                    showDrawing = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "paintbrush.pointed")
                        Text("Draw")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(BoardPalette.surface)
                    )
                    .foregroundStyle(BoardPalette.glyph.opacity(0.9))
                }

                Button {
                    Task { await model.clearBoard() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "trash")
                        Text("Clear")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(BoardPalette.surface)
                    )
                    .foregroundStyle(BoardPalette.glyph.opacity(0.9))
                }
                .disabled(model.sendState.isBusy)
            }
        }
    }

    // MARK: Status

    @ViewBuilder
    private var statusRow: some View {
        switch model.sendState {
        case .idle:
            EmptyView()
        case .saving:
            statusLabel(icon: "arrow.triangle.2.circlepath", tint: BoardPalette.informational, text: "Saving to iCloud…")
        case .saved(let date):
            statusLabel(
                icon: "checkmark.circle.fill",
                tint: BoardPalette.connectedIndicator,
                text: "Sent at \(date.formatted(date: .omitted, time: .shortened))"
            )
        case .failed(let error):
            statusLabel(icon: "exclamationmark.circle.fill", tint: .orange, text: error.userGuidance)
        }
    }

    private func statusLabel(icon: String, tint: Color, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(text).font(.subheadline).foregroundStyle(BoardPalette.glyph.opacity(0.85))
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Presets

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Presets")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(BoardPalette.glyph.opacity(0.75))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(presets.presets) { preset in
                        Button {
                            model.apply(preset)
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: preset.symbol)
                                    .foregroundStyle(BoardPalette.glyph.opacity(0.8))
                                Text(preset.text)
                                    .font(.footnote)
                                    .foregroundStyle(BoardPalette.glyph)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                                Text("\(preset.characterCount) chars")
                                    .font(.caption2)
                                    .foregroundStyle(BoardPalette.glyph.opacity(0.45))
                            }
                            .padding(12)
                            .frame(width: 140, height: 118, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(BoardPalette.surface)
                            )
                        }
                        .accessibilityLabel("Preset: \(preset.text)")
                    }
                }
            }
        }
    }
}

#Preview {
    MessageComposerView()
}
