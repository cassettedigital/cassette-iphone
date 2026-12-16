//
//  GenericDetailTableHeader.swift
//  Amperfy
//
//  Created by Maximilian Bauer on 19.02.22.
//  Copyright (c) 2022 Maximilian Bauer. All rights reserved.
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

// MARK: - RecordName

/// A record's name on its own page (E-record-head: the founder's "B. Grows up", 2026-11-24, and
/// "No matter how long an album name is, we should always print it in full", 2026-11-27). The
/// album, playlist, mix and artist heads fit their name here (a station's name wraps in full under
/// its cover, as the website's station page does: no room, never cut).
///
/// No head holds a room for its name any more (the navigator's calls on 2026-12-02: a room three
/// lines tall left a hole under the cover or the fan for every short name). The album, playlist
/// and mix heads draw the website's stacked title, fitted big (`stacked`); the artist head draws
/// its name in the hero voice (`fit`). Either way the name meets its picture, a long one pushes
/// what's under it down, and a name that needs more than three lines steps down to the section
/// heading's voice (the shout), its floor, and wraps for every line it needs: never an ellipsis on
/// a record's own page. Shelves and grids still cut a long name to their lines.
///
/// Every name here is drawn as the artist writes it, at its size and at the floor alike: never in
/// capitals (C-names-as-written, the founder, 2026-12-16, card 1267: "Müssen nur wollen", dEUS and
/// bdrmm keep their spelling).
enum RecordName {
  struct Fit {
    /// The name, in its voice or at the floor.
    let text: NSAttributedString
  }

  /// Fits `name` to `width` in `voice`, or at the floor past three lines; `set` draws words in a
  /// voice, with the caller's colour, line height and alignment, and the name as written (the
  /// floor's shout role is otherwise set in capitals).
  static func fit(
    _ name: String,
    voice: CassetteTextStyle,
    width: CGFloat,
    set: (CassetteTextStyle, String) -> NSAttributedString
  )
    -> Fit {
    func height(_ text: NSAttributedString) -> CGFloat {
      ceil(text.boundingRect(
        with: CGSize(width: width, height: .greatestFiniteMagnitude),
        options: [.usesLineFragmentOrigin, .usesFontLeading],
        context: nil
      ).height)
    }
    let threeLines = height(set(voice, "A\nA\nA"))
    let whole = set(voice, name)
    if height(whole) <= threeLines + 1 {
      return Fit(text: whole)
    }
    return Fit(text: set(.shout, name))
  }

  /// Shows a fitted name in `label`: every line, wrapped at words, never cut.
  static func show(_ fit: Fit, in label: UILabel) {
    label.attributedText = fit.text
    label.numberOfLines = 0
    // after the text, so the label's own mode rules every line
    label.lineBreakMode = .byWordWrapping
    (label as? StackedNameLabel)?.drop = 0
  }

  // MARK: The stacked head

  /// A record head with the cover on top, as the website draws it below 760 (album.module.css; the
  /// founder, 2026-11-17: once it stacks, the whole top is centred; and 2026-12-02, "I kinda liked
  /// the dramatic header"). The album, playlist and mix heads draw their name here; the artist head
  /// keeps its room (`fit`).
  ///
  /// The name is fitted to its column as the website's stacked title is: as big as its longest
  /// word and its length allow, from 36 up to its length's cap, on lines 0.86 of its size apart
  /// and balanced, centred. Past three lines it steps down to the section heading's voice, its
  /// floor, and wraps for every line it needs. Nothing is held for it: the name meets the cover
  /// and a long one pushes the songs down. Never cut.
  struct Stacked {
    /// The name, centred, in its fitted size or at the floor.
    let text: NSAttributedString
    /// The website's box: every line at its line height.
    let height: CGFloat
    /// The narrowest width that keeps the same lines (the website's `text-wrap: balance`).
    let width: CGFloat
    /// How much higher TextKit sets a line's letters than the website does (`StackedNameLabel`).
    let drop: CGFloat
  }

  /// The website's stacked title size for `name` in a column `width` wide (album.module.css
  /// `.title` below 760, with shape.ts `titleFit`): clamp(36, the longest word's and the length's
  /// fit, the length's cap x 0.6 and never past 76). Lengths count as the website's do. The fit
  /// reads the kit's average letter for the name as written and the lines the whole name may fill
  /// (tokens.json hold.nameFit), the same numbers the website's and Android's heads read.
  static func stackedSize(_ name: String, width: CGFloat) -> CGFloat {
    let longestWord = name.split(whereSeparator: \.isWhitespace).map(\.utf16.count).max() ?? 0
    let word = CGFloat(max(4, longestWord))
    let length = CGFloat(max(1, name.utf16.count))
    let cap: CGFloat = length <= 12 ? 132 : length <= 24 ? 104 : length <= 40 ? 76 : 56
    let letter = CassetteKitTokens.Hold.nameLetter
    let lines = CassetteKitTokens.Hold.nameLines
    let fitted = min(width / (word * letter), width * lines / (length * letter))
    return max(36, min(fitted, min(cap * 0.6, 76)))
  }

  /// The stacked title's lines before it steps down (tokens.json hold.stackedLines).
  static let stackedLines = 3

  static func stacked(_ name: String, width: CGFloat, color: UIColor) -> Stacked {
    let size = stackedSize(name, width: width)
    // the website's title: ExtraBold tracked -0.012em, lines 0.86 apart, the name as written
    let voice = UIFont.cassetteDisplay(size: size, weight: .extraBold)
    let whole = stackedText(
      name,
      font: voice,
      kern: -0.012 * size,
      line: 0.86,
      color: color
    )
    if lineCount(whole, width: width, line: 0.86 * size) <= stackedLines {
      return stacked(whole, width: width, font: voice, line: 0.86 * size)
    }
    // the floor: the section heading's voice, lines 0.92 apart (the website's --t-head-small-page),
    // the name still as written though the shout sets our own words in capitals
    let floor = UIFont.cassette(.shout)
    let text = stackedText(
      name,
      font: floor,
      kern: CassetteTextStyle.shout.kern,
      line: 0.92,
      color: color
    )
    return stacked(text, width: width, font: floor, line: 0.92 * floor.pointSize)
  }

  /// Shows a stacked name in `label`: centred, every line, never cut.
  static func show(_ stacked: Stacked, in label: StackedNameLabel) {
    label.attributedText = stacked.text
    label.numberOfLines = 0
    label.lineBreakMode = .byWordWrapping
    label.drop = stacked.drop
  }

  private static func stacked(
    _ text: NSAttributedString,
    width: CGFloat,
    font: UIFont,
    line: CGFloat
  )
    -> Stacked {
    let lines = lineCount(text, width: width, line: line)
    // balance: the narrowest width that still takes the same lines
    var low = width / CGFloat(max(1, lines))
    var high = width
    while high - low > 1 {
      let mid = (low + high) / 2
      if lineCount(text, width: mid, line: line) <= lines { high = mid } else { low = mid }
    }
    // TextKit sits a short line's letters on its foot; CSS centres the face's height on it
    let drop = max(0, (font.ascender - font.descender - line) / 2)
    return Stacked(text: text, height: CGFloat(lines) * line, width: ceil(high), drop: drop)
  }

  private static func stackedText(
    _ words: String,
    font: UIFont,
    kern: CGFloat,
    line: CGFloat,
    color: UIColor
  )
    -> NSAttributedString {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    paragraph.minimumLineHeight = line * font.pointSize
    paragraph.maximumLineHeight = line * font.pointSize
    paragraph.lineBreakMode = .byWordWrapping
    return NSAttributedString(string: words, attributes: [
      .font: font,
      .foregroundColor: color,
      .kern: kern,
      .paragraphStyle: paragraph,
    ])
  }

  private static func lineCount(_ text: NSAttributedString, width: CGFloat, line: CGFloat) -> Int {
    let height = text.boundingRect(
      with: CGSize(width: width, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin],
      context: nil
    ).height
    return max(1, Int((height / line).rounded()))
  }
}

// MARK: - StackedNameLabel

