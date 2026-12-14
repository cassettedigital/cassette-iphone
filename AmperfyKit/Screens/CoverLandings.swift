//
//  CoverLandings.swift
//  AmperfyKit (Cassette fork)
//
//  The second hostile read (2026-12-14): CarPlay's Made for You row read each mood mix's drawn cover
//  from disk off the main thread (board #1574), but it started a read for every cover missing on
//  every rebuild and rebuilt the whole row whenever one landed, once for every rebuild that had
//  asked. Six covers at a cold connect could rebuild the row dozens of times. Covers a list waits
//  for land here instead: a cover being read is not read again, and the list is drawn again once
//  for a burst of landings, the way BUG-460 already drew it once for a burst of record covers.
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

import Foundation

/// Pictures a list is waiting for, landing in bursts: each is read once at a time, and the list is
/// drawn again once per burst, not once per picture.
@MainActor
public final class CoverLandings {
  /// Runs `run` after `delay` seconds, on the main actor. The tests run it by hand.
  public typealias Schedule = @MainActor (
    _ delay: TimeInterval,
    _ run: @escaping @MainActor () -> ()
  )
    -> ()

  /// The pictures being read now.
  public private(set) var reading = Set<String>()
  /// A redraw is waiting for the rest of its burst.
  public private(set) var isRedrawPending = false

  private let delay: TimeInterval
  private let schedule: Schedule
  /// Something landed that the list hasn't drawn yet.
  private var hasLanded = false
  /// Moves on every redraw and reset, so a waiting redraw that is no longer needed does nothing.
  private var turn = 0
  /// Moves on every reset, so a read that ends after it draws nothing.
  private var resetCount = 0

  /// `delay`: how long a landing waits for the rest of its burst (BUG-460's second). Nonisolated so
  /// the car's session state can hold one as a default value.
  nonisolated public init(delay: TimeInterval = 1, schedule: Schedule? = nil) {
    self.delay = delay
    self.schedule = schedule ?? { delay, run in
      Task { @MainActor in
        try? await Task.sleep(nanoseconds: UInt64(max(0, delay) * 1_000_000_000))
        run()
      }
    }
  }

  /// Reads the picture `key` with `read` unless it is being read already. When the read brings it
  /// (`read` returns true), the list is drawn again with `redraw`: at once when it was the last one
  /// being read, else once the burst's `delay` is up, so pictures landing together draw once.
  public func read(
    _ key: String,
    _ read: @escaping @MainActor () async -> Bool,
    redraw: @escaping @MainActor () -> ()
  ) {
    guard reading.insert(key).inserted else { return }
    let resets = resetCount
    Task { @MainActor [weak self] in
      let landed = await read()
      guard let self, resets == resetCount else { return }
      reading.remove(key)
      if landed { hasLanded = true }
      guard hasLanded else { return }
      if reading.isEmpty {
        drawNow(redraw)
      } else {
        landedOne(redraw)
      }
    }
  }

  /// Something else the list waits for landed (a record's cover downloaded, BUG-460): the list is
  /// drawn again once the burst's `delay` is up, once for every landing in that time.
  public func landed(redraw: @escaping @MainActor () -> ()) {
    hasLanded = true
    landedOne(redraw)
  }

  /// The list is gone (the car disconnected): a waiting redraw does nothing, and reads still running
  /// are forgotten.
  public func reset() {
    resetCount += 1
    turn += 1
    reading.removeAll()
    isRedrawPending = false
    hasLanded = false
  }

  private func landedOne(_ redraw: @escaping @MainActor () -> ()) {
    guard !isRedrawPending else { return }
    isRedrawPending = true
    let waitingTurn = turn
    schedule(delay) { [weak self] in
      guard let self, waitingTurn == turn else { return }
      drawNow(redraw)
    }
  }

  private func drawNow(_ redraw: @escaping @MainActor () -> ()) {
    turn += 1
    isRedrawPending = false
    hasLanded = false
    redraw()
  }
}
