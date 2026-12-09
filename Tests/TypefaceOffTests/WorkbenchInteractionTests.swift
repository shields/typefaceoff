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

@Suite(.serialized) @MainActor struct WorkbenchInteractionTests {
  @Test func testWindowKeepsLayoutsWiderThanTheScreen() async throws {
    let width = try #require(NSScreen.screens.first).frame.width + 96
    let host = WorkbenchTestHost(Color.clear, width: width, height: 200)
    defer { host.window.close() }
    try await host.settle()
    #expect(host.view.bounds.width == width)
  }

  @Test func missingControlsRespectTheDeadlineAcrossLongScrollViews() async throws {
    let host = WorkbenchTestHost(
      ScrollView {
        VStack {
          Button("Visible deadline test control") {}
          Text("Scrollable content").frame(height: 20_000)
        }
      })
    defer { host.window.close() }
    try await host.settle()
    #expect(try await host.element("Visible deadline test control").accessibilityRole?() == .button)
    try #require(
      host.subviews.compactMap { $0 as? NSScrollView }.contains {
        ($0.documentView?.bounds.height ?? 0) > 10_000
      })
    let start = ContinuousClock.now
    let failure = await #expect(throws: (any Error).self) {
      _ = try await host.element("Missing deadline test control", timeout: .milliseconds(100))
    }
    #expect(String(describing: failure).contains("Missing control: Missing deadline test control"))
    #expect(start.duration(to: .now) < .seconds(5))
  }

  @Test func matchingPreviewKeepsTheComparisonUnchangedUntilApply() async throws {
    let model = WorkbenchModel()
    let initial = model.comparison
    let fit = FontFitModel(load: SimilarityModelTests.fitResult)
    let host = WorkbenchTestHost(WorkbenchView(model: model, fit: fit, matching: true))
    defer { host.window.close() }
    try await host.settle()
    let expectedSize = (initial.b?.size ?? 0) + 2
    try await host.press("Font B Optimize size")
    try await host.settle(
      until: { fit.result?.proposed.size == expectedSize && host.isEnabled("Apply") },
      describing: "fit result \(String(describing: fit.result))")
    #expect(model.comparison == initial)
    #expect(try await host.element("Apply").isAccessibilityEnabled?() == true)
    try await host.press("Apply")
    try await host.settle(
      until: { model.comparison.b?.size == expectedSize },
      describing: "b size \(String(describing: model.comparison.b?.size))")
    let candidate = try #require(model.comparison.b)
    #expect(candidate.size == (initial.b?.size ?? 0) + 2)
    #expect(model.comparison.a == initial.a)
    #expect(model.comparison.link?.sizeRatio == candidate.size / initial.a.size)
    host.window.undoManager?.undo()
    #expect(model.comparison == initial)
  }

  @Test(arguments: ["Cancel", "Cancel matching"])
  func cancellingMatchingDiscardsOptions(button: String) async throws {
    let model = WorkbenchModel()
    let initial = model.comparison
    let host = WorkbenchTestHost(WorkbenchView(model: model, matching: true))
    defer { host.window.close() }
    try await host.settle()
    try await host.press("Font B Optimize size")
    try await host.settle()
    try await host.press(button)
    #expect(model.comparison == initial)
  }

  @Test(arguments: [Double?.none, 36])
  func matchingLeadingUsesDisplayOrderAndAppliesOnlyOnConfirmation(leading: Double?) async throws {
    var comparison = Comparison(a: .init("ArialMT"), b: .init("ArialMT"))
    comparison.a.leading = leading
    comparison.b?.leading = 48
    comparison.sample = .custom
    comparison.customText = "Hamburg\nHamburg"
    comparison.calibrate()
    let model = WorkbenchModel(comparison: comparison)
    let fit = FontFitModel()
    let host = WorkbenchTestHost(WorkbenchView(model: model, fit: fit, matching: true))
    defer { host.window.close() }
    try await host.settle()
    let size = try #require(try await host.element("Font B Optimize size").accessibilityFrame?())
    let spacing = try #require(
      try await host.element("Font B Optimize leading").accessibilityFrame?())
    let tracking = try #require(
      try await host.element("Font B Optimize tracking").accessibilityFrame?())
    #expect(size.minX < spacing.minX && spacing.minX < tracking.minX)
    try await host.press("Font B Optimize leading")
    let (states, continuation) = AsyncStream<Bool>.makeStream()
    let subscription = fit.$running.sink { continuation.yield($0) }
    defer {
      subscription.cancel()
      continuation.finish()
    }
    for await running in states {
      if !running { break }
    }
    try await host.settle { host.isEnabled("Apply") }
    var expected = try #require(comparison.b)
    expected.leading = FontRenderer.leading(comparison.a)
    #expect(fit.result?.proposed == expected)
    #expect(model.comparison == comparison)
    let preview = try #require(
      host.subviews.compactMap { $0 as? SpecimenNSTextView }.first {
        $0.accessibilityLabel() == "Font B specimen"
      })
    #expect(preview.string == "Hamburg\nHamburg")
    let baselines = SpecimenLeadingTests.baselines(
      try #require(preview.layoutManager), range: preview.bodyRange)
    try #require(baselines.count == 2)
    #expect(abs(baselines[1] - baselines[0] - expected.leading!) < 0.001)
    try await host.press("Apply")
    #expect(model.comparison.a == comparison.a && model.comparison.b == expected)
    host.window.undoManager?.undo()
    #expect(model.comparison == comparison)
  }

  @Test func matchingWithoutASecondFontIsDisabled() async throws {
    let model = WorkbenchModel(comparison: Comparison(b: nil))
    let host = WorkbenchTestHost(WorkbenchView(model: model, matching: true))
    defer { host.window.close() }
    try await host.settle()
    #expect(!host.isEnabled("Match…"))
    #expect(host.window.sheets.isEmpty)
    #expect(model.comparison.b == nil)
  }

  @Test func matchingVariableWeightsKeepsTheReferenceUnchanged() async throws {
    let name = try #require(FontCatalog().preferredFace(in: "Skia")).id
    var comparison = Comparison(a: .init(name), b: .init(name))
    comparison.a.axes[tagNumber("wght")] = 1.2
    let model = WorkbenchModel(comparison: comparison)
    let fit = FontFitModel(load: SimilarityModelTests.fitResult)
    let host = WorkbenchTestHost(WorkbenchView(model: model, fit: fit, matching: true))
    defer { host.window.close() }
    let axis = try #require(comparison.b?.face.axes.first { $0.tag == "wght" })
    try await host.choose("Font B Optimize axes", nativeTitles: [axis.name], item: axis.name)
    try await host.settle(
      until: { fit.result?.improved == true && host.isEnabled("Apply") },
      describing: "fit result \(String(describing: fit.result))")
    try await host.press("Apply")
    #expect(model.comparison.a == comparison.a)
    #expect(model.comparison.b?.postScriptName == comparison.b?.postScriptName)
    #expect(model.comparison.b?.weight != comparison.b?.weight)
  }

  @Test func inspectorAppearanceAndTypographyActionsRespectUndoAndIsolation() async throws {
    let model = WorkbenchModel()
    let host = WorkbenchTestHost(
      ComparisonInspector(model: model, state: model.inspector), width: 320, height: 900)
    defer { host.window.close() }
    try await host.settle()
    for name in [
      "Reset appearance section", "Reset paired size", "Reset paired tracking",
      "Reset typography section",
    ] {
      #expect(!host.isEnabled(name))
    }
    try await host.press("Inspector appearance link")
    try await host.settle { !model.comparison.appearanceLocked }
    #expect(!model.comparison.appearanceLocked)
    model.edit("Configure sample", undoManager: nil) {
      $0.a.size = 48
      $0.a.tracking = 0.1
      $0.a.features["ot.kern"] = 0
    }
    try await host.settle {
      host.subviews.compactMap { $0 as? NSTextField }.contains {
        $0.accessibilityIdentifier() == "Font A Inspector Size field" && $0.stringValue == "48"
      }
    }
    for name in [
      "Reset appearance section", "Reset paired size", "Reset paired tracking",
      "Reset typography section",
    ] {
      #expect(host.isEnabled(name))
    }
    try await host.press("Reset paired size")
    try await host.settle { model.comparison.a.size == 22 }
    #expect(model.comparison.a.size == 22)
    try await host.press("Reset paired tracking")
    try await host.settle { model.comparison.a.tracking == 0 }
    #expect(model.comparison.a.tracking == 0)
    try await host.press("Reset typography section")
    try await host.settle { model.comparison.a.features.isEmpty }
    #expect(model.comparison.a.features.isEmpty)
    for name in [
      "Reset appearance section", "Reset paired size", "Reset paired tracking",
      "Reset typography section",
    ] {
      #expect(!host.isEnabled(name))
    }
    try await host.press("Inspector appearance link")
    try await host.settle { model.comparison.appearanceLocked }
    #expect(model.comparison.appearanceLocked)
    model.edit("Resize B", undoManager: nil) { $0.b?.size = 33 }
    try await host.settle { host.isEnabled("Reset appearance section") }
    #expect(host.isEnabled("Reset appearance section"))
    model.edit("Resize", undoManager: nil) { $0.a.size = 44 }
    try await host.settle()
    try await host.press("Reset appearance section")
    try await host.settle { model.comparison.a.size == 22 && model.comparison.b?.size == 22 }
    #expect(model.comparison.a.size == 22)
    #expect(model.comparison.b?.size == 22)
    #expect(!host.isEnabled("Reset appearance section"))
  }

  @Test(arguments: [Side.a, .b])
  func appearanceResetClearsCalibrationWhenBothFontsAreAtDefaults(side: Side) async throws {
    let catalog = FontCatalog()
    var comparison = Comparison(a: .init("Arial-BoldMT"), b: .init("ArialMT"))
    comparison.selectFace(FontFace(postScriptName: "ArialMT"), side: .a, catalog: catalog)
    #expect(comparison.a == FontConfiguration("ArialMT"))
    #expect(comparison.b == FontConfiguration("ArialMT"))
    #expect(comparison.link?.weightOffset == -300)
    let model = WorkbenchModel(comparison: comparison)
    let host = WorkbenchTestHost(
      ComparisonInspector(model: model, state: model.inspector), width: 320, height: 900)
    defer { host.window.close() }
    try await host.settle { host.isEnabled("Reset appearance section") }
    try await host.press("Reset appearance section")
    try await host.settle { model.comparison.link?.weightOffset == 0 }
    #expect(model.comparison.a == comparison.a)
    #expect(model.comparison.b == comparison.b)
    #expect(!host.isEnabled("Reset appearance section"))
    host.window.undoManager?.undo()
    try await host.settle { host.isEnabled("Reset appearance section") }
    #expect(model.comparison == comparison)
    try await host.press("Reset appearance section")
    try await host.settle { model.comparison.link?.weightOffset == 0 }
    model.edit("Change weight", undoManager: nil) {
      $0.set(.weight, to: 700, side: side, catalog: catalog)
    }
    #expect(model.comparison.a.postScriptName == "Arial-BoldMT")
    #expect(model.comparison.b?.postScriptName == "Arial-BoldMT")
  }

  @Test func leadingControlsSupportAutoLinkingAndUndo() async throws {
    let model = WorkbenchModel()
    let host = WorkbenchTestHost(
      ComparisonInspector(model: model, state: model.inspector), width: 320, height: 900)
    defer { host.window.close() }
    try await host.settle()
    let field = try #require(
      host.subviews.compactMap { $0 as? NSTextField }.first {
        $0.accessibilityIdentifier() == "Font A Inspector Leading field"
      })
    let automatic = SpecimenText.automaticLeading(model.comparison.a)
    #expect(field.stringValue == SpecificationNumber.format(automatic, precision: 3))
    #expect(field.isEnabled)
    try await host.press("Font A Auto leading")
    try await host.settle { model.comparison.a.leading == automatic && field.isEnabled }
    #expect(model.comparison.b?.leading == automatic)
    host.window.undoManager?.undo()
    #expect(model.comparison.a.leading == nil && model.comparison.b?.leading == nil)
    host.window.undoManager?.redo()
    #expect(model.comparison.a.leading == automatic && model.comparison.b?.leading == automatic)
    try await host.settle()
    try await host.submit("32", to: field)
    try await host.settle { model.comparison.a.leading == 32 && model.comparison.b?.leading == 32 }
    host.window.makeFirstResponder(nil)
    host.window.undoManager?.undo()
    #expect(model.comparison.a.leading == automatic && model.comparison.b?.leading == automatic)
    host.window.undoManager?.redo()
    #expect(model.comparison.a.leading == 32 && model.comparison.b?.leading == 32)
    try await host.settle()
    try await host.press("Font A Auto leading")
    try await host.settle {
      model.comparison.a.leading == nil && model.comparison.b?.leading == nil && field.isEnabled
    }
    let sizeField = try #require(
      host.subviews.compactMap { $0 as? NSTextField }.first {
        $0.accessibilityIdentifier() == "Font A Inspector Size field"
      })
    try await host.submit("40", to: sizeField)
    let resized = SpecimenText.automaticLeading(model.comparison.a)
    #expect(resized > automatic)
    try await host.settle {
      field.stringValue == SpecificationNumber.format(resized, precision: 3)
    }
    try await host.press("Font A Auto leading")
    try await host.settle { model.comparison.a.leading == resized }
    try await host.incrementSlider("Font A Leading", title: "Leading")
    try await host.settle { model.comparison.a.leading != resized }
    #expect(model.comparison.a.leading == model.comparison.b?.leading)
    try await host.press("Inspector appearance link")
    try await host.settle { !model.comparison.appearanceLocked }
    let b = model.comparison.b
    try await host.submit("", to: field)
    try await host.settle { model.comparison.a.leading == nil }
    #expect(model.comparison.b == b)
    #expect(field.isEnabled)
    try await host.press("Font A Auto leading")
    try await host.settle { field.isEnabled }
    try await host.submit("38", to: field)
    try await host.settle { model.comparison.a.leading == 38 }
    try await host.press("Reset paired leading")
    try await host.settle {
      model.comparison.a.leading == nil && model.comparison.b?.leading == nil
    }
    #expect(!model.comparison.appearanceLocked)
  }

  @Test func customTextCanBeCancelledAppliedAndUndone() async throws {
    let model = WorkbenchModel()
    let host = WorkbenchTestHost(WorkbenchView(model: model))
    defer { host.window.close() }
    try await host.settle()
    try await host.choose("Sample selector", nativeTitles: ["Edit Text…"], item: "Edit Text…")
    try await host.settle { sheetEditor(host) != nil }
    let editor = try #require(sheetEditor(host))
    let cancelledSheet = try #require(editor.window)
    host.enter("Discarded sample", in: editor)
    try await host.settle()
    try await host.press("Cancel")
    try await host.settle { host.window.sheets.isEmpty && !cancelledSheet.isVisible }
    #expect(model.comparison.sample == .reading)
    #expect(model.comparison.customText.isEmpty)
    try await host.choose("Sample selector", nativeTitles: ["Edit Text…"], item: "Edit Text…")
    try await host.settle { sheetEditor(host) != nil }
    let replacement = try #require(sheetEditor(host))
    let appliedSheet = try #require(replacement.window)
    host.enter("A custom specimen with punctuation: @ & !", in: replacement)
    try await host.settle()
    try await host.press("Apply")
    try await host.settle { host.window.sheets.isEmpty && !appliedSheet.isVisible }
    #expect(model.comparison.sample == .custom)
    #expect(model.comparison.text == replacement.string)
    host.window.undoManager?.undo()
    try await host.settle { model.comparison.sample == .reading }
    #expect(model.comparison.sample == .reading)
  }

  @Test func workbenchSwapAndHighlightControlsKeepIndependentState() async throws {
    var comparison = Comparison()
    comparison.sample = .custom
    comparison.customText = "agMW"
    comparison.b?.tracking = 0.03
    let model = WorkbenchModel(comparison: comparison)
    let initial = model.comparison
    let host = WorkbenchTestHost(WorkbenchView(model: model))
    defer { host.window.close() }
    try await host.settle()
    try await host.press("Swap fonts")
    try await host.settle { model.comparison.a == initial.b && model.comparison.b == initial.a }
    #expect(model.comparison.a == initial.b)
    #expect(model.comparison.b == initial.a)
    try await host.press("Spacing")
    try await host.settle {
      host.subviews.compactMap { $0 as? SpecimenNSTextView }.contains {
        $0.highlightKinds.values.contains("Shape + Spacing")
      }
    }
    #expect(model.comparison.spacing && model.comparison.shape)
    try await host.press("Shape")
    try await host.settle {
      host.subviews.compactMap { $0 as? SpecimenNSTextView }.contains {
        !$0.highlightKinds.isEmpty && $0.highlightKinds.values.allSatisfy { $0 == "Spacing" }
      }
    }
    #expect(!model.comparison.shape && model.comparison.spacing)
    try await host.press("Spacing")
    try await host.settle { !model.comparison.shape && !model.comparison.spacing }
    #expect(!model.comparison.shape && !model.comparison.spacing)
    #expect(model.comparison.frequency)
    try await host.press("Frequency")
    try await host.settle { !model.comparison.frequency }
    #expect(!model.comparison.frequency)
    try await host.press("Frequency")
    try await host.settle { model.comparison.frequency }
    #expect(model.comparison.frequency)
    try await host.press("Match…")
    _ = try await host.element("Font B Optimize size")
    #expect(host.window.sheets.isEmpty)
    try await host.press("Cancel")
    try await host.settle { host.window.sheets.isEmpty }
  }

  @Test(arguments: [Sample.reading, .alphabet, .numerals])
  func readingSamplesRenderTheirCompleteText(sample: Sample) async throws {
    var comparison = Comparison(b: nil)
    comparison.sample = sample
    let host = WorkbenchTestHost(WorkbenchView(model: WorkbenchModel(comparison: comparison)))
    defer { host.window.close() }
    try await host.settle {
      host.subviews.compactMap { $0 as? SpecimenNSTextView }.first?.string == sample.text
    }
    let specimen = try #require(host.subviews.compactMap { $0 as? SpecimenNSTextView }.first)
    #expect(specimen.string == sample.text)
    let bitmap = try #require(host.view.bitmapImageRepForCachingDisplay(in: host.view.bounds))
    host.view.cacheDisplay(in: host.view.bounds, to: bitmap)
    #expect(bitmap.pixelsWide > 0 && bitmap.pixelsHigh > 0)
  }

  @Test func familyPickerCanRemoveAndRestoreTheSecondFont() async throws {
    let model = WorkbenchModel()
    let host = WorkbenchTestHost(WorkbenchView(model: model))
    defer { host.window.close() }
    try await host.settle { host.window.title == "Helvetica Neue vs. Arial" }
    #expect(host.window.title == "Helvetica Neue vs. Arial")
    try await host.press("Font B family")
    try await host.settle { installedFontsSearch(host) != nil }
    let initialSearch = try #require(installedFontsSearch(host))
    host.enter("None", in: initialSearch)
    try await host.settle()
    try await host.press("None")
    try await host.settle { model.comparison.b == nil && host.window.title == "Helvetica Neue" }
    #expect(model.comparison.b == nil)
    #expect(host.window.title == "Helvetica Neue")
    try await host.press("Font B family")
    try await host.settle { installedFontsSearch(host) != nil }
    let search = try #require(installedFontsSearch(host))
    host.enter("Skia", in: search)
    try await host.settle()
    try await host.press("Skia")
    try await host.settle {
      model.comparison.b?.face.family == "Skia" && model.comparison.b?.face.axes.isEmpty == false
        && host.window.title == "Helvetica Neue vs. Skia"
    }
    #expect(model.comparison.b?.face.family == "Skia")
    #expect(model.comparison.b?.face.axes.isEmpty == false)
    #expect(host.window.title == "Helvetica Neue vs. Skia")
  }

  @Test func glyphArrowKeysSelectTheRequestedGlyph() async throws {
    var comparison = Comparison(b: nil)
    comparison.mode = .glyph
    comparison.sample = .custom
    comparison.customText = "abc"
    comparison.selectedGlyph = "a"
    let model = WorkbenchModel(comparison: comparison)
    let host = WorkbenchTestHost(WorkbenchView(model: model))
    defer { host.window.close() }
    try await host.settle()
    try stepGlyph(host, direction: 1)
    try await host.settle { model.comparison.selectedGlyph == "b" }
    #expect(model.comparison.selectedGlyph == "b")
    try stepGlyph(host, direction: -1)
    try await host.settle { model.comparison.selectedGlyph == "a" }
    #expect(model.comparison.selectedGlyph == "a")
    model.updatePresentation {
      $0.customText = ""
      $0.selectedGlyph = "🦄"
    }
    try await host.settle { glyphCanvasLabel(host)?.hasPrefix("U+1F984") == true }
    try stepGlyph(host, direction: 1)
    #expect(model.comparison.selectedGlyph == "!")
    model.updatePresentation { $0.selectedGlyph = "🦄" }
    try await host.settle()
    try stepGlyph(host, direction: -1)
    #expect(model.comparison.selectedGlyph == "~")
  }

  @Test func modeSegmentsSwitchViewsThroughAccessibility() async throws {
    let model = WorkbenchModel()
    let host = WorkbenchTestHost(WorkbenchView(model: model))
    defer { host.window.close() }
    try await host.settle()
    try await host.press("Glyph")
    try await host.settle { model.comparison.mode == .glyph }
    try await host.press("Text")
    try await host.settle { model.comparison.mode == .text }
  }

  @Test func canonicallyEquivalentCharactersRemainDistinct() async throws {
    var comparison = Comparison(b: nil)
    comparison.mode = .glyph
    comparison.selectedGlyph = ";"
    let model = WorkbenchModel(comparison: comparison)
    let host = WorkbenchTestHost(WorkbenchView(model: model))
    defer { host.window.close() }
    try await host.settle { glyphCanvasLabel(host) != nil }
    model.updatePresentation { $0.selectedGlyph = "\u{37E}" }
    try await host.settle { glyphCanvasLabel(host)?.hasPrefix("U+037E") == true }
    #expect(model.comparison.selectedScalars == ["\u{37E}"])
    let canvas = try await host.element("Glyph canvas")
    #expect(canvas.accessibilityLabel?()?.hasPrefix("U+037E GREEK QUESTION MARK.") == true)
    model.updatePresentation {
      $0.sample = .custom
      $0.customText = "\u{E9}"
      $0.selectedGlyph = "e\u{301}"
    }
    try await host.settle { glyphCanvasLabel(host)?.hasPrefix("U+0065") == true }
    try stepGlyph(host, direction: 1)
    #expect(model.comparison.selectedGlyph == "!")
  }

  @Test func headerSizeSubmissionCalibratesBothFontsAndRejectsInvalidText() async throws {
    let model = WorkbenchModel()
    let host = WorkbenchTestHost(
      WorkbenchView(model: model).environment(\.locale, Locale(identifier: "de_DE")))
    defer { host.window.close() }
    let sizeField: () -> NSTextField? = {
      host.subviews.compactMap { $0 as? SpecificationFieldView }.first {
        $0.field.accessibilityIdentifier() == "Font A Size field"
      }?.field
    }
    try await host.settle { sizeField() != nil }
    let field = try #require(sizeField())
    try await host.submit("32,5", to: field)
    try await host.settle(
      until: { model.comparison.a.size == 32.5 },
      describing: "after 32,5: size \(model.comparison.a.size); \(describe(field, in: host))")
    #expect(model.comparison.b?.size == 32.5)
    #expect(model.comparison.link?.sizeRatio == 1)
    try await host.submit("invalid", to: field)
    #expect(model.comparison.a.size == 32.5)
    field.currentEditor()?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    try await host.settle(
      until: { field.stringValue == "32,5" },
      describing: "after invalid: \(describe(field, in: host))")
    #expect(model.comparison.a.size == 32.5)
    host.setContent(
      WorkbenchView(model: model).environment(\.locale, Locale(identifier: "en_US")))
    try await host.settle(
      until: { field.stringValue == "32.5" },
      describing: "after en_US: \(describe(field, in: host))")
  }

  private func describe<Content>(_ field: NSTextField, in host: WorkbenchTestHost<Content>)
    -> String
  {
    let sizes = host.subviews.compactMap { $0 as? NSTextField }.filter {
      $0.placeholderString == "Size" || $0.placeholderString == "Mixed"
    }.map { "\($0.stringValue.debugDescription)@\(Int($0.convert($0.bounds, to: host.view).minX))" }
    let frame = field.convert(field.bounds, to: host.view)
    return
      "field \(field.stringValue.debugDescription) at \(frame), editing \(field.currentEditor() != nil), "
      + "window \(host.window.frame), size fields \(sizes)"
  }

  @Test(arguments: [480.0, 900.0])
  func inspectorTypographyAndDisclosureControlsChangeOnlyTheirOwnSide(height: Double) async throws {
    let model = WorkbenchModel(comparison: Comparison(a: .init("ArialMT")))
    let originalB = model.comparison.b
    let host = WorkbenchTestHost(
      ComparisonInspector(model: model, state: model.inspector), width: 320, height: height)
    defer { host.window.close() }
    try await host.settle()
    try await host.press("Font A feature ot.kern")
    try await host.settle { model.comparison.a.features["ot.kern"] == 0 }
    #expect(model.comparison.a.features["ot.kern"] == 0)
    try await host.press("Font A feature ot.kern")
    try await host.settle { model.comparison.a.features["ot.kern"] != 0 }
    #expect(model.comparison.a.features["ot.kern"] != 0)
    let scroll = try #require(host.subviews.compactMap { $0 as? NSScrollView }.first)
    let document = try #require(scroll.documentView)
    let expandedHeight = document.frame.height
    try await host.press("Common")
    try await host.settle { document.frame.height < expandedHeight }
    let collapsedHeight = document.frame.height
    #expect(collapsedHeight < expandedHeight)
    try await host.press("Common")
    try await host.settle { document.frame.height > collapsedHeight }
    #expect(document.frame.height > collapsedHeight)
    try await host.press("Automatic shaping")
    try await host.settle()
    #expect(model.comparison.b == originalB)
  }

  @Test(arguments: [480.0, 900.0])
  func inspectorSlidersAdjustAndResetVariableAxes(height: Double) async throws {
    let name = try #require(FontCatalog().preferredFace(in: "Skia")).id
    let model = WorkbenchModel(comparison: Comparison(a: .init(name), b: .init(name)))
    let host = WorkbenchTestHost(
      ComparisonInspector(model: model, state: model.inspector), width: 320, height: height)
    defer { host.window.close() }
    try await host.settle()
    try await host.incrementSlider("Font A Size", title: "Size")
    try await host.settle {
      model.comparison.a.size > 22 && model.comparison.b?.size == model.comparison.a.size
    }
    #expect(model.comparison.a.size > 22)
    #expect(model.comparison.b?.size == model.comparison.a.size)
    let axis = try #require(model.comparison.a.face.axes.first { $0.tag == "wdth" })
    let initial = model.comparison.a.axes[axis.id]
    try await host.incrementSlider("Font A \(axis.name)", title: axis.name)
    try await host.settle { model.comparison.a.axes[axis.id] != initial }
    #expect(model.comparison.a.axes[axis.id] != initial)
  }

  @Test func workbenchToolbarCanHideAndRestoreTheInspector() async throws {
    let host = WorkbenchTestHost(WorkbenchView(model: WorkbenchModel()))
    defer { host.window.close() }
    let strip = try await host.populatedDifferenceStrip()
    let closedWidth = strip.frame.width
    for _ in 0..<2 {
      try await host.press("Show Inspector")
      try await host.settle {
        host.subviews.compactMap { $0 as? SpecificationSliderView }.contains {
          !$0.isHiddenOrHasHiddenAncestor && !$0.visibleRect.isEmpty
        }
      }
      try await host.press("Show Inspector")
      try await host.settle { abs(strip.frame.width - closedWidth) < 0.5 }
      _ = try await host.element("Font A family")
      _ = try await host.element("Font B family")
    }
  }

  @Test func styleAndSamplePickersCommitTheChosenOption() async throws {
    let model = WorkbenchModel()
    let host = WorkbenchTestHost(WorkbenchView(model: model))
    defer { host.window.close() }
    try await host.settle()
    let original = model.comparison.a.postScriptName
    let styles = model.catalog.faces(in: model.comparison.a.face.family).map(\.style)
    try await host.choose("Font A style", nativeTitles: styles)
    try await host.settle { model.comparison.a.postScriptName != original }
    #expect(model.comparison.a.postScriptName != original)
    let samples = Sample.allCases.map(\.title)
    try await host.choose("Sample selector", nativeTitles: samples, item: Sample.alphabet.title)
    try await host.choose("Sample selector", nativeTitles: samples, item: Sample.reading.title)
    try await host.settle { model.comparison.sample == .reading }
    #expect(model.comparison.sample == .reading)
    for sample in [Sample.alphabet, .numerals] {
      try await host.choose("Sample selector", nativeTitles: samples, item: sample.title)
      try await host.settle { model.comparison.sample == sample }
      #expect(model.comparison.sample == sample)
    }
    try await host.choose("Sample selector", nativeTitles: samples, item: "Edit Text…")
    try await host.settle { !host.window.sheets.isEmpty }
    #expect(!host.window.sheets.isEmpty)
    try await host.press("Cancel")
    try await host.settle { host.window.sheets.isEmpty }
    #expect(model.comparison.sample == .numerals)
  }

  @Test func rankedCharacterButtonsSwitchToGlyphInspection() async throws {
    let model = WorkbenchModel()
    let host = WorkbenchTestHost(WorkbenchView(model: model))
    defer { host.window.close() }
    let button = try await host.firstRankedCharacterButton(for: model)
    let help = try #require(button.accessibilityHelp?())
    #expect(help.contains("\nShape "))
    #expect(help.contains("\nSpacing "))
    #expect(help.contains("\nFrequency "))
    // The weight line has its own " · ", so only the name section is checked.
    let nameSection = try #require(help.components(separatedBy: "\nShape").first)
    #expect(!nameSection.contains(" · ") && !nameSection.contains("#"))
    #expect(help.contains(" · weight "))
    #expect(button.accessibilityPerformPress?() == true)
    try await host.settle { model.comparison.mode == .glyph }
    #expect(model.comparison.mode == .glyph)
  }

  private func stepGlyph<Content>(_ host: WorkbenchTestHost<Content>, direction: Int) throws {
    let canvas = try #require(host.subviews.compactMap { $0 as? GlyphDrawingView }.first)
    let text = direction > 0 ? "\u{F703}" : "\u{F702}"
    let event = try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: host.window.windowNumber, context: nil, characters: text,
        charactersIgnoringModifiers: text, isARepeat: false, keyCode: direction > 0 ? 124 : 123))
    canvas.keyDown(with: event)
  }

  private func glyphCanvasLabel<Content>(_ host: WorkbenchTestHost<Content>) -> String? {
    host.subviews.lazy.compactMap { $0 as? GlyphDrawingView }.first?.accessibilityLabel()
  }

  private func installedFontsSearch<Content>(_ host: WorkbenchTestHost<Content>) -> NSTextField? {
    host.subviews.compactMap { $0 as? NSTextField }.first {
      $0.placeholderString == "Search installed fonts"
    }
  }

  private func sheetEditor<Content>(_ host: WorkbenchTestHost<Content>) -> NSTextView? {
    host.subviews.compactMap { $0 as? NSTextView }.first {
      $0.isEditable && !$0.isFieldEditor && $0.window?.sheetParent === host.window
    }
  }
}

