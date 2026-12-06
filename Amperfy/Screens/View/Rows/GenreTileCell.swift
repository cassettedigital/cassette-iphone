//
//  GenreTileCell.swift
//  Amperfy
//
//  Cassette fork, design wave 7 (round 7a, the rows): one genre tile for Library > Genres and Search's start
//  page (no kit part yet; new). Started from the tile that already looked like Cassette, Search's start
//  tile (phone-taste `.genreTile`, soft tiles 2026-11-02): in the record's hue at the one shared soft
//  tone, the record tipped into the top-right corner, the name and the album count at the foot. Now on
//  the kit: the kit's genre tile corner and the kit Tile's ring, the name in the tileLabel role, the
//  count in the caption role, the kit's step inside and between the tiles (`CassetteRows.genreTile*`).
//  The drawing is `GenreTileCell.Tile`, so Search's start page stacks the same tile the Library grid's
//  cells hold.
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

// MARK: - GenreTileCell

@MainActor
final class GenreTileCell: UICollectionViewCell {
  static let reuseIdentifier = "GenreTileCell"
  /// The tile's height. The kit has no tile height for a genre yet; this is the start page's tile.
  static let height: CGFloat = 104

  /// What one tile shows: the genre's name, how many of its albums there are, and one of its records
  /// (the cover image and its path, which keys the tile's colour).
  struct Genre {
    let name: String
    let albumCount: Int
    let cover: UIImage?
    let coverPath: String?
  }

  let tile = Tile()

  override init(frame: CGRect) {
    super.init(frame: frame)
    // In a grid the collection takes the tap and the long-press.
    tile.isUserInteractionEnabled = false
    contentView.addSubview(tile)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    tile.frame = contentView.bounds
  }

  override var isHighlighted: Bool {
    didSet { tile.isHighlighted = isHighlighted }
  }

  // MARK: - Tile

  @MainActor
  final class Tile: UIControl {
    /// The tipped record: its side and how far it overhangs the tile's edge and stands from its top.
    private static let coverSide: CGFloat = 64
    private static let coverOverhang: CGFloat = 8
    private static let coverTop: CGFloat = 10
    private static let coverTurn: CGFloat = 14 * .pi / 180

    private let coverHost = UIView()
    private let coverView = UIImageView()
    private let nameLabel = UILabel()
    private let countLabel = UILabel()
    private var tint: CoverTint = .neutral
    private var genre: Genre?
    private var action: (() -> ())?

    override init(frame: CGRect) {
      super.init(frame: frame)
      layer.cornerRadius = CassetteRows.genreTileCorner
      layer.cornerCurve = .continuous
      clipsToBounds = true
      cassetteKeepsRing()

      // The record, tipped 14 degrees, with the one cover shadow (`CoverShadow`); the shadow sits on a
      // host because the image clips to its corners.
      coverHost.translatesAutoresizingMaskIntoConstraints = false
      coverHost.isUserInteractionEnabled = false
      coverHost.transform = CGAffineTransform(rotationAngle: Self.coverTurn)
      coverView.translatesAutoresizingMaskIntoConstraints = false
      coverView.contentMode = .scaleAspectFill
      coverView.layer.cornerRadius = CassetteRadius.artworkRow
      coverView.layer.masksToBounds = true
      coverHost.addSubview(coverView)
      addSubview(coverHost)

      nameLabel.translatesAutoresizingMaskIntoConstraints = false
      nameLabel.numberOfLines = 2
      nameLabel.lineBreakMode = .byTruncatingTail
      nameLabel.adjustsFontForContentSizeCategory = false
      addSubview(nameLabel)

      countLabel.translatesAutoresizingMaskIntoConstraints = false
      countLabel.font = UIFont.cassette(.caption)
      addSubview(countLabel)

      let padding = CassetteRows.genreTilePadding
      NSLayoutConstraint.activate([
        coverHost.widthAnchor.constraint(equalToConstant: Self.coverSide),
        coverHost.heightAnchor.constraint(equalToConstant: Self.coverSide),
        coverHost.trailingAnchor.constraint(equalTo: trailingAnchor, constant: Self.coverOverhang),
        coverHost.topAnchor.constraint(equalTo: topAnchor, constant: Self.coverTop),
        coverView.topAnchor.constraint(equalTo: coverHost.topAnchor),
        coverView.bottomAnchor.constraint(equalTo: coverHost.bottomAnchor),
        coverView.leadingAnchor.constraint(equalTo: coverHost.leadingAnchor),
        coverView.trailingAnchor.constraint(equalTo: coverHost.trailingAnchor),

        countLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
        countLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),
        nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
        // The name takes at most 70% of the tile, as the start tile's did.
        nameLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.7),
        nameLabel.bottomAnchor.constraint(
          equalTo: countLabel.topAnchor,
          constant: -CassetteKitTokens.Space.xs
        ),
        nameLabel.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: padding),
      ])

      registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (
        self: Self,
        _: UITraitCollection
      ) in
        self.paint()
      }
      isAccessibilityElement = true
      accessibilityTraits = .button
      addAction(UIAction { [weak self] _ in self?.action?() }, for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// One genre; `action` is what a tap on a tile standing alone does (a cell's tap is its grid's).
    func show(_ genre: Genre, action: (() -> ())? = nil) {
      self.genre = genre
      self.action = action
      coverView.image = genre.cover
      coverHost.isHidden = (genre.cover == nil)
      countLabel.text = "\(genre.albumCount)"
      accessibilityLabel =
        "\(genre.name), \(genre.albumCount) album\(genre.albumCount == 1 ? "" : "s")"
      tint = .neutral
      // The colour: from the cache when the cover has been read before (so the grid does not flash
      // neutral), else neutral until the read lands.
      if let coverPath = genre.coverPath, !coverPath.isEmpty {
        if let hit = CoverTint.cached(coverPath: coverPath) { tint = hit }
        Task { [weak self] in
          guard let read = await CoverTint.resolve(coverPath: coverPath),
                self?.genre?.coverPath == coverPath else { return }
          self?.apply(read)
        }
      } else if let cover = genre.cover {
        let key = "genre-tile:\(genre.name)"
        if let hit = CoverTint.cached(key: key) { tint = hit }
        Task { [weak self] in
          let read = await CoverTint.resolve(image: cover, key: key)
          guard self?.genre?.name == genre.name else { return }
          self?.apply(read)
        }
      }
      paint()
    }

    private func apply(_ read: CoverTint) {
      guard read != tint else { return }
      tint = read
      paint()
    }

    /// The tile and its words in the tint, and the record's shadow (a CGColor, so it is laid for the
    /// current appearance here and again when the appearance changes).
    private func paint() {
      backgroundColor = tint.tileFill
      if let genre {
        nameLabel.attributedText = NSAttributedString.cassette(
          genre.name,
          .tileLabel,
          color: tint.tileInk
        )
      }
      countLabel.textColor = tint.tileCount
      CoverShadow.apply(
        to: coverHost.layer,
        bounds: CGRect(x: 0, y: 0, width: Self.coverSide, height: Self.coverSide),
        cornerRadius: CassetteRadius.artworkRow,
        traits: traitCollection
      )
    }

    override var isHighlighted: Bool {
      didSet {
        guard isHighlighted != oldValue else { return }
        UIView.animate(
          withDuration: 0.15,
          delay: 0,
          options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
          self.alpha = self.isHighlighted ? 0.7 : 1
        }
      }
    }
  }
}
