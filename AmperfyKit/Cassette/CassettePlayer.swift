//
//  CassettePlayer.swift
//  AmperfyKit
//
//  Cassette fork, design wave 7 (round 7b, Now Playing): the player's own parts, each the phone twin of
//  one kit part and every size read from the shared kit (`CassetteKitTokens`), never typed here.
//
//    CassettePlayDrawing   the kit's one triangle, pause and stop (`Play.roomPath`), scaled to whatever holds them
//    CassettePlayKey       the kit's PlayKey (round play): the triangle 0.40 of its job's room (the player's 78,
//                          a card's 40, a row's 34, a cover's middle 64), on Apple's glass over a picture and
//                          alone in the ink on calm ground, at least `PlayDisc.hit` to touch
//    CassettePaperGlass    Apple's glass held to the paper: its look and what sits on it change with light and
//                          dark and never with the picture under it (a picture key's glass, the mini player's)
//    CassetteTransportKey  PlayerTransport's side key: Previous, Next, the 10-second keys, a station's album
//    CassetteModeKey       QueueModes' key: Shuffle, Repeat and Keep playing, lit in the accent when on
//    CassetteChip          the kit's Chip: a small outlined capsule in the label type (Swap)
//    CassetteScrubber      the kit's Scrubber and the mini player's line: their sizes and their words
//
//  The transport and the mode keys sit in `CassetteKeyRow`'s transport and toolbar forms (CassetteKey.swift).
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

import SwiftUI
import UIKit

// MARK: - CassettePlayDrawing

/// The kit's one triangle, and its pause and stop (`CassetteKitTokens.Play`, round play; the founder's B, paper
/// glass, 2026-12-09): SVG path data in a room of 24, the triangle `Play.share` of the room tall and already placed
/// where Apple centres its own, so whatever draws it only scales it to its own box and adds no nudge. A key draws it
/// at its room's share; a key with words draws the line form, `Play.line` of the glyph's box, which is the same
/// drawing grown about the box's centre.
public enum CassettePlayDrawing {
  /// The room the kit's paths are written in.
  public static let room: CGFloat = 24

  /// The kit's path data for a glyph, as generated (`Play.roomPath`, `roomPausePath`, `roomStopPath`).
  public static func source(_ glyph: CassettePlayKey.Glyph) -> String {
    switch glyph {
    case .play: CassetteKitTokens.Play.roomPath
    case .pause: CassetteKitTokens.Play.roomPausePath
    case .stop: CassetteKitTokens.Play.roomStopPath
    }
  }

  /// The kit's drawing for a transport icon (play, pause, stop), or nil for any other icon.
  public static func glyph(for icon: CassetteIcon) -> CassettePlayKey.Glyph? {
    switch icon {
    case .play: .play
    case .pause: .pause
    case .stop: .stop
    default: nil
    }
  }

  /// The glyph in a square box `side` wide, the triangle `share` of the box tall, grown about the box's centre.
  public static func path(
    _ glyph: CassettePlayKey.Glyph,
    side: CGFloat,
    share: CGFloat = CassetteKitTokens.Play.share
  )
    -> CGPath {
    let scale = side / room * share / CassetteKitTokens.Play.share
    var transform = CGAffineTransform(translationX: side / 2, y: side / 2)
      .scaledBy(x: scale, y: scale)
      .translatedBy(x: -room / 2, y: -room / 2)
    return parse(source(glyph)).copy(using: &transform) ?? CGMutablePath()
  }