/// A name on the website's line pitch. With lines shorter than the face (0.86 of its size), TextKit
/// sets each line's letters on its foot, `drop` higher than CSS sets them in the same box. So the
/// label draws its text `drop` lower and stands that much taller than the website's box: the
/// letters land where the website's do and nothing is clipped. Its holder sizes it to the box and
/// lets the foot hang over the gap below, as the website's line box does.
///
/// With a drop it measures and draws its text itself, the way `RecordName` counted its lines:
/// UILabel leaves out a line that misses its rect by a fraction of a point, and a two-line name
/// showed only its first line.
final class StackedNameLabel: UILabel {
  var drop: CGFloat = 0 {
    didSet {
      guard drop != oldValue else { return }
      invalidateIntrinsicContentSize()
      setNeedsDisplay()
    }
  }

  /// The text's height at `width`, every line, plus the drop.
  private func height(at width: CGFloat) -> CGFloat {
    guard let text = attributedText, width > 0 else { return 0 }
    let box = text.boundingRect(
      with: CGSize(width: width, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin],
      context: nil
    )
    return ceil(box.height + drop)
  }

  override var intrinsicContentSize: CGSize {
    let width = preferredMaxLayoutWidth > 0 ? preferredMaxLayoutWidth : bounds.width
    guard drop > 0, width > 0 else { return super.intrinsicContentSize }
    return CGSize(width: width, height: height(at: width))
  }

  override func sizeThatFits(_ size: CGSize) -> CGSize {
    guard drop > 0 else { return super.sizeThatFits(size) }
    return CGSize(width: size.width, height: height(at: size.width))
  }

  override func drawText(in rect: CGRect) {
    guard drop > 0, let text = attributedText else { return super.drawText(in: rect) }
    text.draw(
      with: CGRect(
        x: bounds.minX,
        y: bounds.minY + drop,
        width: bounds.width,
        height: .greatestFiniteMagnitude
      ),
      options: [.usesLineFragmentOrigin],
      context: nil
    )
  }
}

// MARK: - DetailHeroStyle

/// How a detail header draws its hero (phone-taste record pages). Every style is compact
/// width only: on iPad and Mac (regular width) each one keeps the classic side-by-side
/// layout.
enum DetailHeroStyle {
  /// Today's centred header (Genre, Podcast, Playlist edit).
  case classic
  /// The record head (album, playlist), the website's stacked head: the 240pt cover centred up
  /// top between the back and more buttons, then centred under it the name fitted big
  /// (`RecordName.stacked`), the answer line in the record's colour, the tracked meta line and
  /// the keys.
  case room
  /// The artist page: a full-bleed photo when the artist has their own, else a fan of
  /// their newest covers, else today's circle; the name in large caps.
  case artistHero
}

// MARK: - DetailHeaderConfiguration

struct DetailHeaderConfiguration {
  var entityContainer: PlayableContainable
  /// Weak: the header sits in the page's own table, so a strong page here kept every
  /// closed album, artist and podcast page in memory (BUG-447).
  weak var rootView: UIViewController?
  var tableView: UITableView
  var playShuffleInfoConfig: PlayShuffleInfoConfiguration?
  var descriptionText: String?
  /// cassette Patch 104 (Root 2): album/artist detail extend the scroll
  /// under the navigation bar so the artwork is the first content and the
  /// nav (back/overflow) floats over it. The header pads its top by the
  /// root view's safe-area inset instead of relying on the bar pushing
  /// the content down. Other detail screens leave this false and keep
  /// the below-the-bar layout.
  var extendsUnderNavigationBar: Bool = false
  /// phone-taste: the hero's look. `.classic` (the default) is today's header.
  var heroStyle: DetailHeroStyle = .classic
}

// MARK: - DetailSubtitleButton

/// Artist line on album detail: keeps the visual size of the title, but
/// expands the touch target vertically so it clears ~44pt.
private final class DetailSubtitleButton: UIButton {
  private let verticalHitSlop: CGFloat = 12

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    bounds.insetBy(dx: 0, dy: -verticalHitSlop).contains(point)
  }
}

// MARK: - DetailAnswerLabel

/// The room's answer line (an album's artist, a playlist's own description), in the answer
/// voice over up to three lines. A UIButton's configuration title cannot be held to a line
/// count, so the room draws the line here and keeps the artist link's behaviour: the same
/// 12pt vertical hit slop as DetailSubtitleButton, the link trait, and the push.
private final class DetailAnswerLabel: UILabel {
  private let verticalHitSlop: CGFloat = 12
  /// Set when the line is a link (the album artist).
  var onActivate: (() -> ())?

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    bounds.insetBy(dx: 0, dy: -verticalHitSlop).contains(point)
  }

  override func accessibilityActivate() -> Bool {
    guard let onActivate else { return false }
    onActivate()
    return true
  }
}

// MARK: - DetailCoverShadowView

/// The one cover shadow (`CoverShadow`, the website's) under a lit hero cover or a fan cover.
/// EntityImageView clips to its corners, so the shadow lives on its own view behind the cover,
/// the same size, on the cover's real shape (rounded rect, or an ellipse for the artist circle),
/// and is laid again when the paper changes.
private final class DetailCoverShadowView: UIView {
  /// The cover's corner and whether it is a circle.
  var shape: () -> (cornerRadius: CGFloat, oval: Bool) = { (0, false) }

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isUserInteractionEnabled = false
    registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (
      self: Self,
      _: UITraitCollection
    ) in
      self.setNeedsLayout()
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let shape = shape()
    CoverShadow.apply(
      to: layer,
      bounds: bounds,
      cornerRadius: shape.cornerRadius,
      oval: shape.oval,
      traits: traitCollection
    )
  }
}

// MARK: - DetailArtistPhotoView

/// The artist's own photo, full bleed: aspect fill biased toward the top quarter of the
/// picture (the mock's `object-position: 50% 25%`), fading out over its lower half.
private final class DetailArtistPhotoView: UIView {
  private let fade = CAGradientLayer()

  var image: UIImage? {
    didSet {
      layer.contents = image?.cgImage
      setNeedsLayout()
    }
  }

  /// Show `image`, cross-fading it in when it arrives after the hero is already laid out
  /// (the photo's geometry is in place from the first pass; only the picture is late).
  func show(_ image: UIImage?, fading: Bool) {
    if fading, window != nil {
      let fadeIn = CATransition()
      fadeIn.type = .fade
      fadeIn.duration = 0.25
      layer.add(fadeIn, forKey: "contents")
    }
    self.image = image
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    clipsToBounds = true
    layer.contentsGravity = .resize
    // The mock's mask: solid to 55%, clear at the bottom edge.
    fade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
    fade.locations = [0, 0.55, 1]
    layer.mask = fade
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    fade.frame = bounds
    layer.contentsRect = Self.contentsRect(imageSize: image?.size ?? .zero, in: bounds.size)
    CATransaction.commit()
  }

  /// The part of the image that fills `size`: the full width or height, the other axis
  /// cropped, centred horizontally and 25% down vertically.
  static func contentsRect(imageSize: CGSize, in size: CGSize) -> CGRect {
    guard imageSize.width > 0, imageSize.height > 0, size.width > 0, size.height > 0
    else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
    let imageAspect = imageSize.width / imageSize.height
    let viewAspect = size.width / size.height
    if imageAspect < viewAspect {
      // Taller than the frame: show the full width and a band of the height.
      let shown = imageAspect / viewAspect
      return CGRect(x: 0, y: (1 - shown) * 0.25, width: 1, height: shown)
    }
    let shown = viewAspect / imageAspect
    return CGRect(x: (1 - shown) * 0.5, y: 0, width: shown, height: 1)
  }
}

// MARK: - DetailCoverFanView

/// No photo: the artist's own newest records, up to three covers fanned 46pt over each
/// other, the second raised 14pt and in front (the mock's `.artistCovers`).
private final class DetailCoverFanView: UIView {
  static let coverSide: CGFloat = 150
  static let overlap: CGFloat = 46
  static let raise: CGFloat = 14
  static var height: CGFloat { coverSide + raise }

