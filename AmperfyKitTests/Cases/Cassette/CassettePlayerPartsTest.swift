//
//  CassettePlayerPartsTest.swift
//  AmperfyKitTests
//
//  Cassette fork, design wave 7 (round 7b, Now Playing): the player's parts read the shared kit
//  (`CassetteKitTokens`). The PlayKey (round play): the kit's path at each job's room, 0.40 of it, the hit, glass on a
//  picture held to the paper and nothing on calm ground, and every caller's ground; the transport keeps Play in the
//  middle with keys hidden; the mode keys say the kit's words for each state; the scrubber and the mini
//  line read Scrubber and MiniScrubber and write the kit's times; the heads sit at `Heading.side`; the
//  THEN card's corner is `Radius.card` and its picture is at the gutter; the Chip reads `Control.chip`.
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
final class CassettePlayerPartsTest: XCTestCase {
  typealias K = CassetteKitTokens

  /// The SE (the narrowest iPhone) and the iPhone 17.
  private let widths: [CGFloat] = [375, 402]

  // MARK: PlayKey (round play)

  /// The repo's root, from this file's place in it (AmperfyKitTests/Cases/Cassette/).
  private var repoRoot: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
  }

  /// A key laid out in a frame `side` square (the room, or SwiftUI's whole hit).
  private func laidOut(
    _ job: CassettePlayKey.Job,
    on ground: CassettePlayKey.Ground,
    side: CGFloat? = nil
  )
    -> CassettePlayKey {
    let key = CassettePlayKey(job: job, on: ground)
    let side = side ?? job.room
    key.frame = CGRect(x: 0, y: 0, width: side, height: side)
    key.layoutIfNeeded()
    key.glyphView.layoutIfNeeded()
    return key
  }

  /// The drawing a key's triangle is, in the key's own space.
  private func drawn(_ key: CassettePlayKey) -> CGRect {
    let bounds = key.glyphView.shape.path?.boundingBoxOfPath ?? .null
    return key.glyphView.convert(bounds, to: key)
  }

  /// The strings in a source file that a pattern's first group catches, read past any line the formatter wraps.
  private func caught(_ pattern: String, in text: String) throws -> [[String]] {
    let regex = try NSRegularExpression(pattern: pattern)
    let all = text as NSString
    return regex.matches(in: text, range: NSRange(location: 0, length: all.length)).map { match in
      (1 ..< match.numberOfRanges).map { group in
        match.range(at: group).location == NSNotFound ? "" : all
          .substring(with: match.range(at: group))
      }
    }
  }

  /// The key draws the kit's paths, byte for byte as the kit's copy in this repo writes them.
  func testPlayKeyDrawsTheKitsPath() throws {
    XCTAssertEqual(CassettePlayDrawing.source(.play), K.Play.roomPath)
    XCTAssertEqual(CassettePlayDrawing.source(.pause), K.Play.roomPausePath)
    XCTAssertEqual(CassettePlayDrawing.source(.stop), K.Play.roomStopPath)
    let copy = try String(
      contentsOf: repoRoot.appendingPathComponent("AmperfyKit/Cassette/CassetteKitTokens.swift"),
      encoding: .utf8
    )
    for (name, glyph) in [
      ("roomPath", CassettePlayKey.Glyph.play),
      ("roomPausePath", .pause),
      ("roomStopPath", .stop),
    ] {
      let written = try caught(#"public static let "# + name + #" =\s*"([^"]*)""#, in: copy)
      XCTAssertEqual(
        written.map(\.[0]),
        [CassettePlayDrawing.source(glyph)],
        "\(name) is the kit copy's, byte for byte"
      )
    }
    // what a key shows is that drawing at its room, in every state
    for job in CassettePlayKey.Job.allCases {
      for glyph in CassettePlayKey.Glyph.allCases {
        let key = laidOut(job, on: .calm)
        key.glyph = glyph
        key.glyphView.layoutIfNeeded()
        XCTAssertEqual(
          key.glyphView.shape.path,
          CassettePlayDrawing.path(glyph, side: job.room),
          "\(job) \(glyph)"
        )
      }
    }
  }

  /// Measured from the drawing: the triangle is `Play.share` of its room tall and `Play.aspect` as wide, pause and
  /// stop the kit's shares of the triangle, at a row's 34, a card's 40, the player's 78 and a cover's 64.
  func testTriangleIsThePlayShareOfItsRoom() {
    for job in [CassettePlayKey.Job.row, .card, .player, .cover] {
      for ground in [CassettePlayKey.Ground.calm, .picture] {
        let key = laidOut(job, on: ground)
        let box = drawn(key)
        XCTAssertEqual(box.height, job.room * K.Play.share, accuracy: 0.01, "\(job) triangle")
        XCTAssertEqual(box.height / job.room, 0.4, accuracy: 0.0005, "\(job) the 0.40")
        XCTAssertEqual(box.width, box.height * K.Play.aspect, accuracy: 0.01, "\(job) aspect")
        key.glyph = .pause
        key.glyphView.layoutIfNeeded()
        XCTAssertEqual(
          drawn(key).height,
          job.room * K.Play.share * K.Play.pauseHeight,
          accuracy: 0.01
        )
        key.glyph = .stop
        key.glyphView.layoutIfNeeded()
        XCTAssertEqual(drawn(key).height, job.room * K.Play.share * K.Play.stopSide, accuracy: 0.01)
      }
    }
    // 13.6, 16 and 31.2 as the model says
    XCTAssertEqual(drawn(laidOut(.row, on: .calm)).height, 13.6, accuracy: 0.01)
    XCTAssertEqual(drawn(laidOut(.card, on: .calm)).height, 16, accuracy: 0.01)
    XCTAssertEqual(drawn(laidOut(.player, on: .calm)).height, 31.2, accuracy: 0.01)
  }

  /// The line form a key with words carries: `Play.line` of its glyph box, the same drawing grown about the box's
  /// centre, and the pills draw it (CassetteKey.glyph) for play, pause and stop.
  func testLineFormIsThePlayLineOfItsBox() {
    let box = CassetteKey.glyphBox
    XCTAssertEqual(box, 20)
    let line = CassettePlayDrawing.path(.play, side: box, share: K.Play.line).boundingBoxOfPath
    XCTAssertEqual(line.height, box * K.Play.line, accuracy: 0.01)
    XCTAssertEqual(line.height / box, 0.68, accuracy: 0.0005)
    XCTAssertEqual(line.width, line.height * K.Play.aspect, accuracy: 0.01)
    // grown about the box's centre: the room's drawing scaled by line / share, the same centre
    let room = CassettePlayDrawing.path(.play, side: box).boundingBoxOfPath
    XCTAssertEqual(
      line.midX - box / 2,
      (room.midX - box / 2) * K.Play.line / K.Play.share,
      accuracy: 0.01
    )
    XCTAssertEqual(line.midY, box / 2, accuracy: 0.01)
    for icon in [CassetteIcon.play, .pause, .stop] {
      let glyph = CassettePlayDrawing.glyph(for: icon)!
      XCTAssertEqual(
        CassetteKey.glyph(icon, box: box).pngData(),
        CassettePlayDrawing.image(glyph, box: box).pngData(),
        "the pills' \(icon) is the kit's line drawing"
      )
    }
    // a key made with Play draws it at the key's glyph box
    let pill = CassetteKey.make(.fill, words: "Play", icon: .play, height: K.Control.head)
    XCTAssertEqual(
      pill.configuration?.image?.pngData(),
      CassettePlayDrawing.image(.play, box: box).pngData()
    )
    // drawn, the image's ink is the line form's height (to a pixel)
    let image = CassettePlayDrawing.image(.play, box: box)
    XCTAssertEqual(inkHeight(of: image), box * K.Play.line, accuracy: 1 / image.scale + 0.01)
    XCTAssertNil(CassettePlayDrawing.glyph(for: .shuffle))
  }

  /// The ink rows of a template image, in points.
  private func inkHeight(of image: UIImage) -> CGFloat {
    guard let cg = image.cgImage, let data = cg.dataProvider?.data,
          let bytes = CFDataGetBytePtr(data) else { return 0 }
    let perRow = cg.bytesPerRow, perPixel = cg.bitsPerPixel / 8
    var rows = 0
    for y in 0 ..< cg.height {
      var inked = false
      for x in 0 ..< cg.width where bytes[y * perRow + x * perPixel + (perPixel - 1)] > 127 {
        inked = true
        break
      }
      if inked { rows += 1 }
    }
    return CGFloat(rows) / image.scale
  }

  /// Each job's room from the kit, the hit at least 44, and the triangle placed by the drawing alone: its optical
  /// centre on the room's centre whatever frame the key is given (no nudge, nothing a caller can move).
  func testRoomPerJobAndHit() {
    XCTAssertEqual(CassettePlayKey.Job.row.room, K.Control.row)
    XCTAssertEqual(CassettePlayKey.Job.card.room, K.Control.card)
    XCTAssertEqual(CassettePlayKey.Job.player.room, K.Control.player)
    XCTAssertEqual(CassettePlayKey.Job.cover.room, K.Control.overCoverMax)
    XCTAssertEqual(CassettePlayKey.Job.allCases.map(\.room), [78, 40, 34, 64])
    // a cover's middle: three quarters of the cover, at most 64
    XCTAssertEqual(CassettePlayKey.room(overCover: 60), 45, accuracy: 0.001)
    XCTAssertEqual(CassettePlayKey.room(overCover: 150), 64)
    XCTAssertEqual(CassettePlayKey.hit, K.Component.PlayDisc.hit)
    XCTAssertEqual(CassettePlayKey.hit, 44)
    XCTAssertEqual(CassettePlayKey.pressedScale, 0.94)
    for job in CassettePlayKey.Job.allCases {
      for ground in [CassettePlayKey.Ground.calm, .picture] {
        let room = job.room
        let key = laidOut(job, on: ground)
        XCTAssertEqual(key.intrinsicContentSize, CGSize(width: room, height: room))
        // the touch reaches at least the kit's hit, however small the room
        let reach = max(room, CassettePlayKey.hit) / 2 - 0.5
        XCTAssertTrue(key.point(inside: CGPoint(x: room / 2 + reach, y: room / 2), with: nil))
        XCTAssertTrue(key.point(inside: CGPoint(x: room / 2, y: room / 2 - reach), with: nil))
        XCTAssertFalse(key.point(inside: CGPoint(x: room / 2 + reach + 2, y: room / 2), with: nil))
        // in its own room and in a bigger frame (SwiftUI's hit): the triangle's optical centre on the frame's centre
        for side in [room, max(room, CassettePlayKey.hit) + 10] {
          let placed = laidOut(job, on: ground, side: side)
          let box = drawn(placed)
          XCTAssertEqual(
            box.minX + K.Play.opticalX * box.width,
            side / 2,
            accuracy: 0.01,
            "\(job) \(ground) across"
          )
          XCTAssertEqual(box.midY, side / 2, accuracy: 0.01, "\(job) \(ground) up and down")
        }
      }
    }
  }

  /// A picture under the key takes Apple's glass, a circle the room's size, the triangle on it; calm ground takes
  /// nothing but the triangle in the paper's ink.
  func testPictureTakesGlassAndCalmTakesNothing() {
    let picture = laidOut(.row, on: .picture)
    let glass = try? XCTUnwrap(picture.glass)
    XCTAssertTrue(glass?.effect is UIGlassEffect)
    XCTAssertEqual(glass?.bounds.size, CGSize(width: 34, height: 34))
    XCTAssertTrue(picture.glyphView.superview === glass?.contentView)
    let calm = laidOut(.card, on: .calm)
    XCTAssertNil(calm.glass)
    XCTAssertFalse(calm.subviews.flatMap(\.subviews).contains { $0 is UIVisualEffectView })
    // the triangle is the paper's ink on either paper; no disc, no shadow
    func rgba(_ color: UIColor) -> [CGFloat] {
      var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
      color.getRed(&r, green: &g, blue: &b, alpha: &a)
      return [r, g, b, a]
    }
    // in the host app's scene, so a change of paper reaches the key as it does on a page
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: calm.frame)
    window.frame = CGRect(x: 0, y: 0, width: 100, height: 100)
    window.addSubview(calm)
    window.isHidden = false
    defer { window.isHidden = true }
    for paper in [UIUserInterfaceStyle.light, .dark] {
      window.overrideUserInterfaceStyle = paper
      RunLoop.current.run(until: Date().addingTimeInterval(0.05))
      calm.glyphView.setNeedsLayout()
      calm.glyphView.layoutIfNeeded()
      let ink = UIColor.cassette(.textPrimary)
        .resolvedColor(with: UITraitCollection(userInterfaceStyle: paper))
      let drawn = rgba(UIColor(cgColor: calm.glyphView.shape.fillColor ?? UIColor.clear.cgColor))
      for (got, want) in zip(drawn, rgba(ink)) {
        XCTAssertEqual(
          got,
          want,
          accuracy: 0.002,
          "the paper's ink on \(paper == .dark ? "dark" : "light")"
        )
      }
    }
    XCTAssertEqual(calm.layer.shadowOpacity, 0)
    XCTAssertNil(calm.backgroundColor)
  }

  /// A colour's red, green, blue and alpha.
  private func components(_ color: UIColor) -> [CGFloat] {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    color.getRed(&r, green: &g, blue: &b, alpha: &a)
    return [r, g, b, a]
  }

  /// The founder's B (2026-12-13): a picture key's glass holds to the paper, never to the picture under it. On each
  /// paper the glass, its content and the triangle take that paper's style, the glass is Apple's tinted with the kit's
  /// wash for that paper (`Play.Glass`), and the triangle is the paper's ink; a change of paper holds it again.
  func testPictureGlassHoldsToThePaper() throws {
    let key = laidOut(.row, on: .picture)
    let glass = try XCTUnwrap(key.glass)
    // in the host app's scene, so a change of paper reaches the key as it does on a page
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: key.frame)
    window.frame = CGRect(x: 0, y: 0, width: 100, height: 100)
    window.addSubview(key)
    window.isHidden = false
    defer { window.isHidden = true }
    typealias G = K.Play.Glass
    for paper in [UIUserInterfaceStyle.dark, .light, .dark, .light] {
      window.overrideUserInterfaceStyle = paper
      RunLoop.current.run(until: Date().addingTimeInterval(0.05))
      window.layoutIfNeeded()
      key.glyphView.setNeedsLayout()
      key.glyphView.layoutIfNeeded()
      let name = paper == .dark ? "dark" : "light"
      XCTAssertEqual(glass.paper, paper, "held to the \(name) paper")
      for view in [glass, glass.contentView, key.glyphView] {
        XCTAssertEqual(
          view.overrideUserInterfaceStyle,
          paper,
          "\(type(of: view)) on the \(name) paper"
        )
      }
      let effect = try XCTUnwrap(glass.effect as? UIGlassEffect)
      XCTAssertFalse(effect.isInteractive)
      let hex = paper == .dark ? G.darkWash : G.lightWash
      let alpha = paper == .dark ? G.darkWashAlpha : G.lightWashAlpha
      let wash: [CGFloat] = [
        CGFloat((hex >> 16) & 0xFF) / 255,
        CGFloat((hex >> 8) & 0xFF) / 255,
        CGFloat(hex & 0xFF) / 255,
        alpha,
      ]
      let tint = try XCTUnwrap(effect.tintColor, "the glass is tinted on the \(name) paper")
      for (got, want) in zip(components(tint), wash) {
        XCTAssertEqual(got, want, accuracy: 0.002, "the kit's \(name) wash")
      }
      XCTAssertEqual(components(CassettePaperGlass.wash(for: paper)), components(tint))
      let ink = UIColor.cassette(.textPrimary)
        .resolvedColor(with: UITraitCollection(userInterfaceStyle: paper))
      let drawn = UIColor(cgColor: key.glyphView.shape.fillColor ?? UIColor.clear.cgColor)
      for (got, want) in zip(components(drawn), components(ink)) {
        XCTAssertEqual(got, want, accuracy: 0.002, "the \(name) paper's ink on the glass")
      }
    }
  }

  /// Pause or stop means the music plays: VoiceOver hears the key as selected. Can't act: the kit's disabled fade.
  func testPlayKeyStates() {
    let key = CassettePlayKey(job: .card, on: .calm)
    XCTAssertEqual(key.accessibilityLabel, "Play")
    XCTAssertFalse(key.accessibilityTraits.contains(.selected))
    key.glyph = .pause
    XCTAssertTrue(key.accessibilityTraits.contains(.selected))
    key.glyph = .stop
    XCTAssertTrue(key.accessibilityTraits.contains(.selected))
    key.glyph = .play
    XCTAssertFalse(key.accessibilityTraits.contains(.selected))
    key.isEnabled = false
    XCTAssertEqual(key.glyphView.alpha, K.Opacity.disabled, accuracy: 0.001)
    key.isEnabled = true
    XCTAssertEqual(key.glyphView.alpha, 1)
  }

  /// Every play key in the app, by the file that places it, with its job and what lies under it (round play's
  /// caller list). A new key, a moved one or a changed ground fails here until this list says it on purpose.
  func testEveryCallerSaysPictureOrCalm() throws {
    let expected: [String: [String]] = [
      // pictures: Apple's glass
      "Amperfy/Screens/View/Collection/AlbumCollectionCell.swift": ["row picture"],
      "Amperfy/Screens/View/Collection/ArtistCircleCollectionCell.swift": ["row picture"],
      "Amperfy/SwiftUI/Mixtape/MoodDoorRow.swift": ["row picture"],
      "Amperfy/SwiftUI/Settings/MacDeviceView.swift": ["row picture"],
      // RadioStationCell (the dial's and Search's rows), RadioOnAirCard (On now), RadioShelfCell (stations, logos)
      "Amperfy/Screens/ViewController/RadiosVC.swift": ["row calm", "card calm", "row picture"],
      // Now Playing's transport: the lead key, a disc in the record's colour (card 1804)
      "Amperfy/Screens/Player/PlayerControlView.swift": ["player lead"],
      // calm: the triangle alone
      "Amperfy/Screens/Player/MiniPlayerView.swift": ["card calm"],
      // Lately's Resume: the card's key, and the tile's on its cover (the founder's phones A, card #1822)
      "Amperfy/Screens/View/Collection/ResumeCardCell.swift": ["row picture", "card calm"],
      "Amperfy/Screens/ViewController/HomeReach.swift": ["card calm"],
      "Amperfy/Screens/ViewController/SearchVC.swift": ["card calm"],
      "Amperfy/Screens/ViewController/SavedVC.swift": ["row calm"],
    ]
    let root = repoRoot.resolvingSymlinksInPath().path
    var found = [String: [String]]()
    for folder in ["Amperfy", "AmperfyKit"] {
      let base = repoRoot.appendingPathComponent(folder)
      let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?
        .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
      for file in files where !file.path.hasSuffix("Cassette/CassettePlayer.swift") {
        let text = try String(contentsOf: file, encoding: .utf8)
        // a key built in UIKit says its job and its ground; one built in SwiftUI says its ground (its job is a row
        // unless it says another)
        let uikit = try caught(
          #"CassettePlayKey\(\s*job:\s*\.(\w+),\s*on:\s*\.(\w+)\s*\)"#,
          in: text
        )
        let swiftUI = try caught(#"CassettePlayKeyView\(([^)]*)\)"#, in: text).map { args in
          let job = try caught(#"job:\s*\.(\w+)"#, in: args[0]).first?[0] ?? "row"
          let ground = try caught(#"on:\s*\.(\w+)"#, in: args[0]).first?[0] ?? "none"
          return "\(job) \(ground)"
        }
        let keys = uikit.map { "\($0[0]) \($0[1])" } + swiftUI
        // the old API is gone: nothing builds a key without saying its ground, nothing draws the old disc
        let built = try caught(#"(CassettePlayKey)\(\s*job:"#, in: text).count
        XCTAssertEqual(
          built,
          uikit.count,
          "\(file.lastPathComponent) builds a key without its ground"
        )
        XCTAssertFalse(
          text.contains("CassettePlayDisc("),
          "\(file.lastPathComponent) uses the old disc"
        )
        if !keys.isEmpty {
          let path = file.resolvingSymlinksInPath().path
          found[String(path.dropFirst(root.count + 1))] = keys
        }
      }
    }
    XCTAssertEqual(found, expected)
  }

  /// The founder's B (2026-12-13): every play key that sits on Apple's glass holds to the paper, read from the files that
  /// place keys. A key is on glass when it is a picture key (its glass is the key's own `CassettePaperGlass`), when the
  /// file that places it makes glass (which must be `CassettePaperGlass`, never Apple's glass made bare, which follows
  /// the picture under it), or when it is a bar's item (Apple's bar glass, which holds because the page paints the bar
  /// the paper before its Play shows). Each such file is named here with how it holds, so a new key on glass fails until
  /// it is named and held.
  func testEveryKeyOnGlassHoldsToThePaper() throws {
    let named: [String: String] = [
      // picture keys: the key's own glass
      "Amperfy/Screens/View/Collection/AlbumCollectionCell.swift": "key's glass",
      "Amperfy/Screens/View/Collection/ArtistCircleCollectionCell.swift": "key's glass",
      "Amperfy/SwiftUI/Mixtape/MoodDoorRow.swift": "key's glass",
      "Amperfy/SwiftUI/Settings/MacDeviceView.swift": "key's glass",
      "Amperfy/Screens/ViewController/RadiosVC.swift": "key's glass",
      "Amperfy/Screens/View/Collection/ResumeCardCell.swift": "key's glass",
      // the mini player: its pill is glass it makes, around a calm key
      "Amperfy/Screens/Player/MiniPlayerView.swift": "paper glass",
      // a record's and an artist's bar Play, beside the ⋯
      "Amperfy/Screens/ViewController/TableViewHelper/DetailScreenChrome.swift": "bar over paper",
      "Amperfy/Screens/ViewController/ArtistDetailVC.swift": "bar over paper",
    ]
    let placesKey = #"CassettePlayKey\(|CassettePlayKeyView\(|CassetteKey\.glyph\(\s*\.play\b|CassetteIcon\.play\b"#
    let bareGlass = #"UIGlassEffect\(|UIVisualEffectView\(|\.glassEffect\(|Configuration\.(?:prominentGlass|glass)\(|\.buttonStyle\(\.glass"#
    let pictureKey = #"CassettePlayKey\(\s*job:\s*\.\w+,\s*on:\s*\.picture\s*\)|CassettePlayKeyView\([^)]*on:\s*\.picture"#
    let barKey = #"UIBarButtonItem\(\s*image:\s*CassetteKey\.glyph\(\s*\.play\b"#
    let root = repoRoot.resolvingSymlinksInPath().path
    var found = [String: String]()
    for folder in ["Amperfy", "AmperfyKit"] {
      let base = repoRoot.appendingPathComponent(folder)
      let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?
        .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
      for file in files where !file.path.hasSuffix("Cassette/CassettePlayer.swift") {
        let text = try String(contentsOf: file, encoding: .utf8)
        guard try !caught("(\(placesKey))", in: text).isEmpty else { continue }
        let path = String(file.resolvingSymlinksInPath().path.dropFirst(root.count + 1))
        let bare = try !caught("(\(bareGlass))", in: text).isEmpty
        if text.contains("CassettePaperGlass(") || bare {
          found[path] = "paper glass"
          XCTAssertFalse(bare, "\(file.lastPathComponent) puts a key on Apple's glass made bare, not held to the paper")
        } else if try !caught("(\(pictureKey))", in: text).isEmpty {
          found[path] = "key's glass"
        } else if try !caught("(\(barKey))", in: text).isEmpty {
          found[path] = "bar over paper"
        }
      }
    }
    XCTAssertEqual(found, named)
    // the key's own glass: a picture key's is the one held glass, and Apple's glass is made bare nowhere else
    let player = try String(
      contentsOf: repoRoot.appendingPathComponent("AmperfyKit/Cassette/CassettePlayer.swift"),
      encoding: .utf8
    )
    XCTAssertEqual(try caught(#"(case \.picture:\s+let glass = CassettePaperGlass\(\))"#, in: player).count, 1)
    XCTAssertEqual(try caught(#"(UIGlassEffect\(|UIVisualEffectView\()"#, in: player).count, 1)
    XCTAssertEqual(try caught(#"(effect\.tintColor = wash\(for: paper\))"#, in: player).count, 1)
    // a glass set on it from outside (UIKit gives a tab bar's accessory Apple's glass again, bare) keeps the wash
    let held = CassettePaperGlass()
    held.effect = UIGlassEffect(style: .regular)
    let tint = try XCTUnwrap((held.effect as? UIGlassEffect)?.tintColor)
    XCTAssertEqual(components(tint), components(CassettePaperGlass.wash(for: held.paper)))
    // the bar over paper: the page paints its bar the paper, and the bar's Play shows only once half the hero has gone
    // under it, when the bar is the paper whole (the page's big title has gone under it first)
    let bar = try String(
      contentsOf: repoRoot.appendingPathComponent(
        "Amperfy/Screens/ViewController/TableViewHelper/DetailStickyHeaderSupport.swift"
      ),
      encoding: .utf8
    )
    XCTAssertTrue(bar.contains("barAppearance.backgroundColor = UIColor.cassette(.surfaceBase)"))
    XCTAssertTrue(bar.contains("collapsedPlayItem?.isHidden = heroProgress < 0.5"))
  }

  // MARK: The transport

  func testTransportKeepsPlayInTheMiddle() {
    let side = CassetteTransportKey.Job.side.box
    let play = CassettePlayKey.Job.player.room
    XCTAssertEqual(side, K.Component.PlayerDisc.sideKey)
    XCTAssertEqual(CassetteTransportKey().intrinsicContentSize, CGSize(width: side, height: side))
    XCTAssertEqual(CassetteTransportKey.Job.side.glyphSize, K.Component.PlayerDisc.side)
    // the 10-second keys: a control's glyph in a touch's box
    let skip = CassetteTransportKey(job: .skip)
    XCTAssertEqual(skip.box, K.Control.touch)
    XCTAssertEqual(skip.intrinsicContentSize, CGSize(width: K.Control.touch, height: K.Control.touch))
    XCTAssertEqual(skip.glyphSize, K.IconSize.control)
    // three keys spread across the scrubber's width (the margins either side); with the 10-second
    // keys, five spread across the sheet's whole width
    let rows: [(width: CGFloat, slots: [CGFloat])] = widths.flatMap { width in [
      (width - 2 * 25, [side, play, side]),
      (width, [skip.box, side, play, side, skip.box]),
    ] }
    for (width, slots) in rows {
      let centres = CassetteKeyRow.transportCentres(width: width, slotWidths: slots)
      XCTAssertEqual(centres[slots.count / 2], width / 2, accuracy: 0.001)
      // space-evenly: the same room before, between and after the keys
      let lefts = zip(centres, slots).map { $0 - $1 / 2 }
      let rights = zip(centres, slots).map { $0 + $1 / 2 }
      let room = lefts[0]
      for i in 1 ..< slots.count {
        XCTAssertEqual(lefts[i] - rights[i - 1], room, accuracy: 0.001)
      }
      XCTAssertEqual(width - rights[slots.count - 1], room, accuracy: 0.001)
      // Previous's and Next's boxes keep at least 16 from Play's face on every phone
      XCTAssertGreaterThanOrEqual(room, 16)
    }
    // a key hidden for a moment keeps its slot: Play does not move
    let row = CassetteKeyRow(form: .transport)
    let previous = CassetteTransportKey()
    let next = CassetteTransportKey()
    let key = CassettePlayKey(job: .player, on: .calm)
    row.setSlots([[previous], [key], [next]])
    // on its own, with no parent to place it, the row keeps the frame it is given
    row.translatesAutoresizingMaskIntoConstraints = true
    row.frame = CGRect(x: 0, y: 0, width: 325, height: play)
    row.layoutIfNeeded()
    let centre = key.center
    previous.isHidden = true
    next.isHidden = true
    row.setNeedsLayout()
    row.layoutIfNeeded()
    XCTAssertEqual(key.center, centre)
    XCTAssertEqual(key.center.x, 325 / 2, accuracy: 0.001)
  }

  // MARK: The mode keys

  func testModeKeysSayTheKitsWords() {
    XCTAssertTrue(CassetteModeKey.words(.shuffle, .off) == ("Shuffle", "off"))
    XCTAssertTrue(CassetteModeKey.words(.shuffle, .on) == ("Shuffle", "on"))
    XCTAssertTrue(CassetteModeKey.words(.repeat, .off) == ("Repeat", "off"))
    XCTAssertTrue(CassetteModeKey.words(.repeat, .on) == ("Repeat", "all"))
    XCTAssertTrue(CassetteModeKey.words(.repeat, .repeatOne) == ("Repeat", "this song"))
    XCTAssertTrue(CassetteModeKey.words(.keepPlaying, .off) == ("Keep playing", "off"))
    XCTAssertTrue(CassetteModeKey.words(.keepPlaying, .on) == ("Keep playing", "on"))
    XCTAssertTrue(CassetteModeKey.words(.keepPlaying, .waiting) == (
      "Keep playing",
      "waiting while repeat is on"
    ))
    // a 44 to touch, the kit's row glyph, the toolbar's 4 between keys
    XCTAssertEqual(CassetteModeKey.width, K.Control.row)
    XCTAssertEqual(CassetteModeKey.side, K.Control.touch)
    XCTAssertEqual(CassetteModeKey.glyphSize, K.IconSize.row)
    XCTAssertEqual(CassetteKeyRow.toolbarGap, K.Space.xs)
    // waiting fades on the kit's token, as on Android
    XCTAssertEqual(CassetteModeKey.waitingAlpha, K.Opacity.disabled)
    XCTAssertEqual(CassetteModeKey.waitingAlpha, 0.4, accuracy: 0.001)
    let key = CassetteModeKey(.keepPlaying)
    key.show(.waiting)
    XCTAssertEqual(key.alpha, CassetteModeKey.waitingAlpha, accuracy: 0.001)
    XCTAssertEqual(key.accessibilityValue, "waiting while repeat is on")
    key.show(.on)
    XCTAssertEqual(key.alpha, 1)
    XCTAssertTrue(key.accessibilityTraits.contains(.selected))
    XCTAssertFalse(key.isSelected)
    // the toolbar is as wide as its shown keys
    let row = CassetteKeyRow(form: .toolbar)
    let keys = [CassetteModeKey(.shuffle), CassetteModeKey(.repeat), key]
    row.setTools(keys)
    XCTAssertEqual(row.intrinsicContentSize.width, 3 * K.Control.row + 2 * K.Space.xs)
    keys[0].isHidden = true
    row.toolsChanged()
    XCTAssertEqual(row.intrinsicContentSize.width, 2 * K.Control.row + K.Space.xs)
    // the touch reaches the full 44 across
    key.frame = CGRect(x: 0, y: 0, width: K.Control.row, height: K.Control.touch)
    XCTAssertTrue(key.point(inside: CGPoint(x: K.Control.row + 4.5, y: 22), with: nil))
  }

  // MARK: The scrubber and the mini line

  func testScrubberReadsTheKit() {
    XCTAssertEqual(CassetteScrubber.track, K.Component.Scrubber.track)
    XCTAssertEqual(CassetteScrubber.hitExtra, K.Component.Scrubber.hitExtra)
    XCTAssertEqual(CassetteScrubber.timesGap, K.Space.sm)
    XCTAssertEqual(CassetteScrubber.miniTrack, K.Component.MiniScrubber.track)
    XCTAssertEqual(CassetteScrubber.miniInset, K.Component.MiniScrubber.inset)
    XCTAssertEqual(CassetteScrubber.heldScale, 1.75)
    let line = CassetteScrubber.line(
      in: CGRect(x: 0, y: 0, width: 300, height: 31),
      track: CassetteScrubber.track
    )
    XCTAssertEqual(line.height, K.Component.Scrubber.track)
    XCTAssertEqual(line.midY, 15.5)
    // the kit's words: elapsed at the start, the time left with a plain hyphen at the end, en dashes
    // while the length is unknown
    XCTAssertEqual(CassetteScrubber.clock(83), "1:23")
    XCTAssertEqual(CassetteScrubber.clock(4442), "74:02")
    XCTAssertEqual(CassetteScrubber.left(at: 30, of: 213), "-3:03")
    XCTAssertEqual(CassetteScrubber.left(at: 0, of: nil), "\u{2013}:\u{2013}\u{2013}")
    XCTAssertEqual(CassetteScrubber.clock(nil), CassetteScrubber.unknown)
    XCTAssertEqual(CassetteScrubber.unknown, "–:––")
  }

  // MARK: Up Next's heads and the THEN card

  func testLiveMarkKeepsItsAirInALabel() throws {
    XCTAssertEqual(CassetteScrubber.liveDot, 8)
    XCTAssertEqual(CassetteScrubber.liveGap, 6)
    // what a label draws, at one pixel a point: the dot's ink, then the air, then LIVE's L
    let label = UILabel()
    label.attributedText = CassetteScrubber.liveWords(font: .systemFont(ofSize: 12), color: .black, kern: 1)
    label.sizeToFit()
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    let image = UIGraphicsImageRenderer(size: label.bounds.size, format: format).image { context in
      label.layer.render(in: context.cgContext)
    }
    let cg = try XCTUnwrap(image.cgImage)
    let width = cg.width, height = cg.height
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let space = CGColorSpaceCreateDeviceRGB()
    let drawn = try XCTUnwrap(CGContext(
      data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    drawn.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    let inked = (0 ..< width).map { x in (0 ..< height).contains { y in pixels[(y * width + x) * 4 + 3] > 127 } }
    var runs = [(start: Int, end: Int)]()
    for (x, ink) in inked.enumerated() where ink {
      if let last = runs.last, last.end == x - 1 { runs[runs.count - 1].end = x } else { runs.append((x, x)) }
    }
    XCTAssertGreaterThanOrEqual(runs.count, 2)
    let dot = runs[0], letter = runs[1]
    let dotWidth = Double(dot.end - dot.start + 1)
    let air = Double(letter.start - dot.end - 1)
    print("live mark: dot \(dotWidth), air \(air)")
    XCTAssertEqual(dotWidth, 8, accuracy: 1, "the 8 dot")
    // the 6 of air (the L's own side bearing may add a point)
    XCTAssertEqual(air, 6, accuracy: 1.5, "the air between the dot and LIVE")
  }

  func testUpNextHeadsAndThenCard() {
    // the playing row's song: a card's title, the kit's cardTitle role (22), never a typed size
    XCTAssertEqual(CassetteNowRow.titleRole, .cardTitle)
    XCTAssertEqual(CassetteNowRow.titleRole.kitRole.size, 22)
    XCTAssertEqual(UIFont.cassette(CassetteNowRow.titleRole).pointSize, 22)
    // the heads sit at the heading's side, over the rows' pictures
    XCTAssertEqual(CassetteHeading.sideInset, K.Component.Heading.side)
    XCTAssertEqual(CassetteHeading.sideInset, CassetteRows.gutter)
    XCTAssertEqual(CassetteRows.groupLabelInset, K.Component.Heading.side)
    // the THEN card: the kit's card corner, its picture at the gutter, a song row inside
    XCTAssertEqual(CassetteThenCard.corner, K.Radius.card)
    XCTAssertEqual(CassetteThenCard.inset + CassetteThenCard.padding, K.Component.TrackRow.gutter)
    XCTAssertEqual(CassetteThenCard.padding, K.Space.sm)
    for width in widths {
      let card = CassetteThenCard.card(width: width)
      let frames = CassetteThenCard.frames(width: width, swapWidth: 70)
      XCTAssertEqual(frames.art.minX, K.Component.TrackRow.gutter)
      XCTAssertEqual(frames.art.width, K.Component.TrackRow.art)
      XCTAssertEqual(frames.art.midY, card.midY)
      XCTAssertEqual(frames.trailing.maxX, card.maxX - CassetteThenCard.padding)
      XCTAssertEqual(card.height, K.Component.TrackRow.height)
    }
  }

  // MARK: Chip

  func testChipReadsTheKit() {
    let chip = CassetteChip(words: "Swap")
    XCTAssertEqual(chip.intrinsicContentSize.height, K.Control.chip)
    XCTAssertEqual(CassetteChip.side, K.Space.md)
    let words = NSAttributedString.cassette("Swap", .sectionLabel, color: .black, uppercase: true)
    XCTAssertEqual(chip.intrinsicContentSize.width, ceil(words.size().width) + 2 * K.Space.md)
    XCTAssertEqual(chip.layer.borderWidth, 1)
    // a touch lands within the platform's 44 of its middle
    chip.frame = CGRect(x: 0, y: 0, width: 80, height: K.Control.chip)
    XCTAssertTrue(chip.point(inside: CGPoint(x: 40, y: -3), with: nil))
  }
}
