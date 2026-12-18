//
//  RadioNightCard.swift
//  Amperfy
//
//  Cassette (founder, 2026-12-18): the radio night's card in On now. While a radio night's shows are
//  on, the homepage's taped flyer takes a slot in On now at a station card's size, right after the
//  person's saved stations ("a custom button to the radio shelf ... 'creating our own station' to
//  feature there (after saved stations) when the event is live"; of the drawings, "use our 'tonight on
//  the radio' banner design from the homepage ... This is fun and I love it").
//
//  The web draws the same card (apps/cassette/src/app/components/radio/RadioNightFlyer.tsx, size
//  "card", and radio-night-banner.module.css's [data-size="card"] block); RadioDial.tsx places it and
//  lib/radio/night-now.ts says when it's on and which station's card it stands in for. The flyer is a
//  moment: it keeps its own look, the event page's ink, tape and test-card colours, and is allowed past
//  the kit's type and colour rules (founder, 2026-12-18, board #1780).
//
//  A tap opens the event page in the person's browser.
//

import AmperfyKit
import UIKit

// MARK: - RadioNight

/// Tonight's radio night, as the website's GET /api/radio/night answers it: when its shows start and end
/// and each hour's show, its station and that station's slug on the dial. Null any day but the night's
/// own. Read when the Radio page shows, at most every 15 minutes (the web's banner asks as often), never
/// offline or in Offline Mode; a miss keeps the last answer.
@MainActor
final class RadioNight {
  static let shared = RadioNight()
  static let didChange = Notification.Name("RadioNight.didChange")
  /// The night's own page, which the card opens.
  static let eventURL = URL(string: CassetteCloud.base + "/radio/tonight")!

  struct Slot: Decodable, Equatable, Sendable {
    let start: Date
    let end: Date
    /// "show" or "intermission".
    let kind: String
    let title: String
    let channel: String?
    /// The station's slug on the dial (website commit d0b2e34c0); nil from a website that doesn't name it
    /// yet, and then no station steps out for the night's card.
    let slug: String?
  }

  struct Night: Decodable, Equatable, Sendable {
    let start: Date
    let end: Date
    let slots: [Slot]

    /// Its shows are on: from the first show to its end, the hours its card stands in On now.
    func isOn(at now: Date) -> Bool { now >= start && now < end }

    func slotIndex(at now: Date) -> Int? {
      slots.firstIndex { now >= $0.start && now < $0.end }
    }

    /// The dial's slug of the station the night is playing at `now`, whose own card gives way to the
    /// night's (founder, 2026-12-18: "why are there two stations playing the same thing"). Nil in the
    /// intermission, between shows, or for an hour whose station the website doesn't name.
    func playingSlug(at now: Date) -> String? {
      guard let index = slotIndex(at: now), slots[index].kind == "show" else { return nil }
      return slots[index].slug
    }
  }

  private struct Payload: Decodable {
    let night: Night?
  }

  private static let every: TimeInterval = 15 * 60

  private(set) var night: Night?
  private var lastRead: Date?
  private var reading = false

  private init() {}

  /// The night's clock. A debug build can be set to an instant of the night, to look at the card before
  /// the night: SIMCTL_CHILD_CASSETTE_NIGHT_AT=2026-12-19T03:20:00Z (the web's ?at=).
  static var now: Date { Date().addingTimeInterval(shift) }

  private static let shift: TimeInterval = {
    #if DEBUG
      if let at = ProcessInfo.processInfo.environment["CASSETTE_NIGHT_AT"],
         let date = ISO8601DateFormatter().date(from: at) {
        return date.timeIntervalSinceNow
      }
    #endif
    return 0
  }()

  private static var route: String {
    #if DEBUG
      // A debug build can read a local answer: SIMCTL_CHILD_CASSETTE_NIGHT_BASE=http://localhost:3201
      if let base = ProcessInfo.processInfo.environment["CASSETTE_NIGHT_BASE"], !base.isEmpty {
        return base + "/api/radio/night"
      }
    #endif
    return CassetteCloud.base + "/api/radio/night"
  }

