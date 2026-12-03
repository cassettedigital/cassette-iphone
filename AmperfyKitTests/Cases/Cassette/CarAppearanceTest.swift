//
//  CarAppearanceTest.swift
//  AmperfyKitTests
//
//  Cassette fork, round 1202: every picture Cassette draws for CarPlay follows the car's light or
//  dark, never the phone's. This Mac's Xcode has no CarPlay simulator, so what the car shows is
//  unseen; these hold what can be held without one: the light car's ink is dark whatever the phone
//  shows, a pair hands back the right variant for every way of asking, and the kit's colours in a
//  drawn picture resolve for the car's appearance.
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

@testable import AmperfyKit
import UIKit
import XCTest

@MainActor
class CarAppearanceTest: XCTestCase {
  /// A square of `color` at `scale`.
  private func swatch(_ color: UIColor, scale: CGFloat = 2) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = scale
    format.opaque = true
    return UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4), format: format)
      .image { context in
        color.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
      }
  }

  /// The brightness (0 to 1) of an image's middle pixel.
  private func brightness(_ image: UIImage) -> CGFloat {
    guard let cg = image.cgImage else { return -1 }
    var pixel = [UInt8](repeating: 0, count: 4)
    let space = CGColorSpaceCreateDeviceRGB()
    let context = CGContext(
      data: &pixel,
      width: 1,
      height: 1,
      bitsPerComponent: 8,
      bytesPerRow: 4,
      space: space,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.draw(
      cg,
      in: CGRect(
        x: -CGFloat(cg.width) / 2,
        y: -CGFloat(cg.height) / 2,
        width: CGFloat(cg.width),
        height: CGFloat(cg.height)
      )
    )
    return (CGFloat(pixel[0]) + CGFloat(pixel[1]) + CGFloat(pixel[2])) / (3 * 255)
  }

  private func luminance(_ color: UIColor) -> CGFloat {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    color.getRed(&r, green: &g, blue: &b, alpha: &a)
    return (r + g + b) / 3
  }

  /// Build 9 drew the light car's numbers in the on-fill role, which follows the phone: cream on a
  /// phone set to light. That is how "the numbers were white" on a light car.
  func testBuild9LightCarInkFollowedThePhone() {
    let onFill = UIColor.cassette(.textOnFill)
    XCTAssertGreaterThan(
      luminance(onFill.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))),
      0.85
    )
    XCTAssertLessThan(
      luminance(onFill.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))),
      0.15
    )
  }

  /// The light car's ink is the paper's darkest ink, whatever the phone shows.
  func testLightCarInkIsDarkOnEitherPhone() {
    for phone in [UIUserInterfaceStyle.light, .dark, .unspecified] {
      let ink = CarAppearance.inkOnLight
        .resolvedColor(with: UITraitCollection(userInterfaceStyle: phone))
      XCTAssertLessThan(luminance(ink), 0.15, "phone \(phone.rawValue)")
    }
    XCTAssertEqual(luminance(CarAppearance.inkOnDark), 1, accuracy: 0.001)
    XCTAssertLessThan(
      luminance(CarAppearance.ink(for: .unspecified)),
      0.15,
      "an unknown car never gets white"
    )
  }

  /// A pair answers every way a car might ask: by appearance alone, with its scale too, or with
  /// no appearance (which gets the light variant, never white).
  func testPairAnswersEveryAsk() {
    let pair = CarAppearance.pair(for: UITraitCollection(displayScale: 2)) { style in
      self.swatch(CarAppearance.ink(for: style))
    }
    guard let asset = pair.imageAsset else { return XCTFail("the pair keeps its asset") }
    let asks: [(String, UITraitCollection, Bool)] = [
      ("light alone", UITraitCollection(userInterfaceStyle: .light), false),
      ("dark alone", UITraitCollection(userInterfaceStyle: .dark), true),
      (
        "light at 2x",
        UITraitCollection(traitsFrom: [.init(displayScale: 2), .init(userInterfaceStyle: .light)]),
        false
      ),
      (
        "dark at 3x",
        UITraitCollection(traitsFrom: [.init(displayScale: 3), .init(userInterfaceStyle: .dark)]),
        true
      ),
      ("no appearance", UITraitCollection(displayScale: 2), false),
      ("nothing at all", UITraitCollection(), false),
    ]
    for (name, traits, white) in asks {
      let shown = brightness(asset.image(with: traits))
      if white { XCTAssertGreaterThan(shown, 0.9, name) }
      else { XCTAssertLessThan(shown, 0.15, name) }
    }
    // handed back resolved for the car of the moment
    let onDarkCar = CarAppearance.pair(for: UITraitCollection(userInterfaceStyle: .dark)) { style in
      self.swatch(CarAppearance.ink(for: style))
    }
    XCTAssertGreaterThan(brightness(onDarkCar), 0.9)
  }

  /// Build 9's pair registered every variant with the car's scale and its white one with no
  /// appearance first. It was sound: asked by appearance alone or with the scale, it found the ink
  /// (so the white numbers came from the ink, not the pair).
  func testBuild9PairByAppearanceAlone() {
    let white = swatch(.white), ink = swatch(CarAppearance.inkOnLight)
    let base = UITraitCollection(displayScale: 2)
    let asset = UIImageAsset()
    asset.register(white, with: base)
    asset.register(white, with: base.modifyingTraits { $0.userInterfaceStyle = .dark })
    asset.register(ink, with: base.modifyingTraits { $0.userInterfaceStyle = .light })
    let lightAlone = brightness(asset.image(with: UITraitCollection(userInterfaceStyle: .light)))
    let lightAt2x = brightness(asset.image(with: UITraitCollection(traitsFrom: [
      base,
      .init(userInterfaceStyle: .light),
    ])))
    XCTAssertLessThan(lightAlone, 0.15, "asked by appearance alone, build 9's pair found the ink")
    XCTAssertLessThan(lightAt2x, 0.15, "asked with its scale, build 9's pair found the ink")
  }

  /// The kit's colours in a drawn picture resolve for the car's appearance, not the phone's: a
  /// dark phone drawing for a light car draws the light paper.
  func testDrawnColoursFollowTheCar() {
    UITraitCollection(userInterfaceStyle: .dark).performAsCurrent {
      let pair = CarAppearance.pair(for: UITraitCollection(userInterfaceStyle: .light)) { _ in
        self.swatch(UIColor.cassette(.surfaceSunken))
      }
      XCTAssertGreaterThan(brightness(pair), 0.8, "light car: the light paper")
      let dark = pair.imageAsset!.image(with: UITraitCollection(userInterfaceStyle: .dark))
      XCTAssertLessThan(brightness(dark), 0.15, "dark car: the dark paper")
    }
  }
}
