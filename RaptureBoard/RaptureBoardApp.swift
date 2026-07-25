//
//  RaptureBoardApp.swift
//  RaptureBoard
//
//  Created by Andrew McDonald on 7/23/26.
//

import SwiftUI

@main
struct RaptureBoardApp: App {
    var body: some Scene {
        WindowGroup {
            MessageComposerView()
                // The board is a dark object; the composer matches it rather
                // than flipping to light and back.
                .preferredColorScheme(.dark)
        }
    }
}
