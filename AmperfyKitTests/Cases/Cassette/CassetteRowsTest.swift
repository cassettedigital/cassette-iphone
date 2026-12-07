//
//  CassetteRowsTest.swift
//  AmperfyKitTests
//
//  Cassette fork, design wave 7 (round 7a, the rows): the row parts lay themselves out with
//  `CassetteRows`, so these prove each part's sizes are the shared kit's (`CassetteKitTokens`), at the
//  iPhone SE's 375pt and the iPhone 17's 402pt. TrackRowCell, ArtistRowCell, PlaylistRowCell and RecordRow
//  are the kit's TrackRow; LetterHeadView and GroupLabelView the heading's group level; GenreTileCell the
//  kit's genre tile corner and tile steps. These fail if a part's numbers drift from the kit's.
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
final class CassetteRowsTest: XCTestCase {
  typealias K = CassetteKitTokens
  typealias Row = K.Component.TrackRow

  /// The SE (the narrowest iPhone) and the iPhone 17.
  private let widths: [CGFloat] = [375, 402]

  // MARK: TrackRowCell

  func testTrackRowCellReadsTheKit() {
    XCTAssertEqual(CassetteRows.height, Row.height)
    XCTAssertEqual(CassetteRows.art, Row.art)
    for width in widths {
      let size = CGSize(width: width, height: CassetteRows.height)
      // A song with its picture and its length.
      let length: CGFloat = 34
      let row = CassetteRows.frames(size: size, lead: .art, trailingWidth: length)
      XCTAssertEqual(
        row.art,
        CGRect(
          x: Row.side + Row.lead,
          y: (Row.height - Row.art) / 2,
          width: Row.art,
          height: Row.art
        )
      )
      XCTAssertEqual(row.words.minX, Row.side + Row.lead + Row.art + Row.artGap)
      XCTAssertEqual(row.trailing.maxX, width - Row.side)
      XCTAssertEqual(row.trailing.width, length)
      XCTAssertEqual(row.words.maxX, row.trailing.minX - Row.artGap)
      XCTAssertEqual(row.number, .zero)

      // A record's own tracklist: the number, `number` wide, in the picture's place.
      let track = CassetteRows.frames(size: size, lead: .number, trailingWidth: length)
      XCTAssertEqual(track.number.minX, row.art.minX)
      XCTAssertEqual(track.number.width, Row.number)
      XCTAssertEqual(track.words.minX, Row.side + Row.lead + Row.number + Row.artGap)
      XCTAssertEqual(track.art, .zero)

      // MOST PLAYED: the rank, then the picture, then the words.
      let ranked = CassetteRows.frames(size: size, lead: .rank, trailingWidth: 0)
      XCTAssertEqual(ranked.number.minX, Row.side + Row.lead)
      XCTAssertEqual(ranked.art.minX, ranked.number.maxX + Row.artGap)
      XCTAssertEqual(ranked.art.width, Row.art)
      XCTAssertEqual(ranked.words.minX, ranked.art.maxX + Row.artGap)
      XCTAssertEqual(ranked.words.maxX, width - Row.side)

      // The playing song, as the website's TrackRow draws it: the kit's waveform box centred over the
      // picture on an art row, and in the number's place (its end at the number's end) on a counted row,
      // for a tracklist and for MOST PLAYED's rank. The length never moves for it.
      let box = K.Component.Waveform.box
      let overArt = CassetteRows.waveform(in: row, lead: .art)
      XCTAssertEqual(overArt.size, CGSize(width: box, height: box))
      XCTAssertEqual(overArt.midX, row.art.midX)
      XCTAssertEqual(overArt.midY, row.art.midY)
      for (counted, lead) in [(track, CassetteRows.Lead.number), (ranked, .rank)] {
        let inNumber = CassetteRows.waveform(in: counted, lead: lead)
        XCTAssertEqual(inNumber.size, CGSize(width: box, height: box))
        XCTAssertEqual(inNumber.maxX, counted.number.maxX)
        XCTAssertEqual(inNumber.midY, counted.number.midY)
        XCTAssertLessThan(inNumber.maxX, counted.words.minX)
      }
      XCTAssertEqual(row.trailing.width, length)
      XCTAssertEqual(row.trailing.maxX, width - Row.side)
      XCTAssertFalse(overArt.intersects(row.trailing))

      // The title takes one line and its line one more, centred together on the row's middle (the
      // website's .rowTitle and .rowLine never wrap; a long one ends in an ellipsis).
      let titleFont = UIFont.cassette(.rowTitle)
      let lineFont = UIFont.cassette(.metadata)
      let words = CassetteRows.words(
        in: row.words,
        titleLineHeight: titleFont.lineHeight,
        lineHeight: lineFont.lineHeight
      )
      XCTAssertEqual(words.title.height, titleFont.lineHeight.rounded(.up))
      XCTAssertEqual(words.line.height, lineFont.lineHeight.rounded(.up))
      XCTAssertEqual(words.line.minY, words.title.maxY)
      XCTAssertEqual(words.title.minX, row.words.minX)
      XCTAssertEqual(words.title.width, row.words.width)
      XCTAssertEqual((words.title.minY + words.line.maxY) / 2, Row.height / 2, accuracy: 0.5)
      let alone = CassetteRows.words(
        in: row.words,
        titleLineHeight: titleFont.lineHeight,
        lineHeight: nil
      )
      XCTAssertEqual(alone.title.midY, Row.height / 2, accuracy: 0.5)
      XCTAssertEqual(alone.line, .zero)

      // Nothing cut at the SE beyond the ellipsis: the words keep most of the row.
      XCTAssertGreaterThan(row.words.width, width / 2)
    }
  }