  private var hosts: [UIView] = []
  private(set) var albumIDs: [String] = []

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    backgroundColor = .clear
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func show(albums: [Album], theme: ThemePreference) {
    let shown = Array(albums.prefix(3))
    albumIDs = shown.map(\.id)
    hosts.forEach { $0.removeFromSuperview() }
    hosts = shown.map { album in
      // the one cover shadow (round 1202), in place of the fan's own black 0.5, radius 20, down 18
      let host = DetailCoverShadowView(frame: CGRect(
        x: 0,
        y: 0,
        width: Self.coverSide,
        height: Self.coverSide
      ))
      host.shape = { (CornerRadius.small.asCGFloat, false) }
      let cover = EntityImageView(frame: host.bounds)
      cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      cover.shape = .rounded(.small)
      cover.display(theme: theme, container: album)
      host.addSubview(cover)
      return host
    }
    // The second cover sits in front of its neighbours.
    for (index, host) in hosts.enumerated() where index != 1 {
      addSubview(host)
    }
    if hosts.count > 1 { addSubview(hosts[1]) }
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let count = CGFloat(hosts.count)
    guard count > 0 else { return }
    let step = Self.coverSide - Self.overlap
    let total = Self.coverSide + step * (count - 1)
    var x = (bounds.width - total) / 2
    for (index, host) in hosts.enumerated() {
      let y = index == 1 ? 0 : Self.raise
      host.frame = CGRect(x: x, y: y, width: Self.coverSide, height: Self.coverSide)
      x += step
    }
  }
}

// MARK: - GenericDetailTableHeader

/// cassette Patch 104 (Root 2): rebuilt programmatically. The old XIB was a
/// fixed-height block (424pt of hand-tuned constants) whose artwork lived in
/// a nested stack below the navigation bar — it could never be the top of
/// the scroll, and its IB-instantiated plain buttons + systemBackground
/// artwork backing leaked the iOS 26 default glass treatment (Root 1).
/// The header now self-sizes, owns no fixed frame constants, and the
/// artwork is the first content of the scroll view.
class GenericDetailTableHeader: UIView {
  /// The page title's bottom edge in this view's coordinates (nil while it is hidden): the bar
  /// and its small title arrive as this edge slides under the bar (DetailStickyHeaderSupport).
  var titleBottom: CGFloat? {
    guard !titleLabel.isHidden, titleLabel.superview != nil else { return nil }
    return titleLabel.convert(titleLabel.bounds, to: self).maxY
  }

  // MARK: Subviews

  let entityImage = EntityImageView(
    frame: CGRect(
      x: 0,
      y: 0,
      width: GenericDetailTableHeader.artworkSide,
      height: GenericDetailTableHeader.artworkSide
    )
  )

  private let titleLabel: StackedNameLabel = {
    let label = StackedNameLabel()
    label.font = UIFont.cassette(.heroTitle)
    label.textColor = UIColor.cassette(.textPrimary)
    label.numberOfLines = 2
    label.lineBreakMode = .byTruncatingTail
    label.setContentCompressionResistancePriority(.required, for: .vertical)
    // its own height, never stretched: in the name's room it sits on the foot (E-record-head)
    label.setContentHuggingPriority(UILayoutPriority(999), for: .vertical)
    return label
  }()

  private let nameTextField: UITextField = {
    let field = UITextField()
    field.font = UIFont.cassette(.heroTitle)
    field.textColor = UIColor.cassette(.textPrimary)
    field.isHidden = true
    field.setContentCompressionResistancePriority(.required, for: .vertical)
    return field
  }()

  // Patch 104 (Root 1): the XIB's invisible full-width system button behind
  // the subtitle label picked up the iOS 26 glass capsule. The subtitle is
  // now a single bare-configured button (label + action in one view).
  private let subtitleButton: UIButton = {
    let button = DetailSubtitleButton(configuration: .cassetteBare())
    button.configuration?.contentInsets = .zero
    return button
  }()

  /// phone-taste: the room's answer line (see DetailAnswerLabel).
  private let answerLabel: DetailAnswerLabel = {
    let label = DetailAnswerLabel()
    label.numberOfLines = 2
    label.lineBreakMode = .byTruncatingTail
    label.isHidden = true
    label.setContentCompressionResistancePriority(.required, for: .vertical)
    return label
  }()

  private let infoLabel: UILabel = {
    let label = UILabel()
    // Quiet mono caption (year / album·song counts) — not Barlow.
    label.font = UIFont.cassette(.caption)
    label.textColor = UIColor.cassette(.textSecondary)
    label.numberOfLines = 2
    label.setContentCompressionResistancePriority(.required, for: .vertical)
    return label
  }()

  private let descriptionLabel: UILabel = {
    let label = UILabel()
    label.font = UIFont.cassette(.body)
    label.textColor = UIColor.cassette(.textSecondary)
    label.numberOfLines = 0
    label.isHidden = true
    return label
  }()

  private let artworkWrap = UIView()
  private let playSlot: UIStackView = {
    let stack = UIStackView()
    stack.axis = .vertical
    return stack
  }()

  private let contentColumn: UIStackView = {
    let stack = UIStackView()
    stack.axis = .vertical
    stack.alignment = .fill
    stack.spacing = CassetteTheme.Spacing.xs
    return stack
  }()

  private let mainStack: UIStackView = {
    let stack = UIStackView()
    stack.axis = .vertical
    stack.alignment = .fill
    stack.spacing = CassetteTheme.Spacing.md
    return stack
  }()

  // MARK: phone-taste lighting

  /// Clips the record's glow at the header's bottom edge while letting it rise 300pt above
  /// the top for overscroll. The glow view inside spans exactly the header, so its scrim
  /// reaches the solid page at the header's bottom edge.
  private var glowClip: UIView?
  private var glowView: CoverGlowView?
  /// The cover's one shadow (`CoverShadow`), behind entityImage.
  private var coverShadow: DetailCoverShadowView?
  /// The artist's own photo, full bleed (artist hero only).
  private var artistPhotoView: DetailArtistPhotoView?
  /// The fan of the artist's newest covers (artist hero, no photo).
  private let fanView = DetailCoverFanView()
  private var fanConstraints: [NSLayoutConstraint] = []
  /// Artist hero with a photo: the hidden circle keeps only a horizontal position, so
  /// nothing asks the hidden artwork block for a height (the stack holds it at zero).
  private var photoConstraints: [NSLayoutConstraint] = []

  /// The record colour this page is lit with; nil until a host lights it (unlit pages,
  /// Genre/Podcast/Playlist edit, never are). Until then a lit style reads `.neutral`.
  private(set) var coverTint: CoverTint?

  /// Whether the artist's own photo is on the phone. Set synchronously from the file, so
  /// the hero opens in the photo's geometry; the picture fades in when it is decoded.
  private var hasArtistPhoto = false
  /// The photo file (and its modification date) shown or being decoded, and one that would
  /// not decode, so it is not tried again on every appearance.
  private var artistPhotoKey: String?
  private var unreadableArtistPhotoKey: String?
  /// Recently decoded artist photos by file and modification date, so opening an artist
  /// again shows the photo in the first frame. A few full-width photos at most.
  @MainActor
  private static let artistPhotoCache = PictureCaches.make("artist photos", megabytes: 24, countLimit: 3)
  /// The artist's newest credited records, for the fan when there is no photo.
  private var fanAlbums: [Album] = []

  var playShuffleInfoView: LibraryElementDetailTableHeaderView?
  var isEditing = false

  /// Optional one-line metadata that replaces the auto-generated info
  /// text (e.g. "2024 · 23m"). Detail VCs set this in their existing
  /// refresh path; nil falls back to the entity's default
  /// `info(for:details:)` output.
  ///
  /// cassette: an EMPTY string is meaningful and distinct from nil — it
  /// means "this screen has nothing worth putting on the line, show no
  /// line." Previously empty was treated like nil and fell through to the
  /// verbose default, so a record with no year and no duration couldn't
  /// end up with a clean header.
  var metadataOverride: String? {
    didSet { refresh() }
  }

  /// phone-taste: the line under the title when it is not the entity's own subtitle (a
  /// playlist's description, shown verbatim). nil falls back to the entity's subtitle (an
  /// album's artist).
  var answerLine: String? {
    didSet {
      guard answerLine != oldValue else { return }
      refresh()
    }
  }

  // MARK: Layout constants

  /// Square artwork side (album / playlist / genre / podcast).
  private static let artworkSide: CGFloat = 240.0
  /// Artist photos render as a slightly smaller circle so the tightened
  /// picture/title/subtitle block reads as one unit.
  private static let artistCircleDiameter: CGFloat = 200.0

