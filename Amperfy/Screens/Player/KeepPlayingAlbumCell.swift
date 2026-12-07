//
//  KeepPlayingAlbumCell.swift
//  Amperfy
//
//  cassette (keep playing, founder 2026-11-02): the record that plays when the album on now
//  ends, as one card under THEN in the queue: its cover, its name, its artist in the
//  playing record's colour, and Swap for the next one down the list. A tap plays it now.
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

final class KeepPlayingAlbumCell: UITableViewCell {
  static let reuseIdentifier = "KeepPlayingAlbumCell"
  /// Round 7b: the card holds one of the kit's song rows (`CassetteThenCard`).
  static let rowHeight: CGFloat = CassetteThenCard.rowHeight

  var onSwap: (() -> ())?
  var onPlay: (() -> ())?

  private let cardView = UIView()
  private let artworkView = EntityImageView(
    frame: CGRect(x: 0, y: 0, width: CassetteRows.art, height: CassetteRows.art)
  )
  private let titleLabel = UILabel()
  private let artistLabel = UILabel()
  /// Swap: the kit's Chip.
  private let swapChip = CassetteChip(words: "Swap")
  private var displayedAlbumID: String?

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    backgroundColor = .clear
    contentView.backgroundColor = .clear
    selectionStyle = .none

    cardView.layer.cornerRadius = CassetteThenCard.corner
    cardView.layer.cornerCurve = .continuous
    contentView.addSubview(cardView)
    contentView.addSubview(artworkView)
    for label in [titleLabel, artistLabel] {
      label.numberOfLines = 1
      label.lineBreakMode = .byTruncatingTail
      label.adjustsFontForContentSizeCategory = false
      label.isUserInteractionEnabled = false
      contentView.addSubview(label)
    }
    swapChip.accessibilityLabel = "Swap for another record"
    swapChip.addTarget(self, action: #selector(swapPressed), for: .touchUpInside)
    contentView.addSubview(swapChip)
    contentView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(cardTapped)))
    cardView.cassetteOnAppearanceChange {
      $0.backgroundColor = UIColor.cassette(.textPrimary).withAlphaComponent(0.06)
    }
  }

  /// The card, and inside it the kit's song row as every list draws one (`CassetteThenCard`, read
  /// from `CassetteRows`): the 48 picture at the gutter, the name and its line after it, Swap where
  /// the row's figure ends.
  override func layoutSubviews() {
    super.layoutSubviews()
    let width = contentView.bounds.width
    cardView.frame = CassetteThenCard.card(width: width)
    let chip = swapChip.intrinsicContentSize
    let frames = CassetteThenCard.frames(width: width, swapWidth: chip.width)
    artworkView.frame = frames.art
    let words = CassetteRows.words(
      in: frames.words,
      titleLineHeight: UIFont.cassette(.rowTitle).lineHeight,
      lineHeight: artistLabel.isHidden ? nil : UIFont.cassette(.answerCompact).lineHeight
    )
    titleLabel.frame = words.title
    artistLabel.frame = words.line
    swapChip.frame = CGRect(
      x: frames.trailing.minX,
      y: frames.trailing.midY - chip.height / 2,
      width: chip.width,
      height: chip.height
    )
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func display(album: Album, artistColor: UIColor) {
    titleLabel.attributedText = NSAttributedString.cassette(
      album.name,
      .rowTitle,
      color: UIColor.cassette(.textPrimary)
    )
    let artist = album.artist?.name ?? ""
    artistLabel.attributedText = NSAttributedString.cassette(artist, .answerCompact, color: artistColor)
    artistLabel.isHidden = artist.isEmpty
    // Only a new record reloads the cover, so a queue refresh never blinks it.
    if album.id != displayedAlbumID {
      displayedAlbumID = album.id
      let setting = appDelegate.storage.settings.accounts.getSetting(album.account?.info).read
      artworkView.display(theme: setting.themePreference, container: album, cornerRadius: .small)
    }
    isAccessibilityElement = true
    accessibilityLabel = ["Then", album.name, artist].filter { !$0.isEmpty }.joined(separator: ", ")
    accessibilityTraits = .button
    accessibilityHint = "Plays it now"
    accessibilityCustomActions = [
      UIAccessibilityCustomAction(name: "Play it now") { [weak self] _ in
        self?.onPlay?()
        return true
      },
      UIAccessibilityCustomAction(name: "Swap for another record") { [weak self] _ in
        self?.onSwap?()
        return true
      },
    ]
  }

  override func accessibilityActivate() -> Bool {
    onPlay?()
    return true
  }

  @objc
  private func cardTapped() {
    onPlay?()
  }

  @objc
  private func swapPressed() {
    onSwap?()
  }
}
