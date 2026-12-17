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
import TypefaceCore

struct LanguageFilters: View {
  @ObservedObject var browser: LanguageBrowserModel
  let comparing: Bool

  var body: some View {
    GeometryReader { geometry in
      let width = max(960, geometry.size.width)
      let column = (width - 192) / 2
      let compact = width < 1240
      HStack(alignment: .top, spacing: 0) {
        if !compact {
          Text("Minimum speakers").foregroundStyle(WorkbenchStyle.secondaryInk)
            .frame(width: 132, height: 24, alignment: .leading)
        }
        VStack(alignment: .leading, spacing: 0) {
          if compact {
            Text("Minimum speakers").foregroundStyle(WorkbenchStyle.secondaryInk)
              .font(.system(size: 11)).frame(height: 18)
          }
          HStack(alignment: .top, spacing: 20) {
            slider.frame(width: column - (compact ? 84 : 216))
            speakerField.frame(width: 64, height: 24)
          }
        }
      }.offset(x: 64, y: compact ? 6 : 20)
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 16) {
          coverage
          Toggle("Show historical", isOn: $browser.filter.showHistorical).toggleStyle(.checkbox)
            .accessibilityIdentifier("Language historical toggle")
          if !compact { totals }
        }
        if compact { totals }
      }
      .frame(width: column + 40, alignment: .leading)
      .offset(x: column + 128, y: compact ? 12 : 20)
      WorkbenchStyle.hairline.frame(width: width - 48, height: 1).offset(x: 24, y: 76)
    }
    .frame(height: 77)
    .font(.system(size: 13))
  }

  private var slider: some View {
    VStack(spacing: 0) {
      Slider(
        value: Binding(
          get: { SpeakerThreshold.position(browser.filter.minimumSpeakers) },
          set: { browser.filter.minimumSpeakers = SpeakerThreshold.value($0) }),
        in: 0...SpeakerThreshold.position(browser.maximumSpeakers)
      )
      .frame(height: 24)
      .accessibilityLabel("Language speaker threshold")
      .accessibilityIdentifier("Language speaker slider")
      .help("Logarithmic scale; All removes the speaker cutoff")
      GeometryReader { geometry in
        let ticks = Array(
          Set([
            0, 100, 1_000, 10_000, 100_000, 1_000_000, 10_000_000, 100_000_000,
            browser.maximumSpeakers,
          ])
        ).sorted()
        ForEach(ticks.filter { $0 <= browser.maximumSpeakers }, id: \.self) { value in
          Text(verbatim: SpeakerThreshold.format(value))
            .font(.system(size: 11)).foregroundStyle(WorkbenchStyle.secondaryInk)
            .fixedSize()
            .position(
              x: 7 + (geometry.size.width - 14) * SpeakerThreshold.position(value)
                / SpeakerThreshold.position(browser.maximumSpeakers),
              y: 7)
        }
      }.frame(height: 16)
    }
  }

  private var speakerField: some View {
    LanguageSpeakerField(
      value: browser.filter.minimumSpeakers, maximum: browser.maximumSpeakers
    ) { browser.filter.minimumSpeakers = $0 }
    .overlay(alignment: .bottom) { WorkbenchStyle.fieldUnderline.frame(height: 1) }
  }

  private var coverage: some View {
    HStack(spacing: 6) {
      Text("Coverage").foregroundStyle(WorkbenchStyle.secondaryInk)
      Picker("Language coverage", selection: $browser.coverageFilter) {
        ForEach(LanguageCoverageFilter.options(comparing: comparing), id: \.self) {
          Text(verbatim: $0.rawValue).tag($0)
        }
      }.labelsHidden().pickerStyle(.menu)
        .accessibilityIdentifier("Language coverage picker").fixedSize()
    }
  }

  private var totals: some View {
    HStack(spacing: 8) {
      Spacer(minLength: 0)
      if browser.checking {
        ProgressView().controlSize(.small).accessibilityLabel("Checking language coverage")
      }
      Text(verbatim: "\(browser.rows.count) languages").foregroundStyle(WorkbenchStyle.secondaryInk)
        .fixedSize()
      Button("Clear Filters", action: browser.clearFilters)
        .accessibilityIdentifier("Language clear filters button")
        .fixedSize()
    }.frame(height: 24)
  }
}

struct LanguageSpeakerField: NSViewRepresentable {
  let value: Int
  let maximum: Int
  let commit: (Int) -> Void

  func makeNSView(context: Context) -> LanguageSpeakerFieldView {
    LanguageSpeakerFieldView(commit: commit)
  }

  func updateNSView(_ view: LanguageSpeakerFieldView, context: Context) {
    view.configure(value: value, maximum: maximum, commit: commit)
  }

  func sizeThatFits(
    _ proposal: ProposedViewSize, nsView: LanguageSpeakerFieldView, context: Context
  ) -> CGSize? {
    CGSize(
      width: proposal.replacingUnspecifiedDimensions().width,
      height: nsView.intrinsicContentSize.height)
  }
}

final class LanguageSpeakerFieldView: NSTextField, NSTextFieldDelegate {
  private var hasDraft = false
  private var value = 0
  private var maximum = 0
  private var commit: (Int) -> Void

  init(commit: @escaping (Int) -> Void) {
    self.commit = commit
    super.init(frame: .zero)
    let help = "Enter All or a count such as 100k or 8.3M; the catalog's largest count is the limit"
    usesSingleLineMode = true
    isBordered = false
    drawsBackground = false
    focusRingType = .none
    font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    placeholderString = "Minimum speaker count"
    toolTip = help
    setAccessibilityLabel("Minimum language speakers")
    setAccessibilityIdentifier("Language speaker field")
    setAccessibilityHelp(help)
    delegate = self
  }

  required init?(coder: NSCoder) { nil }

  func configure(value: Int, maximum: Int, commit: @escaping (Int) -> Void) {
    if value != self.value { hasDraft = false }
    self.value = value
    self.maximum = maximum
    self.commit = commit
    if !hasDraft { restore() }
  }

  func controlTextDidChange(_ notification: Notification) { hasDraft = true }

  func controlTextDidEndEditing(_ notification: Notification) {
    if hasDraft { submit() }
  }

  func control(
    _ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector
  ) -> Bool {
    guard !textView.hasMarkedText() else { return false }
    switch commandSelector {
    case #selector(NSResponder.insertNewline(_:)),
      #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
      submit()
    case #selector(NSResponder.cancelOperation(_:)):
      hasDraft = false
      restore()
      window?.makeFirstResponder(nil)
    default: return false
    }
    return true
  }

  func submit() {
    hasDraft = false
    guard let entry = SpeakerThreshold.parse(stringValue) else {
      NSSound.beep()
      restore()
      return
    }
    value = min(entry, maximum)
    commit(value)
    restore()
  }

  private func restore() { stringValue = SpeakerThreshold.format(value) }
}
