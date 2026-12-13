//
//  CassetteKey.swift
//  AmperfyKit
//
//  The website's key and button row (the kit's Button and ActionRow, design wave 4) at the
//  phone's density: the founder, 2026-11-22, "the web button rows look way better than iOS"
//  (C-rows-model). One key part and one row part for every key row on the iPhone; every number
//  is the shared kit's (tokens.json `control`, generated into CassetteKitTokens.swift), never
//  typed here (design wave 6).
//
//  A key: 48 tall, round ends, 20 of side room, its glyph (20, a quarter bigger than its words)
//  12 before its words in the display face's capitals at 700, 16pt tracked 0.08125em. A key is
//  told every face it can show (Play and Pause, Save and Saved) and is always as wide as the
//  widest, the one it shows now centred in that room, so nothing beside it moves when its state
//  changes (the founder, 2026-12-04: "we should have them reach their maximum state size so
//  they're not constantly bouncing in size on interactions"; the website's PlayKey). A row: keys
//  at their own width, 12 apart, on one line; short of room, the keys give up their words for
//  their glyph in the order the caller names, and a key that holds never does. A phone's record
//  head stretches its row instead: its keys share the column as equal parts, 12 apart.
//

import SwiftUI
import UIKit

// MARK: - CassetteKeyLook

/// How a key is drawn, the kit Button's `look`.
public enum CassetteKeyLook: Sendable {
  /// The one primary dark: an ink fill with the paper's colour for its words.
  case fill
  /// An ink outline at the kit's strength, clear inside.
  case line
  /// Its words alone.
  case word
}

// MARK: - CassetteKeyFace

/// One thing a key can say: its words and its glyph (either may be absent).
public struct CassetteKeyFace: Hashable, Sendable {
  public let words: String?
  public let icon: CassetteIcon?

  public init(_ words: String?, _ icon: CassetteIcon?) {
    self.words = words
    self.icon = icon
  }
}

// MARK: - CassetteKeyButton

/// One key. Make it with `CassetteKey.make`, naming every face it can show; change what it says
/// with `setWords(_:icon:)`. It is always as wide as its widest face.
@MainActor
public final class CassetteKeyButton: UIButton {
  public private(set) var look: CassetteKeyLook = .fill
  public private(set) var words: String?
  public private(set) var icon: CassetteIcon?
  /// Every face the key can show; its width is the widest one's.
  public private(set) var faces = [CassetteKeyFace]()
  private var widest: CGFloat?
  /// Whether its row has asked it to show its glyph alone (it gives way first).
  public private(set) var isGlyphOnly = false
  /// The key's height: the action step, or the record head's step.
  public private(set) var keyHeight: CGFloat = CassetteKitTokens.Control.action
  /// The words' colour, when a lit page asks for its record's ink.
  public var ink: UIColor? {
    didSet { apply() }
  }

  private var heightConstraint: NSLayoutConstraint?
  private var squareConstraint: NSLayoutConstraint?

  fileprivate func configure(look: CassetteKeyLook, height: CGFloat) {
    self.look = look
    keyHeight = height
    translatesAutoresizingMaskIntoConstraints = false
    let h = heightAnchor.constraint(equalToConstant: height)
    h.isActive = true
    heightConstraint = h
    let square = widthAnchor.constraint(equalToConstant: height)
    square.isActive = false
    squareConstraint = square
    setContentHuggingPriority(.required, for: .horizontal)
    setContentCompressionResistancePriority(.required, for: .horizontal)
  }

  /// Every face the key can show, when what it can say changes with its page (a new record).
  public func setFaces(_ faces: [CassetteKeyFace]) {
    var seen = Set<CassetteKeyFace>()
    self.faces = faces.filter { seen.insert($0).inserted }
    widest = nil
    invalidateIntrinsicContentSize()
    superview?.superview?.setNeedsLayout()
  }

  /// What the key says and shows now: one of its faces. A nil glyph is a key of words alone.
  public func setWords(_ words: String?, icon: CassetteIcon?) {
    let face = CassetteKeyFace(words, icon)
    if !faces.contains(face) {
      // a face nobody named: the key takes it in, so it grows to it once and never shrinks back
      assert(
        faces.isEmpty,
        "a key was told a face it wasn't made with: \(words ?? "") (name it in its faces)"
      )
      faces.append(face)
      widest = nil
    }
    self.words = words
    self.icon = icon
    accessibilityLabel = words
    apply()
    invalidateIntrinsicContentSize()
    superview?.superview?.setNeedsLayout()
  }