  // MARK: ArtistRowCell, PlaylistRowCell, RecordRow

  /// The artist row, the playlist row and the record row are the song row's sizes: the 48 picture at
  /// the same place, the words after it, the side margin at the end.
  func testArtistRowCellReadsTheKit() {
    assertPictureRow(trailing: 0)
  }

  func testPlaylistRowCellReadsTheKit() {
    // The same row; in Add to playlist the platform's tick stands at the edge, so the words end
    // `artGap` before the cell's content does.
    assertPictureRow(trailing: 0)
    let size = CGSize(width: 375, height: CassetteRows.height)
    let ticked = CassetteRows.frames(
      size: size,
      lead: .art,
      trailingWidth: 0,
      trailingInset: CassetteRows.artGap
    )
    XCTAssertEqual(ticked.words.maxX, 375 - Row.artGap)
  }

  func testRecordRowReadsTheKit() {
    // The figure at the end (the record's size on the phone).
    assertPictureRow(trailing: 40)
    XCTAssertEqual(CassetteRows.leadX, Row.side + Row.lead)
  }

  private func assertPictureRow(
    trailing: CGFloat,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    for width in widths {
      let size = CGSize(width: width, height: CassetteRows.height)
      let row = CassetteRows.frames(size: size, lead: .art, trailingWidth: trailing)
      XCTAssertEqual(size.height, Row.height, file: file, line: line)
      XCTAssertEqual(row.art.minX, Row.side + Row.lead, file: file, line: line)
      XCTAssertEqual(row.art.size, CGSize(width: Row.art, height: Row.art), file: file, line: line)
      XCTAssertEqual(row.art.midY, Row.height / 2, file: file, line: line)
      XCTAssertEqual(row.words.minX, row.art.maxX + Row.artGap, file: file, line: line)
      let end = trailing > 0 ? row.trailing.minX - Row.artGap : width - Row.side
      XCTAssertEqual(row.words.maxX, end, file: file, line: line)
      if trailing > 0 {
        XCTAssertEqual(row.trailing.maxX, width - Row.side, file: file, line: line)
      }
    }
  }

  // MARK: LetterHeadView and GroupLabelView

  func testLetterHeadAndGroupLabelReadTheKit() {
    let lineHeight = UIFont.cassette(.sectionLabel).lineHeight
    XCTAssertEqual(
      CassetteRows.groupLabelHeight(lineHeight: lineHeight),
      K.Component.Heading.top + lineHeight.rounded(.up) + K.Component.Heading.bottom
    )
    XCTAssertEqual(CassetteRows.groupLabelTop, K.Component.Heading.top)
    XCTAssertEqual(CassetteRows.groupLabelBottom, K.Component.Heading.bottom)
    for width in widths {
      let line = CassetteRows.groupLabelLine(width: width, lineHeight: lineHeight)
      XCTAssertEqual(line.minX, Row.side)
      XCTAssertEqual(line.maxX, width - Row.side)
      XCTAssertEqual(line.minY, K.Component.Heading.top)
      // A grid's letter stands over its first column of tiles.
      let grid = CassetteRows.groupLabelLine(
        width: width,
        lineHeight: lineHeight,
        inset: K.Component.Tile.gutter
      )
      XCTAssertEqual(grid.minX, K.Component.Tile.gutter)
    }
    // The role: the phones' sectionLabel, Barlow Condensed bold 13 in tracked capitals.
    XCTAssertEqual(CassetteTextStyle.sectionLabel.kern, K.Roles.sectionLabel.kern)
    XCTAssertTrue(CassetteTextStyle.sectionLabel.isUppercased)
  }

  // MARK: GenreTileCell

  func testGenreTileCellReadsTheKit() {
    XCTAssertEqual(CassetteRows.genreTileCorner, K.Radius.genreTile)
    XCTAssertEqual(CassetteRows.genreTilePadding, K.Space.md)
    XCTAssertEqual(CassetteRows.genreTileGap, K.Component.Tile.gap)
    XCTAssertEqual(CassetteRows.genreTileGutter, K.Component.Tile.gutter)
    for width in widths {
      let tile = CassetteRows.genreTileWidth(rowWidth: width, columns: 2)
      XCTAssertEqual(
        tile,
        ((width - 2 * K.Component.Tile.gutter - K.Component.Tile.gap) / 2).rounded(.down)
      )
      // Two tiles and their gap fit inside the gutters.
      XCTAssertLessThanOrEqual(2 * tile + K.Component.Tile.gap, width - 2 * K.Component.Tile.gutter)
    }
  }
}