  /// The night, at most once every 15 minutes; `didChange` when the answer is new.
  func refresh() {
    guard !reading, lastRead.map({ Date().timeIntervalSince($0) > Self.every }) ?? true,
          AmperKit.shared.storage.settings.user.isOnlineMode,
          let url = URL(string: Self.route) else { return }
    reading = true
    Task { @MainActor in
      defer { reading = false }
      var request = URLRequest(url: url)
      request.timeoutInterval = 10
      guard let (data, response) = try? await URLSession.shared.data(for: request),
            (response as? HTTPURLResponse)?.statusCode == 200,
            let payload = try? Self.decoder().decode(Payload.self, from: data)
      else { return }
      lastRead = Date()
      guard payload.night != night else { return }
      night = payload.night
      NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
  }

  private static func decoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
      let text = try decoder.singleValueContainer().decode(String.self)
      let precise = ISO8601DateFormatter()
      precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      guard let date = precise.date(from: text) ?? ISO8601DateFormatter().date(from: text) else {
        throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: text))
      }
      return date
    }
    return decoder
  }

  /// "11 PM", "11:30 PM" or "23:00": the night's own Eastern time, on the person's 12 or 24 hours, the
  /// minutes left off on the hour (the web's clock(iso, ET, cycle)).
  static func hour(_ date: Date) -> String {
    let eastern = TimeZone(identifier: "America/New_York") ?? .current
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = eastern
    let twentyFour = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("H") ?? false
    let onTheHour = calendar.component(.minute, from: date) == 0
    let clock = DateFormatter()
    clock.locale = .current
    clock.timeZone = eastern
    clock.setLocalizedDateFormatFromTemplate(twentyFour ? "Hmm" : (onTheHour ? "j" : "jmm"))
    return clock.string(from: date).replacingOccurrences(of: "\u{202F}", with: " ")
  }
}

// MARK: - RadioNightCard

/// The night's card (RadioNightFlyer size="card"): an ink panel with a few white specks of toner in it, a
/// margin of paper round it and a hard shadow, set down a little crooked, two strips of tape across
/// opposite corners. On it the on-air light and "ON AIR · KEXP" in the test card's cyan, the show's name in
/// big condensed capitals (it takes a second line rather than being cut: a show's name carries its host),
/// "NEXT UP · 11 PM" and the next show in yellow, the red strip to join on the right, and the hour
/// filling along its foot in yellow. Slapped down afresh on every hour.
final class RadioNightCard: UIControl {
  // the flyer's own colours (radio-night-banner.module.css), the same in light and dark
  private static let ink = UIColor(red: 14 / 255, green: 12 / 255, blue: 11 / 255, alpha: 1) // #0e0c0b
  private static let paper = UIColor(red: 1, green: 250 / 255, blue: 240 / 255, alpha: 1) // #fffaf0
  private static let cyan = UIColor(red: 85 / 255, green: 1, blue: 1, alpha: 1) // #55ffff
  private static let yellow = UIColor(red: 1, green: 1, blue: 85 / 255, alpha: 1) // #ffff55
  private static let red = UIColor(red: 1, green: 59 / 255, blue: 48 / 255, alpha: 1) // #ff3b30

  /// The flyer's least height: a station card's (RadioOnAirCard.side).
  private static let least: CGFloat = RadioOnAirCard.side
  /// Room under and beside the flyer for its shadow and tilt (the card's padding, 8).
  private static let margin: CGFloat = 8
  private static let ring: CGFloat = 3
  private static let tilt: CGFloat = -0.8 * .pi / 180

  var onOpen: (() -> ())?
  /// The show's name found its width and took a different number of lines: the board sizes again.
  var onResize: (() -> ())?

  /// The paper round the panel, its hard shadow, the tilt.
  private let flyer = UIView()
  private let panel = UIView()
  private let toner = UIView()
  private let light = RadioNightLight()
  private let kicker = UILabel()
  private let title = RadioNightTitle()
  private let toward = UILabel()
  private let nextWhat = UILabel()
  private let strip = UIView()
  private let join = UILabel()
  private let hourLine = RadioNightHour()
  private let tapeL = RadioNightTape()
  private let tapeR = RadioNightTape()
  /// What's on, as last shown: the flyer is slapped down afresh when it changes.
  private(set) var shownKey: String?

