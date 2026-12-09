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

@Suite(.serialized) @MainActor struct GlyphZoomTests {
  @Test func magnificationKeepsTheFittedCanvasAndPointerAnchorFixed() throws {
    let scroll = makeScroll()
    let frame = scroll.canvas.frame
    let anchor = NSPoint(x: 230, y: 180)
    let screenPoint = scroll.canvas.convert(anchor, to: scroll)
    scroll.setZoom(4, at: anchor)
    scroll.layoutSubtreeIfNeeded()
    #expect(scroll.magnification == 4)
    #expect(scroll.canvas.frame == frame)
    let zoomedPoint = scroll.canvas.convert(anchor, to: scroll)
    #expect(abs(zoomedPoint.x - screenPoint.x) < 1)
    #expect(abs(zoomedPoint.y - screenPoint.y) < 1)
    #expect(abs(scroll.contentView.bounds.width * 4 - scroll.contentSize.width) < 1)
    scroll.setZoom(100)
    #expect(scroll.magnification == 8)
    scroll.setZoom(0)
    #expect(scroll.magnification == 1)
    #expect(scroll.contentView.bounds.origin == .zero)
    scroll.setZoom(1)
    scroll.setFrameSize(NSSize(width: 500, height: 300))
    scroll.layoutSubtreeIfNeeded()
    #expect(scroll.canvas.frame.size == scroll.contentSize)
    #expect(scroll.canvas.frame.size != frame.size)
  }

