//
//  PlayingNowWidget.swift
//  Cassette Player iOS fork: the Playing now widget
//
//  The song on now, its cover filling the widget, one key to play or pause (the founder's pick,
//  2026-12-19, of the two drawn options). The small size only: it is the one CarPlay shows, "scaled
//  up and in full color" (WidgetKit, Preparing widgets for additional contexts). The cover is the
//  widget's background and is kept in CarPlay and StandBy (not removable), because the record
//  leads; the words sit on the cover's dark foot, so they read in every context.
//
//  Taps: the key plays or pauses (PlayingNowKeyIntent, run in the app). Anywhere else opens Now
//  Playing on the phone; in a car with a touch screen the system opens Cassette's CarPlay screen
//  instead, and in a car without one nothing is tappable.
//

import ImageIO
import SwiftUI
import UIKit
import WidgetKit

// MARK: - PlayingNowEntry

struct PlayingNowEntry: TimelineEntry {
  let date: Date
  /// nil before anything has played.
  let card: CassetteNowCard?
}

// MARK: - PlayingNowProvider

struct PlayingNowProvider: TimelineProvider {
  func placeholder(in context: Context) -> PlayingNowEntry {
    PlayingNowEntry(date: .now, card: nil)
  }

  func getSnapshot(in context: Context, completion: @escaping (PlayingNowEntry) -> ()) {
    completion(PlayingNowEntry(date: .now, card: CassetteWidgetShelf.readCard()))
  }

  /// One entry and no schedule of its own: the app reloads the widget when the song or the play
  /// state changes, and the key's intent reloads it after every tap.
  func getTimeline(in context: Context, completion: @escaping (Timeline<PlayingNowEntry>) -> ()) {
    let entry = PlayingNowEntry(date: .now, card: CassetteWidgetShelf.readCard())
    completion(Timeline(entries: [entry], policy: .never))
  }
}

// MARK: - PlayingNowWidget

struct PlayingNowWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(
      kind: CassetteWidgetShelf.playingNowKind,
      provider: PlayingNowProvider()
    ) { entry in
      PlayingNowView(card: entry.card)
    }
    .configurationDisplayName("Playing now")
    .description("What's on, with a key to play or pause.")
    .supportedFamilies([.systemSmall])
    .containerBackgroundRemovable(false)
  }
}

// MARK: - PlayingNowView

struct PlayingNowView: View {
  let card: CassetteNowCard?

  @Environment(\.colorScheme)
  private var colorScheme

  var body: some View {
    Group {
      if let card {
        playing(card)
      } else {
        firstRun
      }
    }
    .widgetURL(CassetteWidgetShelf.nowPlayingURL)
  }

  // MARK: The song

  private func playing(_ card: CassetteNowCard) -> some View {
    let hasCover = !card.coverRungs.isEmpty
    return VStack(alignment: .leading, spacing: 0) {
      HStack {
        Spacer(minLength: 0)
        Button(intent: PlayingNowKeyIntent()) {
          WidgetPlayKey(glyph: glyph(for: card), dark: colorScheme == .dark)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(card.isPlaying ? (card.isLive ? "Stop" : "Pause") : "Play")
      }
      Spacer(minLength: 0)
      VStack(alignment: .leading, spacing: CassetteKitTokens.Space.xs) {
        Text(card.title)
          .kitRole(CassetteKitTokens.Roles.cardTitle, asWritten: true)
          .lineLimit(2)
          .minimumScaleFactor(0.85)
        Text(card.artist)
          .kitRole(CassetteKitTokens.Roles.metadata)
          .lineLimit(1)
          .opacity(0.86)
      }
      .foregroundStyle(
        hasCover ? WidgetPaper.ink(dark: true) : WidgetPaper
          .ink(dark: colorScheme == .dark)
      )
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .containerBackground(for: .widget) {
      if hasCover {
        CoverBackground(card: card)
      } else {
        WidgetPaper.surface(dark: colorScheme == .dark)
      }
    }
  }

  private func glyph(for card: CassetteNowCard) -> String {
    guard card.isPlaying else { return CassetteKitTokens.Play.roomPath }
    return card.isLive ? CassetteKitTokens.Play.roomStopPath : CassetteKitTokens.Play.roomPausePath
  }

  // MARK: Before anything has played

  private var firstRun: some View {
    Wordmark()
      .containerBackground(for: .widget) {
        WidgetPaper.surface(dark: colorScheme == .dark)
      }
  }
}

// MARK: - Wordmark

/// The Cassette wordmark (the launch screen's own art, shared from AmperfyKit's asset folder), read at
/// the size it is drawn: the file is 2704 pixels wide, far past what a widget may hold.
private struct Wordmark: View {
  @Environment(\.colorScheme)
  private var colorScheme
  @Environment(\.displayScale)
  private var displayScale

  private static let width: CGFloat = 118

  var body: some View {
    if let image = Self.load(
      colorScheme == .dark ? "LaunchLogo" : "LaunchLogo-light",
      maxPixel: Int((Self.width * displayScale).rounded(.up))
    ) {
      Image(uiImage: image)
        .resizable()
        .scaledToFit()
        .frame(width: Self.width)
        .accessibilityLabel("Cassette")
    }
  }

  private static func load(_ name: String, maxPixel: Int) -> UIImage? {
    guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
          let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
          ] as CFDictionary)
    else { return nil }
    return UIImage(cgImage: image)
  }
}

// MARK: - CoverBackground

/// The cover filling the widget, at the ladder rung its drawn size needs (the kit's own pick), with
/// the dark foot the words sit on, in the paper's sunken surface.
private struct CoverBackground: View {
  let card: CassetteNowCard