  /// A template image of the glyph in a square box `box` wide: the line form (`Play.line`) for a key with words.
  public static func image(
    _ glyph: CassettePlayKey.Glyph,
    box: CGFloat,
    share: CGFloat = CassetteKitTokens.Play.line
  )
    -> UIImage {
    let drawing = path(glyph, side: box, share: share)
    return UIGraphicsImageRenderer(size: CGSize(width: box, height: box)).image { context in
      context.cgContext.addPath(drawing)
      context.cgContext.setFillColor(UIColor.black.cgColor)
      context.cgContext.fillPath()
    }.withRenderingMode(.alwaysTemplate)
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

// MARK: - CassettePlayKey

/// The one play key (the kit's PlayKey, round play): the kit's one triangle at the room its job picks, `Play.share`
/// of it tall, never a symbol and never nudged (the drawing is already placed). The part that places the key says what
/// lies under it: a picture takes Apple's own glass, a circle the room's size, held to the paper (`CassettePaperGlass`:
/// light glass and the dark ink on the light paper, dark glass and the cream ink on the dark, whatever the picture);
/// calm ground (a card, a row, a page, the player) takes nothing, the triangle alone in the paper's ink. A touch lands
/// anywhere within `PlayDisc.hit` of its centre, so a row's 34 is as easy to hit as the 40 and the 78. It squeezes to
/// 0.94 while pressed and its triangle fades to `Opacity.disabled` when it can't act. The words stay the caller's
/// ("Play", "Pause", "Stop", "Tune in to X").
@MainActor
public final class CassettePlayKey: UIButton {
  typealias Disc = CassetteKitTokens.Component.PlayDisc

  /// What the key is for, which picks its room (the kit's jobs).
  public enum Job: Sendable, CaseIterable {
    /// Now Playing's key (`Control.player`, 78).
    case player
    /// The key ending a wide card: Resume, the deep dive, the sure result, On now, the mini player (`Control.card`, 40).
    case card
    /// The key in a cover's corner or at a row's end (`Control.row`, 34).
    case row
    /// The key in a picture's middle: three quarters of the picture, at most `Control.overCoverMax` (64).
    case cover

    /// The key's room: the step its job reads. A picture's glass fills it; on calm ground it is the touch's centre and
    /// what squeezes.
    public var room: CGFloat {
      switch self {
      case .player: CassetteKitTokens.Control.player
      case .card: CassetteKitTokens.Control.card
      case .row: CassetteKitTokens.Control.row
      case .cover: CassetteKitTokens.Control.overCoverMax
      }
    }
  }

  /// What lies under the key, which only the part placing it knows.
  public enum Ground: Sendable {
    /// A cover, a photo, a station's logo, a mix's art: Apple's glass held to the paper, a circle the room's size.
    case picture
    /// Anything else: nothing, the triangle alone in the paper's ink.
    case calm
  }

  /// What the key shows: play, pause while playing, stop on a live station.
  public enum Glyph: Sendable, CaseIterable {
    case play
    case pause
    case stop
  }

  /// The smallest square a touch lands in (`PlayDisc.hit`).
  public static let hit: CGFloat = Disc.hit
  /// The pressed squeeze (the website's `.disc:active`).
  static let pressedScale: CGFloat = 0.94

  /// A cover's middle key: three quarters of the cover, at most 64 (`Control.overCover`, `overCoverMax`).
  public static func room(overCover side: CGFloat) -> CGFloat {
    min(side * CassetteKitTokens.Control.overCover, CassetteKitTokens.Control.overCoverMax)
  }

  public let job: Job
  public let ground: Ground
  /// What the key shows now. Pause or stop means the music plays: VoiceOver hears the key as selected.
  public var glyph: Glyph = .play {
    didSet {
      guard glyph != oldValue else { return }
      paintGlyph()
    }
  }

  /// The room, which squeezes when pressed: the glass (on a picture) and the triangle.
  private let roomView = UIView()
  /// Apple's glass under the triangle, held to the paper, on a picture only.
  public private(set) var glass: CassettePaperGlass?
  /// The triangle (or pause, or stop) in the paper's ink.
  let glyphView = CassettePlayGlyphView()

  public init(job: Job, on ground: Ground) {
    self.job = job
    self.ground = ground
    super.init(frame: CGRect(x: 0, y: 0, width: job.room, height: job.room))
    roomView.isUserInteractionEnabled = false
    addSubview(roomView)
    switch ground {
    case .picture:
      let glass = CassettePaperGlass()
      glass.isUserInteractionEnabled = false
      glass.cornerConfiguration = .capsule()
      roomView.addSubview(glass)
      glass.contentView.addSubview(glyphView)
      // the triangle takes the glass's paper, so it is the paper's ink on it, never the picture's
      glass.held = [glyphView]
      self.glass = glass
    case .calm:
      roomView.addSubview(glyphView)
    }
    accessibilityLabel = "Play"
    paintGlyph()
    setContentHuggingPriority(.required, for: .horizontal)
    setContentHuggingPriority(.required, for: .vertical)
    setContentCompressionResistancePriority(.required, for: .horizontal)
    setContentCompressionResistancePriority(.required, for: .vertical)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override public var intrinsicContentSize: CGSize {
    CGSize(width: job.room, height: job.room)
  }

  /// The room is always its job's, centred in the key; the key's frame may be bigger (SwiftUI gives it the whole hit).
  override public func layoutSubviews() {
    super.layoutSubviews()
    let side = job.room
    roomView.bounds = CGRect(x: 0, y: 0, width: side, height: side)
    roomView.center = CGPoint(x: bounds.midX, y: bounds.midY)
    glass?.frame = roomView.bounds
    glyphView.frame = roomView.bounds
  }

  override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    let dx = min(0, (bounds.width - Self.hit) / 2)
    let dy = min(0, (bounds.height - Self.hit) / 2)
    return bounds.insetBy(dx: dx, dy: dy).contains(point)
  }

  override public var isHighlighted: Bool {
    didSet {
      guard isHighlighted != oldValue else { return }
      let squeeze = isHighlighted ? CGAffineTransform(
        scaleX: Self.pressedScale,
        y: Self.pressedScale
      ) : .identity
      UIView.animate(
        withDuration: 0.2,
        delay: 0,
        usingSpringWithDamping: 0.6,
        initialSpringVelocity: 0,
        options: [.beginFromCurrentState, .allowUserInteraction]
      ) {
        self.roomView.transform = squeeze
      }
    }
  }

  /// A key that can't act: its triangle at the kit's `Opacity.disabled` (the glass stays, so a picture keeps its key).
  override public var isEnabled: Bool {
    didSet { glyphView.alpha = isEnabled ? 1 : CassetteKitTokens.Opacity.disabled }
  }

  private func paintGlyph() {
    glyphView.glyph = glyph
    if glyph == .play {
      accessibilityTraits.remove(.selected)
    } else {
      accessibilityTraits.insert(.selected)
    }
  }
}

// MARK: - CassettePlayGlyphView

/// The kit's drawing as a view: play, pause or stop filling its square at a share (the room's, or the line form's),
/// in the paper's ink, read again whenever the paper changes.
@MainActor
final class CassettePlayGlyphView: UIView {
  override class var layerClass: AnyClass { CAShapeLayer.self }

  var shape: CAShapeLayer { layer as! CAShapeLayer }
  var glyph: CassettePlayKey.Glyph = .play {
    didSet { setNeedsLayout() }
  }

  /// How much of the square the triangle is tall (`Play.share` in a key's room).
  var share: CGFloat = CassetteKitTokens.Play.share {
    didSet { setNeedsLayout() }
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (
      self: Self,
      _: UITraitCollection
    ) in
      self.paint()
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    shape.path = CassettePlayDrawing.path(
      glyph,
      side: min(bounds.width, bounds.height),
      share: share
    )
    paint()
  }

  private func paint() {
    shape.fillColor = UIColor.cassette(.textPrimary).resolvedColor(with: traitCollection).cgColor
  }
}

// MARK: - CassettePaperGlass

/// Apple's glass held to the paper (the founder, 2026-12-13: a primary action changes its colour with light and dark,
/// and never with whatever lies under it). Left alone, iOS 26's glass turns light or dark with the picture under it and
/// turns what sits on it with it: over a pale cover a key went light with a dark triangle, over a dark one dark with a
/// cream triangle, on either paper. Held, the glass, its content and the views it holds take the paper's style, and the
/// glass is tinted with the kit's paper wash (`Play.Glass`: `lightWash` at `lightWashAlpha` on the light paper,
/// `darkWash` at `darkWashAlpha` on the dark). The style alone pins what sits on the glass but not the glass: over a
/// black cover on the light paper it stayed near black under the dark triangle (1.01 : 1, iOS 26.5), so the wash is
/// what holds the glass itself. The paper is the window's (the app's light or dark), read again whenever it changes.
@MainActor
public final class CassettePaperGlass: UIVisualEffectView {
  typealias Wash = CassetteKitTokens.Play.Glass

  /// The kit's wash for a paper.
  public static func wash(for paper: UIUserInterfaceStyle) -> UIColor {
    paper == .dark
      ? UIColor.cassetteHex(Wash.darkWash).withAlphaComponent(Wash.darkWashAlpha)
      : UIColor.cassetteHex(Wash.lightWash).withAlphaComponent(Wash.lightWashAlpha)
  }

  /// Apple's regular glass made for a paper: tinted with the paper's wash, still under a touch.
  public static func effect(for paper: UIUserInterfaceStyle) -> UIGlassEffect {
    let effect = UIGlassEffect(style: .regular)
    effect.isInteractive = false
    effect.tintColor = wash(for: paper)
    return effect
  }

  /// The views sitting on the glass that take its paper too (a key's triangle, the mini player's own view).
  public var held: [UIView] = [] {
    didSet { hold(force: true) }
  }

  /// The paper the glass is held to now.
  public private(set) var paper: UIUserInterfaceStyle = .light

  /// The window whose paper the glass follows, and the watch on it.
  private weak var watched: UIWindow?
  private var watch: (any UITraitChangeRegistration)?

  public init() {
    super.init(effect: Self.effect(for: .light))
    hold(force: true)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  /// Whoever sets the glass, it keeps the paper's wash: a tab bar's accessory (the mini player's pill) is given Apple's
  /// glass again by UIKit, bare, so a glass set here is tinted for the paper before it is used.
  override public var effect: UIVisualEffect? {
    get { super.effect }
    set {
      guard let glass = newValue?.copy() as? UIGlassEffect else {
        super.effect = newValue
        return
      }
      glass.tintColor = Self.wash(for: paper)
      super.effect = glass
    }
  }

  /// The page's paper: its window's style (the dark paper only when it is dark), or before the glass is on a page,
  /// its superview's. Never the glass's own, which it holds itself.
  var pagePaper: UIUserInterfaceStyle {
    (window ?? superview)?.traitCollection.userInterfaceStyle == .dark ? .dark : .light
  }

  /// On a page (or a new one): watch that window's paper and hold to it.
  override public func didMoveToWindow() {
    super.didMoveToWindow()
    if watched !== window {
      if let watched, let watch {
        watched.unregisterForTraitChanges(watch)
      }
      watch = window?.registerForTraitChanges(
        [UITraitUserInterfaceStyle.self],
        target: self,
        action: #selector(paperChanged)
      )
      watched = window
    }
    hold(force: false)
  }

  @objc
  private func paperChanged() {
    hold(force: false)
  }

  /// Pins the glass, its content and the held views to the page's paper and makes the glass again for it.
  private func hold(force: Bool) {
    let paper = pagePaper
    guard force || paper != self.paper || overrideUserInterfaceStyle != paper else { return }
    self.paper = paper
    for view in [self, contentView] + held {
      view.overrideUserInterfaceStyle = paper
    }
    effect = Self.effect(for: paper)
  }
}

// MARK: - CassettePlayKeyView

/// The play key in SwiftUI: `CassettePlayKey` itself, so a SwiftUI page and a UIKit page draw the one key. It takes
/// its room in the layout (34 for a row) and still answers a touch across the whole `PlayDisc.hit`. Hosts layer it with
/// `.overlay(alignment: .bottomTrailing) { CassettePlayKeyView(on: .picture) { ... }.padding(8) }`, never inside
/// another Button: in SwiftUI the outer button's tap wins.
public struct CassettePlayKeyView: View {
  private let job: CassettePlayKey.Job
  private let ground: CassettePlayKey.Ground
  private let glyph: CassettePlayKey.Glyph
  private let label: String
  private let action: () -> ()

  public init(
    job: CassettePlayKey.Job = .row,
    on ground: CassettePlayKey.Ground,
    glyph: CassettePlayKey.Glyph = .play,
    label: String = "Play",
    action: @escaping () -> ()
  ) {
    self.job = job
    self.ground = ground
    self.glyph = glyph
    self.label = label
    self.action = action
  }

  public var body: some View {
    let side = max(job.room, CassettePlayKey.hit)
    PlayKeyRepresentable(job: job, ground: ground, glyph: glyph, label: label, action: action)
      .frame(width: side, height: side)
      .padding(-(side - job.room) / 2)
  }
}

// MARK: - PlayKeyRepresentable

private struct PlayKeyRepresentable: UIViewRepresentable {
  let job: CassettePlayKey.Job
  let ground: CassettePlayKey.Ground
  let glyph: CassettePlayKey.Glyph
  let label: String
  let action: () -> ()

  final class Coordinator {
    var action: () -> ()
    init(action: @escaping () -> ()) { self.action = action }
  }

  func makeCoordinator() -> Coordinator { Coordinator(action: action) }

  func makeUIView(context: Context) -> CassettePlayKey {
    let key = CassettePlayKey(job: job, on: ground)
    let coordinator = context.coordinator
    key.addAction(UIAction { _ in coordinator.action() }, for: .touchUpInside)
    return key
  }

  func updateUIView(_ key: CassettePlayKey, context: Context) {
    context.coordinator.action = action
    key.glyph = glyph
    key.accessibilityLabel = label
  }
}

// MARK: - CassetteTransportKey

/// PlayerTransport's side key: a bare glyph in the ink, in a round box (`PlayerDisc.sideKey`),
/// squeezing to 0.92 while pressed and dimming to `Opacity.disabled` when it can't act. Previous,
/// Next, the 10-second keys and a station's album key are all this key; its job picks the glyph and
/// the box: the transport's own (`PlayerDisc.side` in `PlayerDisc.sideKey`), or the 10-second keys'
/// smaller ones (`IconSize.control` in `Control.touch`), so five keys keep their air on the
/// narrowest phone.
@MainActor
public final class CassetteTransportKey: UIButton {
  typealias Player = CassetteKitTokens.Component.PlayerDisc

  /// The pressed squeeze (the website's `.side:active`).
  static let pressedScale: CGFloat = 0.92

  /// What the key is for, which picks its glyph.
  public enum Job: Sendable {
    /// Previous, Next and a station's album key: the transport's glyph (`PlayerDisc.side`).
    case side
    /// The 10-second keys: a control's glyph (`IconSize.control`) in the platform's touch
    /// (`Control.touch`), so five keys leave room either side of Play on a small phone.
    case skip

    public var glyphSize: CGFloat {
      switch self {
      case .side: Player.side
      case .skip: CassetteKitTokens.IconSize.control
      }
    }

    /// Its box: the website's `.side` for Previous and Next, a touch for the 10-second keys.
    public var box: CGFloat {
      switch self {
      case .side: Player.sideKey
      case .skip: CassetteKitTokens.Control.touch
      }
    }
  }

  public let job: Job
  /// Its glyph.
  public var glyphSize: CGFloat { job.glyphSize }
  /// Its box.
  public var box: CGFloat { job.box }

  public init(job: Job = .side) {
    self.job = job
    super.init(frame: CGRect(x: 0, y: 0, width: job.box, height: job.box))
    var config = UIButton.Configuration.plain()
    config.contentInsets = .zero
    config.background = .clear()
    config.preferredSymbolConfigurationForImage = UIImage
      .SymbolConfiguration(pointSize: job.glyphSize)
    configuration = config
    tintColor = UIColor.cassette(.textPrimary)
    configurationUpdateHandler = { button in
      let ink = UIColor.cassette(.textPrimary)
      button.configuration?.baseForegroundColor = button.isEnabled
        ? ink
        : ink.withAlphaComponent(CassetteKitTokens.Opacity.disabled)
      button.configuration?.background = .clear()
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override public var intrinsicContentSize: CGSize {
    CGSize(width: box, height: box)
  }

  /// A glyph the kit draws (a record): drawn into the key's glyph box. A system symbol goes through
  /// `setImage` or the configuration's image, sized by the key.
  public func setGlyph(_ icon: CassetteIcon) {
    configuration?.image = CassetteKey.glyph(icon, box: glyphSize)
  }

  override public var isHighlighted: Bool {
    didSet {
      guard isHighlighted != oldValue else { return }
      let squeeze = isHighlighted ? CGAffineTransform(
        scaleX: Self.pressedScale,
        y: Self.pressedScale
      ) : .identity
      UIView.animate(
        withDuration: 0.15,
        delay: 0,
        options: [.beginFromCurrentState, .allowUserInteraction]
      ) {
        self.transform = squeeze
      }
    }
  }
}

// MARK: - CassetteModeKey

/// One of Up Next's mode keys (the kit's QueueModes): a bare glyph at the kit's row icon size
/// (`IconSize.row`, the kit's `ICON.row`) in the kit's mode key width (`.modeKey`, 34, the row step
/// `Control.row`), `Control.touch` tall, a touch landing anywhere in a `Control.touch` square; the quiet
/// ink when off, the accent when on and never filled, faint while Keep playing waits on repeat. VoiceOver hears the kit's words:
/// the key's name, then its state ("Shuffle, on"; "Repeat, this song").
@MainActor
public final class CassetteModeKey: UIButton {
  /// Which mode the key sets.
  public enum Mode: Sendable {
    case shuffle
    case `repeat`
    case keepPlaying

    public var name: String {
      switch self {
      case .shuffle: "Shuffle"
      case .repeat: "Repeat"
      case .keepPlaying: "Keep playing"
      }
    }
  }

  /// What the key shows.
  public enum ModeState: Sendable, Equatable {
    case off
    case on
    /// Repeat: one song over and over (its "one" glyph).
    case repeatOne
    /// Keep playing while repeat holds it: on, but waiting.
    case waiting
  }

  /// The key's width in the row: the kit's mode key (`.modeKey` 34, the row step).
  public static let width: CGFloat = CassetteKitTokens.Control.row
  /// Its height and the square a touch lands in (`Control.touch`).
  public static let side: CGFloat = CassetteKitTokens.Control.touch
  /// Its glyph (`IconSize.row`, the kit's QueueModes glyph).
  public static let glyphSize: CGFloat = CassetteKitTokens.IconSize.row
  /// Keep playing while it waits on repeat: the kit's `Opacity.disabled`, as Android reads it (the
  /// kit's CSS types 0.45 there, a board card of its own).
  public static let waitingAlpha: CGFloat = CassetteKitTokens.Opacity.disabled

  /// The kit's words for a mode in a state (QueueModes' titles): the name and what it is now.
  public static func words(_ mode: Mode, _ state: ModeState) -> (label: String, value: String) {
    let value = switch (mode, state) {
    case (.repeat, .on): "all"
    case (.repeat, .repeatOne): "this song"
    case (.keepPlaying, .waiting): "waiting while repeat is on"
    case (_, .off): "off"
    default: "on"
    }
    return (mode.name, value)
  }

  /// The ink for a state: the accent when on (and repeating one), the quiet ink when off or waiting.
  public static func ink(_ state: ModeState) -> UIColor {
    switch state {
    case .on, .repeatOne: UIColor.cassette(.accentProgress)
    case .off, .waiting: UIColor.cassette(.textSecondary)
    }
  }

  public let mode: Mode
  public private(set) var showing: ModeState = .off

  public init(_ mode: Mode) {
    self.mode = mode
    super.init(frame: CGRect(x: 0, y: 0, width: Self.width, height: Self.side))
    var config = UIButton.Configuration.plain()
    config.contentInsets = .zero
    config.background = .clear()
    config.preferredSymbolConfigurationForImage = UIImage
      .SymbolConfiguration(pointSize: Self.glyphSize)
    configuration = config
    configurationUpdateHandler = { button in
      button.configuration?.background = .clear()
    }
    show(.off)
  }

  override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    let dx = min(0, (bounds.width - Self.side) / 2)
    return bounds.insetBy(dx: dx, dy: 0).contains(point)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override public var intrinsicContentSize: CGSize {
    CGSize(width: Self.width, height: Self.side)
  }

  /// Shows a state: its glyph, its ink and its words.
  public func show(_ state: ModeState) {
    showing = state
    let icon: CassetteIcon = switch mode {
    case .shuffle: .shuffle
    case .repeat: state == .repeatOne ? .repeatOne : .repeatAll
    case .keepPlaying: .keepPlaying
    }
    configuration?.image = icon.symbolImage
    configuration?.baseForegroundColor = Self.ink(state)
    alpha = state == .waiting ? Self.waitingAlpha : 1
    let words = Self.words(mode, state)
    accessibilityLabel = words.label
    accessibilityValue = words.value
    // the state is told as a trait: a selected system button paints its own box behind the glyph
    isSelected = false
    if state == .on || state == .repeatOne {
      accessibilityTraits.insert(.selected)
    } else {
      accessibilityTraits.remove(.selected)
    }
  }
}

// MARK: - CassetteChip

/// The kit's Chip: a short choice in a small outlined capsule, `Control.chip` tall, `Space.md` at its
/// sides, the words in the label role in capitals, its ring the ink at the kit's chip line (38%); lit in
/// the paper's ink while selected. A touch lands within `Control.touch` of its middle.
@MainActor
public final class CassetteChip: UIButton {
  /// The chip's height.
  public static let height: CGFloat = CassetteKitTokens.Control.chip
  /// The room at each side of its words.
  public static let side: CGFloat = CassetteKitTokens.Space.md
  /// The ring's share of the ink (the kit's `.chip` line: the ink at 38%).
  public static let lineAlpha: CGFloat = 0.38

  public private(set) var words: String

  public init(words: String) {
    self.words = words
    super.init(frame: .zero)
    layer.cornerCurve = .continuous
    layer.borderWidth = 1
    configurationUpdateHandler = { button in
      guard let chip = button as? CassetteChip else { return }
      chip.paint()
    }
    var config = UIButton.Configuration.plain()
    config.contentInsets = NSDirectionalEdgeInsets(
      top: 0,
      leading: Self.side,
      bottom: 0,
      trailing: Self.side
    )
    config.background = .clear()
    configuration = config
    paint()
    registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (
      self: Self,
      _: UITraitCollection
    ) in
      self.paint()
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  public func setWords(_ words: String) {
    self.words = words
    paint()
    invalidateIntrinsicContentSize()
  }

  override public var intrinsicContentSize: CGSize {
    let text = NSAttributedString.cassette(words, .sectionLabel, color: .black, uppercase: true)
    return CGSize(width: ceil(text.size().width) + 2 * Self.side, height: Self.height)
  }

  override public func layoutSubviews() {
    super.layoutSubviews()
    layer.cornerRadius = bounds.height / 2
  }

  override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    let dy = min(0, (bounds.height - CassetteKitTokens.Control.touch) / 2)
    return bounds.insetBy(dx: 0, dy: dy).contains(point)
  }

  private func paint() {
    let ink = UIColor.cassette(.textPrimary)
    let lit = isSelected
    let wordsInk = lit ? UIColor.cassette(.textOnFill) : ink
    configuration?.attributedTitle = AttributedString(NSAttributedString.cassette(
      words,
      .sectionLabel,
      color: wordsInk,
      uppercase: true
    ))
    configuration?.background = .clear()
    backgroundColor = lit ? UIColor.cassette(.fillSelected) : .clear
    layer
      .borderColor = (
        lit ? UIColor.cassette(.fillSelected) : ink
          .withAlphaComponent(Self.lineAlpha)
      )
      .resolvedColor(with: traitCollection).cgColor
    accessibilityLabel = words
  }
}

// MARK: - CassetteNowRow

/// Up Next's playing row: a card's title beside its picture, so its song takes the kit's `cardTitle`
/// role (22, the Resume card's), not a typed size; `shout` is the heading's and would compete with UP NEXT.
public enum CassetteNowRow {
  public static let titleRole: CassetteTextStyle = .cardTitle
}

// MARK: - CassetteThenCard

/// Up Next's THEN card (phone only: the desk draws Then as a head and rows): one of the kit's song rows
/// on a card. The card's corner is the kit's card (`Radius.card`, D8); its edge sits its own padding
/// (`Space.sm`) outside the rows' gutter, so its picture starts at the gutter like every row's.
public enum CassetteThenCard {
  /// The card's corner.
  public static let corner: CGFloat = CassetteKitTokens.Radius.card
  /// The room between the card's edge and its picture.
  public static let padding: CGFloat = CassetteKitTokens.Space.sm
  /// The card's edge, from the screen's.
  public static let inset: CGFloat = CassetteRows.gutter - padding
  /// The air above and below the card.
  public static let air: CGFloat = CassetteKitTokens.Space.xs
  /// The row holding the card: a song row's height and the air.
  public static let rowHeight: CGFloat = CassetteRows.height + 2 * air

  /// The card in a row `width` wide.
  public static func card(width: CGFloat) -> CGRect {
    CGRect(x: inset, y: air, width: max(0, width - 2 * inset), height: CassetteRows.height)
  }

  /// The row inside the card, in the row's coordinates: the kit's song row with Swap at its end.
  public static func frames(width: CGFloat, swapWidth: CGFloat) -> CassetteRows.Frames {
    var frames = CassetteRows.frames(
      size: CGSize(width: width, height: CassetteRows.height),
      lead: .art,
      trailingWidth: swapWidth
    )
    frames.art = frames.art.offsetBy(dx: 0, dy: air)
    frames.words = frames.words.offsetBy(dx: 0, dy: air)
    frames.trailing = frames.trailing.offsetBy(dx: 0, dy: air)
    return frames
  }
}

// MARK: - CassetteScrubber

/// The kit's Scrubber and the mini player's line, as numbers and words: `SeekableTimeSlider` draws them.
public enum CassetteScrubber {
  typealias Kit = CassetteKitTokens.Component.Scrubber
  typealias Mini = CassetteKitTokens.Component.MiniScrubber

  /// Now Playing's line (`Scrubber.track`).
  public static let track: CGFloat = Kit.track
  /// The touch above and below it (`Scrubber.hitExtra`).
  public static let hitExtra: CGFloat = Kit.hitExtra
  /// The times under it, `Space.sm` below the line.
  public static let timesGap: CGFloat = CassetteKitTokens.Space.sm
  /// The line while the finger holds it: thicker in place, so the times never move. Typed once, here,
  /// as the kit types it (kit.module.css `.scrub[data-drag] .scrubTrack`, scaleY 1.75): with no thumb,
  /// it is the one sign the finger has caught the line.
  public static let heldScale: CGFloat = 1.75
  /// The mini player's line (`MiniScrubber.track`) and its inset from the pill's ends (`MiniScrubber.inset`).
  public static let miniTrack: CGFloat = Mini.track
  public static let miniInset: CGFloat = Mini.inset

  /// The words for a length the player doesn't know yet (the kit's `–:––`, en dashes).
  public static let unknown = "\u{2013}:\u{2013}\u{2013}"

  /// A time as the kit writes it: minutes and two-digit seconds ("3:07", "74:02").
  public static func clock(_ seconds: Double?) -> String {
    guard let seconds, seconds.isFinite, seconds >= 0 else { return unknown }
    let whole = Int(seconds)
    return "\(whole / 60):" + String(format: "%02d", whole % 60)
  }

  /// The time left, as the kit writes it at the line's end: a plain hyphen, then the clock ("-1:23").
  public static func left(at elapsed: Double, of duration: Double?) -> String {
    guard let duration, duration.isFinite, duration > 0 else { return unknown }
    return "-" + clock(max(0, duration - elapsed))
  }

  /// The line's frame in a slider `bounds` tall enough to catch a finger: `track` thick, centred.
  public static func line(in bounds: CGRect, track: CGFloat) -> CGRect {
    CGRect(x: bounds.minX, y: bounds.midY - track / 2, width: bounds.width, height: track)
  }

  /// A station's mark where the times stand (the kit's `.scrubLive`): an 8 dot, 6 of air, then LIVE.
  /// Typed once, here, as the kit types them (kit.module.css `.scrubLive`, `gap: 6px`, `::before` 8px).
  public static let liveDot: CGFloat = 8
  public static let liveGap: CGFloat = 6

  /// LIVE after its dot, in `font` and `color`, tracked `kern`. The air is drawn into the dot's own
  /// attachment, the dot at its start: a label keeps no kern on an attachment, so kern there drew none.
  public static func liveWords(font: UIFont, color: UIColor, kern: CGFloat) -> NSAttributedString {
    let box = CGSize(width: liveDot + liveGap, height: liveDot)
    let dot = UIGraphicsImageRenderer(size: box).image { _ in
      color.setFill()
      UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: liveDot, height: liveDot)).fill()
    }
    let attachment = NSTextAttachment(image: dot)
    attachment.bounds = CGRect(x: 0, y: (font.capHeight - liveDot) / 2, width: box.width, height: box.height)
    let words = NSMutableAttributedString(attachment: attachment)
    words.append(NSAttributedString(string: "LIVE", attributes: [
      .font: font,
      .foregroundColor: color,
      .kern: kern,
    ]))
    return words
  }
}