@MainActor final class WorkbenchTestHost<Content: View> {
  let window: WorkbenchTestWindow
  let view: NSHostingView<AnyView>
  private var menuSelection: WorkbenchTestMenuSelection?

  init(_ content: Content, width: Double = 1440, height: Double = 900) {
    // Nested SwiftUI hosts require the application's extended accessibility tree.
    let enhanced = NSSelectorFromString("accessibilitySetValue:forAttribute:")
    precondition(NSApp.responds(to: enhanced))
    NSApp.perform(enhanced, with: NSNumber(value: true), with: "AXEnhancedUserInterface")
    window = WorkbenchTestWindow(
      contentRect: NSRect(x: 0, y: 0, width: width, height: height),
      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    view = NSHostingView(rootView: AnyView(EmptyView()))
    setContent(content)
    view.sceneBridgingOptions = .all
    window.contentView = view
    if let screen = window.screen {
      window.setFrameTopLeftPoint(NSPoint(x: screen.visibleFrame.minX, y: screen.visibleFrame.maxY))
    }
    window.makeKeyAndOrderFront(nil)
  }

  func setContent(_ content: Content) {
    view.rootView = AnyView(
      content.environment(\.accessibilityEnabled, true)
        .environment(\.workbenchUndoManager, window.undoManager))
  }

  func settle() async throws {
    try await Task.sleep(for: .milliseconds(250))
    view.layoutSubtreeIfNeeded()
  }

  func settle(
    until condition: () -> Bool, describing state: @autoclosure () -> String = "",
    sourceLocation: SourceLocation = #_sourceLocation
  ) async throws {
    try await settle()
    try await waitUntil(
      condition, describing: state(), step: { try await self.settle() },
      sourceLocation: sourceLocation)
  }

  func element(_ label: String, in area: String? = nil, timeout: Duration = .seconds(10))
    async throws
    -> AnyObject
  {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
      if let result = try await find(label, in: area, until: deadline) { return result }
      if ContinuousClock.now < deadline { try await settle() }
    }
    throw MissingControl(label: label, available: accessibilitySummary)
  }

