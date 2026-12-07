//
//  SeekableTimeSlider.swift
//  Amperfy
//
//  Created by Jerome Gangneux for Amperfy on 2026-03-02.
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

/// The player's time line. Round 7b: with `kitTrack` set, it is drawn as the kit's Scrubber (Now
/// Playing, `Scrubber.track`) or the mini player's line (`MiniScrubber.track`): a hairline ground, the
/// played part in the record's colour, round ends, no thumb, ever. While a finger holds it the line
/// thickens in place (`CassetteScrubber.heldScale`), so the times under it never move. The platform's
/// slider still does the work (its value, its tracking, the pointer seeking below); with no
/// `kitTrack` (the Mac's bar) it draws as it always did.
class SeekableTimeSlider: UISlider {
  static let hitAreaExpansion: CGFloat = CassetteScrubber.hitExtra

  /// The line's thickness, or nil for the platform's own drawing.
  var kitTrack: CGFloat? {
    didSet { applyKitLook() }
  }

  private let line = UIView()
  private let ground = UIView()
  private let played = UIView()
  private var playedColor: UIColor = UIColor.cassette(.textPrimary)
  private var groundColor: UIColor = UIColor.cassette(.hairline)

  /// The played part's colour. With the kit's line, the platform's own track stays clear.
  override var minimumTrackTintColor: UIColor? {
    get { kitTrack == nil ? super.minimumTrackTintColor : playedColor }
    set {
      if kitTrack == nil {
        super.minimumTrackTintColor = newValue
      } else {
        playedColor = newValue ?? playedColor
        played.backgroundColor = playedColor
      }
    }
  }

  /// The ground's colour.
  override var maximumTrackTintColor: UIColor? {
    get { kitTrack == nil ? super.maximumTrackTintColor : groundColor }
    set {
      if kitTrack == nil {
        super.maximumTrackTintColor = newValue
      } else {
        groundColor = newValue ?? groundColor
        ground.backgroundColor = groundColor
      }
    }
  }

  override var value: Float {
    didSet { if kitTrack != nil { setNeedsLayout() } }
  }

  override func setValue(_ value: Float, animated: Bool) {
    super.setValue(value, animated: animated)
    if kitTrack != nil { setNeedsLayout() }
  }

  private func applyKitLook() {
    guard let kitTrack else {
      line.removeFromSuperview()
      return
    }
    super.minimumTrackTintColor = .clear
    super.maximumTrackTintColor = .clear
    setThumbImage(UIImage(), for: .normal)
    line.isUserInteractionEnabled = false
    line.clipsToBounds = true
    line.layer.cornerRadius = kitTrack / 2
    ground.backgroundColor = groundColor
    played.backgroundColor = playedColor
    if line.superview == nil {
      line.addSubview(ground)
      line.addSubview(played)
      addSubview(line)
    }
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let kitTrack else { return }
    bringSubviewToFront(line)
    let frame = CassetteScrubber.line(in: bounds, track: kitTrack)
    line.transform = .identity
    line.frame = frame
    ground.frame = line.bounds
    let span = maximumValue - minimumValue
    let fraction = span > 0 ? CGFloat(max(0, min(1, (value - minimumValue) / span))) : 0
    played.frame = CGRect(x: 0, y: 0, width: line.bounds.width * fraction, height: line.bounds.height)
    line.transform = isTracking
      ? CGAffineTransform(scaleX: 1, y: CassetteScrubber.heldScale)
      : .identity
  }

  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    let begins = super.beginTracking(touch, with: event)
    if kitTrack != nil { setNeedsLayout() }
    return begins
  }

  override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    let continues = super.continueTracking(touch, with: event)
    if kitTrack != nil { layoutIfNeeded(); setNeedsLayout() }
    return continues
  }

  override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
    super.endTracking(touch, with: event)
    if kitTrack != nil { setNeedsLayout() }
  }

  override func cancelTracking(with event: UIEvent?) {
    super.cancelTracking(with: event)
    if kitTrack != nil { setNeedsLayout() }
  }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    let expandedBounds = bounds.insetBy(dx: 0, dy: -Self.hitAreaExpansion)
    return expandedBounds.contains(point)
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let touch = touches.first, isPointerSeekAllowed(touch) else {
      super.touchesBegan(touches, with: event)
      return
    }
    let location = touch.location(in: self)
    if let value = valueFromLocation(location) {
      self.value = value
      sendActions(for: .valueChanged)
    }
    super.touchesBegan(touches, with: event)
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let touch = touches.first, isPointerSeekAllowed(touch) else {
      super.touchesMoved(touches, with: event)
      return
    }
    // For pointer/mouse: suppress drag seeking and UISlider's continuous drag behavior.
    _ = touch
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let touch = touches.first, isPointerSeekAllowed(touch) else {
      super.touchesEnded(touches, with: event)
      return
    }
    _ = touch
    super.touchesEnded(touches, with: event)
  }

  private func valueFromLocation(_ location: CGPoint) -> Float? {
    guard bounds.width > 0 else { return nil }
    let fraction = max(0, min(1, location.x / bounds.width))
    return minimumValue + Float(fraction) * (maximumValue - minimumValue)
  }

  private func isPointerSeekAllowed(_ touch: UITouch) -> Bool {
    #if targetEnvironment(macCatalyst)
      return true
    #else
      return touch.type == .indirectPointer
    #endif
  }
}