  @Test func mouseWheelZoomsWhilePreciseScrollingPansBothAxes() throws {
    let scroll = makeScroll()
    var reportedZoom = 1.0
    scroll.zoomChanged = { reportedZoom = $0 }
    let wheel = try scrollEvent(precise: false, x: 0, y: 3)
    #expect(!wheel.hasPreciseScrollingDeltas)
    scroll.canvas.scrollWheel(with: wheel)
    #expect(
      scroll.magnification > 1,
      "wheel delta \(wheel.scrollingDeltaY), inverted \(wheel.isDirectionInvertedFromDevice)")
    #expect(reportedZoom == Double(scroll.magnification))
    scroll.scrollWheel(with: try scrollEvent(precise: false, x: 0, y: -3))
    #expect(scroll.magnification == 1)
    scroll.setZoom(3)
    let original = scroll.contentView.bounds.origin
    let trackpad = try scrollEvent(precise: true, x: 30, y: 40)
    #expect(trackpad.hasPreciseScrollingDeltas)
    #expect(scroll.horizontalScroller?.isEnabled == true)
    #expect(scroll.verticalScroller?.isEnabled == true)
    scroll.scrollWheel(with: trackpad)
    #expect(scroll.magnification == 3)
    #expect(abs(scroll.contentView.bounds.origin.x - (original.x - 10)) < 1)
    #expect(abs(scroll.contentView.bounds.origin.y - (original.y + 40.0 / 3)) < 1)
    let momentum = try scrollEvent(precise: true, x: 30, y: 40, momentum: true)
    #expect(momentum.momentumPhase == .changed)
    scroll.scrollWheel(with: momentum)
    #expect(scroll.magnification == 3)
    #expect(abs(scroll.contentView.bounds.origin.x - (original.x - 20)) < 1)
    scroll.scrollWheel(with: try scrollEvent(precise: true, x: 10_000, y: -10_000))
    #expect(scroll.contentView.bounds.origin == .zero)
  }

  @Test func pinchAndSmartZoomShareTheSameLimitsAndCallbacks() {
    let scroll = makeScroll()
    var reportedZoom = 1.0
    scroll.zoomChanged = { reportedZoom = $0 }
    let gesture = GlyphMagnifyEvent()
    gesture.amount = 0.5
    scroll.magnify(with: gesture)
    #expect(scroll.magnification == 1.5)
    #expect(reportedZoom == 1.5)
    gesture.amount = -10
    scroll.magnify(with: gesture)
    #expect(reportedZoom == 1)
    scroll.smartMagnify(with: gesture)
    #expect(reportedZoom == 2)
    scroll.smartMagnify(with: gesture)
    #expect(reportedZoom == 1)
  }

  @Test func draggingPansWithoutReturningToTextAndStopsOnMouseUp() throws {
    let scroll = makeScroll()
    let canvas = scroll.canvas
    var returnedToText = false
    canvas.showText = { returnedToText = true }
    scroll.setZoom(2)
    #expect(canvas.accessibilityPerformPress())
    #expect(!returnedToText)
    canvas.resetCursorRects()
    let original = scroll.contentView.bounds.origin
    canvas.mouseDown(with: try mouseEvent(.leftMouseDown, x: 200, y: 150))
    canvas.mouseDragged(with: try mouseEvent(.leftMouseDragged, x: 240, y: 180))
    let panned = scroll.contentView.bounds.origin
    #expect(abs(panned.x - (original.x - 20)) < 1)
    #expect(abs(panned.y - (original.y - 15)) < 1)
    #expect(!returnedToText)
    canvas.mouseUp(with: try mouseEvent(.leftMouseUp, x: 240, y: 180))
    canvas.mouseDragged(with: try mouseEvent(.leftMouseDragged, x: 260, y: 200))
    #expect(scroll.contentView.bounds.origin == panned)
    canvas.mouseDown(with: try mouseEvent(.leftMouseDown, x: 200, y: 150))
    canvas.mouseDragged(with: try mouseEvent(.leftMouseDragged, x: 10_000, y: 10_000))
    #expect(scroll.contentView.bounds.origin == .zero)
    canvas.mouseUp(with: try mouseEvent(.leftMouseUp, x: 10_000, y: 10_000))
    scroll.setZoom(1)
    canvas.resetCursorRects()
    canvas.mouseDown(with: try mouseEvent(.leftMouseDown, x: 200, y: 150))
    #expect(returnedToText)
  }

  @Test func zoomControlsAndNavigationPreserveFontSettingsAndViewport() async throws {
    var comparison = Comparison()
    comparison.mode = .glyph
    let model = WorkbenchModel(comparison: comparison)
    let host = WorkbenchTestHost(WorkbenchView(model: model), width: 1280, height: 800)
    defer { host.window.close() }
    try await host.settle()
    let scroll = try #require(host.subviews.compactMap { $0 as? GlyphScrollView }.first)
    #expect(scroll.magnification == 1)
    #expect(try await host.element("Zoom out").isAccessibilityEnabled?() == false)
    try await host.press("Zoom in")
    try await host.settle()
    #expect(scroll.magnification == 1.25)
    try await host.press("Zoom out")
    try await host.settle()
    #expect(scroll.magnification == 1)
    try await host.press("Zoom in")
    try await host.settle()
    #expect(scroll.magnification > 1)
    scroll.magnify(with: GlyphMagnifyEvent())
    try await host.settle()
    let zoom = scroll.magnification
    let bounds = scroll.contentView.bounds
    let frame = scroll.canvas.frame
    let right = try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: host.window.windowNumber, context: nil, characters: "\u{F703}",
        charactersIgnoringModifiers: "\u{F703}", isARepeat: false, keyCode: 124))
    scroll.canvas.keyDown(with: right)
    try await host.settle()
    #expect(model.comparison.selectedGlyph != comparison.selectedGlyph)
    #expect(scroll.magnification == zoom)
    #expect(scroll.contentView.bounds == bounds)
    #expect(scroll.canvas.frame == frame)
    #expect(model.comparison.a == comparison.a)
    #expect(model.comparison.b == comparison.b)
    #expect(model.comparison.link == comparison.link)
    #expect(host.window.undoManager?.canUndo == false)
    try await host.press("Reset glyph zoom")
    try await host.settle()
    #expect(scroll.magnification == 1)
    #expect(scroll.contentView.bounds.origin == .zero)
  }

  @Test func zoomedOverlayRendersAcrossTheViewport() throws {
    let scroll = makeScroll()
    scroll.canvas.update(Comparison())
    scroll.setZoom(8)
    for x in [0.0, 260.0, 560.0] {
      scroll.contentView.scroll(to: NSPoint(x: x, y: 80))
      scroll.reflectScrolledClipView(scroll.contentView)
      let rect = scroll.canvas.visibleRect
      let bitmap = try #require(scroll.canvas.bitmapImageRepForCachingDisplay(in: rect))
      scroll.canvas.cacheDisplay(in: rect, to: bitmap)
      #expect(bitmap.pixelsWide > 0)
    }
  }

  @Test func panActionsAppearOnlyWhenZoomedAndReportTheEdges() throws {
    let scroll = makeScroll()
    #expect(scroll.canvas.accessibilityCustomActions()?.isEmpty == true)
    #expect(GlyphDrawingView().accessibilityCustomActions()?.isEmpty == true)
    scroll.setZoom(2)
    let actions = try #require(scroll.canvas.accessibilityCustomActions())
    #expect(actions.map(\.name) == ["Pan left", "Pan right", "Pan up", "Pan down"])
    func pan(_ name: String) -> Bool {
      actions.first { $0.name == name }?.handler?() ?? false
    }
    let visible = { scroll.contentView.bounds }
    let document = scroll.canvas.bounds
    let start = visible().origin
    #expect(pan("Pan left"))
    #expect(abs(visible().minX - (start.x - scroll.contentSize.width / 8)) < 1)
    #expect(visible().minY == start.y)
    #expect(pan("Pan up"))
    #expect(abs(visible().minY - (start.y + scroll.contentSize.height / 8)) < 1)
    for (name, edge) in [
      ("Pan left", { abs(visible().minX - document.minX) < 1 }),
      ("Pan right", { abs(visible().maxX - document.maxX) < 1 }),
      ("Pan up", { abs(visible().maxY - document.maxY) < 1 }),
      ("Pan down", { abs(visible().minY - document.minY) < 1 }),
    ] {
      for _ in 0..<8 { _ = pan(name) }
      #expect(edge(), "\(name) reaches its edge")
      #expect(!pan(name), "\(name) reports that it cannot move")
    }
    #expect(scroll.magnification == 2)
  }

  @Test func optionArrowKeysPanAZoomedGlyphWithoutSteppingCharacters() throws {
    let scroll = makeScroll()
    var steps: [Int] = []
    scroll.canvas.navigate = { steps.append($0) }
    let visible = { scroll.contentView.bounds.origin }
    func press(_ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = .option, on view: NSView)
      throws
    {
      view.keyDown(
        with: try #require(
          NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers.union(.numericPad),
            timestamp: 0, windowNumber: 0, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode)))
    }
    try press(124, on: scroll.canvas)
    #expect(visible() == .zero)
    try press(124, on: GlyphDrawingView())
    scroll.setZoom(2)
    let start = visible()
    let step = NSSize(width: scroll.contentSize.width / 8, height: scroll.contentSize.height / 8)
    for (keyCode, dx, dy) in [(123, -1.0, 0.0), (126, -1, 1), (124, 0, 1), (125, 0, 0)] {
      try press(UInt16(keyCode), on: scroll.canvas)
      #expect(abs(visible().x - (start.x + dx * step.width)) < 1)
      #expect(abs(visible().y - (start.y + dy * step.height)) < 1)
    }
    try press(0, on: scroll.canvas)
    for modifiers: NSEvent.ModifierFlags in [
      [.option, .shift], [.option, .control], [.option, .command], [], [.shift],
    ] {
      try press(126, modifiers, on: scroll.canvas)
    }
    #expect(visible() == start)
    for _ in 0..<8 { try press(123, on: scroll.canvas) }
    let edge = visible()
    try press(123, on: scroll.canvas)
    #expect(visible() == edge)
    #expect(steps.isEmpty)
    try press(124, [.shift], on: scroll.canvas)
    try press(123, [], on: scroll.canvas)
    #expect(steps == [1, -1])
    #expect(scroll.magnification == 2)
  }

  @Test func focusRingFramesTheVisiblePartOfTheCanvas() throws {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 100, height: 80), styleMask: [],
      backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let standalone = GlyphDrawingView(frame: NSRect(x: 0, y: 0, width: 100, height: 80))
    window.contentView?.addSubview(standalone)
    #expect(standalone.focusRingMaskBounds == NSRect(x: 4, y: 4, width: 92, height: 72))
    let narrow = GlyphScrollView()
    narrow.setFrameSize(NSSize(width: 6, height: 80))
    narrow.layoutSubtreeIfNeeded()
    let narrowVisible = narrow.contentView.bounds
    #expect(narrowVisible.width < 8)
    #expect(
      narrow.canvas.focusRingMaskBounds
        == narrowVisible.insetBy(dx: narrowVisible.width / 2, dy: 4))
    let scroll = makeScroll()
    let canvas = scroll.canvas
    let size = canvas.bounds.size
    #expect(canvas.focusRingMaskBounds == NSRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4))
    scroll.setZoom(4)
    let mask = canvas.focusRingMaskBounds
    let visible = scroll.contentView.bounds
    #expect(mask == visible.insetBy(dx: 1, dy: 1))
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    canvas.drawFocusRingMask()
    NSGraphicsContext.restoreGraphicsState()
    func alpha(at point: NSPoint) -> CGFloat {
      bitmap.colorAt(x: Int(point.x), y: Int(size.height - 1 - point.y))?.alphaComponent ?? 0
    }
    #expect(alpha(at: NSPoint(x: mask.midX, y: mask.midY)) == 1)
    #expect(alpha(at: NSPoint(x: mask.minX - 2, y: mask.midY)) == 0)
    #expect(alpha(at: .zero) == 0)
  }

  private func makeScroll() -> GlyphScrollView {
    _ = NSApplication.shared
    let scroll = GlyphScrollView()
    scroll.setFrameSize(NSSize(width: 640, height: 400))
    scroll.layoutSubtreeIfNeeded()
    return scroll
  }

  private func scrollEvent(precise: Bool, x: Int32, y: Int32, momentum: Bool = false) throws
    -> NSEvent
  {
    let event = try #require(
      CGEvent(
        scrollWheelEvent2Source: nil, units: precise ? .pixel : .line, wheelCount: 2,
        wheel1: y, wheel2: x, wheel3: 0))
    event.location = CGPoint(x: 320, y: 200)
    event.timestamp = UInt64(ProcessInfo.processInfo.systemUptime * 1_000_000_000)
    if momentum {
      event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2)
    }
    return try #require(NSEvent(cgEvent: event))
  }

  private func mouseEvent(_ type: NSEvent.EventType, x: Double, y: Double) throws -> NSEvent {
    try #require(
      NSEvent.mouseEvent(
        with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0,
        windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
  }
}

private final class GlyphMagnifyEvent: NSEvent {
  var amount = 0.5
  override var magnification: CGFloat { amount }
  override var locationInWindow: NSPoint { NSPoint(x: 320, y: 200) }
}
