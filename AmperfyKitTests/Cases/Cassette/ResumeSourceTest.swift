//
//  ResumeSourceTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  BUG-1382 (the founder, 2026-12-13): Resume names what the queue was started from. A mix's
//  queue names the mix, a playlist's the playlist, a record's the record, an artist's the artist;
//  a queue with no honest name keeps the song's album. Both of Home's Resume paths and the car's
//  Resume tile ask the one rule, and the card's tap opens a mix's page, read from the files that do
//  it (the test host doesn't draw Home or the car).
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

  // MARK: The card

  private typealias Card = ResumeSource.Card

  private func card(
    shown: Card,
    named: Card?,
    songAlbum: Card? = .container(id: "album-gold-leaf"),
    holds: Bool = false
  )
    -> Card? {
    ResumeSource.card(shown: shown, named: named, songAlbum: songAlbum, shownHoldsSong: holds)
  }

  /// The founder's fault on the card: the row holds the playing song's record (as the cloud's
  /// Resume row and the car's tile do while a song plays), and a mix or a playlist is the queue:
  /// the card names the mix or the playlist.
  func testTheCardNamesTheMixOverTheSongsRecord() {
    let record = Card.container(id: "album-gold-leaf")
    XCTAssertEqual(card(shown: record, named: .mix(id: "lately"), holds: true), .mix(id: "lately"))
    XCTAssertEqual(
      card(shown: record, named: .container(id: "playlist-kitchen"), holds: true),
      .container(id: "playlist-kitchen")
    )
  }

  /// A card that already names the queue's source stays as it is.
  func testTheCardKeepsWhatAlreadyNamesTheSource() {
    XCTAssertNil(card(shown: .mix(id: "lately"), named: .mix(id: "lately")))
    XCTAssertNil(card(
      shown: .container(id: "playlist-kitchen"),
      named: .container(id: "playlist-kitchen")
    ))
    // another mix is a change
    XCTAssertEqual(
      card(shown: .mix(id: "been-a-while"), named: .mix(id: "lately")),
      .mix(id: "lately")
    )
  }

  /// Nothing names the queue: the song's record, unless the card already holds the song; a mix on
  /// the card gives way.
  func testWithNoNameTheCardFallsToTheSongsRecord() {
    let other = Card.container(id: "album-whiteout")
    XCTAssertNil(card(shown: other, named: nil, holds: true))
    XCTAssertEqual(card(shown: other, named: nil, holds: false), .container(id: "album-gold-leaf"))
    XCTAssertEqual(
      card(shown: .mix(id: "lately"), named: nil, holds: true),
      .container(id: "album-gold-leaf")
    )
    // the record isn't on this phone: the card stays
    XCTAssertNil(card(shown: other, named: nil, songAlbum: nil))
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
    // from the signature's own start, so a signature that ends in its opening brace reads its body
    guard let open = text[start.lowerBound...].firstIndex(of: "{") else { return "" }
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
    XCTAssertTrue(body(of: "static func queueSource(", in: home).contains("ResumeSource.of("))
    XCTAssertTrue(
      body(of: "func queueSource(of song: Song)", in: home)
        .contains("Self.queueSource(")
    )
    XCTAssertTrue(body(of: "static func resumeCard(", in: home).contains("ResumeSource.card("))
    let cloudResume = body(of: "private func preferPlayerForResume(", in: home)
    XCTAssertTrue(
      cloudResume.contains("Self.resumeCard(") && cloudResume.contains("data[.resume] = [card]"),
      "the cloud's Home decides its card by a rule of its own"
    )
    XCTAssertEqual(
      cloudResume.components(separatedBy: "data[.resume] =").count,
      2,
      "the cloud's Home puts something other than the rule's card on Resume"
    )
    XCTAssertFalse(cloudResume.contains("HomeItem("), "the cloud's Home makes its own Resume card")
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

  /// The car's Resume tile (the first of On Repeat) asks the phone's rule too: the queue's source,
  /// among every mix the cloud's Home holds, then the one card rule. Its tile and its tap find a
  /// mix wherever Home draws it, not only on the reaching row, so a mix Resume names is drawn and
  /// played as that mix.
  func testTheCarsResumeTileAsksTheQueuesSource() throws {
    let car = try source(of: "Amperfy/CarPlay/CarPlayHomeTabExtension.swift")
    let items = body(of: "private func carPlayItems(_ section: HomeSection)", in: car)
    XCTAssertTrue(
      items.contains("carResume(items(.resume)"),
      "the car takes Resume's row as the cloud left it"
    )
    XCTAssertFalse(
      items.contains("let resume = items(.resume)"),
      "the car takes Resume's row as the cloud left it"
    )
    let resume = body(of: "private func carResume(", in: car)
    XCTAssertTrue(
      resume.contains("HomeManager.queueSource("),
      "the car's Resume doesn't ask the queue's source"
    )
    XCTAssertTrue(
      resume.contains("mixes: cloudHome.everyMix"),
      "the car's Resume knows only some mixes"
    )
    XCTAssertTrue(
      resume.contains("HomeManager.resumeCard("),
      "the car's Resume decides its tile by a rule of its own"
    )
    XCTAssertTrue(
      resume.contains("mixID: card.mixID"),
      "the car's Resume tile drops the mix it names"
    )
    XCTAssertTrue(body(of: "private func carMix(", in: car).contains("everyMix"))
    XCTAssertFalse(car.contains("carReachMix("), "a mix is looked up in the reaching row alone")
    let home = try source(of: "Amperfy/Screens/ViewController/CloudHome.swift")
    let every = body(of: "var everyMix: [HomeManager.MadeForYouMix]", in: home)
    let parts = ["row(.moodDoors)?.mixes", "row(.reach)?.shelf?.mix", "shelves.compactMap(\\.mix)"]
    for part in parts {
      XCTAssertTrue(every.contains(part), "every mix leaves out \(part)")
    }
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
    // the card shows the mix and its key plays it, by Resume's one play (ResumePlay)
    XCTAssertTrue(
      vc
        .contains("cell.display(mix: mix, coverPaths: MoodDoorRow.coverPaths(of: mix))")
    )
    XCTAssertTrue(vc.contains("ResumePlay.play(.mix(mix)"))
  }

  // MARK: The hostile read (2026-12-14)

  /// Resume plays by one rule on the phone and in the car, for a mix and a record: the song on picks up
  /// where it is when the card holds it, anything else starts the card. The car's tile started a mix
  /// over from its first song (and a record from the top) while the phone's card picked up mid-song.
  func testThePhoneAndTheCarResumeByOneRule() throws {
    let home = try source(of: "Amperfy/Screens/ViewController/HomeManager.swift")
    // the decision itself is ResumeSource's, run by ResumePlayRuleTest; here, that both ask it
    let play = body(of: "_ card: Card,", in: home)
    XCTAssertTrue(play.contains("songOn(in: card"), "Resume's play doesn't ask for the song on")
    XCTAssertTrue(play.contains("ResumeSource.play("), "Resume's play decides by a rule of its own")
    XCTAssertTrue(
      play.contains("player.seek(toSecond: fromSecond)"),
      "Resume's play doesn't pick the song up where it was"
    )
    XCTAssertTrue(
      play.contains("MoodDoorRow.play(mix") && play
        .contains("OneTapPlay.play(container")
    )
    let songOn = body(of: "static func songOn(in card: Card", in: home)
    XCTAssertTrue(
      songOn.contains("ResumeSource.holdsSongOn("),
      "the card's song is found by a rule of its own"
    )
    XCTAssertTrue(
      songOn.contains("queueName: player.contextName"),
      "a mix's song is found outside its queue"
    )
    XCTAssertTrue(
      songOn.contains("additions: player.queueAdditions"),
      "a song added to the queue isn't the card's"
    )
    // the started song an added song joined through: looked up once per song, not every second
    XCTAssertFalse(songOn.contains("library.getSong("), "the card asks the library every second")
    let started = body(of: "private static func startedSong(", in: home)
    XCTAssertTrue(started.contains("startedSongs.value("))

    let vc = try source(of: "Amperfy/Screens/ViewController/HomeVC.swift")
    XCTAssertTrue(
      vc.contains("ResumePlay.play(.mix(mix)"),
      "the phone's card plays a mix by a rule of its own"
    )
    XCTAssertEqual(
      vc.components(separatedBy: "ResumePlay.play(").count,
      3,
      "the phone's card plays a record by a rule of its own"
    )
    XCTAssertTrue(vc.contains(".container(containable, startingAt: sharedHome.resumeStartSong)"))

    let car = try source(of: "Amperfy/CarPlay/CarPlayHomeTabExtension.swift")
    let tap = body(
      of: "row.listImageRowHandler = { [weak self] item, index, completion in",
      in: car
    )
    let resumeTap = try XCTUnwrap(
      tap.range(of: "section == .resume"),
      "the car's Resume tile plays like any other tile"
    )
    let mixTap = try XCTUnwrap(tap.range(of: "playCarMix(mixID"))
    XCTAssertLessThan(
      resumeTap.lowerBound,
      mixTap.lowerBound,
      "the car's Resume tile on a mix starts it from its first song"
    )
    XCTAssertTrue(body(of: "private func playCarResume(", in: car).contains("ResumePlay.play("))
    XCTAssertTrue(body(of: "private func carResume(", in: car).contains("section: .resume"))
  }

  /// The list On Repeat's title opens holds Resume's mix as its first row; tapped there it resumes as
  /// the tile does, never starting the mix over from its first song (the second hostile read).
  func testTheOnRepeatListResumesResumesMix() throws {
    let car = try source(of: "Amperfy/CarPlay/CarPlayHomeTabExtension.swift")
    let list = body(of: "func makeHomeShelfListTemplate(section: HomeSection)", in: car)
    XCTAssertTrue(
      list.contains("makeMixRow(mix, resuming: item.section == .resume ? item : nil)"),
      "the list's Resume mix starts over from its first song"
    )
    let row = body(of: "fileprivate func makeMixRow(", in: car)
    let resume = try XCTUnwrap(
      row.range(of: "self.playCarResume(resumeItem"),
      "the list's Resume mix starts over from its first song"
    )
    let start = try XCTUnwrap(row.range(of: "self.playCarMix(mix.id"))
    XCTAssertLessThan(resume.lowerBound, start.lowerBound)
  }

  /// Songs added to Up Next are noted where the player takes them, and every start begins afresh;
  /// both Resume paths and the car read them (QueueAdditionsTest holds the rule itself).
  func testSongsAddedToTheQueueAreNotedAndRead() throws {
    let facade = try source(of: "AmperfyKit/Player/PlayerFacade.swift")
    for add in [
      "func insertUserQueue(playables: [AbstractPlayable]) {",
      "func appendUserQueue(playables: [AbstractPlayable]) {",
    ] {
      XCTAssertTrue(body(of: add, in: facade).contains("noteAdded("), "\(add) isn't noted")
    }
    for start in [
      "func play(context: PlayContext) {", "func playShuffled(context: PlayContext) {",
      "func clearQueues() {", "func logout(account: Account) {",
    ] {
      XCTAssertTrue(
        body(of: start, in: facade).contains("queueAdditions = ResumeSource.Additions()"),
        "\(start) keeps the last queue's additions"
      )
    }
    let home = try source(of: "Amperfy/Screens/ViewController/HomeManager.swift")
    XCTAssertTrue(
      body(of: "func queueSource(of song: Song)", in: home)
        .contains("additions: player.queueAdditions")
    )
    let car = try source(of: "Amperfy/CarPlay/CarPlayHomeTabExtension.swift")
    XCTAssertTrue(
      body(of: "private func carResume(", in: car)
        .contains("additions: player.queueAdditions")
    )
  }

  /// The car's Resume tile is worked out again whenever anything it reads changes: the song on, the
  /// started song an added song is named by, and what the phone holds.
  func testTheCarsResumeTileKeyHoldsWhatItReads() throws {
    let car = try source(of: "Amperfy/CarPlay/CarPlayHomeTabExtension.swift")
    let resume = body(of: "private func carResume(", in: car)
    for part in [
      "song: song.id",
      "namedBy: player.queueAdditions.namingSong(",
      "held: cloudHome.heldSignature",
    ] {
      XCTAssertTrue(
        resume.contains(part),
        "the car's Resume tile isn't worked out again when \(part) changes"
      )
    }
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