  private func find(_ label: String, in area: String?, until deadline: ContinuousClock.Instant)
    async throws
    -> AnyObject?
  {
    let scrolls = subviews.compactMap { $0 as? NSScrollView }.filter {
      area == nil || $0.accessibilityIdentifier() == area
    }
    let roots = area == nil ? contentRoots : scrolls.map(\.contentView)
    if let result = visibleElement(label, in: roots, until: deadline) { return result }
    for scroll in scrolls {
      guard ContinuousClock.now < deadline else { return nil }
      guard let document = scroll.documentView else { continue }
      // A font table realizes only its visible rows, but its data source lists every row.
      if let table = document as? NSTableView,
        let coordinator = table.dataSource as? FontFamilyTable.Coordinator
      {
        guard let row = coordinator.parent.choices.firstIndex(where: { $0.title == label })
        else { continue }
        table.scrollRowToVisible(row)
        scroll.reflectScrolledClipView(scroll.contentView)
        try await settle()
        if let result = visibleElement(label, in: [scroll.contentView], until: deadline) {
          return result
        }
        continue
      }
      // Older SwiftUI versions expose only the visible portion of a scroll view.
      let original = scroll.contentView.bounds.origin
      let maximum = document.bounds.height - scroll.contentView.bounds.height
      guard maximum > 0 else { continue }
      let step = max(1, scroll.contentView.bounds.height / 2)
      for offset in stride(from: 0, through: maximum + step, by: step) {
        guard ContinuousClock.now < deadline else { break }
        scroll.contentView.scroll(to: NSPoint(x: original.x, y: min(offset, maximum)))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await settle()
        if let result = visibleElement(label, in: [scroll.contentView], until: deadline) {
          return result
        }
      }
      scroll.contentView.scroll(to: original)
      scroll.reflectScrolledClipView(scroll.contentView)
      if ContinuousClock.now < deadline { try await settle() }
    }
    return nil
  }

