//
//  QueueAdditionsTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  The hostile read (2026-12-14): a Play Next song added while a mix played turned Resume to that
//  song's record while it played, then back to the mix. The phone keeps the window's rule now
//  (desk/queue-source.ts, `afterAdding`): songs added while the song on is one of the named queue's
//  join that queue and the name holds; with nothing on, or a song on that isn't the queue's, the
//  queue has no name. These are the window's own cases (queue-source.test.ts), in the phone's terms,
//  then the name Resume reads through them (ResumeSource.of).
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

final class QueueAdditionsTest: XCTestCase {
  /// The mix "Lately" was started with two songs; "Pale Blue" is from another record.
  private let lately = ResumeSource.Mix(
    id: "lately",
    title: "Lately",
    songIDs: ["song-a", "song-b"]
  )

  private func song(_ id: String, album: String) -> ResumeSource.Song {
    ResumeSource.Song(
      id: id, albumName: album, artistID: nil, artistName: nil, albumArtistID: nil,
      albumArtistName: nil
    )
  }

  /// What Resume names while `playing` plays, by the songs added so far.
  private func named(
    _ additions: ResumeSource.Additions,
    playing id: String,
    album: String
  )
    -> ResumeSource {
    guard let naming = additions.namingSong(for: id) else { return .songAlbum }
    return ResumeSource.of(
      contextName: lately.title,
      song: song(naming, album: naming == id ? album : "Gold Leaf"),
      mixes: [lately],
      playlist: { _, _ in nil }
    )
  }

  // The window: "songs added while the mix plays join it and it keeps its name".
  func testSongsAddedWhileTheMixPlaysJoinItAndItKeepsItsName() {
    var additions = ResumeSource.Additions()
    additions.add(["song-pale-blue"], playing: "song-a", playingIsStarted: true)
    XCTAssertFalse(additions.isNameless)
    XCTAssertEqual(additions.namingSong(for: "song-pale-blue"), "song-a")
    XCTAssertEqual(
      additions.namingSong(for: "song-b"),
      "song-b",
      "the mix's own songs still name it"
    )
    // while the added song plays, Resume still names the mix, not the song's record
    XCTAssertEqual(
      named(additions, playing: "song-pale-blue", album: "Pale Blue"),
      .mix(id: "lately")
    )
    XCTAssertEqual(named(additions, playing: "song-b", album: "Gold Leaf"), .mix(id: "lately"))
    // songs added while an added song plays join the mix too
    additions.add(["song-tangerine"], playing: "song-pale-blue", playingIsStarted: false)
    XCTAssertEqual(additions.namingSong(for: "song-tangerine"), "song-a")
    XCTAssertEqual(
      named(additions, playing: "song-tangerine", album: "Tangerine"),
      .mix(id: "lately")
    )
  }

  // The window: "songs added with nothing on make a fresh queue with no name, never yesterday's mix,
  // even the mix's own songs".
  func testSongsAddedWithNothingOnLeaveTheQueueWithNoName() {
    var additions = ResumeSource.Additions()
    additions.add(["song-a", "song-pale-blue"], playing: nil, playingIsStarted: false)
    XCTAssertTrue(additions.isNameless)
    XCTAssertNil(additions.namingSong(for: "song-a"))
    XCTAssertEqual(named(additions, playing: "song-a", album: "Gold Leaf"), .songAlbum)
    XCTAssertEqual(named(additions, playing: "song-pale-blue", album: "Pale Blue"), .songAlbum)
  }

  // The window: "songs added while the hub plays something the window didn't start make a queue
  // with no name". On the phone: a song on that is neither one the queue was started with nor one
  // that joined it.
  func testSongsAddedWhileASongNotTheQueuesPlaysLeaveItWithNoName() {
    var additions = ResumeSource.Additions()
    additions.add(["song-pale-blue"], playing: "song-stranger", playingIsStarted: false)
    XCTAssertTrue(additions.isNameless)
    XCTAssertEqual(named(additions, playing: "song-pale-blue", album: "Pale Blue"), .songAlbum)
    // and it stays without a name until the next start, whatever is added after
    additions.add(["song-tangerine"], playing: "song-a", playingIsStarted: true)
    XCTAssertTrue(additions.isNameless)
  }

  // The window: "an Up Next the hub refused leaves the queue as it was". On the phone: nothing added.
  func testNothingAddedLeavesTheQueueAsItWas() {
    var additions = ResumeSource.Additions()
    additions.add(["song-pale-blue"], playing: "song-a", playingIsStarted: true)
    let before = additions
    additions.add([], playing: nil, playingIsStarted: false)
    XCTAssertEqual(additions, before)
  }

  /// A queue nothing was added to names itself by the song on, as before.
  func testWithNothingAddedTheSongOnNamesTheQueue() {
    let additions = ResumeSource.Additions()
    XCTAssertEqual(additions.namingSong(for: "song-b"), "song-b")
    XCTAssertEqual(named(additions, playing: "song-b", album: "Gold Leaf"), .mix(id: "lately"))
    // a song the mix doesn't hold, with nothing added, is its own record's (the old rule)
    XCTAssertEqual(named(additions, playing: "song-pale-blue", album: "Pale Blue"), .songAlbum)
  }

  /// A song added twice joins once, by the song on when it was first added.
  func testASongAddedAgainKeepsItsPlace() {
    var additions = ResumeSource.Additions()
    additions.add(["song-pale-blue"], playing: "song-a", playingIsStarted: true)
    additions.add(["song-pale-blue"], playing: "song-b", playingIsStarted: true)
    XCTAssertEqual(additions.namingSong(for: "song-pale-blue"), "song-a")
  }
}
