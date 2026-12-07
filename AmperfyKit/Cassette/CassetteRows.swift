//
//  CassetteRows.swift
//  AmperfyKit
//
//  Cassette fork, design wave 7 (round 7a, the rows): where every row part puts its picture, its words
//  and its trailing figure, read from the shared kit (`CassetteKitTokens.Component.TrackRow` and
//  `.Heading`). The app's TrackRowCell, ArtistRowCell, PlaylistRowCell and RecordRow lay themselves out
//  with these frames, and LetterHeadView and GroupLabelView with the group label's, so one change in the
//  kit moves all of them and a test here proves the parts read the kit.
//
//  The leading slot (the 48 picture, or on a record's own tracklist the track number, `number` wide, in its
//  place, or MOST PLAYED's rank then the picture) starts at the kit's row gutter (`TrackRow.gutter`, the
//  headings' side), so a row's picture stands under its heading's first letter; the words start `artGap`
//  after it, and the trailing figure ends at the gutter. The kit's `side` and `lead` are the website's
//  padding inside its own list; the phones do not read them. A record's own tracklist is the kit's short
//  row (`TrackRow.short`); every other list is the full row.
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

import CoreGraphics

// MARK: - CassetteRows

public enum CassetteRows {
  typealias Kit = CassetteKitTokens.Component.TrackRow

  /// Every row's height: the kit's 76 (the 48 picture and 14 above and below it).
  public static let height: CGFloat = Kit.height
  /// A record's own tracklist (the number form): the kit's short row, 52.
  public static let short: CGFloat = Kit.short
  /// The picture's side, square or round.
  public static let art: CGFloat = Kit.art
  /// The track number's (or a rank's) box, where the picture would be.
  public static let number: CGFloat = Kit.number
  /// The row's gutter at both ends: where the leading slot starts and the trailing figure ends, the
  /// headings' side, so the picture lines up with the heading above it.
  public static let gutter: CGFloat = Kit.gutter
  /// The room after the leading slot (and before the trailing figure).
  public static let artGap: CGFloat = Kit.artGap
  /// The scrim under the playing song's waveform on its picture: the kit's sunken surface at this alpha.
  public static let scrimAlpha: CGFloat = Kit.scrimAlpha

  /// Where the leading slot starts.
  public static var leadX: CGFloat { gutter }

  /// What a row shows in its leading slot.
  public enum Lead: Equatable, Sendable {
    /// The 48 picture: a cover, a face, a playlist's picture.
    case art
    /// A record's own tracklist: the track number, `number` wide, in the picture's place.
    case number
    /// MOST PLAYED: the rank, `number` wide, then the picture.
    case rank
    /// Nothing: the words start at the gutter.
    case none
  }

  /// A row's height for what it leads with: a record's own tracklist (the number form) is the kit's
  /// short row; every other list (MOST PLAYED's rank included) the full row.
  public static func height(for lead: Lead) -> CGFloat {
    lead == .number ? short : height
  }

  /// A row's parts, in the row's own coordinates. A part a row does not show is `.zero`.
  public struct Frames: Equatable, Sendable {
    public var number: CGRect
    public var art: CGRect
    /// The title and its one line, centred together on the row's middle.
    public var words: CGRect
    /// The length, a figure (a record's size on the phone) or a tick. It stays while a song plays.
    public var trailing: CGRect

    public init(
      number: CGRect = .zero,
      art: CGRect = .zero,
      words: CGRect = .zero,
      trailing: CGRect = .zero
    ) {
      self.number = number
      self.art = art
      self.words = words
      self.trailing = trailing
    }
  }

  /// Lays out a row `size` big. `trailingWidth` is what the trailing figure needs (0 for none);
  /// `trailingInset` is the room after it (the gutter, unless the platform's accessory already stands
  /// there).
  public static func frames(
    size: CGSize,
    lead: Lead,
    trailingWidth: CGFloat,
    trailingInset: CGFloat = gutter
  )
    -> Frames {
    var frames = Frames()
    let midY = size.height / 2
    var wordsX: CGFloat
    switch lead {
    case .art:
      frames.art = CGRect(x: leadX, y: midY - art / 2, width: art, height: art)
      wordsX = frames.art.maxX + artGap
    case .number:
      frames.number = CGRect(x: leadX, y: 0, width: number, height: size.height)
      wordsX = frames.number.maxX + artGap
    case .rank:
      frames.number = CGRect(x: leadX, y: 0, width: number, height: size.height)
      frames.art = CGRect(
        x: frames.number.maxX + artGap,
        y: midY - art / 2,
        width: art,
        height: art
      )
      wordsX = frames.art.maxX + artGap
    case .none:
      wordsX = gutter
    }
    var wordsEnd = size.width - trailingInset
    if trailingWidth > 0 {
      frames.trailing = CGRect(
        x: size.width - trailingInset - trailingWidth,
        y: 0,
        width: trailingWidth,
        height: size.height
      )
      wordsEnd = frames.trailing.minX - artGap
    }
    frames.words = CGRect(x: wordsX, y: 0, width: max(0, wordsEnd - wordsX), height: size.height)
    return frames
  }