  override init(frame: CGRect) {
    super.init(frame: frame)
    clipsToBounds = false
    addAction(UIAction { [weak self] _ in self?.onOpen?() }, for: .touchUpInside)
    isAccessibilityElement = true
    accessibilityTraits = .link
    accessibilityHint = "Opens the night's page in your browser"

    flyer.isUserInteractionEnabled = false
    flyer.backgroundColor = Self.paper
    flyer.layer.shadowColor = Self.ink.cgColor
    flyer.layer.shadowOpacity = 1
    flyer.layer.shadowRadius = 0
    flyer.layer.shadowOffset = CGSize(width: 5, height: 6)
    panel.backgroundColor = Self.ink
    panel.clipsToBounds = true
    toner.backgroundColor = UIColor(patternImage: Self.tonerImage)
    toner.isUserInteractionEnabled = false

    kicker.font = .cassetteMono(size: 12, weight: .medium)
    kicker.textColor = Self.cyan
    kicker.lineBreakMode = .byTruncatingTail
    title.numberOfLines = 0
    title.lineBreakMode = .byWordWrapping
    toward.font = .cassetteMono(size: 11, weight: .medium)
    toward.textColor = UIColor.white.withAlphaComponent(0.72)
    toward.setContentHuggingPriority(.required, for: .horizontal)
    toward.setContentCompressionResistancePriority(.required, for: .horizontal)
    nextWhat.font = .cassetteMono(size: 12, weight: .medium)
    nextWhat.textColor = Self.yellow
    nextWhat.lineBreakMode = .byTruncatingTail
    nextWhat.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    strip.backgroundColor = Self.red
    strip.isUserInteractionEnabled = false
    join.attributedText = Self.mono("Join →", size: 12, spacing: 0.14, color: Self.ink)
    strip.transform = CGAffineTransform(rotationAngle: 2.4 * .pi / 180)

    let onAir = UIStackView(arrangedSubviews: [light, kicker])
    onAir.axis = .horizontal
    onAir.alignment = .center
    onAir.spacing = 8
    let next = UIStackView(arrangedSubviews: [toward, nextWhat])
    next.axis = .horizontal
    next.alignment = .firstBaseline
    next.spacing = 8
    let info = UIStackView(arrangedSubviews: [onAir, title, next])
    info.axis = .vertical
    info.alignment = .fill
    info.spacing = 8
    info.isUserInteractionEnabled = false

    for v in [flyer, panel, toner, info, strip, join, hourLine, tapeL, tapeR] {
      v.translatesAutoresizingMaskIntoConstraints = false
    }
    addSubview(flyer)
    flyer.addSubview(panel)
    panel.addSubview(toner)
    panel.addSubview(info)
    panel.addSubview(strip)
    strip.addSubview(join)
    panel.addSubview(hourLine)
    flyer.addSubview(tapeL)
    flyer.addSubview(tapeR)

    let r = Self.ring
    let centred = info.centerYAnchor.constraint(equalTo: panel.centerYAnchor, constant: -2)
    centred.priority = .defaultHigh
    NSLayoutConstraint.activate([
      // the panel's box is the card less its margin; the paper round it reaches 3 past that
      flyer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: -r),
      flyer.topAnchor.constraint(equalTo: topAnchor, constant: -r),
      flyer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -(Self.margin - r)),
      flyer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -(Self.margin - r)),
      panel.leadingAnchor.constraint(equalTo: flyer.leadingAnchor, constant: r),
      panel.topAnchor.constraint(equalTo: flyer.topAnchor, constant: r),
      panel.trailingAnchor.constraint(equalTo: flyer.trailingAnchor, constant: -r),
      panel.bottomAnchor.constraint(equalTo: flyer.bottomAnchor, constant: -r),
      panel.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.least),
      toner.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
      toner.topAnchor.constraint(equalTo: panel.topAnchor),
      toner.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
      toner.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
      // the show and its station on the left, what's next under them, the strip to join on the right
      info.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
      info.trailingAnchor.constraint(equalTo: strip.leadingAnchor, constant: -12),
      info.topAnchor.constraint(greaterThanOrEqualTo: panel.topAnchor, constant: 12),
      info.bottomAnchor.constraint(lessThanOrEqualTo: panel.bottomAnchor, constant: -16),
      centred,
      light.widthAnchor.constraint(equalToConstant: 9),
      light.heightAnchor.constraint(equalToConstant: 9),
      strip.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),
      strip.centerYAnchor.constraint(equalTo: panel.centerYAnchor),
      join.leadingAnchor.constraint(equalTo: strip.leadingAnchor, constant: 12),
      join.trailingAnchor.constraint(equalTo: strip.trailingAnchor, constant: -12),
      join.topAnchor.constraint(equalTo: strip.topAnchor, constant: 8),
      join.bottomAnchor.constraint(equalTo: strip.bottomAnchor, constant: -8),
      // the hour along the panel's foot
      hourLine.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
      hourLine.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
      hourLine.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
      hourLine.heightAnchor.constraint(equalToConstant: 4),
      // two strips of tape across opposite corners, top left and bottom right
      tapeL.widthAnchor.constraint(equalToConstant: 64),
      tapeL.heightAnchor.constraint(equalToConstant: 22),
      tapeL.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: -22),
      tapeL.topAnchor.constraint(equalTo: panel.topAnchor, constant: -14),
      tapeR.widthAnchor.constraint(equalToConstant: 64),
      tapeR.heightAnchor.constraint(equalToConstant: 22),
      tapeR.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: 20),
      tapeR.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: 12),
    ])
    // the strip keeps to its words; the show and what's next take the rest of the width
    for v in [strip, join] {
      v.setContentCompressionResistancePriority(.required, for: .horizontal)
      v.setContentHuggingPriority(.required, for: .horizontal)
    }
    for v in [info, title, kicker, nextWhat] {
      v.setContentHuggingPriority(.defaultLow - 1, for: .horizontal)
    }
    tapeL.transform = CGAffineTransform(rotationAngle: -14 * .pi / 180)
    tapeR.transform = CGAffineTransform(rotationAngle: -12 * .pi / 180)
    flyer.transform = CGAffineTransform(rotationAngle: Self.tilt)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    flyer.layer.shadowPath = UIBezierPath(rect: flyer.bounds).cgPath
    // the show's name wraps at the width it was given, so the card's height is the one it needs
    let width = title.bounds.width
    if width > 0, title.preferredMaxLayoutWidth != width {
      title.preferredMaxLayoutWidth = width
      let fits = systemLayoutSizeFitting(
        CGSize(width: bounds.width, height: UIView.layoutFittingCompressedSize.height),
        withHorizontalFittingPriority: .required,
        verticalFittingPriority: .fittingSizeLevel
      ).height
      if abs(fits - bounds.height) > 0.5 { DispatchQueue.main.async { [weak self] in self?.onResize?() } }
    }
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil { light.pulse() }
  }

  /// The night at `now`: what's on and its station, what's next, how far into the hour it is. A new show
  /// slaps the flyer down afresh (once it's on screen); the same show only moves the hour along.
  func show(night: RadioNight.Night, now: Date) {
    let index = night.slotIndex(at: now)
    let on = index.map { night.slots[$0] }
    let next = index.flatMap { i in night.slots.dropFirst(i + 1).first }
    let channel = on?.channel.flatMap { $0.isEmpty ? nil : $0 }
    let kickerText = on?.kind == "show" && channel != nil ? "On air · \(channel!)" : "On air"
    let titleText = on?.kind == "show" ? on!.title : on?.kind == "intermission" ? "Intermission" : "Between shows"
    let nextLine = next.map { "Next up · \(RadioNight.hour($0.start))" } ?? "Last show"
    let nextText = next.map { $0.kind == "intermission" ? "Intermission" : $0.title } ?? "Until \(RadioNight.hour(night.end))"

    let key = "\(index ?? -1)|\(titleText)|\(nextText)"
    if key != shownKey {
      kicker.attributedText = Self.mono(kickerText, size: 12, spacing: 0.14, color: Self.cyan)
      title.attributedText = Self.display(titleText)
      toward.attributedText = Self.mono(nextLine, size: 11, spacing: 0.14, color: UIColor.white.withAlphaComponent(0.72))
      nextWhat.attributedText = Self.mono(nextText, size: 12, spacing: 0.1, color: Self.yellow)
      let channelWords = channel.map { " on \($0)" } ?? ""
      let nextWords = next.map { "Next up at \(RadioNight.hour($0.start)): \(nextText)" } ?? "The last show"
      accessibilityLabel = "On air now: \(titleText)\(channelWords). \(nextWords). Join the night."
      let first = shownKey == nil
      shownKey = key
      invalidateIntrinsicContentSize()
      if !first { slap() }
    }
    if let on {
      let through = now.timeIntervalSince(on.start) / on.end.timeIntervalSince(on.start)
      hourLine.through = CGFloat(min(1, max(0, through)))
    } else {
      hourLine.through = 0
    }
  }

  /// Slapped down: from a touch large and more crooked into its tilt (the web's `slap`).
  func slap() {
    guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
    flyer.transform = CGAffineTransform(rotationAngle: Self.tilt - 1.6 * .pi / 180).scaledBy(x: 1.05, y: 1.05)
    UIView.animate(
      withDuration: 0.5,
      delay: 0,
      usingSpringWithDamping: 0.62,
      initialSpringVelocity: 0,
      options: [.allowUserInteraction, .beginFromCurrentState]
    ) {
      self.flyer.transform = CGAffineTransform(rotationAngle: Self.tilt)
    }
  }

  override var isHighlighted: Bool {
    didSet {
      guard isHighlighted != oldValue else { return }
      // the strip to join lifts and straightens under a finger, as under the web's pointer
      let lifted = CGAffineTransform(translationX: 0, y: -2).rotated(by: -1.2 * .pi / 180)
      let resting = CGAffineTransform(rotationAngle: 2.4 * .pi / 180)
      UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
        self.strip.transform = self.isHighlighted ? lifted : resting
      }
    }
  }

  // MARK: Words

  private static func mono(_ text: String, size: CGFloat, spacing: CGFloat, color: UIColor) -> NSAttributedString {
    NSAttributedString(string: text.uppercased(), attributes: [
      .font: UIFont.cassetteMono(size: size, weight: .medium),
      .kern: size * spacing,
      .foregroundColor: color,
    ])
  }

  /// The show's name: the banner's condensed capitals at the card's 24, set close (line height 0.95).
  private static func display(_ text: String) -> NSAttributedString {
    let size: CGFloat = 24
    let font = UIFont.cassetteDisplay(size: size, weight: .extraBold)
    let line = ceil(size * 0.95)
    let style = NSMutableParagraphStyle()
    style.minimumLineHeight = line
    style.maximumLineHeight = line
    style.lineBreakMode = .byWordWrapping
    return NSAttributedString(string: text.uppercased(), attributes: [
      .font: font,
      .kern: -0.005 * size,
      .foregroundColor: UIColor.white,
      .paragraphStyle: style,
      // the line set closer than the face's own: the capitals sit down in it
      .baselineOffset: (line - font.lineHeight) / 4,
    ])
  }

  // MARK: Toner

  /// The copier's toner: a few white specks in the black, the event page's prints (the web's feTurbulence
  /// noise through its colour matrix, alpha = 2.4 × noise − 1.9). Made once, from a fixed seed, so the
  /// specks are the same on every launch.
  private static let tonerImage: UIImage = {
    let side = 180
    var seed: UInt64 = 7
    func next() -> Double {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Double(seed >> 11) / Double(1 << 53)
    }
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    for i in 0 ..< side * side {
      // three draws, as the web's noise of several octaves sits close to its middle: few pass 0.79
      let noise = (next() + next() + next()) / 3
      let alpha = min(1, max(0, 2.4 * noise - 1.9))
      guard alpha > 0 else { continue }
      let a = UInt8(alpha * 255)
      // premultiplied white
      pixels[i * 4] = a
      pixels[i * 4 + 1] = a
      pixels[i * 4 + 2] = a
      pixels[i * 4 + 3] = a
    }
    let space = CGColorSpaceCreateDeviceRGB()
    guard let provider = CGDataProvider(data: Data(pixels) as CFData),
          let image = CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
          )
    else { return UIImage() }
    return UIImage(cgImage: image, scale: 1, orientation: .up)
  }()
}

