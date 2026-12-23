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

import AppKit
import SwiftUI
import Testing
import TypefaceCore

@testable import TypefaceOff

@Suite(.serialized) @MainActor struct SpecificationSliderTests {
  @Test func nativeAccessibilityAndKeyboardUseRealValuesOnALogarithmicTrack() throws {
    let slider = SpecificationSliderView()
    var values: [Double] = []
    slider.change = { values.append($0) }
    #expect(slider.accessibilityValue() as? Double == 22)
    #expect(slider.accessibilityMinValue() as? Double == 10)
    #expect(slider.accessibilityMaxValue() as? Double == 144)
    #expect(slider.accessibilityPerformIncrement())
    #expect(values.last == 23)
    #expect(slider.accessibilityPerformDecrement())
    #expect(values.last == 22)
    slider.setAccessibilityValue(42)
    #expect(values.last == 42 && slider.doubleValue < 0.6)
    slider.setAccessibilityValue("invalid")
    slider.setAccessibilityValue(200)
    #expect(values.last == 42)
    slider.isEnabled = false
    #expect(!slider.accessibilityPerformIncrement())
    slider.setAccessibilityValue(30)
    #expect(values.last == 42)
    slider.isEnabled = true
    for key in [UInt16(123), 125, 124, 126] {
      let event = try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [.shift], timestamp: 0,
          windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
          isARepeat: false, keyCode: key))
      slider.keyDown(with: event)
    }
    #expect(values.suffix(4) == [32, 22, 32, 42])
    slider.keyDown(
      with: try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
          windowNumber: 0, context: nil, characters: "\t", charactersIgnoringModifiers: "\t",
          isARepeat: false, keyCode: 48)))
    slider.doubleValue = 0.5
    slider.adjust()
    #expect(abs(try #require(values.last) - sqrt(1440)) < 0.001)
    slider.setting = .axis(tagNumber("test"))
    slider.rules = .init(range: 0.0001...0.0004, step: 0.0001)
    slider.doubleValue = 1
    slider.adjust()
    #expect(values.last == 0.0004)
    #expect(SpecificationSliderView(coder: NSCoder()) == nil)
  }

  @Test func draggingGroupsUndoAndDisabledEnvironmentReachesNativeControls() async throws {
    let model = WorkbenchModel()
    let host = WorkbenchTestHost(
      ComparisonInspector(model: model, state: model.inspector).preferredColorScheme(.light)
        .disabled(false),
      width: 320, height: 700)
    defer { host.window.close() }
    try await host.settle()
    let slider = try #require(
      host.subviews.compactMap { $0 as? SpecificationSliderView }.first {
        $0.accessibilityIdentifier() == "Font A Size"
      })
    for (type, x) in [
      (NSEvent.EventType.leftMouseUp, 0.7), (.leftMouseDragged, 0.7), (.leftMouseDragged, 0.6),
    ] {
      NSApp.postEvent(try mouseEvent(type, fraction: x, slider: slider), atStart: true)
    }
    slider.mouseDown(with: try mouseEvent(.leftMouseDown, fraction: 0.7, slider: slider))
    #expect(model.comparison.a.size > 40)
    host.window.undoManager?.undo()
    #expect(model.comparison.a.size == 22 && model.comparison.b?.size == 22)
    let position = slider.setting.position(22, in: slider.rules.range)
    try await host.settle { slider.doubleValue == position }
    for (units, vertical, horizontal) in wheels {
      slider.scrollWheel(with: try wheelEvent(units, vertical: vertical, horizontal: horizontal))
    }
    #expect(model.comparison.a.size == 22 && slider.doubleValue == position)
    host.setContent(
      ComparisonInspector(model: model, state: model.inspector).preferredColorScheme(.light)
        .disabled(true))
    try await host.settle { !slider.isEnabled }
    #expect(
      host.subviews.compactMap { $0 as? SpecificationFieldView }.allSatisfy { !$0.field.isEnabled })
  }

  @Test func scrollWheelLeavesTheValueAndReachesTheEnclosingView() throws {
    let slider = SpecificationSliderView()
    slider.frame = NSRect(x: 0, y: 0, width: 100, height: 24)
    slider.doubleValue = 0.5
    var values: [Double] = []
    slider.change = { values.append($0) }
    let enclosing = WheelRecorder(frame: NSRect(x: 0, y: 0, width: 200, height: 50))
    enclosing.addSubview(slider)
    for (units, vertical, horizontal) in wheels {
      slider.scrollWheel(with: try wheelEvent(units, vertical: vertical, horizontal: horizontal))
    }
    #expect(values.isEmpty && slider.doubleValue == 0.5)
    #expect(enclosing.wheels == wheels.count)
  }

  @Test func disabledAndAutomaticSlidersDrawNoFilledTrackAndAHairlineKnob() throws {
    let cell = SpecificationSliderCell()
    cell.minValue = 0
    cell.maxValue = 1
    cell.doubleValue = 0.5
    let live = try shades(cell)
    cell.isEnabled = false
    let disabled = try shades(cell)
    cell.isEnabled = true
    cell.automatic = true
    let automatic = try shades(cell)
    #expect(live.filled < live.empty - 0.2 && live.knob < live.empty - 0.1)
    for muted in [disabled, automatic] {
      #expect(abs(muted.filled - muted.empty) < 0.01 && abs(muted.knob - muted.empty) < 0.05)
    }
  }

  private let wheels: [(CGScrollEventUnit, Int32, Int32)] = [
    (.line, 3, 0), (.line, 0, -3), (.pixel, 30, 0), (.pixel, 0, 30),
  ]

  private func wheelEvent(_ units: CGScrollEventUnit, vertical: Int32, horizontal: Int32) throws
    -> NSEvent
  {
    let event = try #require(
      CGEvent(
        scrollWheelEvent2Source: nil, units: units, wheelCount: 2, wheel1: vertical,
        wheel2: horizontal, wheel3: 0))
    return try #require(NSEvent(cgEvent: event))
  }

  /// The red component of the track under its filled half, of its empty half and of the knob's
  /// outline, with the slider at its midpoint.
  private func shades(_ cell: SpecificationSliderCell) throws -> (
    filled: CGFloat, empty: CGFloat, knob: CGFloat
  ) {
    let image = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 100, pixelsHigh: 24, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    cell.drawBar(inside: NSRect(x: 0, y: 0, width: 100, height: 24), flipped: false)
    cell.drawKnob(NSRect(x: 60, y: 0, width: 24, height: 24))
    NSGraphicsContext.restoreGraphicsState()
    return (
      try #require(image.colorAt(x: 10, y: 12)).redComponent,
      try #require(image.colorAt(x: 90, y: 12)).redComponent,
      try #require(image.colorAt(x: 65, y: 12)).redComponent
    )
  }

  private func mouseEvent(_ type: NSEvent.EventType, fraction: Double, slider: NSSlider) throws
    -> NSEvent
  {
    try #require(
      NSEvent.mouseEvent(
        with: type,
        location: slider.convert(
          NSPoint(x: slider.bounds.width * fraction, y: slider.bounds.midY), to: nil),
        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: slider.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
        pressure: 1))
  }
}

@MainActor private final class WheelRecorder: NSView {
  var wheels = 0
  override func scrollWheel(with event: NSEvent) { wheels += 1 }
}