  /// The record room's measures (phone.module.css .room, .albumHead, .artistLine, .meta,
  /// .metaAlone, .actions).
  private enum Room {
    static let sideMargin: CGFloat = 22
    static let coverToTitle: CGFloat = 24
    static let titleToLine: CGFloat = 6
    static let lineToMeta: CGFloat = 10
    static let titleToMetaAlone: CGFloat = 10
    static let metaToActions: CGFloat = 18
    static let bottom: CGFloat = 24
    /// The artist name sits 8pt over its meta line (.artistName margin-bottom).
    static let nameToMeta: CGFloat = 8
  }

  /// The artist hero's measures (.artistPhoto, .artistHead, .artistCovers).
  private enum ArtistHero {
    static let photoHeight: CGFloat = 400
    /// The name climbs this far up into the photo's faded foot.
    static let photoOverlap: CGFloat = 92
  }

  /// The name's holder. On the album and playlist heads (`.room`) it is the website's stacked
  /// title's box, holding nothing more (`RecordName.Stacked`). Every other head, the artist's
  /// included, hugs its name: no room is held (the navigator's call on 2026-12-02).
  private let titleRoom = UIView()
  private var titleRoomHeight: NSLayoutConstraint?
  /// The name hugged by its holder (the artist head, the classic head).
  private var roomConstraints: [NSLayoutConstraint] = []
  /// The stacked name: centred in its box at its balanced width, its foot hanging over the gap.
  private var stackedConstraints: [NSLayoutConstraint] = []
  private var stackedWidth: NSLayoutConstraint?
  /// The lit head's whole name, refitted whenever the width is known.
  private var roomName: String?
  /// The artist head's voice while the name fits three lines (the album and playlist heads fit
  /// their own size, `RecordName.stacked`).
  private var roomStyle: CassetteTextStyle = .heroName
  private var roomLineHeight: CGFloat = 0.9

  private enum HeroLayout {
    case classic
    case room
    case artistPhoto
    case artistFan
    case artistCircle

    var isLit: Bool { self != .classic }
    var isArtist: Bool { self == .artistPhoto || self == .artistFan || self == .artistCircle }
  }

  private var heroLayout: HeroLayout {
    guard let config, isCompactWidth else { return .classic }
    switch config.heroStyle {
    case .classic:
      return .classic
    case .room:
      return .room
    case .artistHero:
      if hasArtistPhoto { return .artistPhoto }
      if !fanAlbums.isEmpty { return .artistFan }
      return .artistCircle
    }
  }

  private var config: DetailHeaderConfiguration?

  private var artworkWidthConstraint: NSLayoutConstraint!
  private var playSlotHeightConstraint: NSLayoutConstraint!
  private var compactConstraints: [NSLayoutConstraint] = []
  private var regularConstraints: [NSLayoutConstraint] = []
  private var lastLayoutWidth: CGFloat = 0

  // MARK: Creation

  public static func createTableHeader(configuration: DetailHeaderConfiguration)
    -> GenericDetailTableHeader? {
    let header = GenericDetailTableHeader(frame: CGRect(
      x: 0,
      y: 0,
      width: configuration.rootView?.view.bounds.size.width ?? configuration.tableView.bounds.width,
      height: 1000 // corrected in viewDidLayoutSubviews once nav bar geometry is available
    ))
    header.prepare(configuration: configuration)
    configuration.tableView.tableHeaderView = header
    header.resizeToFit()
    return header
  }

  func prepare(configuration: DetailHeaderConfiguration) {
    config = configuration
    config?.playShuffleInfoConfig?.isEmbeddedInOtherView = true
    // cassette Polish 2 (D1): hand the embedded action bar the entity + root VC
    // so its heart can favorite the container and its overflow can open the
    // entity context menu — no per-VC wiring needed.
    config?.playShuffleInfoConfig?.favoriteEntity = configuration.entityContainer
    config?.playShuffleInfoConfig?.rootViewController = configuration.rootView

    buildHierarchyIfNeeded()

    if let playShuffleInfoConfig = config?.playShuffleInfoConfig {
      playShuffleInfoView = ViewCreator<LibraryElementDetailTableHeaderView>.createFromNib()
      playSlot.addArrangedSubview(playShuffleInfoView!)
      playShuffleInfoView?.prepare(configuration: playShuffleInfoConfig)
      playSlot.isHidden = false
    } else {
      playSlot.isHidden = true
    }

    if let descriptionText = configuration.descriptionText {
      descriptionLabel.text = descriptionText
      descriptionLabel.isHidden = false
    } else {
      descriptionLabel.isHidden = true
    }

    configureArtworkPresentation()
    if configuration.heroStyle == .artistHero {
      refreshArtistPhoto()
    }
    applyLayout()
    refresh()
    registerForTraitChanges(
      [UITraitUserInterfaceStyle.self, UITraitHorizontalSizeClass.self],
      handler: { (self: Self, _: UITraitCollection) in
        self.applyLayout()
        self.refresh()
        self.resizeToFit()
      }
    )
  }

  private var didBuildHierarchy = false