  /// The widest face's room: its side room, its glyph, the gap, its words. A key with its glyph
  /// alone is a circle, and a stretched row sets its keys' widths itself.
  override public var intrinsicContentSize: CGSize {
    let shown = super.intrinsicContentSize
    guard !isGlyphOnly else { return shown }
    if widest == nil {
      widest = faces.map { face in
        Self.probe.configuration = configuration(for: face, glyphOnly: false)
        return Self.probe.intrinsicContentSize.width
      }.max()
    }
    return CGSize(width: max(shown.width, (widest ?? 0).rounded(.up)), height: shown.height)
  }

  /// The button that measures a face it isn't showing.
  private static let probe = UIButton(configuration: .plain())

  /// The row's ask: the glyph alone, a circle at the key's height (only a key with a glyph).
  fileprivate func setGlyphOnly(_ glyphOnly: Bool) {
    let wanted = glyphOnly && icon != nil
    guard wanted != isGlyphOnly else { return }
    isGlyphOnly = wanted
    apply()
  }

  private func apply() {
    configuration = configuration(for: CassetteKeyFace(words, icon), glyphOnly: isGlyphOnly)
    squareConstraint?.isActive = isGlyphOnly
  }

  private func configuration(for face: CassetteKeyFace, glyphOnly: Bool) -> UIButton.Configuration {
    typealias C = CassetteKitTokens.Control
    var config: UIButton.Configuration
    let fg: UIColor
    switch look {
    case .fill:
      config = .filled()
      config.baseBackgroundColor = .cassette(.fillSelected)
      fg = ink ?? .cassette(.textOnFill)
    case .line:
      config = .plain()
      config.background.backgroundColor = .clear
      config.background.strokeColor = (ink ?? .cassette(.textPrimary))
        .withAlphaComponent(CassetteKitTokens.Component.Pill.strokeAlpha)
      config.background.strokeWidth = CassetteKitTokens.Component.Pill.stroke
      fg = ink ?? .cassette(.textPrimary)
    case .word:
      config = .plain()
      config.background.backgroundColor = .clear
      fg = ink ?? .cassette(.textPrimary)
    }
    config.baseForegroundColor = fg
    config.cornerStyle = .capsule
    config.imagePlacement = .leading
    config.imagePadding = C.keyGap
    // one line, always: a key never grows taller; past its room its words are cut
    config.titleLineBreakMode = .byTruncatingTail
    if let icon = face.icon {
      // The glyph in a box a quarter bigger than the words (the kit's 1.25em), or 44% of a
      // circle's side when it stands alone. Play, pause and stop are the kit's one triangle:
      // among words its line form (`Play.line` of the box), alone the circle is its room.
      if glyphOnly, let play = CassettePlayDrawing.glyph(for: icon) {
        config.image = CassettePlayDrawing.image(
          play,
          box: keyHeight,
          share: CassetteKitTokens.Play.share
        )
      } else {
        let box = glyphOnly ? (keyHeight * 0.44).rounded() : CassetteKey.glyphBox
        config.image = CassetteKey.glyph(icon, box: box)
      }
    } else {
      config.image = nil
    }
    if glyphOnly {
      config.attributedTitle = nil
      config.contentInsets = .zero
    } else {
      if let words = face.words {
        config.attributedTitle = AttributedString(NSAttributedString.cassette(
          words,
          .pill,
          color: fg
        ))
      } else {
        config.attributedTitle = nil
      }
      config.contentInsets = NSDirectionalEdgeInsets(
        top: 0,
        leading: C.keyPad,
        bottom: 0,
        trailing: C.keyPad
      )
    }
    return config
  }

  /// In a stretched row the row sets the key's width; in any other it is the key's own.
  fileprivate func setStretched(_ stretched: Bool) {
    let priority: UILayoutPriority = stretched ? .defaultLow : .required
    setContentHuggingPriority(priority, for: .horizontal)
    setContentCompressionResistancePriority(stretched ? .defaultHigh : .required, for: .horizontal)
  }
}

