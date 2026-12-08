<!--
Copyright © 2026 Michael Shields

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
-->

# Accessibility

Where Typeface/Off stands against the Accessibility Nutrition Labels that App
Store Connect asks about, what the app does for each, and what a person must
still check before declaring it. Apple lets an app declare a label only if
“users must be able to complete all of the common tasks of your app using that
feature” ([overview][overview]). Typeface/Off’s common tasks are choosing fonts
A and B, editing the sample text, setting size, weight, leading, tracking, axes,
and typography, linking the fonts’ appearance, inspecting characters in Text and
Glyph, zooming and panning a glyph, finding a character, browsing Languages,
Match, and Undo and Redo. There is no onboarding, login, purchase, or settings
window.

The comparison itself is visual: the app exists to show how two fonts’ shapes
differ. Its controls are built to be named for VoiceOver, and the glyph canvas
is built to name each character and the fonts that lack it, but a person who
cannot see the glyphs cannot make the comparison the app is for. Its disabled
users are mostly sighted: people with low vision, color-vision differences, or
motion sensitivity, and people who use the keyboard or Voice Control instead of
a pointer.

Nothing below has been checked with VoiceOver, Voice Control, Increase Contrast,
Reduce Motion, Reduce Transparency, or a color filter on a real display. The
code-level account is not a substitute for those checks.

| Label                             | Declare? | What decides it                                                                                |
| --------------------------------- | -------- | ---------------------------------------------------------------------------------------------- |
| Reduced Motion                    | After    | The checks below; the app’s own motion follows the setting                                     |
| Differentiate Without Color Alone | After    | Grayscale and color-filter checks with the setting on; A-only and B-only ink need it           |
| Sufficient Contrast               | After    | Measuring system-drawn controls and the toolbar with Increase Contrast and Reduce Transparency |
| Voice Control                     | After    | Voice checks below, and whether panning a zoomed glyph by voice alone is enough                |
| VoiceOver                         | No       | The glyph comparison is the common task, and it cannot be completed without sight              |
| Dark Interface                    | No       | Light only, by the redesign’s Decision 1                                                       |
| Larger Text                       | —        | Not offered on Mac                                                                             |
| Captions, Audio Descriptions      | —        | No audio or video                                                                              |

## Reduced Motion

Apple asks that depth, multi-axis, spinning, and ongoing motion stop or change,
and that meaningful transitions become dissolves or fades
([criteria][reduced-motion]).

- The app draws no animation of its own except the Reset symbol’s wiggle, which
  does not play with Reduce Motion on. Zoom and pan follow the wheel, pinch,
  drag, buttons, keys, and accessibility actions directly and are not animated.
- System spinners mark work in progress in the Differences heading, Match,
  character search, language coverage, and the Languages page. They are the
  system’s and do not follow the setting.
- The spec asks that the Match band and the inspector open without animation.
  The Match band is the app’s own overlay and appears without a transition. The
  inspector is the system’s, and the app disables its animations; whether the
  native presentation still animates with the setting on is unverified.
- Check with Reduce Motion on: each Reset, each spinner, opening and closing the
  inspector, Match, the popovers and sheets, and glyph zoom by wheel, pinch, and
  the zoom buttons, on macOS 15, 26, and 27.

## Differentiate Without Color Alone

Apple asks that common tasks not rely on color as the only way to convey
information, and prefers that this hold by default, with a setting as “a last
resort or stop-gap solution” ([criteria][differentiate]).

- By default: every figure, column, row, and guide carries its letter A or B,
  and a colored letter is still the letter. The key names the three inks in
  words. Language coverage marks differ in form (filled for Complete, hollow for
  Incomplete), with the words beside them. Missing fonts and characters are
  written out, never shown by color alone.
- Only with the system setting on: highlighted characters in the text are
  underlined; in the glyph overlay and the index cells A-only ink is hatched
  rising and B-only ink falling; and the key gains a square of each hatch. With
  the setting off, A-only and B-only ink differ only in hue, so declaring this
  label rests on the setting.
- Check with Differentiate Without Color on, in the Grayscale filter and in the
  Red/Green and Blue/Yellow filters: tell shared, A-only, and B-only ink apart
  in the overlay, the index cells and the key, and find highlighted characters
  in the text at small sizes.

## Sufficient Contrast

Apple asks for 4.5:1 for text and 3:1 for controls and state indicators by
default, or for Increase Contrast to supply them, tested with Bold Text,
Increase Contrast, and Reduce Transparency on ([criteria][contrast]).