  private var accessibilitySummary: String {
    var named = Set<String>()
    var unnamed: [String: Int] = [:]
    var seen = Set<ObjectIdentifier>()
    let deadline = ContinuousClock.now + .seconds(1)
    let snapshot =
      elements + hitElements(until: deadline) + finelySampledHitElements(until: deadline)
    let samplingTimedOut = ContinuousClock.now >= deadline
    // hitElements returns an element once per sample point that lands on it.
    for element in snapshot
    where seen.insert(ObjectIdentifier(element)).inserted {
      let role = element.accessibilityRole?()?.rawValue ?? "no role"
      let names = accessibilityNames(element).filter { !$0.isEmpty }
      if names.isEmpty {
        unnamed[role, default: 0] += 1
      } else {
        named.insert("\(role) \(names.joined(separator: "/"))")
      }
    }
    let unnamedCounts = unnamed.sorted { $0.key < $1.key }.map { "\($0.key) x\($0.value)" }
    let scrolls = subviews.compactMap { $0 as? NSScrollView }.map {
      let bounds = $0.contentView.bounds
      return "document \($0.documentView?.frame.height ?? 0), viewport \(bounds.height), "
        + "offset \(bounds.origin.y)"
    }
    return
      "\(named.sorted().joined(separator: ", ")). Unnamed: \(unnamedCounts.joined(separator: ", ")). "
      + "Scroll views: \(scrolls.joined(separator: "; "))"
      + (samplingTimedOut ? ". Hit-test sampling reached its deadline" : "")
  }

