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

import SwiftUI

struct ResetButton: View {
  let label: String
  let action: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var activation = false

  var body: some View {
    Button {
      activation = Self.activation(after: activation, reduceMotion: reduceMotion)
      action()
    } label: {
      Image(systemName: "slider.horizontal.2.arrow.trianglehead.counterclockwise")
        .symbolEffect(.wiggle, options: .nonRepeating, value: activation)
    }.accessibilityLabel(label)
  }

  static func activation(after current: Bool, reduceMotion: Bool) -> Bool {
    reduceMotion ? current : !current
  }
}
