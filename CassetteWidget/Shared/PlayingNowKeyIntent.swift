//
//  PlayingNowKeyIntent.swift
//  Cassette Player iOS fork: the Playing now widget
//
//  The widget's one key: play or pause (stop, on a station). An AudioPlaybackIntent, so the system
//  runs it in the app's process, where the player lives, even when the app was not running, and
//  (its authentication policy left at the default, always allowed) while the phone is locked, which
//  is how it is in a car. Apple: "if the intent conforms to AudioPlaybackIntent ... the system
//  performs the app intent in the app's process" (WidgetKit, Adding interactivity to widgets).
//
//  Compiled into both targets: the widget needs the type to build its Button. Only the app sets
//  `PlayingNowKey.toggle`; in the widget's own process it is never called.
//

import AppIntents
import Foundation

// MARK: - PlayingNowKey

@MainActor
enum PlayingNowKey {
  /// Set by the app at launch: toggles the player, and returns once the widget's card says so.
  static var toggle: (@MainActor () async -> ())?
}

// MARK: - PlayingNowKeyIntent

struct PlayingNowKeyIntent: AudioPlaybackIntent {
  static let title: LocalizedStringResource = "Play or Pause"
  static let description = IntentDescription("Plays or pauses what's on in Cassette.")
  /// The widget's key only; Siri and Shortcuts have Play/Pause Playback.
  static let isDiscoverable = false

  init() {}

  @MainActor
  func perform() async throws -> some IntentResult {
    await PlayingNowKey.toggle?()
    return .result()
  }
}