// MARK: - CassetteKey

@MainActor
public enum CassetteKey {
  /// A key's glyph box beside its words: a quarter bigger than the key's letters (the kit's 1.25em),
  /// 20. Every key that carries a glyph with words reads it, so their triangles match (round play).
  public static let glyphBox: CGFloat = (CassetteKitTokens.Control.keyLetters * 1.25).rounded()

  /// A new key. `height` is the action step unless the row is a record head's (`Control.head`).
  /// A key whose words change with its state names every face it can show in `faces` (its first
  /// words among them): it is always as wide as the widest.
  public static func make(
    _ look: CassetteKeyLook,
    words: String?,
    icon: CassetteIcon?,
    faces: [CassetteKeyFace] = [],
    height: CGFloat = CassetteKitTokens.Control.action
  )
    -> CassetteKeyButton {
    let key = CassetteKeyButton(frame: .zero)
    key.configure(look: look, height: height)
    key.setFaces(faces)
    key.setWords(words, icon: icon)
    return key
  }

  /// A glyph drawn in a square box of `box` points, as a template image: the kit's own drawing
  /// when Cassette draws the concept (play, pause and stop are the kit's one triangle in its line
  /// form, `Play.line` of the box, round play), else its SF Symbol centred in the same box, so
  /// Play, Pause and Stop take the same room and only a key's words change with its state.
  public static func glyph(_ icon: CassetteIcon, box: CGFloat) -> UIImage {
    let size = CGSize(width: box, height: box)
    if let play = CassettePlayDrawing.glyph(for: icon) {
      return CassettePlayDrawing.image(play, box: box)
    }
    if icon.lucideAsset != nil {
      let source = icon.uiImage
      return UIGraphicsImageRenderer(size: size).image { _ in
        source.draw(in: CGRect(origin: .zero, size: size))
      }.withRenderingMode(.alwaysTemplate)
    }
    let config = UIImage.SymbolConfiguration(pointSize: (box * 0.8).rounded(), weight: .semibold)
    let symbol = icon.symbolImage.applyingSymbolConfiguration(config) ?? icon.symbolImage
    let s = symbol.size
    return UIGraphicsImageRenderer(size: size).image { _ in
      symbol.draw(in: CGRect(
        x: (box - s.width) / 2,
        y: (box - s.height) / 2,
        width: s.width,
        height: s.height
      ))
    }.withRenderingMode(.alwaysTemplate)
  }
}

// MARK: - CassetteKeyRow

/// Two or more keys side by side on one line, the kit's ActionRow: each at its own width,
/// 12 apart. Short of room, the keys named in `givesWay` (first gives first) trade their words
/// for their glyph until the row fits; any other key holds its words. A stretched row is a
/// phone's record head: its keys share the row's whole width as equal parts, 12 apart, and each
/// always shows its words (build 8's halves; the founder, 2026-12-04).
///
/// Two more of the kit's forms (D44: the player's transport and an editor's toolbar go through the
/// one row), each holding any keys, never giving way:
///   transport  Now Playing's keys in fixed slots spread evenly across the row (the kit's
///              `space-evenly`), so the middle slot, Play, is always at the row's centre; a key hidden
///              for a moment leaves its slot empty and nothing moves (`setSlots`)
///   toolbar    small keys close together (`Space.xs` apart), as wide as they are; a hidden key takes
///              no room (`setTools`)
@MainActor
public final class CassetteKeyRow: UIView {
  /// The kit's ActionRow forms this row draws.
  public enum Form: Sendable {
    /// A page's or a record head's keys, giving way as above.
    case keys
    /// Now Playing's transport.
    case transport
    /// Up Next's mode keys.
    case toolbar
  }

  /// The room between a toolbar's keys (the kit's toolbar gap).
  public static let toolbarGap: CGFloat = CassetteKitTokens.Space.xs

  /// The centres of a transport's slots in a row `width` wide, each slot as wide as its key: the free
  /// room shared evenly before, between and after them (the kit's `space-evenly`).
  public static func transportCentres(width: CGFloat, slotWidths: [CGFloat]) -> [CGFloat] {
    guard !slotWidths.isEmpty else { return [] }
    let gap = (width - slotWidths.reduce(0, +)) / CGFloat(slotWidths.count + 1)
    var x: CGFloat = 0
    return slotWidths.map { slot in
      x += gap
      defer { x += slot }
      return x + slot / 2
    }
  }

