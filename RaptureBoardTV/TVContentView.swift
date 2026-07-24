import RaptureBoardCore
import SwiftUI

/// Milestone 0 feasibility screen: fetches the spike record written by the
/// iPhone and shows explicit iCloud availability states. Replaced by the real
/// board UI in Milestone 2.
struct TVContentView: View {
    @State private var status = "Not checked yet"
    @State private var fetchedText: String?
    @State private var isWorking = false

    private let spike = FeasibilitySpikeClient()

    var body: some View {
        VStack(spacing: 32) {
            Text("RaptureBoard TV — Milestone 0 Spike")
                .font(.title2)

            if let fetchedText {
                Text(fetchedText)
                    .font(.system(.largeTitle, design: .monospaced))
                    .padding()
            }

            Text(status)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Fetch Test Record") {
                Task { await fetch() }
            }
            .disabled(isWorking)
        }
        .padding(48)
        .task { await fetch() }
    }

    private func fetch() async {
        isWorking = true
        defer { isWorking = false }
        status = "Checking iCloud…"
        if let accountError = await spike.checkAccount() {
            status = accountError.userGuidance
            return
        }
        do {
            if let text = try await spike.read() {
                fetchedText = text
                status = "Fetched from CloudKit"
            } else {
                status = "iCloud reachable — no test record written yet. Send one from the iPhone app."
            }
        } catch let error as SyncError {
            status = error.userGuidance
        } catch {
            status = "Unexpected error: \(error.localizedDescription)"
        }
    }
}

#Preview {
    TVContentView()
}