  private func buildHierarchyIfNeeded() {
    guard !didBuildHierarchy else { return }
    didBuildHierarchy = true

    backgroundColor = .clear
    // The header sits under the status/navigation bars at rest, so UIKit
    // propagates that covered region into its safeAreaInsets; with the
    // default insetsLayoutMarginsFromSafeArea the layoutMarginsGuide would
    // add it ON TOP of the manual bar clearance from resizeToFit, doubling
    // the gap above the artwork (and re-measuring it during scroll).
    insetsLayoutMarginsFromSafeArea = false
    directionalLayoutMargins = NSDirectionalEdgeInsets(
      top: CassetteTheme.Spacing.md,
      leading: UIView.defaultMarginX,
      bottom: CassetteTheme.Spacing.lg,
      trailing: UIView.defaultMarginX
    )

    subtitleButton.addTarget(self, action: #selector(subtitleButtonPressed), for: .touchUpInside)
    answerLabel.addGestureRecognizer(UITapGestureRecognizer(
      target: self,
      action: #selector(subtitleButtonPressed)
    ))

    entityImage.translatesAutoresizingMaskIntoConstraints = false
    artworkWrap.translatesAutoresizingMaskIntoConstraints = false
    mainStack.translatesAutoresizingMaskIntoConstraints = false
    fanView.translatesAutoresizingMaskIntoConstraints = false

    artworkWrap.addSubview(entityImage)
    artworkWrap.addSubview(fanView)
    fanView.isHidden = true

    titleRoom.translatesAutoresizingMaskIntoConstraints = false
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    titleRoom.addSubview(titleLabel)
    let hug = titleLabel.topAnchor.constraint(equalTo: titleRoom.topAnchor)
    hug.priority = .defaultLow
    // at least the room: a name that needs more lines than its room grows it (E-record-head)
    let room = titleRoom.heightAnchor.constraint(greaterThanOrEqualToConstant: 0)
    room.priority = UILayoutPriority(999)
    titleRoomHeight = room
    roomConstraints = [
      titleLabel.bottomAnchor.constraint(equalTo: titleRoom.bottomAnchor),
      titleLabel.leadingAnchor.constraint(equalTo: titleRoom.leadingAnchor),
      titleLabel.trailingAnchor.constraint(equalTo: titleRoom.trailingAnchor),
      titleLabel.topAnchor.constraint(greaterThanOrEqualTo: titleRoom.topAnchor),
      hug,
    ]
    // the stacked name: the box is the website's, the label a drop taller (StackedNameLabel)
    let stackedWidth = titleLabel.widthAnchor.constraint(equalToConstant: 0)
    stackedWidth.priority = UILayoutPriority(999)
    self.stackedWidth = stackedWidth
    stackedConstraints = [
      titleLabel.topAnchor.constraint(equalTo: titleRoom.topAnchor),
      titleLabel.centerXAnchor.constraint(equalTo: titleRoom.centerXAnchor),
      titleLabel.widthAnchor.constraint(lessThanOrEqualTo: titleRoom.widthAnchor),
      stackedWidth,
    ]
    NSLayoutConstraint.activate(roomConstraints)
    contentColumn.addArrangedSubview(titleRoom)
    contentColumn.addArrangedSubview(nameTextField)
    contentColumn.addArrangedSubview(subtitleButton)
    contentColumn.addArrangedSubview(answerLabel)
    contentColumn.addArrangedSubview(infoLabel)
    contentColumn.addArrangedSubview(playSlot)
    contentColumn.addArrangedSubview(descriptionLabel)
    // Breathing room: tight type block, then air before the action bar and
    // the optional description.
    contentColumn.setCustomSpacing(CassetteTheme.Spacing.lg, after: infoLabel)
    contentColumn.setCustomSpacing(CassetteTheme.Spacing.lg, after: playSlot)

    mainStack.addArrangedSubview(artworkWrap)
    mainStack.addArrangedSubview(contentColumn)
    addSubview(mainStack)

    artworkWidthConstraint = entityImage.widthAnchor
      .constraint(equalToConstant: Self.artworkSide)
    playSlotHeightConstraint = playSlot.heightAnchor.constraint(
      equalToConstant: LibraryElementDetailTableHeaderView.prominentBarHeight
    )

    // The horizontal stack-to-margins pins are dropped just below required so
    // the transient UITableView layout pass that sizes the header at width 0
    // ('UIView-Encapsulated-Layout-Width == 0', before it knows the real
    // width) can't force an unsatisfiable conflict against the 25pt side
    // margins + the 240pt artwork. At the real width nothing competes with
    // them, so they resolve exactly and layout is unchanged. The vertical
    // pins stay required — they drive the self-sizing height and never
    // conflict with a width-0 pass.
    let leadingPin = mainStack.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor)
    let trailingPin = mainStack.trailingAnchor
      .constraint(equalTo: layoutMarginsGuide.trailingAnchor)
    leadingPin.priority = UILayoutPriority(999)
    trailingPin.priority = UILayoutPriority(999)

    NSLayoutConstraint.activate([
      mainStack.topAnchor.constraint(equalTo: layoutMarginsGuide.topAnchor),
      mainStack.bottomAnchor.constraint(equalTo: layoutMarginsGuide.bottomAnchor),
      leadingPin,
      trailingPin,

      entityImage.widthAnchor.constraint(equalTo: entityImage.heightAnchor),
      entityImage.topAnchor.constraint(equalTo: artworkWrap.topAnchor),
      artworkWidthConstraint,
      playSlotHeightConstraint,
    ])

    compactConstraints = [
      entityImage.centerXAnchor.constraint(equalTo: artworkWrap.centerXAnchor),
      entityImage.bottomAnchor.constraint(equalTo: artworkWrap.bottomAnchor),
    ]
    regularConstraints = [
      entityImage.leadingAnchor.constraint(equalTo: artworkWrap.leadingAnchor),
      entityImage.bottomAnchor.constraint(lessThanOrEqualTo: artworkWrap.bottomAnchor),
      artworkWrap.widthAnchor.constraint(equalToConstant: Self.artworkSide),
    ]
    // Artist hero without a photo: the fan sets the artwork block's height; the (hidden)
    // circle only keeps a horizontal position.
    fanConstraints = [
      entityImage.centerXAnchor.constraint(equalTo: artworkWrap.centerXAnchor),
      fanView.topAnchor.constraint(equalTo: artworkWrap.topAnchor),
      fanView.bottomAnchor.constraint(equalTo: artworkWrap.bottomAnchor),
      fanView.leadingAnchor.constraint(equalTo: artworkWrap.leadingAnchor),
      fanView.trailingAnchor.constraint(equalTo: artworkWrap.trailingAnchor),
      fanView.heightAnchor.constraint(equalToConstant: DetailCoverFanView.height),
    ]
    photoConstraints = [
      entityImage.centerXAnchor.constraint(equalTo: artworkWrap.centerXAnchor),
    ]
  }

  // cassette redesign (Surface 1) + Patch 104 (Root 3): the artist photo is
  // a clean circular crop owned by EntityImageView's shape — correct on
  // layout and after async image loads. Everything else keeps the squared
  // rounded crop.
  private func configureArtworkPresentation() {
    guard let entityContainer = config?.entityContainer else { return }
    // cassette: the artist photo is a circular crop. Album covers use a much
    // smaller corner radius (.verySmall = 3pt, vs the .small = 5pt everything
    // else uses) so a bordered / framed cover keeps crisp corners instead of
    // having its border shaved off by the rounding. Other non-artist entities
    // (playlists, podcasts, genres) keep the standard .small.
    if entityContainer is Artist {
      entityImage.shape = .circle
    } else {
      entityImage.shape = .rounded(heroCornerRadius(for: entityContainer))
    }
  }

  /// The hero's corner: an album's 3pt, everything else 5pt. `refresh()` hands it to
  /// `display`, which otherwise puts every cover back to 5pt (BUG-454).
  private func heroCornerRadius(for entityContainer: PlayableContainable) -> CornerRadius {
    entityContainer is Album ? .verySmall : .small
  }

  private var isCompactWidth: Bool {
    traitCollection.horizontalSizeClass == .compact
  }

  private func applyLayout() {
    let compact = isCompactWidth
    let layout = heroLayout
    NSLayoutConstraint.deactivate(
      regularConstraints + compactConstraints + fanConstraints + photoConstraints
    )
    if !compact {
      NSLayoutConstraint.activate(regularConstraints)
    } else if layout == .artistFan {
      NSLayoutConstraint.activate(fanConstraints)
    } else if layout == .artistPhoto {
      // The artwork block is hidden in the stack (height 0). Pinning the 200pt circle's
      // bottom to it, as compactConstraints do, would fight that on every layout pass.
      NSLayoutConstraint.activate(photoConstraints)
    } else {
      NSLayoutConstraint.activate(compactConstraints)
    }
    mainStack.axis = compact ? .vertical : .horizontal
    mainStack.alignment = compact ? .fill : .top
    switch layout {
    case .room:
      mainStack.spacing = Room.coverToTitle
    case .artistCircle, .artistFan:
      // the record head's gap under its picture (the navigator's call on 2026-12-02)
      mainStack.spacing = Room.coverToTitle
    case .artistPhoto, .classic:
      mainStack.spacing = compact ? CassetteTheme.Spacing.md : CassetteTheme.Spacing.xl
    }
    // The page gutter: 22 in the lit styles, today's 25 otherwise. The top margin is
    // resizeToFit's (the bar clearance), so it is kept as it is.
    let side = layout.isLit ? Room.sideMargin : UIView.defaultMarginX
    let bottom = layout.isLit ? Room.bottom : CassetteTheme.Spacing.lg
    let margins = NSDirectionalEdgeInsets(
      top: directionalLayoutMargins.top,
      leading: side,
      bottom: bottom,
      trailing: side
    )
    if directionalLayoutMargins != margins {
      directionalLayoutMargins = margins
    }
    // The artist hero draws its photo or its fan in place of the circle.
    artworkWrap.isHidden = layout == .artistPhoto
    entityImage.isHidden = layout == .artistFan
    fanView.isHidden = layout != .artistFan
    artistPhotoView?.isHidden = layout != .artistPhoto
    applyShadowVisibility()
    artworkWidthConstraint.constant = (compact && config?.entityContainer is Artist)
      ? Self.artistCircleDiameter
      : Self.artworkSide
    let isProminent = config?.playShuffleInfoConfig?.usesProminentPlayButton ?? false
    playSlotHeightConstraint.constant = (compact && isProminent)
      ? LibraryElementDetailTableHeaderView.prominentBarHeight
      : 40.0
  }

