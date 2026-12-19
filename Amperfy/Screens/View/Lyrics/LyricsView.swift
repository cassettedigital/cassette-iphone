//
//  LyricsView.swift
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
import CoreMedia
import Foundation
import UIKit

class LyricsView: UITableView, UITableViewDataSource, UITableViewDelegate {
  private var lyrics: StructuredLyrics? = nil
  private var lyricModels: [LyricTableCellModel] = []
  private var lastIndex: Int?
  // cassette (round 2): lines sit as close as Android's (24 on a 29 line), a little air for a tap to seek
  private var lineSpacing: CGFloat = 6
  private var hasLastLyricsLineAlreadyDisplayedOnce = false
  private var scrollAnimation = true
  /// cassette (the founder, 2026-12-18, round 2): the words follow the song until the person scrolls them
  /// away; then the follow key comes out (the player draws it) and a tap on it brings them back.
  private(set) var following = true {
    didSet { if following != oldValue { onFollowingChanged?(following) } }
  }

  public var onLyricSelected: ((LyricsLine) -> ())?
  public var onFollowingChanged: ((Bool) -> ())?
  /// cassette (the founder, 2026-12-19): a pull down past the first line puts the cover back.
  public var onPulledPastTop: (() -> ())?
  /// How far past the first line a pull has to go, about a line and a half.
  private static let pullToClose: CGFloat = 64
  /// Where the words start from the left, the cover's own edge (the player sets it).
  public var textInset: CGFloat = BasicTableCell.margin.right {
    didSet {
      guard textInset != oldValue else { return }
      LyricTableCell.textInset = textInset
      reloadData()
    }
  }

  override init(frame: CGRect, style: UITableView.Style) {
    super.init(frame: frame, style: style)
    commonInit()
  }

  public required init?(coder aDecoder: NSCoder) {
    super.init(coder: aDecoder)
    commonInit()
  }

  private func commonInit() {
    register(LyricTableCell.self, forCellReuseIdentifier: LyricTableCell.typeName)

    separatorStyle = .none
    clipsToBounds = true

    dataSource = self
    delegate = self
    allowsSelection = true

    backgroundColor = .clear
    // short words still pull, so the pull stays with the words and not the player's sheet
    alwaysBounceVertical = true
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    reloadInsets()

    layer.mask = visibilityMask()
    layer.masksToBounds = true
  }

  /// The words fade at the top and bottom edges over 48, Android's fading edge, and only where more words
  /// are past that edge: plain words opened at their first line show it whole.
  private static let fadeLength: CGFloat = 48

  private func visibilityMask() -> CAGradientLayer {
    let mask = CAGradientLayer()
    mask.frame = bounds
    // the mask moves with the content, so it is laid in the visible room
    mask.frame.origin = CGPoint(x: 0, y: contentOffset.y)
    let height = max(bounds.height, 1)
    let above = contentOffset.y + adjustedContentInset.top
    let below = contentSize.height + adjustedContentInset.bottom - (contentOffset.y + bounds.height)
    let top = min(Self.fadeLength, max(0, above)) / height
    let bottom = min(Self.fadeLength, max(0, below)) / height
    mask.colors = [
      UIColor.white.withAlphaComponent(top > 0 ? 0 : 1).cgColor,
      UIColor.white.cgColor,
      UIColor.white.cgColor,
      UIColor.white.withAlphaComponent(bottom > 0 ? 0 : 1).cgColor,
    ]
    mask.locations = [0, NSNumber(value: Double(top)), NSNumber(value: Double(1 - bottom)), 1]
    return mask
  }

