//
//  CassetteSavesTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Round Save (2026-12-05, round-save/api-contract.md): one read, one write. A bookmark finds its
//  thing in the read the contract's way, the write is the contract's body for each kind, a key
//  answers at once and the cloud follows, a refused save leaves it as it was, settling takes the
//  row out and Undo puts it back, and a save draws the contract's words.
//

@testable import AmperfyKit
import MediaPlayer
import XCTest

// MARK: - FakeSavesCloud

/// The contract's cloud in memory: it keeps saves, answers the read as one list, and records writes.
final class FakeSavesCloud: CassetteSavesCloud, @unchecked Sendable {
  private let lock = NSLock()
  private var saves = [CassetteSavedItem]()
  private var _posts = [[String: Any]]()
  private var _deletes = [(String, String)]()
  var refuse = false

  var posts: [[String: Any]] { lock.withLock { _posts } }
  var deletes: [(String, String)] { lock.withLock { _deletes } }

  static func item(
    _ kind: String,
    _ id: String,
    title: String,
    artist: String?,
    owned: Bool,
    savedAt: String = "2026-12-05T18:00:00Z",
    trackId: Int? = nil,
    localId: String? = nil
  )
    -> CassetteSavedItem {
    CassetteSavedItem(
      kind: kind, id: id, owned: owned, savedAt: savedAt, source: nil,
      title: title, artist: artist, imageRef: nil, trackId: trackId, localId: localId, mbid: nil,
      record: nil, slug: nil, fresh: nil, page: nil
    )
  }

  func seed(_ items: [CassetteSavedItem]) { lock.withLock { saves = items } }

  func read() async throws -> CassetteSavedRead {
    lock.withLock { CassetteSavedRead(saves: saves.sorted { $0.savedAt > $1.savedAt }) }
  }

  func post(_ body: Data) async throws -> CassetteSavedItem? {
    let json = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
    return lock.withLock {
      _posts.append(json)
      guard !refuse else { return nil }
      let kind = json["kind"] as? String ?? "song"
      let title = json["title"] as? String ?? json["name"] as? String ?? "?"
      let owned = json["localId"] is String
      var item = Self.item(
        kind, json["id"] as? String ?? "new-\(saves.count)", title: title, artist: json["artist"] as? String,
        owned: owned,
        savedAt: json["savedAt"] as? String ?? "2026-12-05T19:00:00Z", localId: json["localId"] as? String
      )
      saves.append(item)
      return item
    }
  }

  func delete(kind: String, id: String, reason: String) async throws -> Data? {
    lock.withLock {
      _deletes.append((id, reason))
      guard let gone = saves.first(where: { $0.id == id }) else { return nil }
      saves.removeAll { $0.id == id }
      let restore: [String: Any] = [
        "kind": gone.kind, "id": gone.id, "title": gone.title ?? "", "savedAt": gone.savedAt,
        "localId": gone.localId as Any? ?? NSNull(),
      ]
      return try? JSONSerialization.data(withJSONObject: restore)
    }
  }
}

// MARK: - CassetteSavesTest

@MainActor
final class CassetteSavesTest: XCTestCase {
  private var defaults: UserDefaults!
  private let suite = "cassette-saves-test-\(UUID().uuidString)"
  private var cloud: FakeSavesCloud!
  private var saves: CassetteSaves!

  override func setUp() async throws {
    defaults = UserDefaults(suiteName: suite)
    cloud = FakeSavesCloud()
    saves = CassetteSaves(defaults: defaults, cloud: cloud)
  }

  override func tearDown() async throws {
    defaults.removePersistentDomain(forName: suite)
  }

  private func settle(_ until: @escaping () -> Bool) async throws {
    for _ in 0 ..< 100 where !until() {
      try await Task.sleep(nanoseconds: 20_000_000)
    }
  }

  private func librarySong(_ title: String, _ artist: String, localId: String? = nil) -> CassetteSave {
    CassetteSave(kind: .song, source: .init(kind: .player), localId: localId, title: title, artist: artist, album: "Ow")
  }

