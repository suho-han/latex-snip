# LaTeXSnip — development

File layout, development commands, regression gate.

## Layout

<details>
<summary>file list (Sources 54 · tests 29 · scripts 19)</summary>

    Sources/LaTeXSnip/        54 files
      main.swift              CLI entry point + app bootstrap + --help
      AppBootstrap.swift      menu bar icon, menu state model, permission guidance
      Brand.swift             design tokens + cards/dividers
      BrandControls.swift     custom controls (switch, segmented, field, popup, button, key cap)
      StatusMenu.swift        the dropdown panel (rows, hover, keyboard, subpanels)
      SelectionOverlay.swift  one overlay window per display + two-click rubber band
      SelectionActionBar.swift ✅ Convert / 🔄 Select again / ❌ Cancel bar
      PreviewPanel.swift      the rendered preview shown after copying
      SnipQueue.swift         holds confirmed captures and converts them one at a time
      SnipListPanel.swift     the list of formulas captured in a row
      SnipController.swift    orchestration of one snip + HUD
      SnipPipeline.swift      shared crop→recognise path (app and --simulate-snip)
      Geometry.swift          points↔pixels (pure functions, unit-tested)
      Capture.swift           ScreenCaptureKit capture, PNG encoding/cropping
      Clipboard.swift         the single place that writes the pasteboard (and reads back)
      HotKey.swift            Carbon global hotkey
      HUD.swift               status bubble
      Recognizer.swift        applemodel / codex / openai (Custom API) backends + the pix2text hookup
      CodexLogin.swift        Codex sign-in state + running codex login in Terminal
      Pix2TextModelStore.swift downloads and verifies the Pix2Text model and ONNX Runtime
      Pix2TextRecognizer.swift on-device Pix2Text MFR 1.5 inference
      AppleModelStatus.swift  Apple Intelligence availability + wording
      AsyncDeadline.swift     model-call deadline
      Warmup.swift            warm the model up at launch
      LatexSanitizer.swift    output cleanup + unicode fallback (pure functions)
      Settings.swift          UserDefaults settings + CLI overrides
      SettingsWindow.swift    settings window + shortcut recorder
      RecognitionDemos.swift  the measured values behind the behavior cards
      MorphFormulaView.swift  in-place morph between two readings
      FirstRunGuideWindow.swift the first-run guide (non-modal)
      PermissionDragPanel.swift helper window beside System Settings
      Diagnostics.swift       cdhash / designated-requirement diagnostics
      Log.swift               file logger for ~/Library/Logs/LaTeXSnip.log
      SelfTest.swift          --selftest
      ImageInk.swift          ink ratio and binarisation polarity
      BoldInk.swift           per-glyph stroke-thickness measurement
      BoldWrap.swift          puts \mathbf back + lower/upper case decisions
      UprightInk.swift        puts \mathrm back on a differential
      AccentInk.swift         checks claimed accents against the picture
      AccentAdd.swift         restores accents only the picture has
      DelimiterInk.swift      removes vertical bars the picture does not have
      RadicalDetector.swift   radical-bar detection
      RadicalFixer.swift      boundary-based radical scope repair
      FractionRemedy.swift    nested-fraction reassembly
      ScriptTail.swift        subscript re-reads (nested superscripts, tail direction)
      ReadAgreement.swift     comparison against the inverted second read
      StyleRepair.swift       restores \mathcal · \mathbb style
      GlyphStyle.swift        glyph ink grid + 260 style prototypes (26 KB)
      MiniLatex.swift         mini LaTeX parser
      MiniLatexRenderer.swift mini LaTeX → CGImage layout and drawing
      Updater.swift           release-feed checks and the five-state decision
      ReleaseFeed.swift       release version parsing + API/Atom feeds
      ReleaseInstaller.swift  zip download → verification → bundle swap
      UpdateScheduler.swift   periodic check timer + auto-update policy
    Sources/COnnxRuntime/     C target: ONNX Runtime headers + a shim that opens the library at run time
    Tests/LaTeXSnipTests/     29 files · 291 tests (5 only run with the local corpus PNGs or a model in `LATEXSNIP_MODEL_DIR`)
    scripts/                  build-app.sh, install.sh, release.sh, next-version.sh, publish-release.sh, regress.sh + regress.py + regress-baseline.json,
                              cask-verify.sh, make-icon.sh, make-icon.swift, make-demo-gif.swift,
                              extract-equations.swift, formula-benchmark.py, frac-benchmark.py,
                              script-benchmark.py, style-benchmark.py, sqrt-benchmark.py, glyph-style-train.py
    packaging/                cask template
    docs/                     install · updates · usage · cli · development · reference (+ each .en.md), images/ (screenshots)

</details>

## Development

    /usr/bin/xcrun swift test       # 291 tests
    ./scripts/build-app.sh && ./scripts/install.sh
    ./scripts/release.sh auto       # build → draft → public after GitHub approval
    ./scripts/regress.sh [--update] # regression gate (fixed corpus, installed build)
    LaTeXSnip --update-check        # installed copy vs newest release