  private func accessibilityNames(_ element: AnyObject) -> [String] {
    guard let object = element as? NSObject else { return [] }
    return ["accessibilityIdentifier", "accessibilityLabel", "accessibilityTitle"].compactMap {
      name in
      let selector = NSSelectorFromString(name)
      guard object.responds(to: selector),
        let value = object.perform(selector)?.takeUnretainedValue()
      else { return nil }
      return (value as? String) ?? (value as? NSAttributedString)?.string
    }
  }

  private func visibleElement(
    _ label: String, in roots: [NSView]? = nil, until deadline: ContinuousClock.Instant? = nil
  )
    -> AnyObject?
  {
    func matches(_ element: AnyObject) -> Bool {
      accessibilityNames(element).contains(label)
    }
    if let result = elements.first(where: matches) { return result }
    // Offscreen controls need part of the search deadline for scrolling and layout.
    let scanDeadline = min(deadline ?? .now + .seconds(1), .now + .seconds(1))
    let coarseDeadline = min(scanDeadline, .now + .milliseconds(500))
    let roots = roots ?? contentRoots
    if let result = hitElements(in: roots, until: coarseDeadline, matching: matches).first(
      where: matches)
    {
      return result
    }
    // Deadline-bound searches must run once; lazy compactMap can evaluate its transform twice.
    for root in roots {
      if let result = sampledHits(in: root, rowStep: 4, until: scanDeadline, matching: matches)
        .first(where: matches)
      {
        return result
      }
    }
    return nil
  }

