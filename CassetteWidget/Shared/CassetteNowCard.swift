//
//  CassetteNowCard.swift
//  Cassette Player iOS fork: the Playing now widget
//
//  What the app hands the Home Screen widget: the song on now (or the last one heard), whether it is
//  playing, and the cover at the ladder rungs a small widget can ask for. Compiled into the app
//  (which writes it, CassetteWidgetFeed) and the widget extension (which reads it), so the two
//  never disagree about a name or a path.
//
//  The files sit in the App Group container with "complete until first unlock" protection: CarPlay
//  is mostly used while the phone is locked, and Apple's WWDC25 CarPlay talk says a widget whose
//  data needs protection class A or B "likely won't work in CarPlay".
//

import Foundation

// MARK: - CassetteNowCard

struct CassetteNowCard: Codable, Equatable, Sendable {
  /// The song's name, as written.
  var title: String
  /// Its artist, or a station's show line.
  var artist: String
  /// True while the music plays; false when paused or stopped (the card then holds the last song).
  var isPlaying: Bool
  /// A radio station: its key stops rather than pauses.
  var isLive: Bool
  /// The rungs of the cover written beside the card, smallest first; empty when it has no cover yet.
  var coverRungs: [Int]
  /// Changes whenever the cover's bytes change, so a reload never draws yesterday's cover.
  var coverVersion: String
}

// MARK: - CassetteWidgetShelf

/// Where the card and its covers live, and the widget's kind.
enum CassetteWidgetShelf {
  static let appGroup = "group.digital.cassette.player"
  static let playingNowKind = "CassettePlayingNow"
  /// Opens Now Playing (SceneDelegate); the widget's tap outside its key.
  static let nowPlayingURL = URL(string: "cassette://now-playing")!

  static var folder: URL? {
    FileManager.default
      .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
      .appendingPathComponent("Widget", isDirectory: true)
  }

  static var cardURL: URL? { folder?.appendingPathComponent("now.json") }

  static func coverURL(rung: Int, version: String) -> URL? {
    folder?.appendingPathComponent("cover-\(version)-\(rung).jpg")
  }

  static func readCard() -> CassetteNowCard? {
    guard let url = cardURL, let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(CassetteNowCard.self, from: data)
  }
}
