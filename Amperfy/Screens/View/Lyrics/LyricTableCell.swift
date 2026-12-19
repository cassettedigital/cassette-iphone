//
//  LyricTableCell.swift
//  Amperfy
//
//  Created by Maximilian Bauer on 17.06.24.
//  Copyright (c) 2021 Maximilian Bauer. All rights reserved.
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
import CoreData
import UIKit

// MARK: - LyricTableCellModel

@MainActor
class LyricTableCellModel {
  var lyric: LyricsLine? {
    didSet {
      cell?.refresh()
    }
  }

  var isActiveLine = false {
    didSet {
      cell?.refresh()
    }
  }

  private var attributedString: NSAttributedString?
  private var highlightedAttributedString: NSAttributedString?

  internal weak var cell: LyricTableCell?

  var displayString: NSAttributedString? {
    if isActiveLine {
      return highlightedAttributedString
    } else {
      return attributedString
    }
  }

  /// cassette (the founder, 2026-12-18, round 2, board #1840): one lyrics screen on both phones, Android's
  /// swiped view. Every line in the condensed face at 24, bold, set from the left; the line being sung in
  /// the first ink, the rest in the second, so they read on both papers; plain words all in the first ink.
  /// A blank line between verses keeps one line's room.
  static let face = UIFont.cassetteDisplay(size: 24, weight: .bold)

  init(lyric: LyricsLine, plain: Bool = false) {
    self.lyric = lyric
    self.isActiveLine = false
    let room = NSMutableParagraphStyle()
    room.alignment = .natural
    let shown = lyric.value.isEmpty ? " " : lyric.value
    self.attributedString = NSAttributedString(
      string: shown,
      attributes:
      [
        .font: Self.face,
        .foregroundColor: UIColor.cassette(plain ? .textPrimary : .textSecondary),
        .paragraphStyle: room,
      ]
    )
    self.highlightedAttributedString = NSAttributedString(
      string: shown,
      attributes:
      [
        .font: Self.face,
        .foregroundColor: UIColor.cassette(.textPrimary),
        .paragraphStyle: room,
      ]
    )
  }

  public func calcHeight(containerWidth: CGFloat) -> CGFloat {
    let boundingSize = CGSize(
      width: LyricTableCell.adjustContainerWidthForMargins(containerWidth: containerWidth),
      height: 9_999
    )
    if isActiveLine {
      return highlightedAttributedString?.boundingRect(
        with: boundingSize,
        options: .usesLineFragmentOrigin,
        context: nil
      ).height ?? 0
    } else {
      return attributedString?.boundingRect(
        with: boundingSize,
        options: .usesLineFragmentOrigin,
        context: nil
      ).height ?? 0
    }
  }
}

// MARK: - LyricTableCell

class LyricTableCell: UITableViewCell {
  private weak var viewModel: LyricTableCellModel? = nil

  private var lyricLabel: UILabel!
  override var layoutMargins: UIEdgeInsets { get { BasicTableCell.margin } set {} }

  /// The words start where the cover starts (LyricsView.textInset), as on Android.
  static var textInset: CGFloat = BasicTableCell.margin.right

  static func adjustContainerWidthForMargins(containerWidth: CGFloat) -> CGFloat {
    containerWidth - (2 * textInset)
  }

  public override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    commonInit()
  }

  required init?(coder aDecoder: NSCoder) {
    super.init(coder: aDecoder)
    commonInit()
  }

  private func commonInit() {
    lyricLabel = UILabel(frame: CGRect(
      x: Self.textInset,
      y: 0,
      width: bounds.width - (2 * Self.textInset),
      height: bounds.height
    ))
    lyricLabel.textAlignment = .natural
    lyricLabel.lineBreakMode = .byWordWrapping
    lyricLabel.numberOfLines = 5
    selectionStyle = .none
    contentView.addSubview(lyricLabel)
    backgroundColor = .clear
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    lyricLabel.frame = CGRect(
      x: Self.textInset,
      y: 0,
      width: bounds.width - (2 * Self.textInset),
      height: bounds.height
    )
  }

  func display(model: LyricTableCellModel) {
    viewModel = model
    model.cell = self
    refresh()
  }

  func refresh() {
    guard let model = viewModel else { return }
    lyricLabel.attributedText = model.displayString
    lyricLabel.sizeThatFits(CGSize(width: bounds.width, height: bounds.height))
  }
}