  func isEnabled(_ label: String) -> Bool {
    visibleElement(label)?.isAccessibilityEnabled?() == true
  }

  private struct MissingControl: Error, CustomStringConvertible {
    let label: String
    let available: String
    var description: String { "Missing control: \(label). Available controls: \(available)" }
  }

  func press(_ label: String, in area: String? = nil) async throws {
    if let item = window.toolbar?.items.first(where: { $0.label == label }),
      let action = item.action
    {
      #expect(NSApp.sendAction(action, to: item.target, from: item))
      return
    }
    let control = try await element(label, in: area)
    // SwiftUI toolbar proxies can return false after dispatching the action.
    // Callers verify the resulting model or view state after settling.
    _ = control.accessibilityPerformPress?()
  }

  func incrementSlider(_ label: String, title: String) async throws {
    let sliders = subviews.compactMap { $0 as? NSSlider }
    if let slider = sliders.first(where: { $0.accessibilityIdentifier() == label }) {
      _ = slider.accessibilityPerformIncrement()
      return
    }
    if !sliders.isEmpty {
      // Older SwiftUI omits the native sliders' AX names. The
      // labeled value field immediately above each slider identifies its setting.
      let fields = subviews.compactMap { $0 as? NSTextField }.filter {
        $0.placeholderString == title
      }
      try #require(fields.count == 1, "Expected one value field for \(title)")
      let fieldY = fields[0].convert(fields[0].bounds, to: view).midY
      let slider = try #require(
        sliders.min {
          abs($0.convert($0.bounds, to: view).midY - fieldY)
            < abs($1.convert($1.bounds, to: view).midY - fieldY)
        })
      // AppKit dispatches the action but returns false. Check model changes in
      // the caller rather than using that return value as the success signal.
      _ = slider.accessibilityPerformIncrement()
    } else {
      _ = try await element(label).accessibilityPerformIncrement?()
    }
  }

  func incrementSlider(_ label: String, between leading: String, and trailing: String)
    async throws
  {
    let sliders = subviews.compactMap { $0 as? NSSlider }
    guard !sliders.isEmpty else {
      _ = try await element(label).accessibilityPerformIncrement?()
      return
    }
    // Older SwiftUI omits the native sliders' AX names. The labeled controls on
    // either side of the slider identify it.
    let before = try #require(try await element(leading).accessibilityFrame?())
    let after = try #require(try await element(trailing).accessibilityFrame?())
    let matches = sliders.filter { slider in
      guard let owner = slider.window else { return false }
      let frame = owner.convertToScreen(slider.convert(slider.bounds, to: nil))
      return frame.minX >= before.maxX && frame.maxX <= after.minX
        && frame.minY < before.maxY && frame.maxY > before.minY
        && frame.minY < after.maxY && frame.maxY > after.minY
    }
    try #require(matches.count == 1, "Expected one slider between \(leading) and \(trailing)")
    _ = matches[0].accessibilityPerformIncrement()
  }

  func choose(
    _ label: String, nativeTitles: [String], item: String? = nil,
    sourceLocation: SourceLocation = #_sourceLocation
  ) async throws {
    let allPickers = subviews.compactMap { $0 as? NSPopUpButton }
    let namedPickers = allPickers.filter { $0.accessibilityIdentifier() == label }
    let pickers =
      namedPickers.isEmpty
      ? allPickers.filter { Set(nativeTitles).isSubset(of: Set($0.itemTitles)) } : namedPickers
    if !pickers.isEmpty {
      try #require(pickers.count == 1, "Expected one native picker for \(label)")
      let picker = pickers[0]
      let menu = try #require(picker.menu)
      WorkbenchTestMenuSelection.select(
        menu, title: item, selectedIndex: picker.indexOfSelectedItem)
      return
    }
    let control = try await element(label)
    let selection = WorkbenchTestMenuSelection(title: item)
    menuSelection = selection
    _ = control.accessibilityPerformPress?()
    // AppKit drops a press that arrives while another menu is still tracking.
    try await waitUntil(
      { selection.completed && selection.ended },
      describing: "Menu selection did not complete: \(label) (began: \(selection.began), "
        + "completed: \(selection.completed), ended: \(selection.ended), "
        + "active: \(NSApp.isActive), hidden: \(NSApp.isHidden), key: \(window.isKeyWindow))",
      sourceLocation: sourceLocation)
    try #require(selection.completed, sourceLocation: sourceLocation)
    // AppKit animates dismissal after the selection action and tracking loop end.
    try await Task.sleep(for: .milliseconds(350))
  }

  func enter(_ value: String, in editor: NSTextView) {
    editor.window?.makeFirstResponder(editor)
    editor.insertText(
      value, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
  }

  func enter(_ value: String, in field: NSTextField) {
    field.window?.makeFirstResponder(field)
    field.currentEditor()?.string = value
    (field.currentEditor() as? NSTextView)?.didChangeText()
  }

  func submit(_ value: String, to field: NSTextField) async throws {
    enter(value, in: field)
    try await settle()
    let editor = try #require(field.currentEditor(), "The field is not being edited")
    editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
  }

  private var contentRoots: [NSView] {
    [view]
      + (window.toolbar?.items.compactMap(\.view) ?? []).filter { !$0.isDescendant(of: view) }
      + (window.sheets + (window.childWindows ?? [])
      + NSApp.windows.filter {
        $0.isVisible && String(describing: type(of: $0)).contains("Popover")
      }).filter(\.isVisible).compactMap(\.contentView)
  }

  var hitElements: [AnyObject] {
    hitElements(until: nil)
  }

  private func hitElements(
    in roots: [NSView]? = nil, until deadline: ContinuousClock.Instant?,
    matching matches: ((AnyObject) -> Bool)? = nil
  ) -> [AnyObject] {
    var result: [AnyObject] = []
    for root in roots ?? contentRoots {
      guard let owner = root.window else { continue }
      let hitRoot = contentRoots.first { root.isDescendant(of: $0) } ?? root
      // Small native controls can fall between the fallback grid's sample points.
      for view in descendants(of: root) where view is NSControl {
        if let deadline, ContinuousClock.now >= deadline { return result }
        let frame = owner.convertToScreen(view.convert(view.bounds, to: nil))
        if let hit = hitRoot.accessibilityHitTest(NSPoint(x: frame.midX, y: frame.midY)) {
          let hit = hit as AnyObject
          result.append(hit)
          if matches?(hit) == true { return result }
        }
      }
      let sampled = sampledHits(in: root, rowStep: 16, until: deadline, matching: matches)
      result += sampled
      if let last = sampled.last, matches?(last) == true { return result }
    }
    return result
  }

  // A 15-point row can fall between sample rows 16 points apart.
  func finelySampledHitElements(until deadline: ContinuousClock.Instant? = nil) -> [AnyObject] {
    contentRoots.flatMap { sampledHits(in: $0, rowStep: 4, until: deadline) }
  }

  private func sampledHits(
    in root: NSView, rowStep: Double, until deadline: ContinuousClock.Instant?,
    matching matches: ((AnyObject) -> Bool)? = nil
  )
    -> [AnyObject]
  {
    guard let owner = root.window else { return [] }
    let hitRoot = contentRoots.first { root.isDescendant(of: $0) } ?? root
    var result: [AnyObject] = []
    let bounds = owner.convertToScreen(root.convert(root.visibleRect, to: nil))
    for y in stride(from: bounds.minY + 8, to: bounds.maxY, by: rowStep) {
      for x in stride(from: bounds.minX + 8, to: bounds.maxX, by: 16) {
        if let deadline, ContinuousClock.now >= deadline { return result }
        if let hit = hitRoot.accessibilityHitTest(NSPoint(x: x, y: y)) {
          let hit = hit as AnyObject
          result.append(hit)
          if matches?(hit) == true { return result }
        }
      }
    }
    return result
  }

  var subviews: [NSView] { contentRoots.flatMap { descendants(of: $0) } }

  private func descendants(of view: NSView) -> [NSView] {
    [view] + view.subviews.flatMap { descendants(of: $0) }
  }

  var elements: [AnyObject] {
    var visited = Set<ObjectIdentifier>()
    func descendants(_ element: AnyObject) -> [AnyObject] {
      guard visited.insert(ObjectIdentifier(element)).inserted else { return [] }
      let children = (element.accessibilityChildren?() ?? []) as [AnyObject]
      let contents = (element.accessibilityContents?() ?? []) as [AnyObject]
      let views = (element as? NSView)?.subviews ?? []
      return [element] + (children + contents + views).flatMap(descendants)
    }
    return ([window] + contentRoots).flatMap { descendants($0) }
  }
}

