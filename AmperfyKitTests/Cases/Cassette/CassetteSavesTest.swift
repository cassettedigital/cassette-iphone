//
//  CassetteSavesTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Round Save (2026-12-05): one act saves whatever is in front of you. A key answers at once,
//  the cloud follows, a write that fails puts the old state back, a song on the air is keyed the
//  way the website keys it, and the cloud's answer lays over the phone's copy kind by kind.
//

@testable import AmperfyKit
import MediaPlayer
import XCTest

// MARK: - CassetteSavesTest

@MainActor
final class CassetteSavesTest: XCTestCase {
  private var defaults: UserDefaults!
  private let suite = "cassette-saves-test-\(UUID().uuidString)"

  override func setUp() async throws {
    defaults = UserDefaults(suiteName: suite)
  }

  override func tearDown() async throws {
    defaults.removePersistentDomain(forName: suite)
  }

  private func song(_ id: String) -> CassetteSave {
    CassetteSave(kind: .song, id: id, source: .init(kind: .player))
  }

  /// Waits (up to two seconds) for the store's write to come back.
  private func settle(_ until: @escaping () -> Bool) async throws {
    for _ in 0 ..< 100 where !until() {
      try await Task.sleep(nanoseconds: 20_000_000)
    }
  }

  func testASongOnTheAirIsKeyedAsTheWebsiteKeysIt() {
    // lib/radio/air-songs.ts: JSON.stringify([artist.trim(), title.trim()])
    XCTAssertEqual(
      CassetteSave.airSongId(artist: " Michael Kiwanuka ", title: "Just Another Moment"),
      #"["Michael Kiwanuka","Just Another Moment"]"#
    )
    XCTAssertEqual(
      CassetteSave.airSongId(artist: "AC/DC", title: #"Rock "n" Roll & <More>"#),
      #"["AC/DC","Rock \"n\" Roll & <More>"]"#,
      "no escaped slash, quotes as JavaScript writes them"
    )
    XCTAssertEqual(CassetteSave.airSongId(artist: "Björk", title: "Jóga"), #"["Björk","Jóga"]"#)
  }

  func testAStationNamingNoSongHasNothingToSave() {
    XCTAssertNil(CassetteSave.onAir(artist: "", title: "Morning Show", stationId: "kexp", stationName: "KEXP"))
    XCTAssertNil(CassetteSave.onAir(artist: "Host", title: nil, stationId: "kexp", stationName: "KEXP"))
    let save = CassetteSave.onAir(
      artist: "Sylvan Esso", title: "Sledge", stationId: "the-current", stationName: "The Current"
    )
    XCTAssertEqual(save?.kind, .airSong)
    XCTAssertEqual(save?.source.kind, .station)
    XCTAssertEqual(save?.source.stationId, "the-current")
  }

  func testTheWriteIsTheContractsShape() {
    var save = CassetteSave.onAir(
      artist: "Sylvan Esso", title: "Sledge", stationId: "the-current", stationName: "The Current",
      at: Date(timeIntervalSince1970: 0)
    )!
    save.title = nil
    let body = save.contractBody
    XCTAssertEqual(body["kind"] as? String, "air_song")
    XCTAssertEqual(body["id"] as? String, #"["Sylvan Esso","Sledge"]"#)
    let source = body["source"] as? [String: Any]
    XCTAssertEqual(source?["kind"] as? String, "station")
    XCTAssertEqual(source?["stationId"] as? String, "the-current")
    XCTAssertEqual(source?["label"] as? String, "The Current")
    XCTAssertEqual(source?["at"] as? String, "1970-01-01T00:00:00Z")
    XCTAssertEqual(Set(body.keys), ["kind", "id", "source"], "nothing of today's stores rides along")
  }

  func testAKeyAnswersAtOnceAndTheCloudFollows() async throws {
    let written = Box<[(String, Bool)]>([])
    let saves = CassetteSaves(defaults: defaults) { save, saved in
      await written.append((save.key, saved))
    }
    XCTAssertTrue(saves.toggle(song("a")), "saved")
    XCTAssertTrue(saves.isSaved(song("a")), "at once, before the cloud answers")
    saves.setSaved(song("b"), true)
    XCTAssertEqual(saves.keys, ["song:b", "song:a"], "newest first")
    try await settle { written.value.count == 2 }
    XCTAssertEqual(written.value.map(\.0), ["song:a", "song:b"])
    XCTAssertEqual(defaults.stringArray(forKey: "cassette.saves.v1"), ["song:b", "song:a"], "kept on the phone")
  }

  func testAWriteTheCloudRefusesPutsTheOldStateBack() async throws {
    let saves = CassetteSaves(defaults: defaults) { _, _ in throw CassetteSyncError.notAuthenticated }
    saves.setSaved(song("a"), true)
    XCTAssertTrue(saves.isSaved(song("a")))
    try await settle { !saves.isSaved(self.song("a")) }
    XCTAssertFalse(saves.isSaved(song("a")), "back to not saved")
  }

  /// The lock screen's bookmark, as MPRemoteCommandCenter draws it: on while there's something
  /// to save, active (filled) once saved, its words saying what pressing does. The simulator
  /// draws no lock screen player, so this is the proof of what it shows.
  func testTheLockScreensBookmarkFollowsWhatsPlaying() {
    let command = MPRemoteCommandCenter.shared().bookmarkCommand
    RemoteCommandCenterHandler.paintBookmark(command, saveable: true, saved: false)
    XCTAssertTrue(command.isEnabled, "something to save: the bookmark is on")
    XCTAssertFalse(command.isActive, "not saved: outline")
    XCTAssertEqual(command.localizedTitle, "Save")

    RemoteCommandCenterHandler.paintBookmark(command, saveable: true, saved: true)
    XCTAssertTrue(command.isActive, "saved: filled")
    XCTAssertEqual(command.localizedTitle, "Remove from Saved")

    RemoteCommandCenterHandler.paintBookmark(command, saveable: false, saved: false)
    XCTAssertFalse(command.isEnabled, "a station naming only its show: nothing to save")
  }

  func testTheCloudsAnswerLaysOverThePhonesKindByKind() {
    let remote = CassetteSavedKeys(kinds: [.song, .airSong], keys: ["song:a", "air_song:x", "song:c"])
    let merged = CassetteSaves.merging(
      remote: remote,
      into: ["record:r", "song:b", "song:a", "artist:t", "song:p"],
      keeping: ["song:p", "song:q"]
    )
    XCTAssertEqual(
      merged,
      ["record:r", "song:a", "artist:t", "song:p", "air_song:x", "song:c"],
      "records and artists stay as the phone has them; a song the cloud doesn't hold goes; a write in flight keeps the phone's state"
    )
  }
}

// MARK: - Box

/// A value a test's write closure can change from off the main actor.
final class Box<T>: @unchecked Sendable {
  private let lock = NSLock()
  private var _value: T
  init(_ value: T) { self._value = value }
  var value: T { lock.withLock { _value } }
  func append<E>(_ element: E) async where T == [E] { lock.withLock { _value.append(element) } }
}
