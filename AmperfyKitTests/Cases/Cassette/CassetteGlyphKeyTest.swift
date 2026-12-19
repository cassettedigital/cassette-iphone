//
//  CassetteGlyphKeyTest.swift
//  AmperfyKitTests
//
//  Cassette fork, round player sheet: a key that is a glyph alone (•••, the queue key, a row's Add
//  to playlist, a sheet's close) stands bare on calm ground, the glyph alone in the paper's ink,
//  with no resting fill, ring or disc. A glyph key earns a circle only on a picture (paper glass,
//  `CassettePaperGlass`), and the play key keeps its own model. This reads every file that draws a
//  key and fails on a resting fill nobody named, and on any of the keys made bare getting its
//  circle back.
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
final class CassetteGlyphKeyTest: XCTestCase {
  /// The repo's root, from this file's place in it (AmperfyKitTests/Cases/Cassette/).
  private var repoRoot: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
  }

  /// A key's resting fill, ring or disc, in code: a configuration's own fill or ring, a filled,
  /// grey, tinted, bordered or glass style, a SwiftUI disc behind a label, or a key's own layer
  /// painted. A clear one is no fill.
  private static let restingFill: String = {
    let notClear = #"(?!\s*(?:\.clear|nil|UIColor\.clear)\b)"#
    return [
      #"background\.backgroundColor\s*="# + notClear,
      #"baseBackgroundColor\s*="# + notClear,
      #"background\.strokeColor\s*="#,
      #"Configuration\.(?:tinted|gray|filled|bordered|borderedTinted|borderedProminent|glass|prominentGlass|clearGlass|prominentClearGlass)\(\)"#,
      #"\.buttonStyle\(\.(?:bordered|borderedProminent|glass|glassProminent)\)"#,
      #"\.background\(\s*(?:Circle|Capsule)\(\)"#,
      #"(?:[Bb]utton|[Kk]ey)\.backgroundColor\s*="# + notClear,
      #"(?:[Bb]utton|[Kk]ey)\.layer\.(?:backgroundColor|borderWidth)\s*="#,
    ].map { "(?:\($0))" }.joined(separator: "|")
  }()

  /// The same in a nib: a button configuration in a grey, tinted, filled, bordered or glass style.
  private static let restingNibFill =
    #"buttonConfiguration key="configuration" style="(?:gray|tinted|filled|bordered|borderedTinted|borderedProminent|glass|prominentGlass|clearGlass|prominentClearGlass)""#

  /// Every place that may draw a key with a resting fill, and why it may. Anything else that does
  /// is a glyph key wearing a circle on calm ground.
  private let named: [String: String] = [
    // keys with words: a fill or a ring is the worded key's own look, not a glyph's circle
    "AmperfyKit/CassetteKey.swift": "words (the kit's Key; alone as a glyph only when a narrow iPad row gives way)",
    "Amperfy/Screens/Basics/CassetteIBStyle.swift": "words (the one filled call to action)",
    "Amperfy/Screens/Base.lproj/Main.storyboard": "words (Skip >)",
    "Amperfy/Screens/View/LibraryElementDetailTableHeaderView.swift": "words (a record head's Play and Shuffle)",
    "Amperfy/Screens/View/SearchStartView.swift": "words (Search's start chips)",
    "Amperfy/Screens/ViewController/RadiosVC.swift": "words (the dial's jump chips)",
    "Amperfy/Screens/ViewController/LoginVC.swift": "words (Sign in with Cassette, API, Sign In)",
    "Amperfy/Screens/Player/SectionHeader/UserQueueSectionHeader.xib": "words (Clear)",
    "Amperfy/SwiftUI/ComputerCard/ComputerCard.swift": "words (the card's action)",
    "Amperfy/SwiftUI/Share/ShareSongSheet.swift": "words (Send)",
    // the play key's own model
    "Amperfy/Screens/View/Rows/TrackRowCell.swift": "play key (over the row's artwork)",
    "Amperfy/SwiftUI/Mixtape/MixtapePreviewSheet.swift": "play key (the preview's disc, card #1519)",
    // over moving words: the lyrics screen's Follow the song, a filled capsule as on Android (the founder kept it, 2026-12-19)
    "Amperfy/Screens/Player/LargeCurrentlyPlayingPlayerView.swift": "Follow the song (over the lyrics as they scroll)",
    // not on the phone
    "Amperfy/Screens/Player/PlayerUIHandler.swift": "Mac (the mini player window's latched toggles)",
  ]

  /// Where a glyph key may wear a circle: on a picture, through the paper glass.
  private let pictureGlass: Set<String> = [
    "AmperfyKit/Cassette/CassettePlayer.swift",
    "Amperfy/Screens/Player/MiniPlayerView.swift",
  ]

  private func caught(_ pattern: String, in text: String) throws -> [String] {
    let regex = try NSRegularExpression(pattern: pattern)
    let all = text as NSString
    return regex.matches(in: text, range: NSRange(location: 0, length: all.length)).map {
      all.substring(with: $0.range)
    }
  }

  private func read(_ path: String) throws -> String {
    try String(contentsOf: repoRoot.appendingPathComponent(path), encoding: .utf8)
  }

  /// A declaration's body, from its opening brace to the brace that closes it.
  private func body(of declaration: String, in text: String) throws -> String {
    let start = try XCTUnwrap(text.range(of: declaration), "no \(declaration)")
    let open = try XCTUnwrap(text[start.upperBound...].firstIndex(of: "{"), "no body for \(declaration)")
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

  /// Every file that draws a key with a resting fill, ring or disc is named, with its reason.
  func testEveryKeyWithAFillIsNamed() throws {
    let root = repoRoot.resolvingSymlinksInPath().path
    var found = Set<String>()
    var paperGlass = Set<String>()
    for folder in ["Amperfy", "AmperfyKit"] {
      let base = repoRoot.appendingPathComponent(folder)
      let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?
        .compactMap { $0 as? URL } ?? []
      for file in files {
        let pattern: String
        switch file.pathExtension {
        case "swift": pattern = Self.restingFill
        case "xib", "storyboard": pattern = Self.restingNibFill
        default: continue
        }
        let text = try String(contentsOf: file, encoding: .utf8)
        let path = String(file.resolvingSymlinksInPath().path.dropFirst(root.count + 1))
        if text.contains("CassettePaperGlass(") { paperGlass.insert(path) }
        if try !caught(pattern, in: text).isEmpty { found.insert(path) }
      }
    }
    for path in found.subtracting(named.keys).sorted() {
      XCTFail("\(path) draws a key with a resting fill, ring or disc: a glyph key on calm ground stands bare")
    }
    for path in Set(named.keys).subtracting(found).sorted() {
      XCTFail("\(path) is named but draws no fill now: take it off the list")
    }
    XCTAssertEqual(paperGlass, pictureGlass, "a key's circle on a picture is the paper glass, in these places only")
  }

  /// The ••• on the player sheet and in its queue head: bare, the bookmark's size and weight.
  func testTheMoreKeyStandsBareBesideTheBookmark() throws {
    let visuals = try read("Amperfy/Screens/Player/PopupPlayer+Visuals.swift")
    let more = try body(of: "func refreshOptionButton(", in: visuals)
    XCTAssertEqual(try caught(Self.restingFill, in: more), [], "the ••• has its circle back")
    XCTAssertFalse(more.contains("cornerStyle"), "the ••• has a shape again")
    XCTAssertTrue(more.contains("CassetteIcon.more.uiImage(size: .prominent)"))
    // the bookmark beside it is drawn at the same size, so the two glyphs match
    let saveKey = try read("Amperfy/Screens/Basics/SaveKey.swift")
    XCTAssertTrue(saveKey.contains("static func image(saved: Bool, size: CassetteIconSize = .prominent)"))
    // its 44pt square is still where a touch lands (the nibs size it)
    for nib in [
      "Amperfy/Screens/Player/LargeCurrentlyPlayingPlayerView.xib",
      "Amperfy/Screens/Player/SectionHeader/CurrentlyPlayingTableCell.xib",
    ] {
      let text = try read(nib)
      let ellipsis = try XCTUnwrap(text.range(of: #"image="ellipsis""#), nib)
      let button = try XCTUnwrap(text[..<ellipsis.lowerBound].range(of: "<button ", options: .backwards), nib)
      XCTAssertTrue(text[button.lowerBound ..< ellipsis.lowerBound].contains(#"firstAttribute="width" constant="44""#), nib)
    }
  }

  /// The player's queue key: bare on or off, its state told by colour as the mode keys tell theirs.
  func testTheQueueKeyShowsOnByColour() throws {
    let handler = try read("Amperfy/Screens/Player/PlayerUIHandler.swift")
    let queue = try body(of: "func refreshDisplayPlaylistButton(", in: handler)
    let sheet = try XCTUnwrap(queue.range(of: "case .popupPlayer:"))
    let onTheSheet = String(queue[sheet.upperBound...])
    XCTAssertEqual(try caught(Self.restingFill, in: onTheSheet), [], "the queue key has its filled square back")
    XCTAssertTrue(onTheSheet.contains("CassetteModeKey.ink(isSelected ? .on : .off)"))
    XCTAssertTrue(onTheSheet.contains("displayPlaylistButton.isSelected = false"))
    // the mode keys' own colours: the accent on, the quiet ink off
    XCTAssertEqual(CassetteModeKey.ink(.on), UIColor.cassette(.accentProgress))
    XCTAssertEqual(CassetteModeKey.ink(.off), UIColor.cassette(.textSecondary))
  }

  /// Saved's row keys, the sheets' close keys and the sign-in's close: bare.
  func testRowAndCloseKeysStandBare() throws {
    let saved = try body(of: "private func roundKey(", in: read("Amperfy/Screens/ViewController/SavedVC.swift"))
    XCTAssertEqual(try caught(Self.restingFill, in: saved), [], "Saved's row keys have their ring back")
    XCTAssertFalse(saved.contains("cornerStyle"), "Saved's row keys have a shape again")

    let close = try body(of: "static func closeKey(", in: read("Amperfy/Screens/Basics/CassetteIBStyle.swift"))
    XCTAssertEqual(try caught(Self.restingFill, in: close), [], "a sheet's close has its grey disc back")
    for sheet in ["PlainDetailsVC", "NotificationDetailVC"] {
      let code = try read("Amperfy/Screens/ViewController/\(sheet).swift")
      XCTAssertTrue(code.contains("CassetteIBStyle.closeKey(button)"), sheet)
    }

    let login = try read("Amperfy/Screens/ViewController/LoginVC.swift")
    let loginClose = try body(of: "fileprivate lazy var closeButton: UIButton =", in: login)
    XCTAssertEqual(try caught(Self.restingFill, in: loginClose), [], "the sign-in's close has its glass disc back")

    // a bare key is small to the eye, never to the finger: each is the kit's touch square, 44
    XCTAssertGreaterThanOrEqual(CassetteKitTokens.Control.touch, 44)
    for (name, key) in [("Saved's row key", saved), ("a sheet's close", close), ("the sign-in's close", loginClose)] {
      for side in ["width", "height"] {
        let sizes = try caught(#"\#(side)Anchor\.constraint\(equalToConstant: [^)]+\)"#, in: key)
        XCTAssertFalse(sizes.isEmpty, "\(name) has no \(side) of its own, so its touch area is the glyph's")
        for size in sizes {
          let value = size.components(separatedBy: "equalToConstant: ").last?.dropLast() ?? ""
          let points = value == "CassetteKitTokens.Control.touch" ? CassetteKitTokens.Control.touch : CGFloat(Double(value) ?? 0)
          XCTAssertGreaterThanOrEqual(points, 44, "\(name)'s touch area is \(value) \(side), under the kit's 44")
        }
      }
    }
  }

  /// The nibs keep no grey style under a key the code makes bare.
  func testNibsHoldNoGreyKeys() throws {
    for nib in [
      "Amperfy/Screens/Player/LargeCurrentlyPlayingPlayerView.xib",
      "Amperfy/Screens/Player/SectionHeader/CurrentlyPlayingTableCell.xib",
      "Amperfy/Screens/Player/SectionHeader/ContextQueueNextSectionHeader.xib",
      "Amperfy/Screens/Player/PlayerControlView.xib",
      "Amperfy/Screens/ViewController/PlainDetailsVC.xib",
      "Amperfy/Screens/ViewController/NotificationDetailVC.xib",
    ] {
      XCTAssertEqual(try caught(Self.restingNibFill, in: read(nib)), [], nib)
    }
  }
}
