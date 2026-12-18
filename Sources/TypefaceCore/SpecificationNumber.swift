// Copyright © 2026 Michael Shields
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

import Foundation

public enum SpecificationNumber {
  public static func precision(_ values: [Double], computed: Bool = false) -> Int {
    if computed { return 3 }
    let rounded = values.map { ($0 * 1000).rounded() / 1000 }
    for digits in 0..<3 {
      let scale = pow(10.0, Double(digits))
      if rounded.allSatisfy({ abs($0 * scale - ($0 * scale).rounded()) < 0.000_001 }) {
        return digits
      }
    }
    return 3
  }

  static func rounded(_ value: Double, precision: Int) -> Double {
    let scale = pow(10.0, Double(precision))
    return (value * scale).rounded() / scale
  }

  public static func format(_ value: Double, precision: Int, locale: Locale = .current) -> String {
    let rounded = rounded(value, precision: precision)
    return (rounded == 0 ? 0 : rounded).formatted(
      .number.precision(.fractionLength(precision)).grouping(.never).locale(locale))
  }

  public static func parse(_ text: String, locale: Locale = .current) -> Double? {
    let formatter = NumberFormatter()
    formatter.locale = locale
    formatter.numberStyle = .decimal
    formatter.isLenient = false
    formatter.usesGroupingSeparator = false
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    var range = NSRange(location: 0, length: text.utf16.count)
    var result: AnyObject?
    do { try formatter.getObjectValue(&result, for: text, range: &range) } catch { return nil }
    guard range.length == text.utf16.count, let value = (result as? NSNumber)?.doubleValue,
      value.isFinite
    else { return nil }
    return value
  }
}

public struct SpecificationValue: Equatable, Sendable {
  public enum Entry: Equatable, Sendable {
    case number(Double)
    case automatic
  }

  public let range: ClosedRange<Double>
  public let step: Double
  public let allowsAutomatic: Bool

  public init(range: ClosedRange<Double>, step: Double, allowsAutomatic: Bool = false) {
    precondition(
      range.lowerBound.isFinite && range.upperBound.isFinite && step.isFinite && step > 0)
    self.range = range
    self.step = step
    self.allowsAutomatic = allowsAutomatic
  }

  public func entry(_ text: String, locale: Locale = .current) -> Entry? {
    if allowsAutomatic && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return .automatic
    }
    return SpecificationNumber.parse(text, locale: locale).flatMap(accepting).map(Entry.number)
  }

  /// The value that entering `value` sets, or nil if the range rejects it. Entering a label's value
  /// sets its end, and a value between an end and a label beyond it is held at the end: Core Text
  /// reports a font's axis ends truncated to four decimal places, so Skia's Weight is 0.4799 to
  /// 3.1999, which its labels state as 0.48 and 3.20.
  public func accepting(_ value: Double) -> Double? {
    let ends = [range.lowerBound, range.upperBound].map {
      SpecificationNumber.rounded($0, precision: rangePrecision)
    }
    guard (min(ends[0], range.lowerBound)...max(ends[1], range.upperBound)).contains(value) else {
      return nil
    }
    if value == ends[0] { return range.lowerBound }
    if value == ends[1] { return range.upperBound }
    return min(max(value, range.lowerBound), range.upperBound)
  }

  /// The range's ends as the help tag and the inspector slider state them.
  public func rangeLabels(locale: Locale = .current) -> [String] {
    [range.lowerBound, range.upperBound].map {
      SpecificationNumber.format($0, precision: rangePrecision, locale: locale)
    }
  }

  private var rangePrecision: Int {
    SpecificationNumber.precision([range.lowerBound, range.upperBound])
  }

  public func stepping(_ value: Double, direction: Int, shift: Bool = false, option: Bool = false)
    -> Double
  {
    let increment = step * (shift ? 10 : 1) / (option ? 10 : 1)
    let next = ((value + Double(direction) * increment) * 1_000_000).rounded() / 1_000_000
    return min(range.upperBound, max(range.lowerBound, next))
  }
}