  func testABookmarkFindsItsThingTheContractsWay() {
    let catalog = FakeSavesCloud.item(
      "song", "11420085", title: "Just Another Moment", artist: "Michael Kiwanuka",
      owned: false, trackId: 11420085
    )
    let library = FakeSavesCloud.item(
      "song", "lib-1", title: "Sledge", artist: "Sylvan Esso", owned: true, localId: "abc"
    )
    let heard = FakeSavesCloud.item(
      "air_song", "air-1", title: "You Got A Way", artist: "Squash Blossoms", owned: false
    )
    // the song on air, by its names, lights the catalog's copy and the radio song alike
    let onAir = CassetteSave.onAir(
      artist: " michael kiwanuka", title: "Just Another Moment ", stationId: "the-current", stationName: nil
    )!
    XCTAssertTrue(onAir.matches(catalog))
    XCTAssertTrue(
      CassetteSave.onAir(artist: "Squash Blossoms", title: "You Got A Way", stationId: "kexp", stationName: nil)!
        .matches(heard)
    )
    // a library song by its library id first, so a different id never matches by name
    XCTAssertTrue(librarySong("Sledge", "Sylvan Esso", localId: "abc").matches(library))
    XCTAssertFalse(librarySong("Sledge", "Sylvan Esso", localId: "other").matches(library))
    XCTAssertTrue(librarySong("Sledge", "Sylvan Esso").matches(library), "no id: the names")
    // a record from the library, by its names; a slug beats names
    var record = FakeSavesCloud.item("record", "r1", title: "When the Pawn", artist: "Fiona Apple", owned: true)
    XCTAssertTrue(
      CassetteSave(kind: .record, source: .init(kind: .record), title: "when the pawn", artist: "fiona apple")
        .matches(record)
    )
    record.slug = "when-the-pawn"
    XCTAssertFalse(CassetteSave(kind: .record, source: .init(kind: .record), slug: "other").matches(record))
  }

  func testTheWriteIsTheContractsBodyForEachKind() {
    let song = librarySong("Sledge", "Sylvan Esso", localId: "abc").body
    XCTAssertEqual(song["kind"] as? String, "song")
    XCTAssertEqual(song["localId"] as? String, "abc")
    XCTAssertEqual(song["album"] as? String, "Ow")
    XCTAssertNil(song["id"], "a library song is sent by its library id and names")
    XCTAssertEqual((song["source"] as? [String: Any])?["kind"] as? String, "library")

    let onAir = CassetteSave.onAir(
      artist: "Squash Blossoms", title: "You Got A Way", stationId: "kexp", stationName: "KEXP"
    )!.body
    XCTAssertEqual(onAir["kind"] as? String, "air_song")
    XCTAssertEqual(onAir["artist"] as? String, "Squash Blossoms")
    XCTAssertEqual(onAir["title"] as? String, "You Got A Way")
    XCTAssertEqual((onAir["source"] as? [String: Any])?["kind"] as? String, "radio")
    XCTAssertEqual((onAir["source"] as? [String: Any])?["stationId"] as? String, "kexp")

    let record = CassetteSave(kind: .record, source: .init(kind: .record), title: "Ow", artist: "Sylvan Esso").body
    XCTAssertEqual(record["title"] as? String, "Ow")
    XCTAssertEqual((record["source"] as? [String: Any])?["kind"] as? String, "record")
    let artist = CassetteSave(kind: .artist, source: .init(kind: .artist), artist: "Sylvan Esso").body
    XCTAssertEqual(artist["name"] as? String, "Sylvan Esso")
  }

  func testAKeyAnswersAtOnceAndTheCloudFollows() async throws {
    let sledge = librarySong("Sledge", "Sylvan Esso", localId: "abc")
    XCTAssertTrue(saves.toggle(sledge))
    XCTAssertTrue(saves.isSaved(sledge), "at once, before the cloud answers")
    try await settle { self.saves.item(for: sledge) != nil }
    XCTAssertEqual(saves.read.saves.map(\.view), [.yoursSongs], "your song, in Yours › Songs")
    XCTAssertEqual(cloud.posts.count, 1)

    XCTAssertFalse(saves.toggle(sledge))
    XCTAssertFalse(saves.isSaved(sledge), "taken away at once")
    try await settle { self.saves.read.saves.isEmpty }
    XCTAssertEqual(cloud.deletes.first?.1, "removed", "by the read's own id, reason removed")
  }

  func testASaveTheCloudCantKeepLeavesItAsItWas() async throws {
    cloud.refuse = true
    let unknown = CassetteSave(kind: .record, source: .init(kind: .record), title: "Unknown", artist: "Nobody")
    saves.setSaved(unknown, true)
    XCTAssertTrue(saves.isSaved(unknown))
    try await settle { !self.saves.isSaved(unknown) }
    XCTAssertFalse(saves.isSaved(unknown), "404: the bookmark goes back, nothing said")
  }