  /// Self-sizing replacement for the old fixed-height constant zoo. Sizes the
  /// header as topInset + mainStackHeight + bottomInset so the margin and the
  /// frame always land together — no transient constraint break, no
  /// "Unable to simultaneously satisfy constraints" from Auto Layout.
  func resizeToFit() {
    guard let config else { return }
    // cassette (header-pop fix, round 3): hard freeze for the whole pop. While
    // the host VC is mid-transition out of the stack, ANY re-measure here would
    // reset the table's content layout and snap the scrolled-collapsed hero back
    // to expanded ("pops in"). The reassignment guard below (round 2) covered
    // only one trigger; this covers all of them for the transition's duration.
    if (config.rootView as? BasicTableViewController)?.isHeaderTransitionFrozen == true {
      return
    }
    let tableWidth = config.tableView.bounds.width > 0
      ? config.tableView.bounds.width
      : config.rootView?.view.bounds.width ?? 0
    guard tableWidth > 0 else { return }

    // Determine the desired top clearance.
    // For screens that extend under the nav bar the inset is the STATUS-BAR
    // height (= nav bar's minY in window space) so art starts at the button
    // line, not below it. Guard: if neither value is available yet (early
    // viewDidLoad call before the window hierarchy is settled) return — the
    // VC's viewDidLayoutSubviews will call us back with correct geometry.
    let topInset: CGFloat
    if config.extendsUnderNavigationBar {
      let navBarMinY = config.rootView?.navigationController?.navigationBar.frame.minY ?? 0
      let safeTop = config.rootView?.view.safeAreaInsets.top ?? 0
      guard navBarMinY > 0 || safeTop > 0 else { return }
      let statusBarH = navBarMinY > 0 ? navBarMinY : safeTop
      switch heroLayout {
      case .artistPhoto:
        // phone-taste: the photo starts at y = 0 under the status bar and the name
        // climbs 92pt into its faded foot (.artistHead margin-top -92).
        topInset = ArtistHero.photoHeight - ArtistHero.photoOverlap
      case .artistFan:
        // The fan starts just under the back and more buttons (.artistCovers).
        topInset = statusBarH + 44
      case .classic, .room, .artistCircle:
        topInset = statusBarH + CassetteTheme.Spacing.sm
      }
    } else {
      topInset = directionalLayoutMargins.top
    }
    let bottomInset = directionalLayoutMargins.bottom

    // Measure the main content stack independently of the header's current
    // frame and margins so topInset + stackHeight + bottomInset are computed
    // together. Setting margins.top on a small frame first, then calling
    // systemLayoutSizeFitting on the whole view, creates a window where the
    // layout engine sees e.g. margins.top=70 inside a frame.height=100 — the
    // artwork's 240×240 + labels are crushed to ~14pt and a constraint breaks.
    let hInset = directionalLayoutMargins.leading + directionalLayoutMargins.trailing
    let innerWidth = max(0, tableWidth - hInset)
    if roomName != nil, innerWidth != lastRoomWidth {
      fitRoomTitle(width: innerWidth)
    }
    let stackH = mainStack.systemLayoutSizeFitting(
      CGSize(width: innerWidth, height: UIView.layoutFittingCompressedSize.height),
      withHorizontalFittingPriority: .required,
      verticalFittingPriority: .fittingSizeLevel
    ).height
    let newHeight = ceil(topInset + stackH + bottomInset)

    // Apply margin and frame together — they're always in sync from here on.
    if directionalLayoutMargins.top != topInset {
      directionalLayoutMargins.top = topInset
    }

    guard newHeight != frame.height || tableWidth != lastLayoutWidth else { return }
    // Defer mid-scroll re-measures: re-assigning tableHeaderView while dragging
    // mutates frame.maxY mid-flight, giving updateAlpha a spurious progress
    // spike → title flashes in then drops. The scroll-end hooks in both detail
    // VCs land the deferred size once the scroll settles.
    if config.tableView.isDragging || config.tableView.isDecelerating { return }

    // cassette: do NOT re-measure while the host VC is leaving the stack (a pop,
    // including the interactive edge-swipe). For the screens that extend under
    // the nav bar, `topInset` is derived from the nav bar's minY / the view's
    // top safe-area inset (see above) — both of which SHIFT mid-pop as UIKit
    // transitions the bar toward the destination's large-title layout. That
    // makes `newHeight` differ, and re-assigning `tableHeaderView` here resets
    // the table's content layout, snapping the scrolled-collapsed hero back to
    // expanded ("pops in") for the duration of the swipe. The VC is leaving, so
    // its header never needs a new size; skip. (Push-in sizing is unaffected —
    // the pushed VC is moving TO, not FROM, its parent. A cancelled pop
    // self-heals: viewIsAppearing recomputes the sticky-title alpha from the
    // preserved offset, and the next settled layout re-measures if needed.)
    guard let rootView = config.rootView,
          !rootView.isMovingFromParent, !rootView.isBeingDismissed else { return }

    lastLayoutWidth = tableWidth
    UIView.performWithoutAnimation {
      frame = CGRect(x: 0, y: 0, width: tableWidth, height: newHeight)
      // Re-assigning makes the table view pick up the new frame.
      config.tableView.tableHeaderView = self
    }
  }

  func refresh() {
    guard let config = config else { return }
    let entityContainer = config.entityContainer
    let theme = appDelegate.storage.settings.accounts.getSetting(entityContainer.account?.info).read
      .themePreference
    entityImage.display(
      theme: theme,
      container: entityContainer,
      cornerRadius: heroCornerRadius(for: entityContainer)
    )

    let layout = heroLayout
    let tint = coverTint ?? .neutral
    applyTitle(name: entityContainer.name, layout: layout)

    // The line under the title: a playlist's own description, else the entity's subtitle
    // (an album's artist, the tappable link).
    let lineText = answerLine ?? entityContainer.subtitle
    let lineIsLink = entityContainer is Album && answerLine == nil
    if layout.isLit {
      // phone-taste: the answer voice in the record's colour (never brand orange), up to
      // two lines for an album and three for a playlist.
      subtitleButton.isHidden = true
      if let lineText, !lineText.isEmpty {
        answerLabel.attributedText = NSAttributedString.cassette(
          lineText,
          .answer,
          color: tint.text,
          alignment: .center,
          lineHeightMultiple: 1.05
        )
        // E-record-head (design wave 6): on a lit record head the artist is one line, cut with an
        // ellipsis and whole for VoiceOver, so the facts and keys under it never move.
        answerLabel.numberOfLines = heroLayout == .room ? 1 : (entityContainer is Album ? 2 : 3)
        answerLabel.lineBreakMode = .byTruncatingTail
        answerLabel.isHidden = false
        answerLabel.isUserInteractionEnabled = lineIsLink
        answerLabel.accessibilityTraits = lineIsLink ? .link : .staticText
        answerLabel.onActivate = lineIsLink ? { [weak self] in self?.subtitleButtonPressed() } : nil
      } else {
        answerLabel.isHidden = true
      }
    } else {
      answerLabel.isHidden = true
      // Album artist is the tappable link (Barlow). Other entities keep quiet mono
      // under the title. Year lives on infoLabel in mono caption. A lit page (an album
      // at regular width) colours the link from its record instead of brand orange.
      var subtitleAttributes = AttributeContainer()
      subtitleAttributes.font = UIFont.cassette(lineIsLink ? .rowTitle : .cardSubtitle)
      subtitleAttributes.foregroundColor = lineIsLink
        ? (coverTint ?? .neutral).text // the warm neutral, never orange, before the cover is read (I-T4)
        : UIColor.cassette(.textSecondary)
      if let lineText {
        subtitleButton.configuration?.attributedTitle = AttributedString(
          lineText,
          attributes: subtitleAttributes
        )
        subtitleButton.isHidden = false
        subtitleButton.isUserInteractionEnabled = lineIsLink
        subtitleButton.accessibilityTraits = lineIsLink ? .link : .staticText
      } else {
        subtitleButton.isHidden = true
      }
    }

    let infoText: String
    if let metadataOverride {
      // Patch 026: detail VCs supply a curated metadata line (e.g.
      // "2024 · 23m") so we skip the verbose default info text. Empty is a
      // deliberate "no line" (see the property doc), not a fall-through.
      infoText = metadataOverride
    } else {
      var isCountInfoHidden = false
      if let playShuffleInfoConfig = config.playShuffleInfoConfig {
        isCountInfoHidden = !playShuffleInfoConfig.isInfoAlwaysHidden && playShuffleInfoConfig
          .isShuffleHidden && !isCompactWidth
      }
      let detailLevel = isCountInfoHidden ? DetailType.noCountInfo : DetailType.long
      infoText = entityContainer.info(
        for: entityContainer.account?.apiType.asServerApiType,
        details: DetailInfoType(type: detailLevel, settings: appDelegate.storage.settings)
      )
    }
    infoLabel.isHidden = infoText.isEmpty
    if layout.isLit {
      // phone-taste: the tracked mono meta in capitals, ink2.
      infoLabel.attributedText = NSAttributedString.cassette(
        infoText,
        .meta,
        color: .cassette(.textSecondary),
        alignment: .center
      )
    } else {
      infoLabel.attributedText = nil
      infoLabel.font = UIFont.cassette(.caption)
      infoLabel.textColor = UIColor.cassette(.textSecondary)
      infoLabel.text = infoText
    }

    if layout.isLit {
      applyLitSpacing(layout: layout, hasMeta: !infoText.isEmpty)
    } else {
      contentColumn.setCustomSpacing(UIStackView.spacingUseDefault, after: titleRoom)
      // Quiet meta (year) sits tight under the artist. When that line is absent,
      // keep real air between artist and the play controls — a hidden infoLabel
      // collapses its trailing spacing and used to leave play crushed under the
      // artist (stack default xs).
      if !subtitleButton.isHidden {
        if infoText.isEmpty {
          contentColumn.setCustomSpacing(CassetteTheme.Spacing.lg, after: subtitleButton)
        } else {
          // Year under artist: stack default xs (4) was too tight against the
          // UIButton subtitle's intrinsic padding; 2 was worse. Match the air
          // between title and artist (xs) plus a little — 8pt reads as one
          // quiet meta line, not glued to the name.
          contentColumn.setCustomSpacing(8, after: subtitleButton)
        }
      }
      contentColumn.setCustomSpacing(CassetteTheme.Spacing.lg, after: infoLabel)
    }

    // Every head is centred under its picture on a phone, as the website's album and artist pages
    // are below 760 (the founder, 2026-11-17; the navigator, 2026-12-02), its keys sharing the
    // column as equal parts (the founder, 2026-12-04). The lit labels carry
    // their alignment in their attributed text (with the line height), so the label-wide
    // alignment is only set for the classic header.
    let centred = isCompactWidth
    let textAlignment: NSTextAlignment = centred ? .center : .left
    if !layout.isLit {
      titleLabel.textAlignment = textAlignment
      infoLabel.textAlignment = textAlignment
    }
    nameTextField.textAlignment = textAlignment
    descriptionLabel.textAlignment = centred ? .center : .natural
    playShuffleInfoView?.keyAlignment = centred ? .stretch : .leading
    subtitleButton.contentHorizontalAlignment = centred ? .center : .leading

    if isEditing {
      titleLabel.isHidden = true
      titleRoom.isHidden = true
      nameTextField.isHidden = false
      nameTextField.text = entityContainer.name
    } else {
      titleLabel.isHidden = false
      titleRoom.isHidden = false
      nameTextField.isHidden = true
    }

    playShuffleInfoView?.refresh()
    resizeToFit()
  }

