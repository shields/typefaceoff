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

/// The most opaque point along the middle of `view`'s top edge, where a focus ring drawn just
/// inside its bounds lies.
@MainActor func focusRingAlpha(of view: NSView) -> CGFloat {
  let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
  view.cacheDisplay(in: view.bounds, to: bitmap)
  let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
  return (0..<Int(3 * scale)).map {
    bitmap.colorAt(x: bitmap.pixelsWide / 2, y: $0)!.alphaComponent
  }.max()!
}

/// A window that is key whenever the test says so, though the test runner cannot take
/// foreground focus.
@MainActor final class FocusTestWindow: NSWindow {
  var key = true {
    didSet {
      NotificationCenter.default.post(
        name: key ? NSWindow.didBecomeKeyNotification : NSWindow.didResignKeyNotification,
        object: self)
    }
  }

  override var isKeyWindow: Bool { key }

  convenience init(content: NSView) {
    self.init(
      contentRect: NSRect(origin: .zero, size: content.frame.size), styleMask: [.titled],
      backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    contentView = content
  }
}
