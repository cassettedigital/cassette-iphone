//
//  ResumePlayRuleTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  The second hostile read (2026-12-14): Resume's one play (ResumePlay, the phone's card and the
//  car's tile) was held only by reading its source. Its decision lives in ResumeSource now and is
//  run here: the song on picks up where it is when the card holds it, anything else starts the
//  card. And the started song an added song joined through is looked up once per song, not on each
//  of the card's once-a-second asks.
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

@testable import AmperfyKit
import XCTest

@MainActor
final class ResumePlayRuleTest: XCTestCase {
  private let mixSongs = ["m1", "m2", "m3"]
  private let recordSongs: Set<String> = ["r1", "r2", "r3"]

  private var mix: ResumeSource.CardSongs { .mix(title: "Lately", songIDs: mixSongs) }
  private var record: ResumeSource.CardSongs {
    let songs = recordSongs
    return .container(holds: { songs.contains($0) })
  }

  private func holds(
    _ songOn: String,
    _ card: ResumeSource.CardSongs,
    queue: String = "Lately",
    additions: ResumeSource.Additions = .init()
  )
    -> Bool {
    ResumeSource.holdsSongOn(songOn, card: card, queueName: queue, additions: additions)
  }

  /// A mix holds its own songs while its queue plays, and nothing once another queue plays.
  func testAMixHoldsItsSongsWhileItsQueuePlays() {
    XCTAssertTrue(holds("m2", mix))
    XCTAssertFalse(holds("m2", mix, queue: "Weekday Nights"), "another queue's song is the mix's")
    XCTAssertFalse(holds("m2", mix, queue: ""), "an unnamed queue's song is the mix's")
    XCTAssertFalse(holds("x", mix), "a song outside the mix is the mix's")
  }

  /// A song added to Up Next while the mix plays joins it (the window's rule), so the card holds it;
  /// once the queue lost its name, nothing added is held.
  func testASongAddedWhileTheMixPlaysIsTheMixs() {
    var additions = ResumeSource.Additions()
    additions.add(["x"], playing: "m2", playingIsStarted: true)
    XCTAssertTrue(holds("x", mix, additions: additions))

    var nameless = ResumeSource.Additions()
    nameless.add(["x"], playing: nil, playingIsStarted: false)
    XCTAssertFalse(holds("x", mix, additions: nameless))
    XCTAssertFalse(holds("m2", mix, additions: nameless), "a nameless queue still names the mix")
  }

  /// A record holds its songs, and a song added while one of them played, through that song.
  func testARecordHoldsItsSongsAndWhatJoinedThem() {
    XCTAssertTrue(holds("r2", record, queue: ""))
    XCTAssertFalse(holds("x", record, queue: ""))
    var additions = ResumeSource.Additions()
    additions.add(["x"], playing: "r1", playingIsStarted: true)
    XCTAssertTrue(holds("x", record, queue: "", additions: additions))
    var elsewhere = ResumeSource.Additions()
    elsewhere.add(["x"], playing: "y", playingIsStarted: true)
    XCTAssertFalse(holds("x", record, queue: "", additions: elsewhere), "joined another record")
  }

  /// The card holds the song on: playing, it carries on; paused, it plays on from where it was (from
  /// the top when it hadn't begun). Anything else starts the card.
  func testResumePicksUpTheSongOnOrStartsTheCard() {
    XCTAssertEqual(
      ResumeSource.play(holdsSongOn: true, isPlaying: true, progressSeconds: 95),
      .carryOn
    )
    XCTAssertEqual(
      ResumeSource.play(holdsSongOn: true, isPlaying: false, progressSeconds: 95),
      .playOn(fromSecond: 95)
    )
    XCTAssertEqual(
      ResumeSource.play(holdsSongOn: true, isPlaying: false, progressSeconds: 0),
      .playOn(fromSecond: nil)
    )
    XCTAssertEqual(
      ResumeSource.play(holdsSongOn: false, isPlaying: true, progressSeconds: 95),
      .start
    )
    XCTAssertEqual(
      ResumeSource.play(holdsSongOn: false, isPlaying: false, progressSeconds: 0),
      .start
    )
  }

  /// The card asks about once a second; the started song is looked up once per song.
  func testTheStartedSongIsLookedUpOncePerSong() {
    let lookup = ResumeSource.LastLookup<NSString>()
    var lookUps = 0
    let found = NSString(string: "r1")
    for _ in 0 ..< 60 {
      XCTAssertEqual(lookup.value(for: "a|r1", lookUp: { lookUps += 1; return found }), found)
    }
    XCTAssertEqual(lookUps, 1, "the library is asked on every check")
    _ = lookup.value(for: "a|r2", lookUp: { lookUps += 1; return found })
    XCTAssertEqual(lookUps, 2, "another song is answered by the last one")
    _ = lookup.value(for: "a|r2", isValid: { _ in false }, lookUp: { lookUps += 1; return found })
    XCTAssertEqual(lookUps, 3, "a song deleted from the library is kept")
    _ = lookup.value(for: "a|r3", lookUp: { lookUps += 1; return nil })
    _ = lookup.value(for: "a|r3", lookUp: { lookUps += 1; return nil })
    XCTAssertEqual(lookUps, 5, "a song not found yet is never asked again")
  }
}

// MARK: - BoardSweepSourceTest

/// Wiring that only a phone would show (a relaunch, a wake in the background), held by reading
/// the source, so a fix that is taken out fails here.
final class BoardSweepSourceTest: XCTestCase {
  private func source(_ path: String) throws -> String {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 4 {
      root.deleteLastPathComponent()
    }
    return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
  }

  /// BUG-1225: a paused song's place is written as it pauses, and again as the app leaves.
  func testAPausedPlaceIsWrittenToDisk() throws {
    let player = try source("AmperfyKit/Player/AudioPlayer.swift")
    XCTAssertTrue(player.contains("backendAudioPlayer.pause()\n      keepPausedPlace()"))
    XCTAssertTrue(player.contains("try? context?.save()"))
    let scene = try source("Amperfy/SceneDelegate.swift")
    let background = scene.components(separatedBy: "func sceneDidEnterBackground").last ?? ""
    XCTAssertTrue(background.contains("storage.main.saveContext()"))
  }

  /// BUG-1432: an empty artwork list is a good read; the cover fill-in runs after it.
  func testAnEmptyArtworkListDoesNotStopTheCoverFill() throws {
    let executor = try source("AmperfyKit/Cassette/IntentExecutor.swift")
    XCTAssertFalse(executor.contains("guard !manifestByAlbum.isEmpty"))
  }

  /// BUG-1435: covers are asked for when the songs land, and a wake in the background waits.
  func testCoversAreAskedForWhenSongsLand() throws {
    let transfers = try source("AmperfyKit/Cassette/CassetteTransferSession.swift")
    XCTAssertEqual(
      transfers.components(separatedBy: "fetchCoversForLandedSongs()").count - 1,
      2,
      "once as songs are recorded, once before iOS is told the wake is done"
    )
    XCTAssertTrue(transfers.contains("await IntentExecutor.shared.waitForLandedCovers()"))
  }

  /// BUG-1309: the empty playlist's words sit under its keys, not centred over them.
  func testAnEmptyPlaylistsWordsSitUnderItsKeys() throws {
    let page = try source("Amperfy/Screens/ViewController/PlaylistDetailVC.swift")
    XCTAssertFalse(page.contains("contentUnavailableConfiguration ="))
    XCTAssertTrue(page.contains("playlist.songCount == 0 ? emptyFooter(width: width)"))
  }
}