  /// The title in the header's voice: today's Barlow Bold 30, the stacked ExtraBold name, or the
  /// artist hero's 46pt name with a soft shadow, each as the artist writes it.
  private func applyTitle(name: String, layout: HeroLayout) {
    useStackedName(layout == .room)
    switch layout {
    case .classic:
      roomName = nil
      titleRoomHeight?.isActive = false
      titleLabel.drop = 0
      titleLabel.attributedText = nil
      titleLabel.font = UIFont.cassette(.heroTitle)
      titleLabel.textColor = UIColor.cassette(.textPrimary)
      titleLabel.text = name
      titleLabel.numberOfLines = 2
      titleLabel.lineBreakMode = .byTruncatingTail
      titleLabel.preferredMaxLayoutWidth = 0
      titleLabel.adjustsFontSizeToFitWidth = false
      titleLabel.accessibilityLabel = nil
      titleLabel.layer.shadowOpacity = 0
    case .room:
      // the website's stacked title (RecordName.stacked): its size, line and box are its own
      roomName = name
      titleLabel.adjustsFontSizeToFitWidth = false
      titleLabel.accessibilityLabel = name
      titleLabel.layer.shadowOpacity = 0
      fitRoomTitle(width: lastRoomWidth)
    case .artistPhoto, .artistFan, .artistCircle:
      // the artist's name keeps the record heads' room (R2-head.long-name, design wave 6): it
      // was shrunk to fit, broke inside a word and was cut silently
      roomName = name
      roomStyle = .heroName
      roomLineHeight = 0.9
      titleLabel.adjustsFontSizeToFitWidth = false
      titleLabel.accessibilityLabel = name
      // The mock's text-shadow (0 2px 18px rgba(0,0,0,.5)) lifts the name off a photo; on the
      // paper, beside a fan or a circle, it smudged.
      titleLabel.layer.shadowColor = UIColor.black.cgColor
      titleLabel.layer.shadowOpacity = layout == .artistPhoto ? 0.5 : 0
      titleLabel.layer.shadowRadius = 9
      titleLabel.layer.shadowOffset = CGSize(width: 0, height: 2)
      fitRoomTitle(width: lastRoomWidth)
  }
  }

  /// The width the lit head's name was last fitted to.
  private var lastRoomWidth: CGFloat = 0

  /// Swaps the name's constraints between the room (sat on its foot) and the stacked box.
  private func useStackedName(_ stacked: Bool) {
    if stacked {
      NSLayoutConstraint.deactivate(roomConstraints)
      NSLayoutConstraint.activate(stackedConstraints)
    } else {
      NSLayoutConstraint.deactivate(stackedConstraints)
      NSLayoutConstraint.activate(roomConstraints)
    }
  }

  /// E-record-head (`RecordName`). The album and playlist heads: the website's stacked title,
  /// fitted to the column, centred and balanced, its box exactly its lines. The artist head: the
  /// name in its voice on the foot of a three-line room. Past three lines either steps down to the
  /// section heading's voice, its floor, on every line it needs. Never cut.
  private func fitRoomTitle(width: CGFloat) {
    guard let name = roomName, width > 0 else { return }
    lastRoomWidth = width
    let ink = UIColor.cassette(.textPrimary)
    if heroLayout == .room {
      let stacked = RecordName.stacked(name, width: width, color: ink)
      RecordName.show(stacked, in: titleLabel)
      titleLabel.preferredMaxLayoutWidth = stacked.width
      stackedWidth?.constant = stacked.width
      titleRoomHeight?.constant = stacked.height
      titleRoomHeight?.isActive = true
      return
    }
    // the artist head: the hero voice, centred as the website's artist page is below 760, and no
    // room held: the name meets the fan or the circle and a long one pushes the rest down
    let lineHeight = roomLineHeight
    let fit = RecordName.fit(name, voice: roomStyle, width: width) { style, words in
      NSAttributedString.cassette(
        words,
        style,
        color: ink,
        uppercase: false,
        alignment: .center,
        lineHeightMultiple: lineHeight
      )
    }
    RecordName.show(fit, in: titleLabel)
    titleLabel.preferredMaxLayoutWidth = width
    titleRoomHeight?.isActive = false
  }

  /// The lit styles' rhythm: title to line 6, line to meta 10 (meta 10 under the title
  /// when there is no line), meta to the pills 18. The artist name sits 8 over its meta.
  private func applyLitSpacing(layout: HeroLayout, hasMeta: Bool) {
    let hasLine = !answerLabel.isHidden
    let afterTitle: CGFloat
    if layout.isArtist {
      afterTitle = hasMeta ? Room.nameToMeta : Room.metaToActions
    } else if hasLine {
      afterTitle = Room.titleToLine
    } else {
      afterTitle = hasMeta ? Room.titleToMetaAlone : Room.metaToActions
    }
    contentColumn.setCustomSpacing(afterTitle, after: titleRoom)
    contentColumn.setCustomSpacing(hasMeta ? Room.lineToMeta : Room.metaToActions, after: answerLabel)
    contentColumn.setCustomSpacing(Room.metaToActions, after: infoLabel)
  }

  // MARK: phone-taste lighting