  @Environment(\.displayScale)
  private var displayScale

  var body: some View {
    GeometryReader { frame in
      ZStack {
        WidgetPaper.surface(dark: true)
        if let image = cover(for: frame.size) {
          Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: frame.size.width, height: frame.size.height)
            .clipped()
        }
        LinearGradient(stops: Self.footStops, startPoint: .top, endPoint: .bottom)
      }
    }
  }

  private func cover(for size: CGSize) -> UIImage? {
    let wanted = CassetteKitTokens.Images.pickRung(
      w: Double(size.width),
      h: Double(size.height),
      scale: Double(displayScale),
      aspect: CassetteKitTokens.Images.assumedCoverAspect
    )
    // The rung asked for, else the nearest one written above it, else the largest written.
    let rung = card.coverRungs.first { $0 >= wanted } ?? card.coverRungs.last
    guard let rung, let url = CassetteWidgetShelf.coverURL(rung: rung, version: card.coverVersion)
    else { return nil }
    return UIImage(contentsOfFile: url.path)
  }

  private static let footStops: [Gradient.Stop] = {
    let sunken = WidgetPaper.color(CassetteKitTokens.Color.surfaceSunken)
    // The foot of the drawing the founder picked (2026-12-19): clear over the top half, then the
    // sunken paper at 0.42, 0.66 and 0.86 down to the edge.
    return [
      Gradient.Stop(color: sunken.opacity(0), location: 0.46),
      Gradient.Stop(color: sunken.opacity(0.42), location: 0.62),
      Gradient.Stop(color: sunken.opacity(0.66), location: 0.82),
      Gradient.Stop(color: sunken.opacity(0.86), location: 1),
    ]
  }()
}

// MARK: - WidgetPlayKey

/// The kit's play key at a card's room (Control.card, 40) over a picture: the kit's own drawing
/// (CassettePlayDrawing, shared with the app) on the paper glass's wash and shadow (tokens.json
/// play.glass), held to the paper like CassettePaperGlass: light glass and dark ink on the light
/// paper, dark glass and cream ink on the dark. A widget draws no live glass, so it is the wash alone.
private struct WidgetPlayKey: View {
  let glyph: String
  let dark: Bool

  var body: some View {
    let room = CassetteKitTokens.Control.card
    let glass = CassetteKitTokens.Play.Glass.self
    ZStack {
      Circle()
        .fill(
          WidgetPaper.color(dark ? glass.darkWash : glass.lightWash)
            .opacity(dark ? glass.darkWashAlpha : glass.lightWashAlpha)
        )
        .shadow(
          color: WidgetPaper.color(dark ? glass.darkShadow : glass.lightShadow)
            .opacity(dark ? glass.darkShadowAlpha : glass.lightShadowAlpha),
          radius: glass.shadowBlur / 2,
          y: glass.shadowY
        )
      KitGlyph(source: glyph)
        .fill(WidgetPaper.ink(dark: dark))
    }
    .frame(width: room, height: room)
    .contentShape(Circle())
  }
}

// MARK: - KitGlyph

private struct KitGlyph: Shape {
  let source: String

  func path(in rect: CGRect) -> Path {
    let side = min(rect.width, rect.height)
    var path = Path(CassettePlayDrawing.path(source: source, side: side))
    path = path.offsetBy(dx: rect.midX - side / 2, dy: rect.midY - side / 2)
    return path
  }
}

// MARK: - WidgetPaper

/// The paper and its ink, from the kit's generated colours (CassetteKitTokens.Color): the light
/// paper's numbers are tokens.json's `light` values for the same roles.
enum WidgetPaper {
  static func color(_ rgb: UInt32) -> Color {
    Color(
      red: Double((rgb >> 16) & 0xFF) / 255,
      green: Double((rgb >> 8) & 0xFF) / 255,
      blue: Double(rgb & 0xFF) / 255
    )
  }

  static func ink(dark: Bool) -> Color {
    dark ? color(CassetteKitTokens.Color.textPrimary) : color(lightTextPrimary)
  }

  static func surface(dark: Bool) -> Color {
    dark ? color(CassetteKitTokens.Color.surfaceSunken) : color(lightSurfaceRaised)
  }

  // tokens.json color.textPrimary.light and color.surfaceRaised.light.
  private static let lightTextPrimary: UInt32 = 0x15110E
  private static let lightSurfaceRaised: UInt32 = 0xF8F1E4
}

// MARK: - Kit type roles

extension Text {
  /// A kit type role (CassetteKitTokens.Roles): its face, weight, size and tracking. `asWritten`
  /// keeps a name's own capitals where an older generated role still says capitals (the kit's
  /// tokens.json now marks card titles as written; the founder, 2026-12-16, names as written).
  func kitRole(_ role: CassetteKitTokens.TypeRole, asWritten: Bool = false) -> some View {
    font(.custom(Self.postScriptName(role), fixedSize: role.size))
      .tracking(role.kern)
      .textCase(role.upper && !asWritten ? .uppercase : nil)
  }

  private static func postScriptName(_ role: CassetteKitTokens.TypeRole) -> String {
    switch (role.face, role.weight) {
    case ("DM Mono", 500...): "DMMono-Medium"
    case ("DM Mono", _): "DMMono-Regular"
    case ("Barlow Condensed", 800...): "BarlowCondensed-ExtraBold"
    case ("Barlow Condensed", 700...): "BarlowCondensed-Bold"
    case ("Barlow Condensed", 600...): "BarlowCondensed-SemiBold"
    default: "BarlowCondensed-Regular"
    }
  }
}