// MARK: - Parts

/// The show's name, its lines balanced (the web's text-wrap: balance): when it takes two lines, they're
/// drawn as near the same length as they'll go, so no word hangs on its own under the rest.
final class RadioNightTitle: UILabel {
  override func drawText(in rect: CGRect) {
    super.drawText(in: balanced(rect))
  }

  private func height(_ width: CGFloat) -> CGFloat {
    textRect(forBounds: CGRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude), limitedToNumberOfLines: 0).height
  }

  private func balanced(_ rect: CGRect) -> CGRect {
    let full = height(rect.width)
    var low: CGFloat = 1
    var high = rect.width
    while high - low > 1 {
      let mid = (low + high) / 2
      if height(mid) <= full { high = mid } else { low = mid }
    }
    return CGRect(x: rect.minX, y: rect.minY, width: ceil(high), height: rect.height)
  }
}

/// The red on-air light, its glow pulsing out from it (the web's `onair`).
final class RadioNightLight: UIView {
  private let glow = CALayer()

  override init(frame: CGRect) {
    super.init(frame: frame)
    let red = UIColor(red: 1, green: 59 / 255, blue: 48 / 255, alpha: 1)
    backgroundColor = red
    glow.backgroundColor = red.cgColor
    glow.opacity = 0
    layer.insertSublayer(glow, at: 0)
    isUserInteractionEnabled = false
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    layer.cornerRadius = bounds.width / 2
    glow.frame = bounds
    glow.cornerRadius = bounds.width / 2
  }