  /// Lights the header with its record: the glow behind it, the cover's shadow and the answer
  /// line's colour. `glowImage` is a small decode of the cover (nil shows no glow), cached under
  /// `glowKey`; an unchanged key leaves the glow as it is. The glow sits outside mainStack and
  /// never re-measures the header. The shadow is the one cover shadow, never the record's colour.
  func applyCoverLight(tint: CoverTint, glowImage: UIImage?, glowKey: String) {
    coverTint = tint
    installGlowIfNeeded()
    glowView?.show(image: glowImage, key: glowKey)
    installShadowsIfNeeded()
    applyShadowVisibility()
    refresh()
  }

  private func installGlowIfNeeded() {
    guard glowClip == nil else { return }
    let clip = UIView()
    clip.translatesAutoresizingMaskIntoConstraints = false
    clip.isUserInteractionEnabled = false
    clip.backgroundColor = .clear
    clip.clipsToBounds = true
    let glow = CoverGlowView(recipe: .page)
    glow.translatesAutoresizingMaskIntoConstraints = false
    clip.addSubview(glow)
    // Backmost: behind the photo, the cover and the text.
    insertSubview(clip, at: 0)
    let overscroll: CGFloat = 300
    NSLayoutConstraint.activate([
      clip.topAnchor.constraint(equalTo: topAnchor, constant: -overscroll),
      clip.bottomAnchor.constraint(equalTo: bottomAnchor),
      clip.leadingAnchor.constraint(equalTo: leadingAnchor),
      clip.trailingAnchor.constraint(equalTo: trailingAnchor),
      glow.topAnchor.constraint(equalTo: topAnchor),
      glow.bottomAnchor.constraint(equalTo: bottomAnchor),
      glow.leadingAnchor.constraint(equalTo: leadingAnchor),
      glow.trailingAnchor.constraint(equalTo: trailingAnchor),
    ])
    glowClip = clip
    glowView = glow
  }

  /// The one cover shadow (round 1202, the website's, `CoverShadow`) in place of the October
  /// mock's `.heroCover` pair (the record's colour at half strength, radius 30 down 30, with black
  /// 0.5, radius 9 down 8). It sits behind entityImage at its size, inside artworkWrap (which
  /// spans the full width in compact layout, so the shadow can never go on artworkWrap itself).
  private func installShadowsIfNeeded() {
    guard coverShadow == nil else { return }
    let host = DetailCoverShadowView()
    host.shape = { [weak self] in
      guard let self else { return (0, false) }
      if case .circle = entityImage.shape { return (0, true) }
      // the radius actually drawn (an album's 3pt, else 5pt)
      return (entityImage.layer.cornerRadius, false)
    }
    host.translatesAutoresizingMaskIntoConstraints = false
    artworkWrap.insertSubview(host, belowSubview: entityImage)
    NSLayoutConstraint.activate([
      host.topAnchor.constraint(equalTo: entityImage.topAnchor),
      host.bottomAnchor.constraint(equalTo: entityImage.bottomAnchor),
      host.leadingAnchor.constraint(equalTo: entityImage.leadingAnchor),
      host.trailingAnchor.constraint(equalTo: entityImage.trailingAnchor),
    ])
    coverShadow = host
  }

  /// The cover's shadow shows under a visible cover only.
  private func applyShadowVisibility() {
    coverShadow?.isHidden = entityImage.isHidden || artworkWrap.isHidden
    coverShadow?.setNeedsLayout()
  }

  // MARK: Artist hero

  /// The artist's newest credited records (newest first), for the fan when the artist has
  /// no photo of their own. Rebuilds the fan when the set changed.
  func setArtistFan(albums: [Album]) {
    guard config?.heroStyle == .artistHero else { return }
    let shown = Array(albums.prefix(3))
    guard shown.map(\.id) != fanAlbums.map(\.id) || fanView.albumIDs != shown.map(\.id)
    else { return }
    fanAlbums = shown
    let theme = appDelegate.storage.settings.accounts
      .getSetting(config?.entityContainer.account?.info).read.themePreference
    fanView.show(albums: shown, theme: theme)
    applyLayout()
    refresh()
  }

  /// Shows the artist's own photo full bleed when it is on the phone (the one test every
  /// surface uses, `Artist.hasOwnPhotoOnDisk`; a shared artwork row can carry someone
  /// else's face). Call again when an artwork download finishes: a photo that lands
  /// replaces the fan.
  ///
  /// The layout is chosen here, synchronously, from the file: the header measures in the
  /// photo's geometry from its first pass instead of opening as the fan and re-laying out
  /// when the decode lands. The picture comes from the cache at once on a second open, and
  /// otherwise fades in when it is decoded off the main thread.
  func refreshArtistPhoto() {
    guard config?.heroStyle == .artistHero, let artist = config?.entityContainer as? Artist
    else { return }
    guard artist.hasOwnPhotoOnDisk, let path = artist.artwork?.imagePath else {
      clearArtistPhoto()
      return
    }
    let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate]
      as? Date
    let key = "\(path)|\(modified?.timeIntervalSince1970 ?? 0)"
    guard key != artistPhotoKey else { return }
    guard key != unreadableArtistPhotoKey else {
      clearArtistPhoto()
      return
    }
    artistPhotoKey = key
    installArtistPhotoIfNeeded()
    let cached = Self.artistPhotoCache.object(forKey: key as NSString)
    artistPhotoView?.show(cached, fading: false)
    if !hasArtistPhoto {
      hasArtistPhoto = true
      applyLayout()
      refresh()
    }
    guard cached == nil else { return }
    // About 3x the width of a phone, decoded off the main thread.
    let maxPixel = Int((max(bounds.width, 430) * 3).rounded())
    Task { @MainActor [weak self] in
      let decoded = await Task.detached(priority: .userInitiated) {
        AmbientSourceDecoder.thumbnail(contentsOfFile: path, maxPixelSize: maxPixel)
      }.value
      guard let self, artistPhotoKey == key else { return }
      guard let decoded else {
        // Unreadable: back to the fan (or the circle), and not tried again for this file.
        unreadableArtistPhotoKey = key
        clearArtistPhoto()
        return
      }
      Self.artistPhotoCache.keep(decoded, forKey: key)
      artistPhotoView?.show(decoded, fading: true)
    }
  }

  /// Back to the fan (or the circle): no photo on the phone, or one that would not decode.
  private func clearArtistPhoto() {
    guard hasArtistPhoto || artistPhotoKey != nil else { return }
    artistPhotoKey = nil
    hasArtistPhoto = false
    artistPhotoView?.show(nil, fading: false)
    applyLayout()
    refresh()
  }

  private func installArtistPhotoIfNeeded() {
    guard artistPhotoView == nil else { return }
    let photo = DetailArtistPhotoView()
    photo.translatesAutoresizingMaskIntoConstraints = false
    // Above the glow, below the name.
    if let glowClip {
      insertSubview(photo, aboveSubview: glowClip)
    } else {
      insertSubview(photo, at: 0)
    }
    NSLayoutConstraint.activate([
      photo.topAnchor.constraint(equalTo: topAnchor),
      photo.leadingAnchor.constraint(equalTo: leadingAnchor),
      photo.trailingAnchor.constraint(equalTo: trailingAnchor),
      photo.heightAnchor.constraint(equalToConstant: ArtistHero.photoHeight),
    ])
    artistPhotoView = photo
  }

  func startEditing() {
    isEditing = true
    refresh()
  }

  func endEditing() {
    isEditing = false
    defer { refresh() }
    guard let nameText = nameTextField.text, let playlist = config?.entityContainer as? Playlist,
          nameText != playlist.name, let account = playlist.account else { return }
    playlist.name = nameText
    titleLabel.text = nameText
    guard appDelegate.storage.settings.user.isOnlineMode else { return }

    Task { @MainActor in do {
      try await self.appDelegate.getMeta(account.info).librarySyncer
        .syncUpload(playlistToUpdateName: playlist)
    } catch {
      self.appDelegate.eventLogger.report(topic: "Playlist Update Name", error: error)
    }}
  }

  @objc
  private func subtitleButtonPressed() {
    guard let album = config?.entityContainer as? Album,
          answerLine == nil,
          let artist = album.artist,
          let account = album.account,
          let navController = config?.rootView?.navigationController
    else { return }
    appDelegate.userStatistics.usedAction(.alertGoToAlbum)
    navController.pushViewController(
      AppStoryboard.Main.segueToArtistDetail(account: account, artist: artist),
      animated: true
    )
  }
}
