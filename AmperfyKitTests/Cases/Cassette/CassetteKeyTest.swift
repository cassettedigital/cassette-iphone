//
//  CassetteKeyTest.swift
//  AmperfyKitTests
//
//  Cassette fork, round 1204: a key is always as wide as its widest state, so nothing beside it
//  moves when its state changes (the founder, 2026-12-04: "we should have them reach their maximum
//  state size so they're not constantly bouncing in size on interactions"), and a phone's record
//  head shares its row as equal parts. These fail when a key's width changes between its states.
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

@testable import AmperfyKit
import UIKit
import XCTest

@MainActor
class CassetteKeyTest: XCTestCase {
  /// The keys whose words change with their state today: a record's play key (Resume while paused
  /// on it, board #1360), a station's, and a station's Save.
  private let stateSets: [[CassetteKeyFace]] = [
    [CassetteKeyFace("Play", .play), CassetteKeyFace("Pause", .pause), CassetteKeyFace("Resume", .play)],
    [CassetteKeyFace("Tune in", .play), CassetteKeyFace("Stop", .stop)],
    [CassetteKeyFace("Save", .bookmark), CassetteKeyFace("Saved", .bookmarkFilled)],
  ]

  private func width(of key: CassetteKeyButton, showing face: CassetteKeyFace) -> CGFloat {
    key.setWords(face.words, icon: face.icon)
    return key.intrinsicContentSize.width
  }

  func testAKeyHoldsItsWidthInEveryState() {
    for faces in stateSets {
      for look in [CassetteKeyLook.fill, .line] {
        for start in faces {
          let key = CassetteKey.make(
            look,
            words: start.words,
            icon: start.icon,
            faces: faces,
            height: 48
          )
          let widths = (faces + faces.reversed()).map { width(of: key, showing: $0) }
          XCTAssertEqual(
            Set(widths).count,
            1,
            "\(faces.compactMap(\.words)) changes width between its states: \(widths)"
          )
        }
      }
    }
  }

  func testTheWidestStateSetsTheWidth() {
    let alone = CassetteKey.make(.fill, words: "Stop", icon: .stop, height: 48)
    let held = CassetteKey.make(.fill, words: "Stop", icon: .stop, faces: stateSets[1], height: 48)
    let tuneIn = CassetteKey.make(.fill, words: "Tune in", icon: .play, height: 48)
    XCTAssertGreaterThan(held.intrinsicContentSize.width, alone.intrinsicContentSize.width)
    XCTAssertEqual(held.intrinsicContentSize.width, tuneIn.intrinsicContentSize.width, accuracy: 1)
  }

  func testTransportGlyphsTakeOneRoom() {
    let sizes = [CassetteIcon.play, .pause, .stop].map { CassetteKey.glyph($0, box: 20).size }
    XCTAssertEqual(Set(sizes.map(\.width)), [20])
    XCTAssertEqual(Set(sizes.map(\.height)), [20])
  }

  func testAStretchedRowSharesItsWidthAndNeverMoves() {
    let play = CassetteKey.make(.fill, words: "Play", icon: .play, faces: stateSets[0], height: 48)
    let shuffle = CassetteKey.make(.line, words: "Shuffle", icon: .shuffle, height: 48)
    let row = CassetteKeyRow(alignment: .stretch)
    row.setKeys([play, shuffle], givesWay: [shuffle])
    // laid by its frame, as the made-for-you head lays it
    row.translatesAutoresizingMaskIntoConstraints = true
    row.frame = CGRect(x: 0, y: 0, width: 358, height: 48)
    row.layoutIfNeeded()
    let half = (358 - CassetteKitTokens.Space.md) / 2
    XCTAssertEqual(play.frame.width, half, accuracy: 0.5)
    XCTAssertEqual(shuffle.frame.width, half, accuracy: 0.5)
    XCTAssertFalse(shuffle.isGlyphOnly, "a key keeps its words while it has a half")
    let before = [play.frame, shuffle.frame]
    play.setWords("Pause", icon: .pause)
    row.setNeedsLayout()
    row.layoutIfNeeded()
    XCTAssertEqual([play.frame, shuffle.frame], before)
  }

