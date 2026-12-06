//
//  PlaylistRowCell.swift
//  Amperfy
//
//  Cassette fork, design wave 7 (round 7a, the rows): the playlist row (no kit part yet; new). Library >
//  Playlists with the pinned "Saved songs" and the made-for-you playlists, Search's playlists, the playlist
//  editor's playlist picker and Add to playlist. It replaces Amperfy's PlaylistTableCell and its xib, the
//  pinned row's own drawing (SavedSongsPinnedRow) and the made-for-you list's SwiftUI rows.
//
//  The song row's sizes (`CassetteRows`, the kit's TrackRow): 76 tall, a 48 picture at the row corner,
//  the name in the rowTitle role and one line in the metadata role ("N songs"). "Saved songs" is this row
//  with the bookmark tile. In Add to playlist a playlist the song is already in carries the platform's
//  tick. The drawing is `PlaylistRowCell.Row`, so a table header or footer (the pinned row, the
//  made-for-you playlists) draws the same row the cells do.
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

import AmperfyKit
import UIKit

// MARK: - PlaylistRowCell

@MainActor
final class PlaylistRowCell: BasicTableCell {
  /// The kit's row height (76).
  static let rowHeight: CGFloat = CassetteRows.height

  let row = Row()

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    build()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    build()
  }

  override var layoutMargins: UIEdgeInsets {
    get { UIEdgeInsets(top: 0, left: CassetteRows.side, bottom: 0, right: CassetteRows.side) }
    set {}
  }

  private func build() {
    selectionStyle = .none
    // In a table the table takes the tap, the swipe and the long-press.
    row.isUserInteractionEnabled = false
    contentView.addSubview(row)
    backgroundColor = UIColor.cassette(.surfaceBase)
    contentView.backgroundColor = UIColor.cassette(.surfaceBase)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    row.trailingInset = accessoryView == nil && accessoryType == .none ? CassetteRows
      .side : CassetteRows.artGap
    row.frame = contentView.bounds
  }

  /// A playlist. `ticked` is Add to playlist's mark: true when the song is in this playlist already,
  /// false when it is not, nil in every other list (no mark).
  func display(playlist: Playlist, ticked: Bool? = nil) {
    row.show(playlist: playlist)
    // VoiceOver reads the cell, which carries the tick's state.
    row.isAccessibilityElement = false
    accessibilityLabel = row.accessibilityLabel
    accessoryView = nil
    if let ticked {
      accessoryType = ticked ? .checkmark : .none
      tintColor = UIColor.cassette(.textPrimary)
      accessibilityTraits = ticked ? [.button, .selected] : .button
    } else {
      accessoryType = .none
      accessibilityTraits = .button
    }
    setNeedsLayout()
  }

  // MARK: - Row

  /// The playlist row's drawing, for a cell or standing alone as a table's header or footer (then it is
  /// its own button).
  @MainActor
  final class Row: UIControl {
    /// What the picture slot shows.
    enum Picture {
      /// A playlist's own cover (the person's pick, else its preset).
      case playlist(Playlist)
      /// The pinned "Saved songs": the bookmark on the sunken paper.
      case saved
      /// A picture drawn elsewhere (a made-for-you playlist's), filling the slot.
      case view(UIView)
    }

    private let nameLabel = UILabel()
    private let infoLabel = UILabel()
    private let cover = EntityImageView(frame: CGRect(
      x: 0,
      y: 0,
      width: CassetteRows.art,
      height: CassetteRows.art
    ))
    private let tile = UIView()
    private let glyph = UIImageView(image: CassetteIcon.bookmarkFilled.uiImage(size: .prominent))
    private var customPicture: UIView?
    /// The room after the words: the side margin, or less when the platform's tick stands there.
    var trailingInset: CGFloat = CassetteRows.side {
      didSet { if trailingInset != oldValue { setNeedsLayout() } }
    }

    override init(frame: CGRect) {
      super.init(frame: frame)
      nameLabel.font = UIFont.cassette(.rowTitle)
      nameLabel.textColor = UIColor.cassette(.textPrimary)
      nameLabel.numberOfLines = 2
      nameLabel.lineBreakMode = .byTruncatingTail
      infoLabel.font = UIFont.cassette(.metadata)
      infoLabel.textColor = UIColor.cassette(.textSecondary)
      infoLabel.numberOfLines = 1
      infoLabel.lineBreakMode = .byTruncatingTail
      for label in [nameLabel, infoLabel] {
        label.adjustsFontForContentSizeCategory = false
        label.isUserInteractionEnabled = false
        addSubview(label)
      }
      cover.isUserInteractionEnabled = false
      addSubview(cover)
      tile.backgroundColor = UIColor.cassette(.surfaceSunken)
      tile.layer.cornerRadius = CornerRadius.small.asCGFloat
      tile.layer.cornerCurve = .continuous
      tile.isUserInteractionEnabled = false
      tile.isHidden = true
      glyph.tintColor = UIColor.cassette(.textPrimary)
      glyph.contentMode = .center
      tile.addSubview(glyph)
      addSubview(tile)
      isAccessibilityElement = true
      accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// A playlist of the person's own: its cover, its name, "N songs · length".
    func show(playlist: Playlist) {
      let info = playlist.info(
        for: playlist.account?.apiType.asServerApiType,
        details: DetailInfoType(type: .short, settings: appDelegate.storage.settings)
      )
      show(name: playlist.name, line: info, picture: .playlist(playlist))
    }

    /// Any playlist row: a name, its one line and a picture.
    func show(name: String, line: String?, picture: Picture) {
      nameLabel.text = name
      infoLabel.text = line
      infoLabel.isHidden = (line ?? "").isEmpty
      customPicture?.removeFromSuperview()
      customPicture = nil
      switch picture {
      case let .playlist(playlist):
        cover.isHidden = false
        tile.isHidden = true
        cover.display(
          theme: appDelegate.storage.settings.accounts.getSetting(playlist.account?.info).read
            .themePreference,
          container: playlist
        )
      case .saved:
        cover.isHidden = true
        tile.isHidden = false
      case let .view(view):
        cover.isHidden = true
        tile.isHidden = true
        view.isUserInteractionEnabled = false
        view.layer.cornerRadius = CornerRadius.small.asCGFloat
        view.layer.cornerCurve = .continuous
        view.clipsToBounds = true
        addSubview(view)
        customPicture = view
      }
      accessibilityLabel = [name, line ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let frames = CassetteRows.frames(
        size: bounds.size,
        lead: .art,
        trailingWidth: 0,
        trailingInset: trailingInset
      )
      cover.frame = frames.art
      tile.frame = frames.art
      glyph.frame = tile.bounds
      customPicture?.frame = frames.art
      let words = frames.words
      let nameHeight = min(
        nameLabel.sizeThatFits(CGSize(width: words.width, height: .greatestFiniteMagnitude)).height,
        (nameLabel.font.lineHeight * 2).rounded(.up)
      )
      let lineHeight = infoLabel.isHidden ? 0 : infoLabel.font.lineHeight.rounded(.up)
      let top = ((words.height - nameHeight - lineHeight) / 2).rounded()
      nameLabel.frame = CGRect(x: words.minX, y: top, width: words.width, height: nameHeight)
      infoLabel.frame = CGRect(
        x: words.minX,
        y: top + nameHeight,
        width: words.width,
        height: lineHeight
      )
    }

    override var isHighlighted: Bool {
      didSet { backgroundColor = isHighlighted ? UIColor.cassette(.surfaceSunken) : .clear }
    }
  }
}