  public func scrollViewDidScroll(_ scrollView: UIScrollView) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.mask = visibilityMask()
    CATransaction.commit()
  }

  public func display(lyrics: StructuredLyrics, scrollAnimation: Bool) {
    self.lyrics = lyrics
    self.scrollAnimation = scrollAnimation
    reloadViewModels()
  }

  public func highlightAllLyrics() {
    lyricModels.forEach { $0.isActiveLine = true }
  }

  public func clear() {
    lyrics = nil
    reloadViewModels()
  }

  public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    lyricModels.count
  }

  public func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
    guard let model = lyricModels.object(at: indexPath.row) else { return 0.0 }
    return lineSpacing + model.calcHeight(containerWidth: bounds.width)
  }

  public func tableView(
    _ tableView: UITableView,
    estimatedHeightForRowAt indexPath: IndexPath
  )
    -> CGFloat {
    guard let model = lyricModels.object(at: indexPath.row) else { return 0.0 }
    return lineSpacing + model.calcHeight(containerWidth: bounds.width)
  }

  public func tableView(
    _ tableView: UITableView,
    cellForRowAt indexPath: IndexPath
  )
    -> UITableViewCell {
    let cell = dequeueReusableCell(
      withIdentifier: LyricTableCell.typeName,
      for: indexPath
    ) as! LyricTableCell
    if let model = lyricModels.object(at: indexPath.row) {
      cell.display(model: model)
    }
    return cell
  }

  public func tableView(
    _ tableView: UITableView,
    shouldHighlightRowAt indexPath: IndexPath
  )
    -> Bool {
    guard lyrics?.synced == true,
          let model = lyricModels.object(at: indexPath.row),
          model.lyric?.start != nil
    else { return false }
    return true
  }

  public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    guard lyrics?.synced == true,
          let model = lyricModels.object(at: indexPath.row),
          let lyric = model.lyric,
          lyric.start != nil
    else { return }
    following = true
    onLyricSelected?(lyric)
  }

  public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
    if lyrics?.synced == true { following = false }
  }

  public func scrollViewWillEndDragging(
    _ scrollView: UIScrollView,
    withVelocity velocity: CGPoint,
    targetContentOffset: UnsafeMutablePointer<CGPoint>
  ) {
    let pulled = -(scrollView.contentOffset.y + scrollView.adjustedContentInset.top)
    if pulled > Self.pullToClose { onPulledPastTop?() }
  }

  /// The follow key: back to the line being sung, and following again.
  public func follow() {
    following = true
    guard let lastIndex, lyricModels.indices.contains(lastIndex) else { return }
    scrollToRow(at: IndexPath(row: lastIndex, section: 0), at: .middle, animated: scrollAnimation)
  }

  private func reloadViewModels() {
    lyricModels.removeAll()
    lastIndex = nil
    hasLastLyricsLineAlreadyDisplayedOnce = false
    following = true
    reloadInsets()

    guard let lyrics = lyrics else {
      reloadData()
      return
    }

    for lyric in lyrics.line {
      let model = LyricTableCellModel(lyric: lyric, plain: !lyrics.synced)
      lyricModels.append(model)
    }
    reloadData()
    // plain words open at their first line (round 2); timed ones go to the line being sung
    if !lyrics.synced {
      layoutIfNeeded()
      setContentOffset(CGPoint(x: 0, y: -adjustedContentInset.top), animated: false)
    }
  }

  /// Timed words keep the sung line in the middle of the room; plain ones start at its top.
  func reloadInsets() {
    let middle = lyrics?.synced == false ? 0 : frame.height / 2
    contentInset = UIEdgeInsets(
      top: middle,
      left: 0,
      bottom: lyrics?.synced == false ? 0 : frame.height / 2,
      right: 0
    )
  }

  func scroll(toTime time: CMTime) {
    guard let lyrics = lyrics,
          !lyricModels.isEmpty,
          lyrics.synced // if the lyrics are not synced -> only display
    else { return }

    let isAutoScrollAllowed = following

    guard let indexOfNextLine = lyrics.line.firstIndex(where: { $0.startTime >= time }) else {
      if !hasLastLyricsLineAlreadyDisplayedOnce {
        if isAutoScrollAllowed {
          scrollToRow(
            at: IndexPath(row: lyricModels.count - 1, section: 0),
            at: .middle,
            animated: scrollAnimation
          )
          hasLastLyricsLineAlreadyDisplayedOnce = true
        }
      }
      if let lastIndex = lastIndex,
         let lastIndexModel = lyricModels.object(at: lastIndex) {
        lastIndexModel.isActiveLine = false
        reconfigureRows(at: [IndexPath(row: lastIndex, section: 0)])
      }
      lastIndex = nil
      return
    }

    var prevIndex: Int?
    hasLastLyricsLineAlreadyDisplayedOnce = false
    let indexOfCurrentLine = max(indexOfNextLine - 1, 0)
    if let lastIndex = lastIndex,
       let lastIndexModel = lyricModels.object(at: lastIndex) {
      lastIndexModel.isActiveLine = false
      prevIndex = lastIndex
    }
    lastIndex = indexOfCurrentLine
    let curIndexModel = lyricModels.object(at: indexOfCurrentLine)
    curIndexModel?.isActiveLine = true

    if prevIndex != indexOfCurrentLine {
      if curIndexModel != nil {
        reconfigureRows(at: [IndexPath(row: indexOfCurrentLine, section: 0)])
      }
      if let prevIndex = prevIndex, lyricModels.object(at: prevIndex) != nil {
        reconfigureRows(at: [IndexPath(row: prevIndex, section: 0)])
      }
    }
    if isAutoScrollAllowed {
      scrollToRow(
        at: IndexPath(row: indexOfCurrentLine, section: 0),
        at: .middle,
        animated: scrollAnimation
      )
    }
  }
}
