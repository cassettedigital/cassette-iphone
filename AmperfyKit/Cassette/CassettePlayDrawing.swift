//
//  CassettePlayDrawing.swift
//  AmperfyKit — Cassette Player iOS fork
//
//  The kit's play, pause and stop drawings as paths, with nothing but CoreGraphics, so the app and the
//  Home Screen widget (CassetteWidget, which compiles this file too) draw the one triangle. The glyph
//  names, the template images and the keys live beside CassettePlayKey in CassettePlayer.swift.
//

import CoreGraphics

/// The kit's one triangle, and its pause and stop (`CassetteKitTokens.Play`, round play; the founder's B, paper
/// glass, 2026-12-09): SVG path data in a room of 24, the triangle `Play.share` of the room tall and already placed
/// where Apple centres its own, so whatever draws it only scales it to its own box and adds no nudge. A key draws it
/// at its room's share; a key with words draws the line form, `Play.line` of the glyph's box, which is the same
/// drawing grown about the box's centre.
public enum CassettePlayDrawing {
  /// The room the kit's paths are written in.
  public static let room: CGFloat = 24

  /// The kit's path data (`Play.roomPath`, `roomPausePath`, `roomStopPath`) in a square box `side` wide, the
  /// triangle `share` of the box tall, grown about the box's centre.
  public static func path(
    source: String,
    side: CGFloat,
    share: CGFloat = CassetteKitTokens.Play.share
  )
    -> CGPath {
    let scale = side / room * share / CassetteKitTokens.Play.share
    var transform = CGAffineTransform(translationX: side / 2, y: side / 2)
      .scaledBy(x: scale, y: scale)
      .translatedBy(x: -room / 2, y: -room / 2)
    return parse(source).copy(using: &transform) ?? CGMutablePath()
  }

  /// Reads the path data the kit's generator writes: absolute M, L, H, V, A (its arcs are circles, rx = ry, never
  /// turned) and Z.
  public static func parse(_ data: String) -> CGPath {
    var spaced = ""
    for character in data {
      if character.isLetter {
        spaced += " \(character) "
      } else if character == "," {
        spaced += " "
      } else if character == "-", let last = spaced.last, last.isNumber || last == "." {
        spaced += " -"
      } else {
        spaced.append(character)
      }
    }
    let tokens = spaced.split(separator: " ")
    let path = CGMutablePath()
    var index = 0
    var command: Character = "M"
    var current = CGPoint.zero
    var start = CGPoint.zero
    func number() -> CGFloat {
      defer { index += 1 }
      return index < tokens.count ? CGFloat(Double(tokens[index]) ?? 0) : 0
    }
    while index < tokens.count {
      if let first = tokens[index].first, first.isLetter {
        command = first
        index += 1
        if command == "Z" {
          path.closeSubpath()
          current = start
          continue
        }
      }
      switch command {
      case "M":
        current = CGPoint(x: number(), y: number())
        start = current
        path.move(to: current)
        command = "L"
      case "L":
        current = CGPoint(x: number(), y: number())
        path.addLine(to: current)
      case "H":
        current.x = number()
        path.addLine(to: current)
      case "V":
        current.y = number()
        path.addLine(to: current)
      case "A":
        let radius = number()
        _ = number() // ry: the kit's corners are circles
        _ = number() // the turn: always 0
        let large = number() != 0
        let sweep = number() != 0
        let end = CGPoint(x: number(), y: number())
        addArc(to: path, from: current, to: end, radius: radius, large: large, sweep: sweep)
        current = end
      default:
        assertionFailure("the kit's play paths use M, L, H, V, A and Z only")
        return path
      }
    }
    return path
  }

  /// An SVG arc of a circle from `p1` to `p2`, by its centre (the SVG spec's endpoint to centre conversion).
  private static func addArc(
    to path: CGMutablePath,
    from p1: CGPoint,
    to p2: CGPoint,
    radius: CGFloat,
    large: Bool,
    sweep: Bool
  ) {
    let hx = (p1.x - p2.x) / 2
    let hy = (p1.y - p2.y) / 2
    let half = hx * hx + hy * hy
    guard half > 0, radius > 0 else {
      path.addLine(to: p2)
      return
    }
    let r = max(radius, half.squareRoot())
    let k = ((r * r - half) / half).squareRoot() * (large == sweep ? -1 : 1)
    let centre = CGPoint(x: k * hy + (p1.x + p2.x) / 2, y: -k * hx + (p1.y + p2.y) / 2)
    let from = atan2(p1.y - centre.y, p1.x - centre.x)
    var delta = atan2(p2.y - centre.y, p2.x - centre.x) - from
    if sweep, delta < 0 { delta += 2 * .pi }
    if !sweep, delta > 0 { delta -= 2 * .pi }
    path.addRelativeArc(center: centre, radius: r, startAngle: from, delta: delta)
  }
}