extension WorkbenchTestHost where Content == WorkbenchView {
  func populatedDifferenceStrip(sourceLocation: SourceLocation = #_sourceLocation) async throws
    -> DifferenceStripView
  {
    func populatedStrip() -> DifferenceStripView? {
      subviews.lazy.compactMap { $0 as? DifferenceStripView }.first {
        ($0.documentView?.frame.width ?? 0) > DifferenceStripView.fadeWidth
      }
    }
    try await settle(
      until: { populatedStrip() != nil },
      describing: "no ranked characters in the Differences strip",
      sourceLocation: sourceLocation)
    return try #require(populatedStrip(), sourceLocation: sourceLocation)
  }

  func firstRankedCharacterButton(for model: WorkbenchModel) async throws -> AnyObject {
    let comparison = model.comparison
    let scores = try #require(try await model.initialWork.ranking.value(for: comparison))
    let first = try #require(
      Differences.ranked(
        scores, shape: comparison.shape, spacing: comparison.spacing,
        frequency: comparison.frequency
      ).first)
    return try await element(
      "Inspect \(unicodeDescription(first.glyph))", in: "Differences strip scroll area")
  }
}

@MainActor final class WorkbenchTestWindow: NSWindow {
  private let testUndoManager = UndoManager()
  override var undoManager: UndoManager? { testUndoManager }

  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
}

