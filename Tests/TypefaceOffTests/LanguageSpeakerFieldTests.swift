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

@Suite(.serialized) @MainActor struct LanguageSpeakerFieldTests {
  @Test func draftsCommitWhenEditingEndsAndInvalidEntriesRevert() {
    var commits: [Int] = []
    let view = LanguageSpeakerFieldView(commit: { _ in })
    func configure(_ value: Int) {
      view.configure(value: value, maximum: 920_000_000) { commits.append($0) }
    }
    configure(8_300_000)
    #expect(view.stringValue == "8.3M")
    #expect(view.accessibilityIdentifier() == "Language speaker field")
    #expect(view.accessibilityLabel() == "Minimum language speakers")
    #expect(view.placeholderString == "Minimum speaker count")
    #expect(view.toolTip == view.accessibilityHelp())
    let notification = Notification(name: NSControl.textDidChangeNotification, object: view)
    view.controlTextDidEndEditing(notification)
    #expect(commits.isEmpty)
    view.stringValue = "5M"
    view.controlTextDidChange(notification)
    configure(8_300_000)
    #expect(view.stringValue == "5M")
    configure(100_000)
    #expect(view.stringValue == "100k")
    view.controlTextDidEndEditing(notification)
    #expect(commits.isEmpty)
    view.stringValue = "5M"
    view.controlTextDidChange(notification)
    view.controlTextDidEndEditing(notification)
    #expect(commits == [5_000_000] && view.stringValue == "5M")
    view.controlTextDidEndEditing(notification)
    #expect(commits.count == 1)
    view.stringValue = "bad"
    view.controlTextDidChange(notification)
    view.controlTextDidEndEditing(notification)
    #expect(commits.count == 1 && view.stringValue == "5M")
    view.stringValue = "1000M"
    view.submit()
    #expect(commits.last == 920_000_000 && view.stringValue == "920M")
    view.stringValue = "all"
    view.submit()
    #expect(commits.last == 0 && view.stringValue == "All")
    configure(1_000)
    #expect(view.stringValue == "1k")
    #expect(LanguageSpeakerFieldView(coder: NSCoder()) == nil)
  }

  @Test func returnCommitsAndEscapeRevertsTheDraft() {
    var commits: [Int] = []
    let view = LanguageSpeakerFieldView(commit: { _ in })
    view.configure(value: 0, maximum: 920_000_000) { commits.append($0) }
    let notification = Notification(name: NSControl.textDidChangeNotification, object: view)
    let editor = NSTextView()
    view.stringValue = "100k"
    view.controlTextDidChange(notification)
    #expect(
      view.control(view, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
    #expect(commits == [100_000] && view.stringValue == "100k")
    view.stringValue = "2M"
    view.controlTextDidChange(notification)
    #expect(
      view.control(view, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
    #expect(view.stringValue == "100k")
    view.controlTextDidEndEditing(notification)
    #expect(commits == [100_000])
    #expect(
      !view.control(view, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:))))
    view.stringValue = "3M"
    #expect(
      !view.control(
        view, textView: MarkedSpeakerEditor(),
        doCommandBy: #selector(NSResponder.insertNewline(_:))))
    #expect(commits == [100_000] && view.stringValue == "3M")
  }

  @Test func hostedFieldCommitsOnFocusLossAndRevertsOnEscape() async throws {
    var commits: [Int] = []
    let host = WorkbenchTestHost(
      LanguageSpeakerField(value: 8_300_000, maximum: 920_000_000) { commits.append($0) }
        .frame(width: 64, height: 24), width: 200, height: 100)
    defer { host.window.close() }
    try await host.settle()
    let view = try #require(host.subviews.compactMap { $0 as? LanguageSpeakerFieldView }.first)
    #expect(view.stringValue == "8.3M")
    #expect(view.alignmentRect(forFrame: view.frame).width == 64)
    host.enter("5M", in: view)
    try await host.settle()
    #expect(commits.isEmpty)
    host.window.makeFirstResponder(nil)
    #expect(commits == [5_000_000] && view.stringValue == "5M")
    host.enter("bad", in: view)
    try await host.settle()
    let editor = try #require(view.currentEditor())
    editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    #expect(view.currentEditor() == nil && view.stringValue == "5M")
    #expect(commits == [5_000_000])
  }
}

@MainActor private final class MarkedSpeakerEditor: NSTextView {
  override func hasMarkedText() -> Bool { true }
}
