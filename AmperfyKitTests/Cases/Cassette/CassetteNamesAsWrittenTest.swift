//
//  CassetteNamesAsWrittenTest.swift
//  AmperfyKitTests
//
//  Cassette fork, C-names-as-written (the founder, 2026-12-16, board card 1267): a name shows as
//  the artist writes it, on every surface. German capitals change meaning ("Müssen nur wollen",
//  "Wir sind Helden") and forced capitals misspell names (ß becomes SS, dEUS becomes DEUS, bdrmm
//  becomes BDRMM). A name is an artist or band, a record, a song, a playlist, a mix, a station, a
//  show, a disc's own title, a person's, a computer's or a phone's name. Our own words (headings,
//  kickers, meta lines, keys, tab and door labels, genre and mood words) keep their capitals.
//
//  This holds the kit's four name roles to the artist's spelling, and reads every file in the app
//  and its kit for capitals set by hand: each one is named here with why it is our own words, so
//  capitals coming back on a name fail here.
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
import UIKit
import XCTest

@MainActor
final class CassetteNamesAsWrittenTest: XCTestCase {
  /// Names that forced capitals misspell or change.
  private let names = [
    "Müssen nur wollen",
    "Wir sind Helden",
    "Ich möchte Teil einer Jugendbewegung sein",
    "bdrmm",
    "dEUS",
    "of Montreal",
    "Die Straße",
  ]

  /// The roles that draw a name: a station's and the device page's title, the artist's and the
  /// computer's name, the Now Playing title, the Resume and Deep dive cards' record.
  private let nameRoles: [CassetteTextStyle] = [.pageTitle, .heroName, .playerTitle, .cardTitle]

  // MARK: The roles

  /// The four name roles set a name as written, in UIKit and in the kit's numbers.
  func testTheNameRolesKeepTheArtistsSpelling() {
    for style in nameRoles {
      XCTAssertFalse(style.isUppercased, "\(style) sets a name in capitals")
      XCTAssertFalse(style.kitRole.upper, "the kit's \(style) is in capitals")
      for name in names {
        XCTAssertEqual(
          NSAttributedString.cassette(name, style, color: .black).string,
          name,
          "\(style) respelled \(name)"
        )
      }
    }
    // the website's own name roles, from the same kit
    let website = CassetteKitTokens.Taste.Roles.self
    XCTAssertFalse(website.heroName.upper, "the website's hero name, in capitals")
    XCTAssertFalse(website.name.upper, "the website's name, in capitals")
    // the playing row in the queue and the Resume card read the card title
    XCTAssertFalse(CassetteNowRow.titleRole.isUppercased)
    for name in names {
      XCTAssertEqual(ResumeCardName.text(name).string, name, "the Resume card respelled \(name)")
    }
  }

  /// Our own words keep their capitals: the roles that set them, and a name role asked for them.
  func testOurOwnWordsKeepTheirCapitals() {
    for style in [CassetteTextStyle.shout, .kicker, .meta, .pill, .sectionLabel] {
      XCTAssertTrue(style.isUppercased, "\(style) lost its capitals")
    }
    let ours = NSAttributedString.cassette("Saved", .pageTitle, color: .black, uppercase: true)
    XCTAssertEqual(ours.string, "SAVED")
    XCTAssertEqual(
      CassetteHeading.attributed(shout: "More by", answer: "bdrmm", answerColor: .black).string,
      "MORE BY bdrmm",
      "a heading's shout is our words, its answer the name as written"
    )
  }

  // MARK: Capitals by hand

