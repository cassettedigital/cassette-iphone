//
//  ResumeSourceTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  BUG-1382 (the founder, 2026-12-13): Resume names what the queue was started from. A mix's
//  queue names the mix, a playlist's the playlist, a record's the record, an artist's the artist;
//  a queue with no honest name keeps the song's album. Both of Home's Resume paths ask the one rule,
//  and the card's tap opens a mix's page, read from the files that do it (the test host doesn't
//  draw Home).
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

final class ResumeSourceTest: XCTestCase {
  /// "Come Down" from the record "Gold Leaf" by Night Owls, the band also on its album.
  private let song = ResumeSource.Song(
    id: "song-come-down",
    albumName: "Gold Leaf",
    artistID: "artist-night-owls",
    artistName: "Night Owls",
    albumArtistID: "artist-night-owls",
    albumArtistName: "Night Owls"
  )

  /// Lately holds the song; Been a While doesn't.
  private let mixes = [
    ResumeSource.Mix(id: "lately", title: "Lately", songIDs: ["song-tangerine", "song-come-down"]),
    ResumeSource.Mix(id: "been-a-while", title: "Been a While", songIDs: ["song-tangerine"]),
  ]

  /// The person's playlist "Kitchen Radio" holds the song.
  private func playlist(_ name: String, _ songID: String) -> String? {
    name == "Kitchen Radio" && songID == song.id ? "playlist-kitchen" : nil
  }

  private func source(_ contextName: String, song: ResumeSource.Song? = nil) -> ResumeSource {
    ResumeSource.of(contextName: contextName, song: song ?? self.song, mixes: mixes, playlist: playlist)
  }

  func testAMixQueueNamesTheMix() {
    XCTAssertEqual(source("Lately"), .mix(id: "lately"))
  }

  func testAPlaylistQueueNamesThePlaylist() {
    XCTAssertEqual(source("Kitchen Radio"), .playlist(id: "playlist-kitchen"))
  }

  func testARecordQueueNamesTheRecord() {
    XCTAssertEqual(source("Gold Leaf"), .album)
  }

  func testAnArtistQueueNamesTheArtist() {
    XCTAssertEqual(source("Night Owls"), .artist(id: "artist-night-owls"))
    // a song by a guest on the band's record: the album's artist names the queue
    let guest = ResumeSource.Song(
      id: song.id,
      albumName: "Gold Leaf",
      artistID: "artist-guest",
      artistName: "A Guest",
      albumArtistID: "artist-night-owls",
      albumArtistName: "Night Owls"
    )
    XCTAssertEqual(source("Night Owls", song: guest), .artist(id: "artist-night-owls"))
    XCTAssertEqual(source("A Guest", song: guest), .artist(id: "artist-guest"))
  }

  /// The names the player gives queues that nobody started from one thing keep the song's album.
  func testAQueueWithNoHonestNameKeepsTheSongsAlbum() {
    for name in ["", "Mixed Context", "Saved songs", "All music", "Siri Intent", "Random Songs"] {
      XCTAssertEqual(source(name), .songAlbum, name)
    }
  }

  /// Two mixes can share a title across days: a mix that doesn't hold the song never names it.
  func testAMixMustHoldTheSong() {
    XCTAssertEqual(source("Been a While"), .songAlbum)
    let song = ResumeSource.Song(id: "song-come-down", albumName: "Been a While")
    XCTAssertEqual(source("Been a While", song: song), .album)
  }

  /// The founder's fault, every way round: while a mix or a playlist queue plays, Resume never
  /// names a song's album, even when the album shares the queue's name.
  func testNeverTheSongsAlbumWhileAMixOrPlaylistPlays() {
    let namesake = ResumeSource.Song(
      id: "song-come-down",
      albumName: "Lately",
      artistID: "artist-lately",
      artistName: "Kitchen Radio"
    )
    for song in [song, namesake] {
      for queue in ["Lately", "Kitchen Radio"] {
        let found = source(queue, song: song)
        XCTAssertNotEqual(found, .album, "\(queue) gave the song's album")
        XCTAssertNotEqual(found, .songAlbum, "\(queue) gave the song's album")
        if case .artist = found { XCTFail("\(queue) gave the song's artist") }
      }
    }
  }

