//
//  LandedSongTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  12-18 (the founder's "Build all six", part 6): a downloaded song shows at once. A song used
//  to become a library entry only from the website's answer to the phone's song list, so while
//  the website turned that list away (403 not_this_device, 12-13 to 12-18) 77 songs on six
//  albums sat on the founder's iPhone unseen. Each download now carries what it is (the album
//  and artist its request names, its own name and length) and makes its own entry as it
//  lands; the regroup later moves it onto the website's album with no duplicate left behind.
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//

@testable import AmperfyKit
import CoreData
import XCTest

@MainActor
class LandedSongTest: XCTestCase {
  var cdHelper: CoreDataHelper!
  var library: LibraryStorage!
  var account: Account!
  var context: NSManagedObjectContext!
  let accountInfo = TestAccountInfo.create1()

  override func setUp() async throws {
    cdHelper = CoreDataHelper()
    library = cdHelper.createSeededStorage()
    account = library.getAccount(info: accountInfo)
    context = cdHelper.persistentContainer.viewContext
    // On-device-only mode is where a song is shown only once it has an entry.
    UserDefaults.standard.set(false, forKey: CassetteLibraryFilterProvider.serverModeDefaultsKey)
  }

  private func landed(_ sid: String, _ title: String, album: String, artist: String) -> CassetteLandedSong {
    CassetteLandedSong(subsonicTrackId: sid, title: title, albumName: album, artistName: artist, duration: 200)
  }

  /// A download as it lands, carrying what it is.
  private func landing(_ song: CassetteLandedSong?, sid: String) -> (meta: CassetteTransferMetadata, downloadedAt: Date) {
    (
      CassetteTransferMetadata(
        cassetteLocalId: "lid-\(sid)",
        mbid: nil,
        subsonicTrackId: sid,
        ext: "flac",
        intentId: "intent-1",
        contentFingerprint: nil,
        landed: song
      ),
      Date()
    )
  }

  private func ownedAlbums() -> Set<String> {
    DeviceOwnershipManager(context: context).fetchOwnedAlbumIds()
  }

  private func song(_ sid: String) -> Song? {
    library.getSong(for: account, id: sid)
  }

  private func albums(named name: String) -> [AlbumMO] {
    let request: NSFetchRequest<AlbumMO> = AlbumMO.fetchRequest()
    request.predicate = NSPredicate(format: "name == %@", name)
    return (try? context.fetch(request)) ?? []
  }

  private func groupItem(sid: String, key: String, album: String, artist: String) -> CassetteDeviceGroupingItem {
    CassetteDeviceGroupingItem(
      cassetteLocalId: "lid-\(sid)",
      subsonicTrackId: sid,
      groupKey: key,
      displayAlbum: album,
      displayArtist: artist,
      artistGroupKey: nil,
      albumArtRef: nil,
      trackTitle: nil,
      duration: nil,
      discTrackIndex: nil,
      year: nil
    )
  }

  // MARK: The landing makes the entry

  /// The 12-16..12-18 case: the songs land, the website never answers, and they show anyway.
  func testALandedSongShowsWithoutTheWebsitesAnswer() throws {
    let batch = [
      landing(landed("ht-1", "Papercut", album: "Hybrid Theory", artist: "Linkin Park"), sid: "ht-1"),
      landing(landed("ht-2", "One Step Closer", album: "Hybrid Theory", artist: "Linkin Park"), sid: "ht-2"),
    ]
    let made = try CassetteTransferSession.persistLandings(batch, context: context, accountInfo: accountInfo)

    XCTAssertEqual(made, 2)
    let landedId = AlbumRegrouper.landedAlbumId(albumName: "Hybrid Theory")
    XCTAssertEqual(ownedAlbums(), [landedId], "the album shows in the library at once")
    let papercut = try XCTUnwrap(song("ht-1"))
    XCTAssertEqual(papercut.title, "Papercut")
    XCTAssertEqual(papercut.album?.name, "Hybrid Theory")
    XCTAssertEqual(papercut.artist?.name, "Linkin Park")
    XCTAssertGreaterThan(papercut.size, 0, "the album page hides a song with no size")
    XCTAssertEqual(papercut.remoteDuration, 200)
    XCTAssertEqual(papercut.album?.managedObject.songCount, 2)
    XCTAssertFalse(context.hasChanges, "saved with the ownership records")
  }

  /// A download restored from a build before this carries nothing: it is still owned, and the
  /// next pass over its request gives it an entry (testASongAlreadyHereGetsItsEntry).
  func testALandingWithoutItsDescriptionStillRecordsTheSong() throws {
    let made = try CassetteTransferSession.persistLandings(
      [landing(nil, sid: "old-1")], context: context, accountInfo: accountInfo
    )
    XCTAssertEqual(made, 0)
    XCTAssertEqual(DeviceOwnershipManager(context: context).fetchAllSubsonicTrackIds(), ["old-1"])
    XCTAssertNil(song("old-1"))
  }

