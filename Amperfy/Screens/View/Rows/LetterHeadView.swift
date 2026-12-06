//
//  LetterHeadView.swift
//  Amperfy
//
//  Cassette fork, design wave 7 (round 7a, the rows): one letter head for every Library list (no kit part
//  yet; it is the heading's group level). A table list's section head (a letter, "5 Stars", a year) and
//  the Albums grid's letter are both a GroupLabelView. It replaces the table header restyle (Apple's
//  header view in the section label) and the grid's own 22pt letter (CommonCollectionSectionHeader).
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

// MARK: - LetterHeadView

/// A table list's section head.
@MainActor
final class LetterHeadView: UITableViewHeaderFooterView {
  static let reuseIdentifier = "LetterHeadView"
  /// The group label's height.
  static var height: CGFloat { GroupLabelView.height }

  let label = GroupLabelView()

  override init(reuseIdentifier: String?) {
    super.init(reuseIdentifier: reuseIdentifier)
    var background = UIBackgroundConfiguration.clear()
    background.backgroundColor = .clear
    backgroundConfiguration = background
    contentView.addSubview(label)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  func show(_ title: String) {
    label.text = title
  }

  /// The table also hands its section title to the platform's own label; the group label draws it,
  /// so that one stays empty.
  override func updateConfiguration(using state: UIViewConfigurationState) {
    contentConfiguration = nil
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    textLabel?.isHidden = true
    detailTextLabel?.isHidden = true
    label.frame = contentView.bounds
    contentView.bringSubviewToFront(label)
  }

  // MARK: - InGrid

  /// The Albums grid's section head: the count line over the first section ("20 ALBUMS"), then the
  /// letter as a GroupLabelView. Both start at the grid's own gutter, over the first column of tiles.
  @MainActor
  final class InGrid: UICollectionReusableView {
    static let reuseIdentifier = "LetterHeadView.InGrid"
    /// The count line (phone-taste `.libCount`): the kit's medium step above it, one line of the meta role.
    private static let countTop: CGFloat = CassetteKitTokens.Space.md
    private static var countLineHeight: CGFloat { UIFont.cassette(.meta).lineHeight.rounded(.up) }
    private static var countBlockHeight: CGFloat { countTop + countLineHeight }

    /// The head's height for what it shows; zero when it shows nothing.
    static func height(showsCount: Bool, showsTitle: Bool) -> CGFloat {
      switch (showsCount, showsTitle) {
      case (true, true): return countBlockHeight + GroupLabelView.height
      case (true, false): return countBlockHeight + CassetteKitTokens.Component.Tile.gap
      case (false, true): return GroupLabelView.height
      case (false, false): return 0
      }
    }

    private let countLabel = UILabel()
    private let label = GroupLabelView()
    private var leadingInset: CGFloat = CassetteKitTokens.Component.Tile.gutter

    override init(frame: CGRect) {
      super.init(frame: frame)
      countLabel.numberOfLines = 1
      countLabel.isHidden = true
      addSubview(countLabel)
      addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// `leadingInset` is the grid's left inset, so the count line and the letter stand over the first
    /// column of tiles on every device.
    func display(title: String?, count: String? = nil, leadingInset: CGFloat) {
      self.leadingInset = leadingInset
      label.leadingInset = leadingInset
      label.text = title
      label.isHidden = (title == nil)
      if let count {
        countLabel.attributedText = NSAttributedString.cassette(
          count,
          .meta,
          color: .cassette(.textSecondary)
        )
        countLabel.accessibilityLabel = count
      } else {
        countLabel.attributedText = nil
        countLabel.accessibilityLabel = nil
      }
      countLabel.isHidden = (count == nil)
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let countHeight = countLabel.isHidden ? 0 : Self.countBlockHeight
      countLabel.frame = CGRect(
        x: leadingInset,
        y: Self.countTop,
        width: max(0, bounds.width - 2 * leadingInset),
        height: Self.countLineHeight
      )
      label.frame = CGRect(x: 0, y: countHeight, width: bounds.width, height: GroupLabelView.height)
    }
  }
}
