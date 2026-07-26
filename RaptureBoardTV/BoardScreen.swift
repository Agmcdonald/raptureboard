import RaptureBoardCore
import RaptureBoardUI
import SwiftUI
import UIKit

/// The full-screen ambient board. Almost no chrome: charcoal field, tile grid,
/// and a remote-invoked status overlay (Play/Pause to open, Menu to close).
struct BoardScreen: View {
    @State private var model = BoardViewModel()
    @State private var showOverlay = false
    @State private var showHint = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            BoardPalette.background.ignoresSafeArea()

            // The whole board is one button, so clicking Select opens settings.
            // Play/Pause works too, but nobody thinks to try it — the click is
            // what people actually reach for.
            Button {
                showOverlay = true
            } label: {
                // Sample screen-care luminance on a slow clock; the drift and
                // dim are deliberately too subtle to notice moment to moment.
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    let shift = model.screenCare.shiftOffset(now: context.date)
                    AnimatedBoardView(coordinator: model.coordinator)
                        .opacity(model.boardLuminance(at: context.date))
                        // Slow pixel orbit: too gradual to notice, but no tile
                        // edge sits on the same pixels for long.
                        .offset(x: shift.x, y: shift.y)
                        .animation(.linear(duration: 15), value: shift.x)
                }
                .padding(.horizontal, 48)
                .padding(.vertical, 32)
            }
            // No focus chrome at all: the board must look like a board, not a
            // focused control with a white plate behind it.
            .buttonStyle(InvisibleFocusButtonStyle())
            .focusEffectDisabled()
            // Unfocusable while the panel is open, so focus can't slip behind
            // it and leave the panel unable to handle the remote.
            .disabled(showOverlay)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityHint("Opens board settings")

            if showHint && !showOverlay {
                settingsHint
                    .transition(.opacity)
            }

            if showOverlay {
                TVSettingsOverlay(model: model) { showOverlay = false }
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showOverlay)
        .animation(.easeInOut(duration: 0.6), value: showHint)
        .onPlayPauseCommand { showOverlay.toggle() }
        .onAppear {
            // Keep the board awake while frontmost. We cannot override system
            // sleep settings — that honesty is part of ADR-002.
            UIApplication.shared.isIdleTimerDisabled = true
            model.start()
            // Route CloudKit change notifications into a debounced refetch.
            RemoteNotificationRouter.onChange = { [model] in
                await model.handleChangeNotification()
            }
            #if DEBUG
            model.startBoardDemoIfRequested()
            #endif
            flashSettingsHint()
            Task { await model.refresh() }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                model.handleScenePhaseActive()
                Task { await model.refresh() }
            case .background:
                model.handleScenePhaseBackground()
            default:
                break
            }
        }
    }

    /// Briefly says how to reach settings, then gets out of the way. An
    /// ambient board shouldn't carry permanent chrome, but an invisible menu
    /// isn't a menu.
    private var settingsHint: some View {
        VStack {
            Spacer()
            HStack(spacing: 10) {
                Image(systemName: "hand.tap")
                Text("Click for settings")
            }
            .font(.callout)
            .foregroundStyle(BoardPalette.glyph.opacity(0.55))
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .background(Capsule().fill(BoardPalette.surface.opacity(0.85)))
            .padding(.bottom, 40)
        }
        .allowsHitTesting(false)
    }

    /// Show the hint for a few seconds on each launch.
    private func flashSettingsHint() {
        showHint = true
        Task {
            try? await Task.sleep(for: .seconds(6))
            showHint = false
        }
    }

    private var accessibilityLabel: String {
        model.accessibilityText.isEmpty
            ? "Empty board"
            : model.accessibilityText.replacingOccurrences(of: "\n", with: ", ")
    }
}

#Preview {
    BoardScreen()
}