@MainActor private final class WorkbenchTestMenuSelection: NSObject {
  private let title: String?
  private(set) var began = false
  private(set) var completed = false
  private(set) var ended = false

  init(title: String?) {
    self.title = title
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(opened), name: NSMenu.didBeginTrackingNotification, object: nil)
  }

  deinit { NotificationCenter.default.removeObserver(self) }

  @objc private func opened(_ notification: Notification) {
    guard let menu = notification.object as? NSMenu else { return }
    began = true
    NotificationCenter.default.removeObserver(self)
    NotificationCenter.default.addObserver(
      self, selector: #selector(closed), name: NSMenu.didEndTrackingNotification, object: menu)
    let timer = Timer(
      timeInterval: 0.1, target: self, selector: #selector(select), userInfo: menu, repeats: false)
    RunLoop.main.add(timer, forMode: .common)
    RunLoop.main.add(timer, forMode: .eventTracking)
  }

  @objc private func closed(_ notification: Notification) {
    NotificationCenter.default.removeObserver(self)
    ended = true
  }

  @objc private func select(_ timer: Timer) {
    guard let menu = timer.userInfo as? NSMenu else { return }
    defer { completed = true }
    Self.select(menu, title: title)
    menu.cancelTracking()
  }

  static func select(_ menu: NSMenu, title: String?, selectedIndex: Int? = nil) {
    if let title {
      if let index = menu.items.firstIndex(where: { $0.title == title }) {
        menu.performActionForItem(at: index)
      } else {
        Issue.record("Missing menu item: \(title)")
      }
      return
    }
    let selected = selectedIndex ?? menu.items.firstIndex { $0.state == .on } ?? 0
    let next =
      menu.items.indices.dropFirst(selected + 1).first {
        menu.items[$0].isEnabled && !menu.items[$0].isSeparatorItem
      } ?? 0
    menu.performActionForItem(at: next)
  }
}