  /// The glow, every 2.4 seconds: out 10 past the light and gone by 70% of the beat. Asked again whenever
  /// the light comes back on screen, which drops a layer's animations.
  func pulse() {
    glow.removeAllAnimations()
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    let grow = CAKeyframeAnimation(keyPath: "transform.scale")
    grow.values = [1, (9 + 20) / 9.0, 1]
    grow.keyTimes = [0, 0.7, 1]
    let fade = CAKeyframeAnimation(keyPath: "opacity")
    fade.values = [0.6, 0, 0]
    fade.keyTimes = [0, 0.7, 1]
    let beat = CAAnimationGroup()
    beat.animations = [grow, fade]
    beat.duration = 2.4
    beat.repeatCount = .infinity
    beat.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
    glow.add(beat, forKey: "onair")
  }
}

/// The hour, a yellow line filling along the flyer's foot while a show is on.
final class RadioNightHour: UIView {
  private let done = CALayer()

  var through: CGFloat = 0 {
    didSet { if through != oldValue { setNeedsLayout() } }
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = UIColor.white.withAlphaComponent(0.14)
    done.backgroundColor = UIColor(red: 1, green: 1, blue: 85 / 255, alpha: 1).cgColor
    layer.addSublayer(done)
    isUserInteractionEnabled = false
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    CATransaction.begin()
    CATransaction.setAnimationDuration(UIAccessibility.isReduceMotionEnabled ? 0 : 1)
    CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
    done.frame = CGRect(x: 0, y: 0, width: bounds.width * through, height: bounds.height)
    CATransaction.commit()
  }
}