  // MARK: Callers

  /// The repo's root, from this file's place in it (AmperfyKitTests/Cases/Cassette/).
  private var repoRoot: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
  }

  private func source(of file: String) throws -> String {
    try String(contentsOf: repoRoot.appendingPathComponent(file), encoding: .utf8)
  }

  /// A function's body in a source file, from its signature to its matching brace.
  private func body(of signature: String, in text: String, file: StaticString = #filePath, line: UInt = #line) -> String {
    guard let start = text.range(of: signature) else {
      XCTFail("no \(signature)", file: file, line: line)
      return ""
    }
    guard let open = text[start.upperBound...].firstIndex(of: "{") else { return "" }
    var depth = 0
    var index = open
    while index < text.endIndex {
      if text[index] == "{" { depth += 1 }
      if text[index] == "}" {
        depth -= 1
        if depth == 0 { return String(text[open ... index]) }
      }
      index = text.index(after: index)
    }
    return String(text[open...])
  }

  /// Both Resume paths ask the one rule: the cloud's Home (preferPlayerForResume) and the phone's
  /// own (updateRecent). Neither takes the song's album straight off the song on now.
  func testBothResumePathsAskTheQueuesSource() throws {
    let home = try source(of: "Amperfy/Screens/ViewController/HomeManager.swift")
    XCTAssertTrue(body(of: "func queueSource(of song: Song)", in: home).contains("ResumeSource.of("))
    for path in ["private func preferPlayerForResume(", "func updateRecent()"] {
      let code = body(of: path, in: home)
      XCTAssertTrue(code.contains("queueSource(of: song)"), "\(path) doesn't ask the queue's source")
      XCTAssertFalse(
        code.contains("let liveAlbum = song.album"),
        "\(path) still puts the song's album on Resume"
      )
    }
    // the mixes are known before the cloud path asks
    let cloud = body(of: "private func applyCloudHome()", in: home)
    let mixes = try XCTUnwrap(cloud.range(of: "applyCloudMixes(mixes)"))
    let resume = try XCTUnwrap(cloud.range(of: "preferPlayerForResume("))
    XCTAssertLessThan(mixes.lowerBound, resume.lowerBound, "Resume is asked before the mixes are in")
  }

  /// Resume's card for a mix opens the mix's page, found among every made-for-you mix (not only
  /// the reaching row's), and its key plays or pauses the mix.
  func testResumeOnAMixOpensTheMix() throws {
    let vc = try source(of: "Amperfy/Screens/ViewController/HomeVC.swift")
    let selection = body(of: "didSelectItemAt indexPath: IndexPath", in: vc)
    let mixBranch = try XCTUnwrap(selection.components(separatedBy: "let playableContainer").first)
    XCTAssertTrue(mixBranch.contains("selectedItem.mixID"))
    XCTAssertTrue(mixBranch.contains("sharedHome.mix(id: mixID)"))
    XCTAssertTrue(mixBranch.contains("openMadeForYou(mix)"))
    XCTAssertFalse(vc.contains("reachMix("), "a mix is looked up in the reaching row alone")
    let home = try source(of: "Amperfy/Screens/ViewController/HomeManager.swift")
    XCTAssertTrue(body(of: "var everyMix: [MadeForYouMix]", in: home).contains("madeForYouMixes"))
    // the card shows the mix and its key plays it
    XCTAssertTrue(vc.contains("cell.display(mix: mix, coverPaths: MoodDoorRow.coverPaths(of: mix))"))
    XCTAssertTrue(vc.contains("MoodDoorRow.play(mix)"))
  }

  /// The card says what it resumes: "Resume Lately", no artist line, the mix's own picture.
  func testTheCardNamesTheMix() throws {
    let cell = try source(of: "Amperfy/Screens/View/Collection/ResumeCardCell.swift")
    let display = body(of: "func display(mix: HomeManager.MadeForYouMix", in: cell)
    XCTAssertTrue(display.contains("accessibilityLabel = \"Resume \\(mix.title)\""))
    XCTAssertTrue(display.contains("artistLabel.isHidden = true"))
    XCTAssertTrue(display.contains("MadeForYouArt(mix: mix"))
  }
}