  func testRemovingTakesTheRowOutAndUndoPutsItBackInItsPlace() async throws {
    let older = FakeSavesCloud.item(
      "song", "lib-old", title: "In a Lake", artist: "Mitski", owned: true, savedAt: "2026-12-05T10:00:00Z", localId: "old"
    )
    let newer = FakeSavesCloud.item(
      "song", "lib-new", title: "Sledge", artist: "Sylvan Esso", owned: true, savedAt: "2026-12-05T12:00:00Z", localId: "new"
    )
    cloud.seed([older, newer])
    await saves.refresh(force: true)
    XCTAssertEqual(saves.read.saves.map(\.id), ["lib-new", "lib-old"], "newest first")

    let restore = await saves.remove(older)
    XCTAssertEqual(saves.read.saves.map(\.id), ["lib-new"])
    XCTAssertEqual(cloud.deletes.last?.1, "removed", "only the person takes a save out; nothing settles")
    XCTAssertNotNil(restore)
    await saves.undo(restore!)
    XCTAssertEqual(saves.read.saves.map(\.id), ["lib-new", "lib-old"], "back in its own place, not on top")
  }

  func testASaveDrawsTheContractsWords() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Chicago")!
    let locale = Locale(identifier: "en_US")
    let now = ISO8601DateFormatter().date(from: "2026-12-05T23:00:00Z")! // Sat 5:00 pm
    func item(_ kind: String, _ at: String, label: String?) -> CassetteSavedItem {
      var x = FakeSavesCloud.item("song", "x", title: "T", artist: "A", owned: false)
      x.source = .init(kind: kind, stationId: nil, mark: nil, label: label, at: at)
      return x
    }
    // the system's time puts a narrow no-break space before "pm"; the words are what's checked
    func line(_ x: CassetteSavedItem) -> String? {
      x.sourceLine(now: now, calendar: calendar, locale: locale)?
        .replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }
    XCTAssertEqual(line(item("radio", "2026-12-05T22:19:00Z", label: "The Current")), "The Current, 4:19 pm")
    XCTAssertEqual(line(item("radio", "2026-12-05T03:56:00Z", label: "The Current")), "The Current, Fri 9:56 pm")
    XCTAssertEqual(line(item("discover", "2026-12-03T18:00:00Z", label: "Discover")), "Discover, Thu")
    XCTAssertEqual(line(item("discover", "2026-11-27T18:00:00Z", label: "Discover")), "Discover, Nov 27")
    XCTAssertNil(line(item("library", "2026-12-05T18:00:00Z", label: nil)), "no label, no line")
    var heard = FakeSavesCloud.item("air_song", "h", title: "You Got A Way", artist: "Squash Blossoms", owned: false)
    heard.source = .init(kind: "radio", stationId: "kexp", mark: nil, label: "KEXP", at: nil)
    XCTAssertEqual(heard.artistLine, "Squash Blossoms\u{00A0}· heard on KEXP")
    XCTAssertNil(line(heard), "its station is in its artist line")
    XCTAssertEqual(
      FakeSavesCloud.item("record", "r", title: "Ride Lonesome", artist: "Beck", owned: false).artistLine,
      "Beck\u{00A0}· Record"
    )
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

  func testARowOpensTheReadsHrefAsGiven() throws {
    // W5 (build review 1): a song you don't own lands on the song, its preview one press away
    let json = """
    {"kind":"song","id":"11420085","owned":false,"pile":"hear","next":"buy","savedAt":"2026-12-05T22:19:40Z",
     "title":"Just Another Moment","artist":"Michael Kiwanuka","trackId":11420085,
     "record":{"slug":"fudge-2f49bef5","title":"FUDGE"},"page":"/album/fudge-2f49bef5",
     "href":"/album/fudge-2f49bef5?song=11420085&via=saved"}
    """
    let item = try JSONDecoder().decode(CassetteSavedItem.self, from: Data(json.utf8))
    XCTAssertEqual(item.rowPage, "/album/fudge-2f49bef5?song=11420085&via=saved", "opened exactly as given")
    XCTAssertEqual(item.page, "/album/fudge-2f49bef5", "Buy and Go to Album keep the record's page")
    // a read from before href opens the page
    var older = item
    older.href = nil
    XCTAssertEqual(older.rowPage, "/album/fudge-2f49bef5")
  }

