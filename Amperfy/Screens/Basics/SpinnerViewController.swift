//
//  SpinnerViewController.swift
//  Amperfy
//
//  Created by Maximilian Bauer on 25.02.21.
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
import Foundation
import UIKit

class SpinnerViewController: UIViewController {
  private var spinner = UIActivityIndicatorView(style: .large)
  private var isDisplayed = false

  override func loadView() {
    view = UIView()

    // cassette Patch 033: drop UIColor.quaternarySystemFill (the iOS
    // dark-mode fill which composites to a cool blue-grey on top of the
    // warm Cassette palette). Use bg2 so the spinner overlay sits on the
    // same neutral grey family as the rest of the chrome.
    if #available(iOS 13.0, *) {
      view.backgroundColor = UIColor.cassette(.surfaceRaised)
      spinner.color = UIColor.placeholderText
    } else {
      view.backgroundColor = UIColor(white: 0.9, alpha: 1.0)
    }

    spinner.translatesAutoresizingMaskIntoConstraints = false
    spinner.startAnimating()
    view.addSubview(spinner)

    spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor).isActive = true

    NSLayoutConstraint(
      item: view!,
      attribute: .centerY,
      relatedBy: .equal,
      toItem: spinner,
      attribute: .centerY,
      multiplier: 1.0,
      constant: 200
    ).isActive = true
  }

  func display(on hostVC: UIViewController) {
    if !isDisplayed {
      hostVC.addChild(self)
      view.frame = hostVC.view.frame
      hostVC.view.addSubview(view)
      didMove(toParent: hostVC)
      isDisplayed = true
    }
  }

  func hide() {
    if isDisplayed {
      willMove(toParent: nil)
      view.removeFromSuperview()
      removeFromParent()
      isDisplayed = false
    }
  }
}

// MARK: - CassettePictureBusyView

/// The kit's PictureBusy (packages/cassette-kit/src/PictureChoice.tsx, choice.module.css `.busy`) on the
/// iPhone: a picture still on its way, shown over the picture itself. A soft shade over the whole picture,
/// and in its middle a round of deep glass (at most 72, 46% of the picture) with a 1 rim, holding the
/// loading mark (a three-quarter ring, 54% of the round, the kit's `loading` glyph) turning once each
/// `glide` (900 ms on its 0.65 0 0.35 1 curve). Under Reduce Motion the mark stands still. The colours are
/// the website's `--over-*`, the same on both papers; Android draws the same (CassettePictureBusy.kt).
///
/// First caller: the player's cover while the computer finds a song's lyrics (the founder, 2026-12-18,
/// board #1840). Place it over the picture with the picture's frame and corner radius.
final class CassettePictureBusyView: UIView {
  private let face = UIView()
  private let mark = CAShapeLayer()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    isAccessibilityElement = false
    clipsToBounds = true
    backgroundColor = UIColor(red: 10 / 255, green: 8 / 255, blue: 6 / 255, alpha: 0.16)
    face.backgroundColor = UIColor(red: 18 / 255, green: 15 / 255, blue: 12 / 255, alpha: 0.74)
    face.layer.borderWidth = 1
    face.layer.borderColor = UIColor.white.withAlphaComponent(0.2).cgColor
    face.layer.shadowColor = UIColor.black.cgColor
    face.layer.shadowOpacity = 0.22
    face.layer.shadowOffset = CGSize(width: 0, height: 4)
    face.layer.shadowRadius = 7
    addSubview(face)
    mark.fillColor = UIColor.clear.cgColor
    mark.strokeColor = UIColor.white.cgColor
    mark.lineCap = .round
    face.layer.addSublayer(mark)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    let side = min(72, 0.46 * min(bounds.width, bounds.height))
    face.frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
    face.layer.cornerRadius = side / 2
    // the kit's loading glyph in a room of 24: a ring of 8.5 drawn with a 2 line, from the top round to the right
    let unit = side * 0.54 / 24
    mark.frame = face.bounds
    mark.lineWidth = 2 * unit
    mark.path = UIBezierPath(
      arcCenter: CGPoint(x: side / 2, y: side / 2), radius: 8.5 * unit,
      startAngle: -.pi / 2, endAngle: 0, clockwise: false
    ).cgPath
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    turn()
  }

  override var isHidden: Bool {
    didSet { turn() }
  }

  private func turn() {
    mark.removeAnimation(forKey: "turn")
    guard window != nil, !isHidden, !UIAccessibility.isReduceMotionEnabled else { return }
    let spin = CABasicAnimation(keyPath: "transform.rotation.z")
    spin.fromValue = 0
    spin.toValue = 2 * Double.pi
    spin.duration = 0.9
    spin.timingFunction = CAMediaTimingFunction(controlPoints: 0.65, 0, 0.35, 1)
    spin.repeatCount = .infinity
    mark.add(spin, forKey: "turn")
  }
}
