//
//  RecordRow.swift
//  Amperfy
//
//  Cassette fork, design wave 7 (round 7a, the rows): the record row (no kit part yet; new), the twin of
//  Android's item_record_row. Settings > Albums on this phone lists its BIGGEST records with it. The song
//  row's sizes (`CassetteRows`, the kit's TrackRow): 76 tall, the 48 cover at the row corner, the name in
//  the rowTitle role, one line in the metadata role (the artist), and a figure at the end (the record's
//  size on the phone) in the metadata role. No line between rows (the kit). It replaces This phone's
//  hand-built BIGGEST rows.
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
import SwiftUI

#if !targetEnvironment(macCatalyst)

  // MARK: - RecordRow

  struct RecordRow: View {
    let name: String
    let line: String?
    let figure: String?
    /// The cover on disk, or nil while it is found (the kit's empty picture shows meanwhile).
    let coverPath: String?

    var body: some View {
      HStack(spacing: CassetteRows.artGap) {
        DeviceCoverView(
          path: coverPath,
          title: name,
          side: CassetteRows.art,
          radius: CassetteRadius.artworkRow
        )
        .frame(width: CassetteRows.art, height: CassetteRows.art)
        .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 0) {
          Text(name)
            .font(.cassette(.rowTitle))
            .foregroundStyle(Color.cassette(.textPrimary))
            .lineLimit(1)
            .truncationMode(.tail)
          if let line, !line.isEmpty {
            Text(line)
              .font(.cassette(.metadata))
              .foregroundStyle(Color.cassette(.textSecondary))
              .lineLimit(1)
              .truncationMode(.tail)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if let figure, !figure.isEmpty {
          Text(figure)
            .font(.cassette(.metadata))
            .foregroundStyle(Color.cassette(.textSecondary))
            .lineLimit(1)
            .fixedSize()
        }
      }
      .padding(.leading, CassetteRows.leadX)
      .padding(.trailing, CassetteRows.gutter)
      .frame(height: CassetteRows.height)
      .background(Color.cassette(.surfaceBase))
      .accessibilityElement(children: .combine)
    }
  }

#endif