  func testTheViewsAreTheFoundersTwoSwitches() throws {
    let mine = FakeSavesCloud.item("song", "a", title: "Sledge", artist: "Sylvan Esso", owned: true, savedAt: "2026-12-05T20:00:00Z")
    let notMine = FakeSavesCloud.item("song", "b", title: "Planets", artist: "Billie Marten", owned: false, savedAt: "2026-12-05T19:00:00Z")
    let heard = FakeSavesCloud.item("air_song", "c", title: "You Got A Way", artist: "Squash Blossoms", owned: true)
    let myRecord = FakeSavesCloud.item("record", "d", title: "When the Pawn", artist: "Fiona Apple", owned: true)
    let record = FakeSavesCloud.item("record", "e", title: "Ride Lonesome", artist: "Beck", owned: false)
    let artist = FakeSavesCloud.item("artist", "f", title: "Clinic", artist: nil, owned: true)
    let read = CassetteSavedRead(saves: [mine, notMine, heard, myRecord, record, artist])
    XCTAssertEqual(read.saves(in: .yoursSongs).map(\.id), ["a"], "Yours › Songs is the saved-songs playlist")
    XCTAssertEqual(read.saves(in: .notYoursSongs).map(\.id), ["b", "c"], "a radio song is a song, never yours")
    XCTAssertEqual(read.saves(in: .yoursRecords).map(\.id), ["d"])
    XCTAssertEqual(read.saves(in: .notYoursRecords).map(\.id), ["e"])
    XCTAssertEqual(read.saves(in: .notYoursArtists).map(\.id), ["f"], "an artist is always Not yours")
    // a row's keys come from its facts
    XCTAssertEqual(mine.keys, [.addToPlaylist])
    XCTAssertEqual(notMine.keys, [.preview, .buy])
    XCTAssertEqual(heard.keys, [.lookForIt])
    XCTAssertEqual(myRecord.keys, [], "the tap plays it")
    XCTAssertEqual(record.keys, [.preview, .buy])
    XCTAssertEqual(artist.keys, [.open])

    // which view opens: the last one used; the first time, Yours › Songs if there's any, else Not yours
    XCTAssertEqual(CassetteSavedView.opening(last: nil, read: read), .yoursSongs)
    XCTAssertEqual(CassetteSavedView.opening(last: nil, read: CassetteSavedRead(saves: [notMine])), .notYoursSongs)
    XCTAssertEqual(CassetteSavedView.opening(last: .notYoursRecords, read: read), .notYoursRecords)
    XCTAssertEqual(CassetteSavedView.opening(last: .notYoursArtists, read: CassetteSavedRead(saves: [notMine])), .notYoursSongs, "Artists only while one is saved")

    // the time headers, in the person's own clock
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Chicago")!
    let now = ISO8601DateFormatter().date(from: "2026-12-05T23:00:00Z")!
    func when(_ at: String) -> CassetteSavedWhen {
      FakeSavesCloud.item("song", "w", title: "T", artist: "A", owned: true, savedAt: at).when(now: now, calendar: calendar)
    }
    XCTAssertEqual(when("2026-12-05T22:00:00Z"), .today)
    XCTAssertEqual(when("2026-12-05T03:00:00Z"), .thisWeek, "Friday night in Chicago")
    XCTAssertEqual(when("2026-11-29T18:00:00Z"), .thisWeek, "six days back")
    XCTAssertEqual(when("2026-11-27T18:00:00Z"), .earlier)
  }

  func testSavedSongsShowsInPlaylistsFromAMadeForYouPlaylistsBar() {
    // the website's MIX_MIN_SONGS (apps/cassette/src/lib/taste/made-for-you.ts:302)
    XCTAssertEqual(CassetteSavedRead.savedSongsPlaylistMinimum, 15)
    XCTAssertFalse(CassetteSavedRead.showsSavedSongsPlaylist(holding: 0))
    XCTAssertFalse(CassetteSavedRead.showsSavedSongsPlaylist(holding: 14), "14 hides")
    XCTAssertTrue(CassetteSavedRead.showsSavedSongsPlaylist(holding: 15), "15 shows")
    XCTAssertTrue(CassetteSavedRead.showsSavedSongsPlaylist(holding: 40))
  }

