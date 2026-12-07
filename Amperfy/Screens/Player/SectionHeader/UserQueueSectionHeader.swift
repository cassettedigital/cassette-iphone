//
//  UserQueueSectionHeader.swift
//  Amperfy
//
//  Created by Maximilian Bauer on 22.11.21.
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
import MarqueeLabel
import UIKit

class UserQueueSectionHeader: UIView {
  @IBOutlet
  weak var nameLabel: MarqueeLabel!
  @IBOutlet
  weak var rightButton: UIButton!

  static let frameHeight: CGFloat = 28.0 + margin.top + margin.bottom
  static let margin = UIEdgeInsets(
    top: 8,
    left: UIView.defaultMarginX,
    bottom: 8,
    right: UIView.defaultMarginX
  )

  private var buttonPressAction: (() -> ())?

  /// Round 7b: in the player sheet the head is the heading's group level (round 7a's group label,
  /// at `Heading.side`, the kit's air above and below), with CLEAR a bare key at its end. The Mac's
  /// queue (QueueVC), which shares this nib, keeps the nib's label and margins.
  private var isInSheet = false
  private let groupLabel = GroupLabelView()
  /// The sheet's head height: the group label's.
  static var sheetFrameHeight: CGFloat { GroupLabelView.height }

  /// The sheet's head: the group label, CLEAR at its end on the label's line.
  func useSheetHead() {
    guard !isInSheet else { return }
    isInSheet = true
    nameLabel.isHidden = true
    groupLabel.translatesAutoresizingMaskIntoConstraints = false
    insertSubview(groupLabel, at: 0)
    for constraint in constraints where constraint.firstItem === rightButton || constraint.secondItem === rightButton {
      constraint.isActive = false
    }
    rightButton.translatesAutoresizingMaskIntoConstraints = false
    let line = CassetteRows.groupLabelTop + GroupLabelView.lineHeight.rounded(.up) / 2
    NSLayoutConstraint.activate([
      groupLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
      groupLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
      groupLabel.topAnchor.constraint(equalTo: topAnchor),
      groupLabel.heightAnchor.constraint(equalToConstant: GroupLabelView.height),
      rightButton.trailingAnchor.constraint(
        equalTo: trailingAnchor,
        constant: -CassetteHeading.sideInset
      ),
      rightButton.centerYAnchor.constraint(equalTo: topAnchor, constant: line),
    ])
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
  }

  required init?(coder aDecoder: NSCoder) {
    super.init(coder: aDecoder)
    self.layoutMargins = Self.margin
  }

  func hide() {
    nameLabel.text = ""
    nameLabel.isHidden = true
    groupLabel.text = nil
    rightButton.isHidden = true
    rightButton.isEnabled = false
  }

  func display(name: String, buttonPressAction: @escaping (() -> ())) {
    nameLabel.text = name.uppercased()
    nameLabel.isHidden = isInSheet
    groupLabel.text = isInSheet ? name : nil
    nameLabel.applyAmperfyStyle()
    applyCassetteType()
    rightButton.isHidden = false
    rightButton.isEnabled = true
    self.buttonPressAction = buttonPressAction
  }

  /// cassette (BUG-418): section-label type for the queue name, and the XIB's
  /// gray system "Clear" button becomes a bare ink2 label in the same face.
  private func applyCassetteType() {
    nameLabel.font = UIFont.cassette(.sectionLabel)
    nameLabel.textColor = UIColor.cassette(.textSecondary)
    var clear = UIButton.Configuration.cassetteBare()
    var attributes = AttributeContainer()
    attributes.font = UIFont.cassette(.sectionLabel)
    attributes.foregroundColor = UIColor.cassette(.textSecondary)
    clear.attributedTitle = AttributedString("CLEAR", attributes: attributes)
    clear.contentInsets = NSDirectionalEdgeInsets(
      top: 6,
      leading: CassetteKitTokens.Space.sm,
      bottom: 6,
      trailing: 0
    )
    rightButton.configuration = clear
    rightButton.tintColor = UIColor.cassette(.textSecondary)
  }

  override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
    super.traitCollectionDidChange(previousTraitCollection)
    if !nameLabel.isHidden { applyCassetteType() }
  }

  @IBAction
  func rightButtonPressed(_ sender: Any) {
    if let buttonAction = buttonPressAction {
      buttonAction()
    }
  }
}
