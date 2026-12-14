//
//  OwnedIdsOneReadTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  Board #1494 (2026-12-14): which albums and artists are on the phone was learned by loading every
//  owned song with its album, artist and genre, twice for Home's first frame and once for each
//  list's filter. It is one read of two ids per song now. The answers must not change, including
//  while changes are still unsaved (a regroup moves songs between albums before it saves).
//

@testable import AmperfyKit
import CoreData
import XCTest

@MainActor
final class OwnedIdsOneReadTest: XCTestCase {
  private var cdHelper: CoreDataHelper!
  private var library: LibraryStorage!
  private var account: Account!
  private var context: NSManagedObjectContext!

  override func setUp() async throws {
    cdHelper = CoreDataHelper()
    library = cdHelper.createSeededStorage()
    account = library.getAccount(info: TestAccountInfo.create1())
    context = cdHelper.persistentContainer.viewContext
  }

  private func album(_ id: String) -> Album {
    let album = library.createAlbum(account: account)
    album.id = id
    return album
  }

  private func artist(_ id: String) -> Artist {
    let artist = library.createArtist(account: account)
    artist.id = id
    return artist
  }

  @discardableResult
  private func song(_ id: String, album: Album, artist: Artist, owned: Bool) -> Song {
    let song = library.createSong(account: account)
    song.id = id
    song.album = album
    song.artist = artist
    if owned {
      let row = DeviceOwnershipMO(context: context)
      row.cassetteLocalId = "lid-\(id)"
      row.subsonicTrackId = id
      row.filePath = "lid-\(id).mp3"
      row.downloadedAt = Date()
      row.fileSizeBytes = 0
    }
    return song
  }

  func testOneReadGivesTheSameIds() throws {
    let kept = album("al-kept"), elsewhere = album("al-elsewhere")
    let mine = artist("ar-mine"), theirs = artist("ar-theirs")
    song("t1", album: kept, artist: mine, owned: true)
    song("t2", album: kept, artist: mine, owned: true)
    song("t3", album: elsewhere, artist: theirs, owned: false)
    try context.save()

    let manager = DeviceOwnershipManager(context: context)
    let sets = manager.fetchOwnedIdSets()
    XCTAssertEqual(sets.trackIds, ["t1", "t2"])
    XCTAssertEqual(sets.albumIds, ["al-kept"])
    XCTAssertEqual(sets.artistIds, ["ar-mine"])
    XCTAssertEqual(manager.fetchOwnedAlbumIds(), ["al-kept"])
    XCTAssertEqual(manager.fetchOwnedArtistIds(), ["ar-mine"])
    XCTAssertEqual(manager.fetchAllSubsonicTrackIds(), ["t1", "t2"])
  }

  func testUnsavedChangesStillCount() throws {
    let first = album("al-first"), second = album("al-second")
    let who = artist("ar-who")
    let moved = song("t1", album: first, artist: who, owned: true)
    try context.save()

    // A regroup moves the song before it saves: the answer follows it at once.
    moved.album = second
    XCTAssertTrue(context.hasChanges)
    let manager = DeviceOwnershipManager(context: context)
    XCTAssertEqual(manager.fetchOwnedAlbumIds(), ["al-second"])
    XCTAssertEqual(manager.fetchOwnedIdSets().albumIds, ["al-second"])
  }
}