  /// The repo's root, from this file's place in it (AmperfyKitTests/Cases/Cassette/).
  private var repoRoot: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
  }

  /// Capitals set by hand: a string upper-cased or capitalised, a styled text asked for capitals, a
  /// SwiftUI or UIKit text transform.
  private static let capitals = [
    #"\.uppercased\(\)"#, "localizedUppercase", #"\.capitalized\b"#, "localizedCapitalized",
    #"uppercase:\s*true"#, #"\.textCase\(\.uppercase\)"#, #"transform\s*=\s*\.uppercase"#,
  ].joined(separator: "|")

  /// Every place that sets capitals by hand, one reason for each in the file's order, each our
  /// own words or not drawn at all. A name never belongs here.
  private let named: [String: [String]] = [
    "Amperfy/CarPlay/CarPlayHomeTabExtension.swift": [
      "a Home row's own words in the car's title case (the cloud's shout and answer)",
      "a mood door's label, a mood word",
    ],
    "Amperfy/CarPlay/CarPlayStyle.swift": [
      "word art in capitals only when the caller asks: a mood door",
    ],
    "Amperfy/Screens/Player/LargeCurrentlyPlayingPlayerView.swift": [
      "only the empty sheet's own words (No music playing)",
    ],
    "Amperfy/Screens/Player/SectionHeader/CurrentlyPlayingTableCell.swift": [
      "only the empty row's own words (No music playing)",
    ],
    "Amperfy/Screens/Player/PlayerUIHandler.swift": [
      "a file's format (FLAC)",
    ],
    "Amperfy/Screens/Player/SectionHeader/ContextQueuePrevSectionHeader.swift": [
      "the queue's section (Previous)",
    ],
    "Amperfy/Screens/Player/SectionHeader/UserQueueSectionHeader.swift": [
      "the queue's section (Next from Queue)",
    ],
    "Amperfy/Screens/View/Rows/GroupLabelView.swift": [
      "a group's label (Disc 2, a letter, a queue section)",
    ],
    "Amperfy/Screens/ViewController/AlbumsCollectionVC.swift": [
      "the index's letter",
      "the index's letter",
    ],
    "Amperfy/Screens/ViewController/AlbumsVC.swift": [
      "the index's letter",
      "the index's letter",
    ],
    "Amperfy/Screens/ViewController/ArtistsVC.swift": [
      "a section's letter",
      "the index's letter",
    ],
    "Amperfy/Screens/ViewController/CommonScreenOperations.swift": [
      "the account picture's initials, a monogram",
    ],
    "Amperfy/Screens/ViewController/HomeEditorVC.swift": [
      "the editor's sections (Visible, Hidden)",
    ],
    "Amperfy/Screens/ViewController/HomeReach.swift": [
      "the ON HOME chip",
    ],
    "Amperfy/Screens/ViewController/HomeVC.swift": [
      "a Home row's shout from the cloud",
      "the time of day's row (EVENINGS)",
      "a Home row's own title",
      "the shout as VoiceOver says it (On Repeat)",
    ],
    "Amperfy/Screens/ViewController/MixDetailVC.swift": [
      "the meta line (songs and length)",
    ],
    // the night's flyer card copies the web's banner, set in capitals; the founder kept it as built (2026-12-19)
    "Amperfy/Screens/ViewController/RadioNightCard.swift": [
      "the flyer's mono lines in capitals (On air, Next up, Join, and the next show's name)",
      "the flyer's show name in the banner's condensed capitals",
    ],
    "Amperfy/Screens/ViewController/RadioStationVC.swift": [
      "the station's meta line: its network, city and Live (kept as it was, a meta line)",
    ],
    "Amperfy/Screens/ViewController/RadiosVC.swift": [
      "a dial section's name (Public radio)",
      "a station's initials, a monogram (hidden behind its word art)",
      "a station's initials, a monogram (hidden behind its word art)",
    ],
    "Amperfy/Screens/ViewController/SavedVC.swift": [
      "the page's title (Saved)",
      "a time group (This week)",
    ],
    "Amperfy/SwiftUI/Basics/SettingsSection.swift": [
      "a Settings section's header",
    ],
    "Amperfy/SwiftUI/ComputerCard/FadeText.swift": [
      "only the fallback Your computer, never a computer's name",
    ],
    "Amperfy/SwiftUI/Settings/DiagnosticsSettingsView.swift": [
      "a log entry's category",
    ],
    "Amperfy/SwiftUI/Settings/LicenseSettingsView.swift": [
      "a licence's kind (MIT)",
    ],
    "Amperfy/SwiftUI/Settings/MacDeviceView.swift": [
      "the state's first letter while the computer has no name (Asleep)",
    ],
    "Amperfy/SwiftUI/Settings/ThisPhoneView.swift": [
      "the page title's count (12 ALBUMS)",
    ],
    "AmperfyKit/CassetteFont.swift": [
      "a role's capitals, or the caller's ask",
      "a heading's shout, our words",
      "a heading's shout, our words (SwiftUI)",
    ],
    "AmperfyKit/CassetteKey.swift": [
      "a key's words (PLAY, SHUFFLE)",
    ],
    "AmperfyKit/Api/Subsonic/SsAlbumParserDelegate.swift": [
      "a release type (Album, EP)",
    ],
    "AmperfyKit/Assets/UIImageAssetsExtension.swift": [
      "a placeholder cover's initial, a monogram",
    ],
    "AmperfyKit/Cassette/CassettePlayer.swift": [
      "a chip's words, measured (Swap)",
      "a chip's words (Swap)",
    ],
    "AmperfyKit/Common/Utilities.swift": [
      "the library's index letter",
      "the library's index letter",
    ],
    "AmperfyKit/Home/ListeningShelves.swift": [
      "a mood word (Wistful)",
    ],
    "AmperfyKit/Home/ResumeCardName.swift": [
      "compares a cut name's last word with the joining words, never drawn",
    ],
  ]

  /// Each match in `text`, by its line, leaving out comment lines and trailing comments.
  private func capitals(in text: String) throws -> [String] {
    let regex = try NSRegularExpression(pattern: Self.capitals)
    var found: [String] = []
    for line in text.components(separatedBy: "\n") {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.hasPrefix("//") { continue }
      let code = trimmed.components(separatedBy: " //").first ?? trimmed
      let all = code as NSString
      for match in regex.matches(in: code, range: NSRange(location: 0, length: all.length)) {
        found.append("\(trimmed) [\(all.substring(with: match.range))]")
      }
    }
    return found
  }

  private func read(_ path: String) throws -> String {
    try String(contentsOf: repoRoot.appendingPathComponent(path), encoding: .utf8)
  }

  /// Code with every space and line break taken out, so a wrapped call reads as one line.
  private func squeezed(_ code: String) -> String {
    code.filter { !$0.isWhitespace }
  }

  /// A declaration's body, from its opening brace to the brace that closes it.
  private func body(of declaration: String, in text: String) throws -> String {
    let start = try XCTUnwrap(text.range(of: declaration), "no \(declaration)")
    let open = try XCTUnwrap(
      text[start.upperBound...].firstIndex(of: "{"),
      "no body for \(declaration)"
    )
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
    XCTFail("\(declaration) never closes")
    return ""
  }

  /// Every place in the app and its kit that sets capitals by hand is named, once for each time,
  /// with why it is our own words. A new one, or one more in a named file, fails: a name shows as
  /// the artist writes it.
  func testEveryCapitalByHandIsNamed() throws {
    let root = repoRoot.resolvingSymlinksInPath().path
    var found: [String: [String]] = [:]
    for folder in ["Amperfy", "AmperfyKit"] {
      let base = repoRoot.appendingPathComponent(folder)
      let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?
        .compactMap { $0 as? URL } ?? []
      for file in files where file.pathExtension == "swift" {
        let path = String(file.resolvingSymlinksInPath().path.dropFirst(root.count + 1))
        // the kit's numbers are generated, and say `upper` for every role
        if path == "AmperfyKit/Cassette/CassetteKitTokens.swift" { continue }
        let matches = try capitals(in: String(contentsOf: file, encoding: .utf8))
        if !matches.isEmpty { found[path] = matches }
      }
    }
    XCTAssertFalse(found.isEmpty, "read no files: the scan is looking in the wrong place")
    for (path, matches) in found.sorted(by: { $0.key < $1.key }) {
      let listed = "\n  " + matches.joined(separator: "\n  ")
      guard let reasons = named[path] else {
        XCTFail("\(path) sets capitals by hand, unnamed: a name shows as written" + listed)
        continue
      }
      XCTAssertEqual(
        matches.count,
        reasons.count,
        "\(path) sets capitals by hand \(matches.count) times, \(reasons.count) named: "
          + "a new one on a name? (card 1267)" + listed
      )
    }
    for path in Set(named.keys).subtracting(found.keys).sorted() {
      XCTFail("\(path) is named but sets no capitals now: take it off the list")
    }
  }

  // MARK: Names drawn in a capitals role

  /// A name set in a role that is otherwise in capitals asks for its own spelling: the record and
  /// artist heads' floor (the shout), the Search top result (the shout), Now Playing's station line
  /// (the kicker), and a station's or a mix's word art.
  func testNamesInACapitalsRoleAskForTheirSpelling() throws {
    let head = try read("Amperfy/Screens/View/GenericDetailTableHeader.swift")
    let stacked = try body(of: "static func stacked(_ name: String", in: head)
    XCTAssertFalse(stacked.contains("uppercased"), "the stacked record name is in capitals again")
    let artist = try squeezed(body(of: "private func fitRoomTitle(", in: head))
    XCTAssertTrue(artist.contains("uppercase:false"), "the artist's name at the floor, in capitals")

    let search = try read("Amperfy/Screens/ViewController/SearchVC.swift")
    let highlight = try squeezed(body(of: "enum SearchHighlight", in: search))
    let styled = highlight.components(separatedBy: ".cassette(").count - 1
    XCTAssertGreaterThan(styled, 0)
    XCTAssertEqual(
      highlight.components(separatedBy: "uppercase:false").count - 1,
      styled,
      "the Search top result's name is in the shout's capitals again"
    )

    let player = try read("Amperfy/Screens/Player/LargeCurrentlyPlayingPlayerView.swift")
    let station = try squeezed(body(of: "private func refreshStationRow(", in: player))
    XCTAssertTrue(
      station.contains(".kicker,color:ink,uppercase:false"),
      "the station's name over the song is in the kicker's capitals again"
    )

    let art = try read("Amperfy/CarPlay/CarPlayStyle.swift")
    for declaration in ["static func phoneWordArt(", "func mosaicArt("] {
      let drawing = try squeezed(body(of: declaration, in: art))
      XCTAssertTrue(drawing.contains("uppercase:false"), "\(declaration) draws a name in capitals")
    }
  }

  /// The stacked record name is fitted for the name as written, from the kit's numbers (tokens.json
  /// hold.nameFit), not a hand copy of the website's sum for capitals.
  func testTheStackedNameFitReadsTheKit() throws {
    let head = try read("Amperfy/Screens/View/GenericDetailTableHeader.swift")
    let size = try squeezed(body(of: "static func stackedSize(", in: head))
    XCTAssertTrue(size.contains("CassetteKitTokens.Hold.nameLetter"))
    XCTAssertTrue(size.contains("CassetteKitTokens.Hold.nameLines"))
    XCTAssertFalse(size.contains("*0.5)"), "the fit reads a letter for capitals again")
    XCTAssertFalse(size.contains("3.6"), "the fit reads the website's old sum for capitals again")
    // mixed case is narrower than capitals, never wider
    XCTAssertLessThan(CassetteKitTokens.Hold.nameLetter, 0.5)
    XCTAssertGreaterThan(CassetteKitTokens.Hold.nameLines, 0)
  }
}
