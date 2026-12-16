//
//  ResumeCardName.swift
//  AmperfyKit
//
//  Cassette (BUG-1387): the Resume card's name, in the card title as written. A record's name takes
// up to three  lines with its artist's italic line under them (the navigator, round 1129). A name
// with no artist under it (a  made-for-you mix, a playlist) may take that line too: on an iPhone SE
// "Been a While Since the Back of the Shelf"  lost "SHELF" after three lines while the artist's
// line sat empty. A name still too long ends on the last whole  word that fits, never on a joining
// word ("BACK…", not "BACK OF THE…"), the ellipsis right after it.
//
//  Pure, so it is tested with the card's own type at the widths the card gives its name.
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

import UIKit

/// The Resume card's name: how many lines it may take, and where a name too long for them ends.
public enum ResumeCardName {
  /// A record's name, with its artist's line under it.
  public static let lines = 3
  /// A name with no artist under it takes the artist's line as well. Four lines of the title are no
  /// taller than three and the artist's line, so the words still sit within the cover's top and
  /// foot.
  public static let linesAlone = 4

  /// The lines a name may take on the card.
  public static func lines(withArtist: Bool) -> Int {
    withArtist ? lines : linesAlone
  }

  /// Words a cut name never ends on: they promise a word that never comes. Compared in capitals,
  /// so a name in any case meets them.
  static let joiningWords: Set<String> = [
    "A", "AN", "THE", "AND", "OR", "NOR", "BUT", "OF", "TO", "IN", "ON", "AT", "BY", "FOR", "FROM",
    "WITH", "AS", "&", "+",
  ]

  /// Marks a cut name never ends on either: "THE DRIVER:" ends "THE DRIVER…".
  private static let strays = CharacterSet(charactersIn: ",;:-/&\u{2013}\u{2014}")

  /// The name in the card title, as the artist writes it (C-names-as-written, the founder,
  /// 2026-12-16, card 1267), in the paper's ink.
  public static func text(_ name: String) -> NSAttributedString {
    NSAttributedString.cassette(name, .cardTitle, color: UIColor.cassette(.textPrimary))
  }

  /// The name as it shows in `lines` lines of `width`: whole when it fits, else ended on the last
  /// whole word that fits and isn't a joining word, the ellipsis right after it. Only when no such
  /// word fits does it end on a joining word; one word longer than a whole line is left to UIKit's
  /// own cut.
  public static func cut(_ name: String, width: CGFloat, lines: Int) -> NSAttributedString {
    let full = text(name)
    guard lines > 0, lineCount(full, width: width) > lines else { return full }
    let words = name.split(separator: " ").map(String.init)
    for endsOnAJoiningWord in [false, true] {
      for count in stride(from: words.count - 1, through: 1, by: -1) {
        var kept = words.prefix(count).joined(separator: " ")
        while let last = kept.unicodeScalars.last, strays.contains(last) {
          kept.removeLast()
        }
        guard let last = kept.split(separator: " ").last else { continue }
        if !endsOnAJoiningWord, joiningWords.contains(last.uppercased()) { continue }
        let candidate = text(kept + "\u{2026}")
        if lineCount(candidate, width: width) <= lines { return candidate }
      }
    }
    return full
  }

  /// How many lines of the card title `text` takes in `width`.
  public static func lineCount(_ text: NSAttributedString, width: CGFloat) -> Int {
    let height = text.boundingRect(
      with: CGSize(width: width, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      context: nil
    ).height
    return Int((height / UIFont.cassette(.cardTitle).lineHeight).rounded())
  }
}
