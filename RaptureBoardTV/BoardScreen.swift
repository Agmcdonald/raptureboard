import RaptureBoardCore
import RaptureBoardUI
import SwiftUI
import UIKit

/// The full-screen ambient board. Almost no chrome: charcoal field, tile grid,
/// and a remote-invoked status overlay (Play/Pause to open, Menu to close).
struct BoardScreen: View {
    @State private var model = BoardViewModel()
    @State private var showOverlay = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            BoardPalette.background.ignoresSafeArea()

            // Sample screen-care luminance on a slow clock; the drift and dim
            // are deliberately too subtle to notice moment to moment.
            TimelineView(.periodic(from: .now, by: 15)) { context in
                AnimatedBoardView(coordinator: model.coordinator)
                    .opacity(model.boardLuminance(at: context.date))
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 32)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)

            if showOverlay {
                TVSettingsOverlay(model: model) { showOverlay = false }
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showOverlay)
        .focusable(!showOverlay)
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

    private var accessibilityLabel: String {
        model.accessibilityText.isEmpty
            ? "Empty board"
            : model.accessibilityText.replacingOccurrences(of: "\n", with: ", ")
    }
}

#Preview {
    BoardScreen()
}
