//
//  ArtistRowCell.swift
//  Amperfy
//
//  Cassette fork, design wave 7 (round 7a, the rows): the artist row, the phone twin of the kit's
//  ArtistRows. Library > Artists, Albums in list style, a genre's artists and albums, Search's recent
//  finds and the playlist editor's library pickers. It replaces Amperfy's GenericTableCell and its xib.
//
//  The song row's sizes (`CassetteRows`, the kit's TrackRow): 76 tall, a 48 face in a circle with the
//  kit's ring (an artist is always a circle, D46), or a record's cover at the row corner, the name in
//  the rowTitle role and one line in the metadata role (an artist's is how many albums: "1 album",
//  "N albums"). A row that is not on the phone dims. The row's
//  menu is the list's long-press, its swipe actions the list's.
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

// MARK: - ArtistRowCell

@MainActor
final class ArtistRowCell: BasicTableCell {
  /// The kit's row height (76).
  static let rowHeight: CGFloat = CassetteRows.height

  let titleLabel = UILabel()
  let subtitleLabel = UILabel()
  let entityImage = EntityImageView(frame: CGRect(
    x: 0,
    y: 0,
    width: CassetteRows.art,
    height: CassetteRows.art
  ))

  private var container: PlayableContainable?
  /// Weak: a cell lives in its page, so a strong page here kept it in memory (BUG-447).
  private weak var rootView: UITableViewController?

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    build()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    build()
  }

  override var layoutMargins: UIEdgeInsets {
    get { UIEdgeInsets(top: 0, left: CassetteRows.gutter, bottom: 0, right: CassetteRows.gutter) }
    set {}
  }

  private func build() {
    selectionStyle = .none
    titleLabel.font = UIFont.cassette(.rowTitle)
    titleLabel.textColor = UIColor.cassette(.textPrimary)
    titleLabel.numberOfLines = 1
    titleLabel.lineBreakMode = .byTruncatingTail
    subtitleLabel.font = UIFont.cassette(.metadata)
    subtitleLabel.textColor = UIColor.cassette(.textSecondary)
    subtitleLabel.numberOfLines = 1
    subtitleLabel.lineBreakMode = .byTruncatingTail
    for label in [titleLabel, subtitleLabel] {
      label.adjustsFontForContentSizeCategory = false
      contentView.addSubview(label)
    }
    entityImage.isUserInteractionEnabled = false
    contentView.addSubview(entityImage)
    backgroundColor = UIColor.cassette(.surfaceBase)
    contentView.backgroundColor = UIColor.cassette(.surfaceBase)
    accessoryType = .none
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let frames = CassetteRows.frames(
      size: contentView.bounds.size,
      lead: entityImage.isHidden ? .none : .art,
      trailingWidth: 0,
      trailingInset: accessoryView == nil ? CassetteRows.gutter : CassetteRows.artGap
    )
    if !entityImage.isHidden { entityImage.frame = frames.art }
    let words = CassetteRows.words(
      in: frames.words,
      titleLineHeight: titleLabel.font.lineHeight,
      lineHeight: subtitleLabel.isHidden ? nil : subtitleLabel.font.lineHeight
    )
    titleLabel.frame = words.title
    subtitleLabel.frame = words.line
  }

  /// One row: `container` is an artist (a face in a circle) or a record (its cover), or, in Search's
  /// recent finds and the pickers, a genre or a podcast. `cassetteIsOwned` false dims it; nil is a list
  /// with no such filter.
  func display(
    container: PlayableContainable,
    rootView: UITableViewController,
    cassetteIsOwned: Bool? = nil
  ) {
    self.container = container
    self.rootView = rootView
    entityImage.isHidden = false
    entityImage.shape = container is Artist ? .circle : .rounded(.small)
    entityImage.display(
      theme: appDelegate.storage.settings.accounts.getSetting(container.account?.info).read
        .themePreference,
      container: container
    )
    titleLabel.text = container.name
    let line: String
    if let artist = container as? Artist {
      // An artist's line is how many albums they have, as the Android row says it: the server's
      // count when it gave one, else the albums here.
      let count = artist.remoteAlbumCount > 0 ? artist.remoteAlbumCount : artist.albumCount
      line = CassetteRows.albumCount(count) ?? ""
    } else {
      let info = container.info(
        for: container.account?.apiType.asServerApiType,
        details: DetailInfoType(type: .short, settings: appDelegate.storage.settings)
      )
      line = [container.subtitle ?? "", info]
        .filter { !$0.isEmpty }
        .joined(separator: " \(CommonString.oneMiddleDot) ")
    }
    subtitleLabel.text = line
    subtitleLabel.isHidden = line.isEmpty

    // Library filtering: in Server Mode the list shows the whole catalogue and what is not on the
    // phone dims (ink alphas only).
    let ownershipAlpha: CGFloat = (cassetteIsOwned == false) ? 0.6 : 1.0
    titleLabel.alpha = ownershipAlpha
    subtitleLabel.alpha = ownershipAlpha
    entityImage.alpha = ownershipAlpha
    setNeedsLayout()
  }
}