  /// The pass over an album's request: its songs already on the phone with no entry get one.
  func testASongAlreadyHereGetsItsEntry() throws {
    _ = try CassetteTransferSession.persistLandings([landing(nil, sid: "old-1")], context: context, accountInfo: accountInfo)
    let intent = CassetteSyncIntent(
      id: "i-1", scope: "album", targetId: "Linkin%20Park::Meteora",
      state: "syncing", intentKind: "add", targetDeviceId: nil
    )
    let tracks = [CassetteSyncTrack(
      subsonicTrackId: "old-1", cassetteLocalId: "lid-old-1", mbid: nil,
      title: "Numb", duration: 185, fileExtension: "flac"
    )]
    let songs = IntentExecutor.landedSongs(for: intent, tracks: tracks)
    let made = AlbumRegrouper(context: context).materializeLanded(Array(songs.values), accountInfo: accountInfo)

    XCTAssertEqual(made, 1)
    XCTAssertEqual(song("old-1")?.album?.name, "Meteora")
    XCTAssertEqual(song("old-1")?.artist?.name, "Linkin Park")
  }

  func testASongNotOnThePhoneGetsNoEntry() {
    let made = AlbumRegrouper(context: context).materializeLanded(
      [landed("elsewhere", "Crawling", album: "Hybrid Theory", artist: "Linkin Park")],
      accountInfo: accountInfo
    )
    XCTAssertEqual(made, 0)
    XCTAssertNil(song("elsewhere"))
  }

  /// A song the regroup (or the computer's library) already placed keeps its place.
  func testASongWithAnEntryIsLeftAlone() throws {
    let album = library.createAlbum(account: account)
    album.id = "inherited:linkin park\u{1f}hybrid theory"
    album.name = "Hybrid Theory"
    let existing = library.createSong(account: account)
    existing.id = "ht-1"
    existing.title = "Papercut"
    existing.album = album
    try context.save()
    _ = try CassetteTransferSession.persistLandings([landing(nil, sid: "ht-1")], context: context, accountInfo: accountInfo)

    let made = AlbumRegrouper(context: context).materializeLanded(
      [landed("ht-1", "Papercut (renamed)", album: "Something Else", artist: "Linkin Park")],
      accountInfo: accountInfo
    )
    XCTAssertEqual(made, 0)
    XCTAssertEqual(song("ht-1")?.album?.id, album.id)
    XCTAssertEqual(song("ht-1")?.title, "Papercut")
  }

  // MARK: One album, never two

  /// More songs of an album already on the phone join it instead of starting a second one.
  func testALandingJoinsTheAlbumAlreadyOnThePhone() throws {
    let album = library.createAlbum(account: account)
    album.id = "inherited:linkin park\u{1f}hybrid theory"
    album.name = "Hybrid Theory"
    let lp = library.createArtist(account: account)
    lp.id = "inherited-artist:linkin park"
    lp.name = "Linkin Park"
    album.artist = lp
    try context.save()

    _ = try CassetteTransferSession.persistLandings(
      [landing(landed("ht-9", "Pushing Me Away", album: "hybrid theory", artist: "LINKIN PARK"), sid: "ht-9")],
      context: context, accountInfo: accountInfo
    )
    XCTAssertEqual(song("ht-9")?.album?.id, album.id)
    XCTAssertNil(library.getAlbum(
      for: account, id: AlbumRegrouper.landedAlbumId(albumName: "Hybrid Theory"), isDetailFaultResolution: false
    ))
  }

  /// The website buckets an album's songs by its name, so a compilation sent one performer at a
  /// time lands as one album, as the website will group it.
  func testACompilationSentOnePerformerAtATimeLandsAsOneAlbum() throws {
    _ = try CassetteTransferSession.persistLandings([
      landing(landed("c-1", "Song A", album: "Pure Moods", artist: "Enya"), sid: "c-1"),
      landing(landed("c-2", "Song B", album: "Pure Moods", artist: "Enigma"), sid: "c-2"),
    ], context: context, accountInfo: accountInfo)

    XCTAssertEqual(albums(named: "Pure Moods").count, 1)
    XCTAssertEqual(song("c-1")?.artist?.name, "Enya")
    XCTAssertEqual(song("c-2")?.artist?.name, "Enigma")
  }