  public private(set) var form: Form = .keys
  /// The transport's slots, each holding the keys that take turns in it (Next and a station's album).
  public private(set) var slots = [[UIView]]()
  /// The toolbar's keys.
  public private(set) var tools = [UIView]()

  /// A transport or a toolbar row.
  public convenience init(form: Form) {
    self.init(alignment: .leading)
    self.form = form
  }

  /// A transport's slots, left to right. Each slot holds one key, or keys that take turns in the same
  /// place; a slot is as wide as its widest key, and a hidden key leaves it empty.
  public func setSlots(_ slots: [[UIView]]) {
    for view in self.slots.flatMap({ $0 }) where !slots.flatMap({ $0 }).contains(view) {
      view.removeFromSuperview()
    }
    self.slots = slots
    for view in slots.flatMap({ $0 }) where view.superview !== self {
      view.translatesAutoresizingMaskIntoConstraints = true
      addSubview(view)
    }
    invalidateIntrinsicContentSize()
    setNeedsLayout()
  }

  /// A toolbar's keys, left to right.
  public func setTools(_ tools: [UIView]) {
    for view in self.tools where !tools.contains(view) { view.removeFromSuperview() }
    self.tools = tools
    for view in tools where view.superview !== self {
      view.translatesAutoresizingMaskIntoConstraints = true
      addSubview(view)
    }
    invalidateIntrinsicContentSize()
    setNeedsLayout()
  }

  /// A toolbar asks again for its width when one of its keys shows or hides.
  public func toolsChanged() {
    invalidateIntrinsicContentSize()
    setNeedsLayout()
  }

  override public var intrinsicContentSize: CGSize {
    switch form {
    case .keys:
      return super.intrinsicContentSize
    case .transport:
      let height = slots.flatMap { $0 }.map(\.intrinsicContentSize.height).max() ?? 0
      return CGSize(width: UIView.noIntrinsicMetric, height: height)
    case .toolbar:
      let shown = tools.filter { !$0.isHidden }
      let width = shown.map(\.intrinsicContentSize.width).reduce(0, +)
        + CGFloat(max(0, shown.count - 1)) * Self.toolbarGap
      let height = shown.map(\.intrinsicContentSize.height).max() ?? 0
      return CGSize(width: width, height: height)
    }
  }

  private func layOutTransport() {
    let widths = slots.map { slot in slot.map(\.intrinsicContentSize.width).max() ?? 0 }
    let centres = Self.transportCentres(width: bounds.width, slotWidths: widths)
    for (slot, centre) in zip(slots, centres) {
      for view in slot {
        let size = view.intrinsicContentSize
        view.bounds = CGRect(origin: .zero, size: size)
        view.center = CGPoint(x: centre, y: bounds.midY)
      }
    }
  }

  private func layOutToolbar() {
    var x: CGFloat = 0
    for view in tools where !view.isHidden {
      let size = view.intrinsicContentSize
      view.bounds = CGRect(origin: .zero, size: size)
      view.center = CGPoint(x: x + size.width / 2, y: bounds.midY)
      x += size.width + Self.toolbarGap
    }
  }

  public enum Alignment: Sendable {
    case leading
    case center
    /// Equal parts of the row's whole width: a phone's record head.
    case stretch
  }

  public var alignment: Alignment = .leading {
    didSet { applyAlignment() }
  }

  public private(set) var keys = [CassetteKeyButton]()
  private var givesWay = [CassetteKeyButton]()
  private let stack = UIStackView()
  private var leadingConstraint: NSLayoutConstraint!
  private var centerConstraint: NSLayoutConstraint!
  private var trailingConstraint: NSLayoutConstraint!

