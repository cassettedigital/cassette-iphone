//
//  ResumeCardNameTest.swift
//  AmperfyKitTests (Cassette fork)
//
//  BUG-1387: on an iPhone SE the Resume card cut "Been a While Since the Back of the Shelf" after
//  three lines ("BEEN A WHILE / SINCE THE / BACK OF THE…") while the artist's line under it sat
//  empty. A name with no artist under it now takes that line, and a name still too long ends on a
//  word that isn't a joining word. Measured in the card's own type at the widths the card gives
//  its name; the card reads the rule from the file that draws it (the test host doesn't draw Home).
//
//  Names show as the artist writes them (C-names-as-written, the founder, 2026-12-16, card 1267),
//  and mixed case is narrower than capitals: "Been a While Since the Back of the Shelf" now fits
//  three lines on an SE. The fault is held with a longer name that still needs four.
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

final class ResumeCardNameTest: XCTestCase {
  /// The name's room on the card: the screen less Home's two 20 gutters, the card's 12 padding
  /// each side, the 112 cover, the 16 gaps either side of the words and the key's 40 room
  /// (ResumeCardCell). 375 is an iPhone SE, 402 an iPhone 17.
  private static func nameWidth(screen: CGFloat) -> CGFloat {
    screen - 2 * 20 - 2 * 12 - 112 - 2 * 16 - CassetteKitTokens.Control.card
  }

  private let se = nameWidth(screen: 375)
  private let seventeen = nameWidth(screen: 402)
  private let longMix = "Been a Long While Since the Back of the Shelf"
  private let longRecord = "Everything We Said on the Long Drive Back from the Coast"

  private var title: UIFont { UIFont.cassette(.cardTitle) }

  private func lines(_ text: NSAttributedString, _ width: CGFloat) -> Int {
    ResumeCardName.lineCount(text, width: width)
  }

  override func setUp() {
    super.setUp()
    // measured in the card's own face, or the widths mean nothing
    XCTAssertTrue(
      title.familyName.contains("Barlow"),
      "the card title's face isn't in the test host"
    )
  }

  /// The fault: three lines can't hold the long mix's name on an SE, four can, and the card
  /// shows it whole.
  func testALongMixNameFitsOnAnSE() {
    let full = ResumeCardName.text(longMix)
    XCTAssertGreaterThan(lines(full, se), ResumeCardName.lines, "the name fits three lines now")
    let shown = ResumeCardName.cut(
      longMix,
      width: se,
      lines: ResumeCardName.lines(withArtist: false)
    )
    XCTAssertEqual(shown.string, longMix, "the name is cut, or respelled")
    XCTAssertLessThanOrEqual(lines(shown, se), ResumeCardName.linesAlone)
  }

  /// At 402 the long mix's name fits in three lines, as it always did: the fourth line is never
  /// used there.
  func testThe402CardIsUnchanged() {
    let full = ResumeCardName.text(longMix)
    XCTAssertLessThanOrEqual(lines(full, seventeen), ResumeCardName.lines)
    let shown = ResumeCardName.cut(longMix, width: seventeen, lines: ResumeCardName.lines)
    XCTAssertEqual(shown.string, longMix)
  }

  /// A name alone takes the artist's line and no more height: four lines of the title, the 4
  /// under them and the progress line's 3 sit within the 112 cover, its top less the room above
  /// the capitals (the words never pass the cover's top or foot).
  func testFourLinesStayWithinTheCover() {
    let block = CGFloat(ResumeCardName.linesAlone) * title.lineHeight + 4 + 3
    XCTAssertLessThanOrEqual(block, 112 + max(title.ascender - title.capHeight, 0))
    let withArtist = CGFloat(ResumeCardName.lines) * title.lineHeight + 4
      + UIFont.cassette(.answerCompact).lineHeight + 8 + 3
    XCTAssertLessThanOrEqual(block, withArtist, "a name alone is taller than a name and its artist")
  }

  /// A record keeps its artist's line, so its name keeps three lines; a cut name ends on a word
  /// that carries meaning, the ellipsis right after it, never "Back of the…".
  func testACutNeverEndsOnAJoiningWord() {
    XCTAssertEqual(ResumeCardName.lines(withArtist: true), 3)
    XCTAssertEqual(ResumeCardName.lines(withArtist: false), 4)
    for (name, width) in [(longMix, se), (longRecord, se), (longRecord, seventeen)] {
      let shown = ResumeCardName.cut(name, width: width, lines: ResumeCardName.lines).string
      XCTAssertTrue(shown.hasSuffix("\u{2026}"), "\(name) at \(width) wasn't cut")
      let last = shown.dropLast().split(separator: " ").last.map(String.init) ?? ""
      XCTAssertFalse(
        ResumeCardName.joiningWords.contains(last.uppercased()),
        "\(shown) ends on \(last)"
      )
      XCTAssertLessThanOrEqual(lines(ResumeCardName.text(String(shown.dropLast())), width), 3)
    }
    XCTAssertEqual(
      ResumeCardName.cut(longMix, width: se, lines: ResumeCardName.lines).string,
      "Been a Long While Since the Back\u{2026}"
    )
  }

  /// A name ends on a joining word only when nothing else fits, and a stray mark never sits
  /// before the ellipsis.
  func testTheCutsOtherEnds() {
    let driver = ResumeCardName.cut("The Driver: A Novel", width: 60, lines: 1)
    XCTAssertEqual(driver.string, "The\u{2026}")
    XCTAssertEqual(ResumeCardName.cut("Bye: The End", width: 60, lines: 1).string, "Bye\u{2026}")
    XCTAssertEqual(ResumeCardName.cut("Gold Leaf", width: se, lines: 3).string, "Gold Leaf")
  }

  // MARK: The card

  private var repoRoot: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
  }

  /// The card asks the rule: a record's name its lines by whether an artist shows, a mix's name
  /// four, and the label cuts by `ResumeCardName.cut`.
  func testTheCardAsksTheRule() throws {
    let cell = try String(
      contentsOf: repoRoot
        .appendingPathComponent("Amperfy/Screens/View/Collection/ResumeCardCell.swift"),
      encoding: .utf8
    )
    XCTAssertTrue(cell.contains(
      "nameLabel.numberOfLines = ResumeCardName.lines(withArtist: !artistLabel.isHidden)"
    ))
    XCTAssertTrue(
      cell
        .contains("nameLabel.numberOfLines = ResumeCardName.lines(withArtist: false)")
    )
    XCTAssertTrue(cell.contains(
      "attributedText = ResumeCardName.cut(name, width: width, lines: numberOfLines)"
    ))
    XCTAssertFalse(
      cell.contains("label.numberOfLines = 3"),
      "the card's name is held to three lines again"
    )
  }
}
