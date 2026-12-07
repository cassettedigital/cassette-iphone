//
//  CassettePlayer.swift
//  AmperfyKit
//
//  Cassette fork, design wave 7 (round 7b, Now Playing): the player's own parts, each the phone twin of
//  one kit part and every size read from the shared kit (`CassetteKitTokens`), never typed here.
//
//    CassettePlayKey       the kit's PlayKey: one disc for every job (the player's 78, a card's 40, a row's
//                          34), its glyph the face times `PlayDisc.glyphRatio`, at least `PlayDisc.hit` to touch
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

// MARK: - CassettePlayKey

/// The one play key (the kit's PlayKey): a cream disc with play, pause or stop, at the size its job
/// picks. Its frame is its face; a touch lands anywhere within `PlayDisc.hit` of its centre, so a
/// row's 34 is as easy to hit as the 40 and the 78. The disc carries the website's shadow and squeezes
/// to 0.94 while pressed. The words stay the caller's ("Play", "Pause", "Stop", "Tune in to X").
@MainActor
public final class CassettePlayKey: UIButton {
  typealias Disc = CassetteKitTokens.Component.PlayDisc

  /// What the key is for, which picks its size (the kit's jobs).
  public enum Job: Sendable {
    /// Now Playing's big disc (`Control.player`, 78).
    case player
    /// The disc ending a wide card: Resume, the deep dive, the sure result, On now (`Control.card`, 40).
    case card
    /// The disc on a cover or at a row's end (`Control.row`, 34).
    case row

    public var face: CGFloat {
      switch self {
      case .player: CassetteKitTokens.Control.player
      case .card: CassetteKitTokens.Control.card
      case .row: CassetteKitTokens.Control.row
      }
    }
  }

  /// What the disc shows: play, pause while playing or loading, stop on a live station.
  public enum Glyph: Sendable {
    case play
    case pause
    case stop

    var icon: CassetteIcon {
      switch self {
      case .play: .play
      case .pause: .pause
      case .stop: .stop
      }
    }
  }

  /// The smallest square a touch lands in (`PlayDisc.hit`).
  public static let hit: CGFloat = Disc.hit
  /// The pressed squeeze (the website's `.disc:active .discFace`).
  static let pressedScale: CGFloat = 0.94

  /// The glyph's size for a job: the face times the kit's `PlayDisc.glyphRatio`, rounded (15 at 34,
  /// 18 at 40, 34 at 78), the website's own rule (`.discFace svg`).
  public static func glyphSize(for job: Job) -> CGFloat {
    (job.face * Disc.glyphRatio).rounded()
  }

  /// How far right the play triangle sits from the face's centre, so it looks centred: a triangle's
  /// weight sits left of its box's middle (its centroid is a sixth of its width in), and half of that,
  /// about 8% of the glyph, reads as centred. Rounded to a half point: 1 at 34, 1.5 at 40, 2.5 at 78.
  /// Pause and stop are symmetric and stay put.
  public static func playNudge(for job: Job) -> CGFloat {
    (glyphSize(for: job) * 0.08 * 2).rounded() / 2
  }

  public let job: Job
  /// What the disc shows now. Pause or stop means the music plays: VoiceOver hears the key as selected.
  public var glyph: Glyph = .play {
    didSet {
      guard glyph != oldValue else { return }
      paintGlyph()
    }
  }

  private let face = UIView()
  private let glyphView = UIImageView()

  public init(job: Job) {
    self.job = job
    super.init(frame: CGRect(x: 0, y: 0, width: job.face, height: job.face))
    face.isUserInteractionEnabled = false
    face.backgroundColor = UIColor.cassette(.fillSelected)
    face.layer.shadowColor = UIColor.black.cgColor
    face.layer.shadowOpacity = 0.45
    face.layer.shadowRadius = 6
    face.layer.shadowOffset = CGSize(width: 0, height: 4)
    addSubview(face)
    glyphView.contentMode = .center
    glyphView.tintColor = UIColor.cassette(.textOnFill)
    face.addSubview(glyphView)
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
    CGSize(width: job.face, height: job.face)
  }

  /// The app sets every view's tint through `UIView.appearance()`, which lands when a view joins a
  /// window and would paint the glyph in the ink: the glyph takes its own colour back here.
  override public func didMoveToWindow() {
    super.didMoveToWindow()
    glyphView.tintColor = UIColor.cassette(.textOnFill)
  }

  /// The disc is always its job's face, centred in the key; the key's frame may be bigger (SwiftUI
  /// gives it the whole hit).
  override public func layoutSubviews() {
    super.layoutSubviews()
    let side = job.face
    face.bounds = CGRect(x: 0, y: 0, width: side, height: side)
    face.center = CGPoint(x: bounds.midX, y: bounds.midY)
    face.layer.cornerRadius = side / 2
    face.layer.shadowPath = UIBezierPath(ovalIn: face.bounds).cgPath
    let nudge = glyph == .play ? Self.playNudge(for: job) : 0
    glyphView.frame = face.bounds.offsetBy(dx: nudge, dy: 0)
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
        self.face.transform = squeeze
      }
    }
  }

  private func paintGlyph() {
    let config = UIImage.SymbolConfiguration(pointSize: Self.glyphSize(for: job), weight: .bold)
    glyphView.image = glyph.icon.symbolImage.applyingSymbolConfiguration(config)?
      .withRenderingMode(.alwaysTemplate)
    if glyph == .play {
      accessibilityTraits.remove(.selected)
    } else {
      accessibilityTraits.insert(.selected)
    }
    setNeedsLayout()
  }
}

// MARK: - CassettePlayDisc

/// The play key in SwiftUI: `CassettePlayKey` itself, so a SwiftUI page and a UIKit page draw the one
/// disc. It takes its face's room in the layout (34 for a row) and still answers a touch across the
/// whole `PlayDisc.hit`. Hosts layer it with `.overlay(alignment: .bottomTrailing) { CassettePlayDisc
/// { ... }.padding(8) }`, never inside another Button: in SwiftUI the outer button's tap wins.
public struct CassettePlayDisc: View {
  private let job: CassettePlayKey.Job
  private let glyph: CassettePlayKey.Glyph
  private let label: String
  private let action: () -> ()

  public init(
    job: CassettePlayKey.Job = .row,
    glyph: CassettePlayKey.Glyph = .play,
    label: String = "Play",
    action: @escaping () -> ()
  ) {
    self.job = job
    self.glyph = glyph
    self.label = label
    self.action = action
  }

  public var body: some View {
    let side = max(job.face, CassettePlayKey.hit)
    PlayKeyRepresentable(job: job, glyph: glyph, label: label, action: action)
      .frame(width: side, height: side)
      .padding(-(side - job.face) / 2)
  }
}

// MARK: - PlayKeyRepresentable

private struct PlayKeyRepresentable: UIViewRepresentable {
  let job: CassettePlayKey.Job
  let glyph: CassettePlayKey.Glyph
  let label: String
  let action: () -> ()

  final class Coordinator {
    var action: () -> ()
    init(action: @escaping () -> ()) { self.action = action }
  }

  func makeCoordinator() -> Coordinator { Coordinator(action: action) }

  func makeUIView(context: Context) -> CassettePlayKey {
    let key = CassettePlayKey(job: job)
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