  // MARK: The words and the playing song

  /// The title and its line in `words`: one line each (the website's `.rowTitle` and `.rowLine` never
  /// wrap; a long one ends in an ellipsis), centred together on the row's middle. `lineHeight` nil is a
  /// row with no line under its title.
  public static func words(
    in words: CGRect,
    titleLineHeight: CGFloat,
    lineHeight: CGFloat?
  )
    -> (title: CGRect, line: CGRect) {
    let title = titleLineHeight.rounded(.up)
    let line = lineHeight.map { $0.rounded(.up) } ?? 0
    let top = (words.minY + (words.height - title - line) / 2).rounded()
    return (
      CGRect(x: words.minX, y: top, width: words.width, height: title),
      line > 0 ? CGRect(x: words.minX, y: top + title, width: words.width, height: line) : .zero
    )
  }

  /// The playing song's waveform, the kit's Waveform box, as the website's TrackRow draws it: on a
  /// counted row (a record's own tracklist, MOST PLAYED's rank) it takes the number's place, its end at
  /// the number's end; on every other row it stands centred over the picture (on its scrim). The length
  /// never moves for it.
  public static func waveform(in frames: Frames, lead: Lead) -> CGRect {
    let box = CassetteKitTokens.Component.Waveform.box
    switch lead {
    case .number, .rank:
      return CGRect(
        x: frames.number.maxX - box,
        y: frames.number.midY - box / 2,
        width: box,
        height: box
      )
    case .art:
      return CGRect(
        x: frames.art.midX - box / 2,
        y: frames.art.midY - box / 2,
        width: box,
        height: box
      )
    case .none:
      return CGRect(x: gutter, y: frames.words.midY - box / 2, width: box, height: box)
    }
  }

  // MARK: The artist row's line

  /// An artist row's line: how many albums, "1 album" or "N albums" (the Android row's words); nil for
  /// none, so the name stands alone.
  public static func albumCount(_ count: Int) -> String? {
    guard count > 0 else { return nil }
    return count == 1 ? "1 album" : "\(count) albums"
  }

  // MARK: The group label (a Library list's letter, an album's DISC 2)

  /// The air above a group label: the heading's own (`Component.Heading.top`).
  public static let groupLabelTop: CGFloat = CassetteKitTokens.Component.Heading.top
  /// The air below it, before the first row: the heading's own (`Component.Heading.bottom`).
  public static let groupLabelBottom: CGFloat = CassetteKitTokens.Component.Heading.bottom
  /// Its side inset: the heading's side (`Component.Heading.side`), where the rows' pictures start too.
  public static let groupLabelInset: CGFloat = CassetteKitTokens.Component.Heading.side

  /// A group label's height for one line of `lineHeight`.
  public static func groupLabelHeight(lineHeight: CGFloat) -> CGFloat {
    groupLabelTop + lineHeight.rounded(.up) + groupLabelBottom
  }

  /// The label's line in a group label `width` wide, `inset` in from both sides.
  public static func groupLabelLine(
    width: CGFloat,
    lineHeight: CGFloat,
    inset: CGFloat = groupLabelInset
  )
    -> CGRect {
    CGRect(
      x: inset,
      y: groupLabelTop,
      width: max(0, width - 2 * inset),
      height: lineHeight.rounded(.up)
    )
  }

  // MARK: The genre tile (Library > Genres, Search's start page)

  /// The tiles' corner: the kit's genre tile corner.
  public static let genreTileCorner: CGFloat = CassetteKitTokens.Radius.genreTile
  /// The words' inset inside a tile and the gap between tiles: the kit tile's gap.
  public static let genreTilePadding: CGFloat = CassetteKitTokens.Space.md
  public static let genreTileGap: CGFloat = CassetteKitTokens.Component.Tile.gap
  /// The grid's side margin: the kit tile's page gutter.
  public static let genreTileGutter: CGFloat = CassetteKitTokens.Component.Tile.gutter
  /// A tile's height: the kit's genre tile (`Component.GenreTile.height`).
  public static let genreTileHeight: CGFloat = CassetteKitTokens.Component.GenreTile.height
  /// The record tipped into a tile's top-right corner: its side (`Component.GenreTile.record`).
  public static let genreTileRecord: CGFloat = CassetteKitTokens.Component.GenreTile.record

  /// Each tile's width when `columns` tiles share a row `width` wide inside the grid's gutters.
  public static func genreTileWidth(rowWidth width: CGFloat, columns: Int) -> CGFloat {
    let count = CGFloat(max(1, columns))
    return ((width - 2 * genreTileGutter - (count - 1) * genreTileGap) / count).rounded(.down)
  }
}