  /// When the website answers at last, the regroup moves the songs onto its album and clears
  /// the one the landing made: one album, both songs, nothing left behind.
  func testTheRegroupLeavesOneAlbumWhenTheWebsiteAnswers() throws {
    _ = try CassetteTransferSession.persistLandings([
      landing(landed("ht-1", "Papercut", album: "Hybrid Theory", artist: "Linkin Park"), sid: "ht-1"),
      landing(landed("ht-2", "One Step Closer", album: "Hybrid Theory", artist: "Linkin Park"), sid: "ht-2"),
    ], context: context, accountInfo: accountInfo)
    let key = "inherited:linkin park\u{1f}hybrid theory"

    AlbumRegrouper(context: context).regroup(
      items: [
        groupItem(sid: "ht-1", key: key, album: "Hybrid Theory", artist: "Linkin Park"),
        groupItem(sid: "ht-2", key: key, album: "Hybrid Theory", artist: "Linkin Park"),
      ],
      accountInfo: accountInfo
    )

    XCTAssertEqual(albums(named: "Hybrid Theory").map(\.id), [key], "one album, the website's")
    XCTAssertEqual(ownedAlbums(), [key])
    XCTAssertEqual(song("ht-1")?.album?.id, key)
    XCTAssertEqual(song("ht-2")?.album?.id, key)
    XCTAssertEqual(song("ht-1")?.album?.managedObject.songCount, 2)
    XCTAssertNil(library.getAlbum(
      for: account, id: AlbumRegrouper.landedAlbumId(albumName: "Hybrid Theory"), isDetailFaultResolution: false
    ), "the landed album is purged once empty")
  }

  /// The same, the other way round: a song the regroup already placed, then its download lands
  /// again (a refresh): no second album.
  func testALandingAfterTheRegroupMakesNoSecondAlbum() throws {
    _ = try CassetteTransferSession.persistLandings(
      [landing(landed("ht-1", "Papercut", album: "Hybrid Theory", artist: "Linkin Park"), sid: "ht-1")],
      context: context, accountInfo: accountInfo
    )
    let key = "inherited:linkin park\u{1f}hybrid theory"
    AlbumRegrouper(context: context).regroup(
      items: [groupItem(sid: "ht-1", key: key, album: "Hybrid Theory", artist: "Linkin Park")],
      accountInfo: accountInfo
    )
    _ = try CassetteTransferSession.persistLandings(
      [landing(landed("ht-1", "Papercut", album: "Hybrid Theory", artist: "Linkin Park"), sid: "ht-1")],
      context: context, accountInfo: accountInfo
    )
    XCTAssertEqual(albums(named: "Hybrid Theory").map(\.id), [key])
  }

  // MARK: What a download carries

  /// A download restored from before this build has no description and still decodes.
  func testADownloadRecordFromBeforeStillDecodes() throws {
    let old = #"{"cassetteLocalId":"abc","subsonicTrackId":"s-1","ext":"mp3","intentId":"i-1"}"#
    let meta = try JSONDecoder().decode(CassetteTransferMetadata.self, from: Data(old.utf8))
    XCTAssertNil(meta.landed)
    XCTAssertEqual(meta.subsonicTrackId, "s-1")
  }

  func testADownloadRecordKeepsWhatTheSongIs() throws {
    let song = landed("s-1", "Papercut", album: "Hybrid Theory", artist: "Linkin Park")
    let meta = landing(song, sid: "s-1").meta
    let back = try JSONDecoder().decode(CassetteTransferMetadata.self, from: JSONEncoder().encode(meta))
    XCTAssertEqual(back.landed, song)
  }

  /// The request's album and artist, as the website's encodeAlbumTargetId writes them.
  func testTheRequestNamesTheAlbumAndArtist() {
    let target = IntentExecutor.decodeAlbumTarget("Sigur%20R%C3%B3s::%C3%81g%C3%A6tis%20byrjun")
    XCTAssertEqual(target?.artist, "Sigur Rós")
    XCTAssertEqual(target?.album, "Ágætis byrjun")
    // An encoded "::" inside a name is not the separator.
    XCTAssertEqual(IntentExecutor.decodeAlbumTarget("A%3A%3AB::C")?.artist, "A::B")
    XCTAssertNil(IntentExecutor.decodeAlbumTarget("localid@0123456789abcdef0123456789abcdef"))
  }

  func testASongWithNoNameCarriesNothing() {
    let intent = CassetteSyncIntent(
      id: "i-1", scope: "album", targetId: "Linkin%20Park::Meteora",
      state: "syncing", intentKind: "add", targetDeviceId: nil
    )
    let tracks = [
      CassetteSyncTrack(subsonicTrackId: "m-1", cassetteLocalId: "l-1", mbid: nil, title: "Numb", duration: 185, fileExtension: "flac"),
      CassetteSyncTrack(subsonicTrackId: "m-2", cassetteLocalId: "l-2", mbid: nil, title: nil, duration: 200, fileExtension: "flac"),
    ]
    let songs = IntentExecutor.landedSongs(for: intent, tracks: tracks)
    XCTAssertEqual(Set(songs.keys), ["l-1"])
    XCTAssertEqual(songs["l-1"]?.albumName, "Meteora")
  }
}