- The palette’s text colors meet 4.5:1 on paper. Under Increase Contrast, A’s
  red becomes `#8f2530` (8.3:1), B’s blue `#1a527d` (8.0:1), secondary ink
  `#3f4248`, hairlines take the track color, tracks take secondary ink, and
  field underlines become ink. `ComparisonAccessibilityTests` pins these values
  in both states, and the app re-resolves them when the setting changes while it
  runs.
- The app is light only (Decision 1), so the dark-mode checks reduce to
  confirming that it stays light, menus included.
- Open: checkboxes, sliders, segmented controls, the focus ring, and the toolbar
  are drawn by the system; whether they reach 3:1 against paper, with and
  without Increase Contrast, is unmeasured. Reduce Transparency on the toolbar
  and the inspector’s glass on macOS 26 and 27 is unverified.
- Check on macOS 15, 26, and 27 with Increase Contrast and Reduce Transparency
  each on and off, switching them while the app runs. Measure with Accessibility
  Inspector or Digital Color Meter.

## Voice Control

Apple asks that every common task work by voice alone: names that match visible
text, Show names and Show numbers on every control, dictation into every field,
and actions or menu items for drags and hover-only controls, with commands such
as “Pan left” and “Zoom out” ([criteria][voice-control]).

- Every control is built as a system control or a button with a name; numbers
  are text fields with full labels such as “Font A size”. Nothing depends on
  hovering: a field’s stepper also appears with keyboard focus.
- Zoom has buttons and View menu items. A zoomed glyph has Pan left, Pan right,
  Pan up, and Pan down accessibility actions, and Left and Right Arrow move
  between characters.
- Keyboard: with Full Keyboard Access on, Tab reaches every control, and the
  glyph canvas shows the system focus ring. With the canvas focused, Option with
  an arrow key pans a zoomed glyph by the same step as the Pan actions, and the
  canvas’s help says so.
- Open: spoken names that differ from the visible text (the field “22” is named
  “Font A size”) rely on Show names or Show numbers; whether Voice Control’s own
  scroll and zoom commands reach the glyph canvas is unverified.
- Check: Show names and Show numbers in the main window, the inspector, Match,
  the font and character pickers, and the sample text editor; dictate into every
  field; pan and zoom a glyph by voice; Undo and Redo by voice; pan with Option
  and the arrow keys under Full Keyboard Access and Sticky Keys.

## VoiceOver

Apple asks that every visual element be reachable and every common task be
completable without sighted help ([criteria][voiceover]). The app is built to
the spec’s VoiceOver wording: numbers read with their labels and units (“Font B
leading, automatic, 25.720 points”), family names are buttons (“Font B family,
Arial”), index characters are buttons in one “Differences” group with their name
and rank (“Inspect U+0040 COMMERCIAL AT, 1 of 99”), and the glyph canvas names
the character, the inks, and any font or character that is missing. The
Appearance and Typography titles in the inspector and the Match title are
headings; the Languages page has none. VoiceOver does not announce changes that
happen away from the cursor, such as a Match result.

The label is not declared because the comparison itself cannot be made by ear.

## Dark Interface

Not declared. The specimens, glyph canvas, inspector and pickers are light by
design (Decision 1), and Apple’s test requires the interface to stay dark
([criteria][dark]). Qualifying would need a dark paper and ink palette, which
changes how a font’s weight reads, so it is a product decision.

[overview]:
  https://developer.apple.com/help/app-store-connect/manage-app-accessibility/overview-of-accessibility-nutrition-labels
[reduced-motion]:
  https://developer.apple.com/help/app-store-connect/manage-app-accessibility/reduced-motion-evaluation-criteria
[differentiate]:
  https://developer.apple.com/help/app-store-connect/manage-app-accessibility/differentiate-without-color-alone-evaluation-criteria
[contrast]:
  https://developer.apple.com/help/app-store-connect/manage-app-accessibility/sufficient-contrast-evaluation-criteria
[voice-control]:
  https://developer.apple.com/help/app-store-connect/manage-app-accessibility/voice-control-evaluation-criteria
[voiceover]:
  https://developer.apple.com/help/app-store-connect/manage-app-accessibility/voiceover-evaluation-criteria
[dark]:
  https://developer.apple.com/help/app-store-connect/manage-app-accessibility/dark-interface-evaluation-criteria
