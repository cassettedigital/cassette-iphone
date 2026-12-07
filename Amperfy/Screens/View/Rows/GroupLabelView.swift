//
//  GroupLabelView.swift
//  Amperfy
//
//  Cassette fork, design wave 7 (round 7a, the rows): the heading's group level, the phone twin of the
//  kit's SectionHead group level (the groupLabel role). One line in the phones' sectionLabel role (Barlow
//  Condensed bold 13, tracked capitals, the secondary ink) at the rows' side inset, with the heading's own
//  air above and below (`CassetteRows.groupLabel*`, read from `Component.Heading`). An album's DISC 2 is
//  this view; every Library list's letter is this view inside LetterHeadView. It replaces
//  AlbumDetailVC's hand-placed disc label.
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

// MARK: - GroupLabelView

@MainActor
final class GroupLabelView: UIView {
  /// The label's one line in the sectionLabel role.
  static var lineHeight: CGFloat { UIFont.cassette(.sectionLabel).lineHeight }
  /// The whole group label: the heading's air above, the line, the heading's air below.
  static var height: CGFloat { CassetteRows.groupLabelHeight(lineHeight: lineHeight) }

  private let label = UILabel()

  /// Where the line starts: the heading's side (where the rows' pictures start too), or a grid's own
  /// gutter so it stands over the tiles.
  var leadingInset: CGFloat = CassetteRows.groupLabelInset {
    didSet { if leadingInset != oldValue { setNeedsLayout() } }
  }

  /// The words, set in capitals.
  var text: String? {
    didSet { paint() }
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    label.numberOfLines = 1
    label.lineBreakMode = .byTruncatingTail
    label.adjustsFontForContentSizeCategory = false
    label.accessibilityTraits = .header
    addSubview(label)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  private func paint() {
    guard let text, !text.isEmpty else {
      label.attributedText = nil
      label.accessibilityLabel = nil
      return
    }
    label.attributedText = NSAttributedString.cassette(
      text,
      .sectionLabel,
      color: .cassette(.textSecondary),
      uppercase: true
    )
    label.accessibilityLabel = text
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    label.frame = CassetteRows.groupLabelLine(
      width: bounds.width,
      lineHeight: Self.lineHeight,
      inset: leadingInset
    )
  }
}