/// A strip of clear tape gone a little yellow, the paper under it showing through, torn at both ends.
final class RadioNightTape: UIView {
  private let film = CAGradientLayer()
  private let torn = CAShapeLayer()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    film.colors = [
      UIColor(red: 244 / 255, green: 236 / 255, blue: 206 / 255, alpha: 0.86).cgColor,
      UIColor(red: 232 / 255, green: 222 / 255, blue: 186 / 255, alpha: 0.8).cgColor,
      UIColor(red: 244 / 255, green: 236 / 255, blue: 206 / 255, alpha: 0.86).cgColor,
    ]
    film.locations = [0, 0.6, 1]
    film.startPoint = CGPoint(x: 0, y: 0.41)
    film.endPoint = CGPoint(x: 1, y: 0.59)
    film.mask = torn
    layer.addSublayer(film)
    layer.shadowColor = UIColor(red: 14 / 255, green: 12 / 255, blue: 11 / 255, alpha: 1).cgColor
    layer.shadowOpacity = 0.28
    layer.shadowRadius = 0.8
    layer.shadowOffset = CGSize(width: 0, height: 1)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    film.frame = bounds
    let w = bounds.width
    let h = bounds.height
    let edge: [(CGFloat, CGFloat)] = [
      (0, 0), (1, 0), (0.97, 0.2), (1, 0.4), (0.97, 0.6), (1, 0.8), (0.97, 1),
      (0, 1), (0.03, 0.8), (0, 0.6), (0.03, 0.4), (0, 0.2),
    ]
    let path = UIBezierPath()
    for (i, p) in edge.enumerated() {
      let point = CGPoint(x: p.0 * w, y: p.1 * h)
      if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
    }
    path.close()
    torn.path = path.cgPath
    layer.shadowPath = path.cgPath
  }
}
