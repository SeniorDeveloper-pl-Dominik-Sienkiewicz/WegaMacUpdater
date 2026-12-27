---
name: run-app
description: Build Wega Mac Updater, check that it can read its own resources, and render its Updates screen from fixtures without starting the live app. Use before handing off a change a user can see, after a resource or build change, and when asked to run, start, open or screenshot the app.
---

# Check Wega without letting it touch this Mac

Green tests do not show that a screen looks right. Run every command from the root of your worktree. Nothing here
needs a secret.

**Never start the live app**: no `swift run WegaMacUpdater`, no opening a built `.app`, and no
`WEGA_LAYOUT_REGRESSION_TEST=1`. It has no safe mode:

- `AppDelegate.applicationDidFinishLaunching` settles interrupted updates, may unregister the privileged helper,
  downloads the app catalog and can start the menu-bar agent, which schedules scans and background updates.
- A temporary `HOME` does not contain it. `UserDefaults` still go to the owner's real preferences
  (`ScanLayoutRegression.swift` says why), and the helper registration belongs to the whole Mac.

Only the owner checks the live window, menu bar and Settings. Say in the report that you did not.

## 1. Start: build and self-check

```bash
swift build --product WegaMacUpdater --jobs 4
```

```bash
"$(swift build --product WegaMacUpdater --show-bin-path)/WegaMacUpdater" --wega-selfcheck-resources
```

`WegaMain` handles this flag and exits before the app object exists. Never leave the flag out: the same binary
without it is the live app.

## 2. Smoke check

The second command prints exactly this line and exits with 0:

```text
wega: bundled resources are readable (endpoints.json, app-catalog.json, WegaAppIcon.png)
```

## 3. Look at the change

`UpdatePreviewScenario` holds invented packages, and `UpdatePreviewWindow` draws them with the app's own views but
none of its live stores. Draw them to PNG files with a throwaway test. It never shows a window and is never committed:

```bash
mkdir -p .build/run-app && cat > Tests/MacUpdaterUITests/ThrowawayRenderTests.swift <<'SWIFT'
import AppKit
import SwiftUI
import Testing
@testable import WegaMacUpdater

@MainActor
struct ThrowawayRenderTests {
    @Test(arguments: [UpdatePreviewScenario.eightResults, .failure], [NSAppearance.Name.aqua, .darkAqua])
    func render(scenario: UpdatePreviewScenario, look: NSAppearance.Name) throws {
        let folder = try #require(ProcessInfo.processInfo.environment["RENDER_DIR"])
        try withLanguage(.pl) {
            let view = NSHostingView(rootView: UpdatePreviewWindow(scenario: scenario)
                .frame(width: 940, height: 640).background(Color(nsColor: .windowBackgroundColor)))
            view.frame = NSRect(x: 0, y: 0, width: 940, height: 640)
            let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: look)
            window.contentView = view
            view.layoutSubtreeIfNeeded()
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(scenario.rawValue)-\(look.rawValue).png"))
        }
    }
}
SWIFT
RENDER_DIR="$PWD/.build/run-app" swift test --jobs 4 --no-parallel --filter ThrowawayRenderTests
```

Expect `render(scenario:look:) with 4 test cases passed` and four PNG files in `.build/run-app`. Zero executed tests
is a failure. Open the files and read them: `eightResults` is titled „8 aktualizacji” and lists Firefox, git, Example
Notes and typescript; `failure` says „Zaktualizowano 1 z 2” with Firefox under „Wymaga uwagi”.

Pick the scenarios and the language (`.pl`, `.en`) your change affects. For another view, put it in `NSHostingView`
with invented values, never with a live store. The pictures show layout and text, not clicks, toolbars, sheets or
animation.

## 4. Stop and clean up

Nothing keeps running. Remove the throwaway test and the pictures:

```bash
rm Tests/MacUpdaterUITests/ThrowawayRenderTests.swift .build/run-app/*.png
```

`git status --short` must not list the test file. `.build` is ordinary SwiftPM output that Git ignores.

## 5. Report

Name the commit, the self-check line, the scenarios, languages and appearances you looked at and what you saw. List
what stayed unchecked, always including the live app.

If a command here no longer works, correct this file in the same change.