  public init(alignment: Alignment = .leading) {
    self.alignment = alignment
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    stack.axis = .horizontal
    stack.alignment = .center
    stack.distribution = .fill
    stack.spacing = CassetteKitTokens.Space.md
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)
    self.leadingConstraint = stack.leadingAnchor.constraint(equalTo: leadingAnchor)
    self.centerConstraint = stack.centerXAnchor.constraint(equalTo: centerXAnchor)
    self.trailingConstraint = stack.trailingAnchor.constraint(equalTo: trailingAnchor)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: topAnchor),
      stack.bottomAnchor.constraint(equalTo: bottomAnchor),
      stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor),
      stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
    ])
    applyAlignment()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  /// The row's keys, left to right, and which of them give way when short (first gives first).
  public func setKeys(_ keys: [CassetteKeyButton], givesWay: [CassetteKeyButton] = []) {
    for key in self.keys { key.removeFromSuperview() }
    self.keys = keys
    self.givesWay = givesWay
    for key in keys { stack.addArrangedSubview(key) }
    applyAlignment()
    setNeedsLayout()
  }

  private func applyAlignment() {
    let stretched = alignment == .stretch
    leadingConstraint.isActive = alignment == .leading || stretched
    centerConstraint.isActive = alignment == .center
    trailingConstraint.isActive = stretched
    stack.distribution = stretched ? .fillEqually : .fill
    for key in keys { key.setStretched(stretched) }
    setNeedsLayout()
  }

  override public func layoutSubviews() {
    super.layoutSubviews()
    switch form {
    case .transport:
      layOutTransport()
      return
    case .toolbar:
      layOutToolbar()
      return
    case .keys:
      break
    }
    let room = bounds.width
    guard room > 0 else { return }
    for key in keys { key.setGlyphOnly(false) }
    // a stretched row's keys keep their words: each has its share of the row
    guard alignment != .stretch else { return }
    var step = 0
    while naturalWidth() > room, step < givesWay.count {
      givesWay[step].setGlyphOnly(true)
      step += 1
    }
    super.layoutSubviews()
  }

  private func naturalWidth() -> CGFloat {
    let visible = keys.filter { !$0.isHidden }
    let widths = visible.map { $0.isGlyphOnly ? $0.keyHeight : $0.intrinsicContentSize.width }
    return widths.reduce(0, +) + CGFloat(max(0, visible.count - 1)) * stack.spacing
  }
}

// MARK: - CassetteKeyStyle

/// The same key in SwiftUI, as a button style: `Button("Send") { … }.buttonStyle(CassetteKeyStyle(.fill))`.
/// A key whose words change with its state names every one in `holds` (`["Send", "Sending",
/// "Sent"]`): it is always as wide as the widest, its words now centred in that room. Every
/// number is the kit's, as for `CassetteKey`.
public struct CassetteKeyStyle: ButtonStyle {
  let look: CassetteKeyLook
  let height: CGFloat
  let holds: [String]

  public init(
    _ look: CassetteKeyLook,
    height: CGFloat = CassetteKitTokens.Control.action,
    holds: [String] = []
  ) {
    self.look = look
    self.height = height
    self.holds = holds
  }

  public func makeBody(configuration: Configuration) -> some View {
    KeyBody(look: look, height: height, holds: holds, configuration: configuration)
  }

  private struct KeyBody: View {
    let look: CassetteKeyLook
    let height: CGFloat
    let holds: [String]
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled)
    private var isEnabled

    private var ink: Color {
      look == .fill ? Color.cassette(.textOnFill) : Color.cassette(.textPrimary)
    }

    var body: some View {
      // every state's words, unseen, under the words now: the key is as wide as the widest
      ZStack {
        ForEach(holds, id: \.self) { Text($0).hidden().accessibilityHidden(true) }
        configuration.label
      }
      .font(.cassette(.pill))
      .tracking(CassetteTextStyle.pill.kern)
      .textCase(.uppercase)
      .lineLimit(1)
      .foregroundStyle(ink)
      .padding(.horizontal, CassetteKitTokens.Control.keyPad)
      .frame(height: height)
      .background {
        switch look {
        case .fill:
          Capsule().fill(Color.cassette(.fillSelected))
        case .line:
          Capsule().strokeBorder(
            Color.cassette(.textPrimary).opacity(CassetteKitTokens.Component.Pill.strokeAlpha),
            lineWidth: CassetteKitTokens.Component.Pill.stroke
          )
        case .word:
          Color.clear
        }
      }
      .contentShape(Capsule())
      .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : CassetteOpacity.disabled)
    }
  }
}
