//
//  ContentView.swift
//  RaptureBoard
//
//  Created by Andrew McDonald on 7/23/26.
//

import RaptureBoardCore
import SwiftUI

/// Milestone 0 feasibility screen: writes a test record to the shared CloudKit
/// container and reads it back, with explicit iCloud availability states.
/// Replaced by the real composer in Milestone 8.
struct ContentView: View {
    @State private var draft = "HELLO FROM IPHONE"
    @State private var status = "Not checked yet"
    @State private var isWorking = false

    private let spike = FeasibilitySpikeClient()

    var body: some View {
        NavigationStack {
            Form {
                Section("Test message") {
                    TextField("Message", text: $draft)
                        .textInputAutocapitalization(.characters)
                }
                Section("CloudKit spike") {
                    Button("Write Test Record") {
                        Task { await write() }
                    }
                    .disabled(isWorking || draft.isEmpty)

                    Button("Read Test Record") {
                        Task { await read() }
                    }
                    .disabled(isWorking)
                }
                Section("Status") {
                    Text(status)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Milestone 0 Spike")
        }
    }

    private func write() async {
        isWorking = true
        defer { isWorking = false }
        status = "Writing to CloudKit…"
        do {
            try await spike.write(draft)
            status = "Saved. Now fetch it on the Apple TV."
        } catch let error as SyncError {
            status = error.userGuidance
        } catch {
            status = "Unexpected error: \(error.localizedDescription)"
        }
    }

    private func read() async {
        isWorking = true
        defer { isWorking = false }
        status = "Reading from CloudKit…"
        do {
            if let text = try await spike.read() {
                status = "Read back: \(text)"
            } else {
                status = "iCloud reachable — no test record exists yet."
            }
        } catch let error as SyncError {
            status = error.userGuidance
        } catch {
            status = "Unexpected error: \(error.localizedDescription)"
        }
    }
}

#Preview {
    ContentView()
}
