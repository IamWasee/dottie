//
//  DottieAudioLevelMeter.swift
//  leanring-buddy
//
//  How loud the mic is while the user talks, for the cursor's waveform. It
//  changes about 40 times a second, so it lives in its own small object:
//  as one of CompanionManager's published values it made every window that
//  watches CompanionManager (all of Home, Settings, the menu bar panel)
//  redraw 40 times a second for as long as the user held the talk key.
//

import Combine
import CoreGraphics

@MainActor
final class DottieAudioLevelMeter: ObservableObject {
    @Published private(set) var level: CGFloat = 0

    func update(to newLevel: CGFloat) {
        // An unchanged level (silence) still told every watcher to redraw.
        guard newLevel != level else { return }
        level = newLevel
    }
}