  /// The record head at the narrowest phone (iPhone SE, 375 wide, the head's 22 gutters): Play,
  /// Pause and Resume each keep their words in a half as wide as the widest, and Shuffle keeps its
  /// words beside it (board #1360). With KEYROW_OUT set (TEST_RUNNER_KEYROW_OUT), it also draws
  /// each state in both papers for the round's pictures.
  func testTheRecordHeadHoldsEveryWordAtTheNarrowestPhone() throws {
    for width: CGFloat in [375, 402] {
      let play = CassetteKey.make(.fill, words: "Play", icon: .play, faces: stateSets[0], height: 48)
      let shuffle = CassetteKey.make(.line, words: "Shuffle", icon: .shuffle, height: 48)
      let row = CassetteKeyRow(alignment: .stretch)
      row.setKeys([play, shuffle], givesWay: [shuffle])
      row.translatesAutoresizingMaskIntoConstraints = true
      row.frame = CGRect(x: 22, y: 16, width: width - 44, height: 48)
      let page = UIView(frame: CGRect(x: 0, y: 0, width: width, height: 80))
      page.addSubview(row)
      // in the host app's scene, so a change of paper reaches the keys
      let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
      let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: page.frame)
      window.frame = page.frame
      window.addSubview(page)
      window.isHidden = false
      var frames: [[CGRect]] = []
      for face in stateSets[0] {
        play.setWords(face.words, icon: face.icon)
        row.setNeedsLayout()
        row.layoutIfNeeded()
        frames.append([play.frame, shuffle.frame])
        XCTAssertFalse(play.isGlyphOnly, "\(face.words ?? "") keeps its words at \(width)")
        XCTAssertFalse(shuffle.isGlyphOnly, "Shuffle keeps its words at \(width)")
        XCTAssertGreaterThanOrEqual(play.frame.width, play.intrinsicContentSize.width - 0.5)
        XCTAssertGreaterThanOrEqual(shuffle.frame.width, shuffle.intrinsicContentSize.width - 0.5)
        if let out = ProcessInfo.processInfo.environment["KEYROW_OUT"] {
          for paper in [UIUserInterfaceStyle.light, .dark] {
            window.overrideUserInterfaceStyle = paper
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            page.backgroundColor = UIColor.cassette(.surfaceBase)
            page.setNeedsLayout()
            page.layoutIfNeeded()
            var image = UIImage()
            page.traitCollection.performAsCurrent {
              image = UIGraphicsImageRenderer(bounds: page.bounds).image { _ in
                page.drawHierarchy(in: page.bounds, afterScreenUpdates: true)
              }
            }
            let name = "\(Int(width))-\(paper == .dark ? "dark" : "light")-\(face.words ?? "").png"
            try image.pngData()?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name))
          }
        }
      }
      XCTAssertEqual(Set(frames.map { "\($0)" }).count, 1, "nothing moves at \(width)")
      window.isHidden = true
    }
  }

  func testAGivingWayRowDecidesOnTheWidestState() {
    // a row with room for Play and Shuffle at their widest: Pause never tips Shuffle to its glyph
    let play = CassetteKey.make(.fill, words: "Play", icon: .play, faces: stateSets[0], height: 48)
    let shuffle = CassetteKey.make(.line, words: "Shuffle", icon: .shuffle, height: 48)
    let room = play.intrinsicContentSize.width + CassetteKitTokens.Space.md + shuffle
      .intrinsicContentSize.width
    let row = CassetteKeyRow(alignment: .center)
    row.setKeys([play, shuffle], givesWay: [shuffle])
    row.translatesAutoresizingMaskIntoConstraints = true
    row.frame = CGRect(x: 0, y: 0, width: room, height: 48)
    row.layoutIfNeeded()
    XCTAssertFalse(shuffle.isGlyphOnly)
    let before = [play.frame, shuffle.frame]
    play.setWords("Pause", icon: .pause)
    row.setNeedsLayout()
    row.layoutIfNeeded()
    XCTAssertFalse(shuffle.isGlyphOnly)
    XCTAssertEqual([play.frame, shuffle.frame], before)
  }
}