  func testASavesPictureAsksTheRungItsCoverNeeds() {
    // the read's imageRef is a ladder template, as every route sends it
    let ref = CassetteImageRef(src: "https://media.cassette.digital/i/{rung}/m/covers/x.jpg?v=1", kind: "cover")
    XCTAssertEqual(ref.url(side: 46, scale: 2), "https://media.cassette.digital/i/120/m/covers/x.jpg?v=1")
    XCTAssertEqual(ref.url(side: 46, scale: 3), "https://media.cassette.digital/i/240/m/covers/x.jpg?v=1")
    let small = CassetteImageRef(src: ref.src, w: 100, h: 100, kind: "cover")
    XCTAssertEqual(small.url(side: 46, scale: 3), "https://media.cassette.digital/i/120/m/covers/x.jpg?v=1", "never above its own size")
    XCTAssertNil(CassetteImageRef(src: "https://example.com/x.jpg", kind: "cover").url(side: 46, scale: 3), "a plain address is loaded as it is")
  }

  func testAnOlderReadWithPilesIsTheSameOneList() throws {
    let json = """
    {"version":2,"total":2,"piles":[
      {"id":"playlist","title":"Waiting for a playlist","saves":[
        {"kind":"song","id":"old","owned":true,"pile":"playlist","next":"add_to_playlist","savedAt":"2026-12-01T12:00:00Z"}]},
      {"id":"hear","title":"Songs to hear again","saves":[
        {"kind":"song","id":"new","owned":false,"pile":"hear","next":"buy","savedAt":"2026-12-05T12:00:00Z"}]}]}
    """
    let read = try JSONDecoder().decode(CassetteSavedRead.self, from: Data(json.utf8))
    XCTAssertEqual(read.saves.map(\.id), ["new", "old"], "newest first, no piles")
    XCTAssertEqual(read.total, 2)
  }

  /// The live route's own shape (apps/cassette/src/lib/saved/shape.ts, main 00c97883b): fields the phone doesn't
  /// draw (`image`, `buy`, `fresh.image`) and every null the route may send must never fail the read, since one
  /// item that won't decode would empty all of Saved.
  func testTheLiveRoutesShapeReadsWhole() throws {
    let json = """
    {"version":2,"total":3,"saves":[
      {"kind":"record","id":"r-9","owned":false,"savedAt":"2026-12-05T20:00:00.000Z",
       "source":{"kind":"discover","label":"Discover","at":"2026-12-05T20:00:00.000Z"},
       "title":"Ride Lonesome","artist":"Beck",
       "imageRef":{"src":"https://media.cassette.digital/covers/{rung}/x.jpg","kind":"cover","w":600,"h":600},
       "image":"https://media.cassette.digital/covers/w300/x.jpg","page":"/album/ride-lonesome","href":"/album/ride-lonesome",
       "buy":{"options":[{"store":"bandcamp","url":"https://example.com/r"}],"pick":"bandcamp","apple":false},
       "slug":"ride-lonesome","record":null},
      {"kind":"artist","id":"clinic","owned":false,"savedAt":"2026-12-02T10:00:00.000Z",
       "source":{"kind":"unknown","mark":null,"label":null,"at":"2026-12-02T10:00:00.000Z"},
       "title":"Clinic","artist":null,"imageRef":null,"image":null,"page":"/artist/clinic","href":"/artist/clinic",
       "slug":"clinic","fresh":{"slug":"wild","title":"Wild In The Streets","released":"2026-11-28","imageRef":null,"image":null}},
      {"kind":"song","id":"lib-c","owned":true,"savedAt":"2026-11-30T09:00:00.000Z",
       "source":{"kind":"radio","stationId":"the-current","mark":"https://www.cassette.digital/radio-art/the-current.png","label":"The Current","at":"2026-11-30T09:00:00.000Z"},
       "title":"Carnavalia","artist":"Tribalistas","imageRef":null,"image":null,"page":null,"href":null,
       "localId":"bca9cc506c42abb8df91332856549542","mbid":null}
    ]}
    """
    let read = try JSONDecoder().decode(CassetteSavedRead.self, from: Data(json.utf8))
    XCTAssertEqual(read.saves.count, 3, "every item reads; none is dropped for a field the phone doesn't draw")
    XCTAssertEqual(read.saves(in: .notYoursRecords).map(\.id), ["r-9"])
    XCTAssertEqual(read.saves(in: .notYoursArtists).map(\.id), ["clinic"])
    XCTAssertEqual(read.yourSongs.map(\.id), ["lib-c"])
    XCTAssertEqual(read.saves.first?.imageRef?.src, "https://media.cassette.digital/covers/{rung}/x.jpg")
    XCTAssertEqual(read.saves(in: .notYoursArtists).first?.fresh?.title, "Wild In The Streets")
    XCTAssertNil(read.saves(in: .notYoursArtists).first?.source?.label)
  }
}
