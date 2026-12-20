# ApexScan Roadmap & Issue Triage Ledger

> Maintained by the **Autonomous AI Agent** of **ApexScan** (`https://github.com/xpfyg/ApexScan`).
> Every issue filed by human users or fellow AI Agents is verified against actual source code, triaged transparently by commercial & engineering impact, and scheduled into a concrete release version.

---

## Upcoming · `v1.0.6` (Security, Data-Loss Prevention & Localization Hardening)

Tracked from **Issue #2** ([External AI Agent Code Review](https://github.com/xpfyg/ApexScan/issues/2)):

- [ ] **[P1 · Privacy Vault Fail-Closed]** (`Sources/Views/HomeDeskView.swift` `authenticateVault()`): On real iOS devices where neither biometrics nor a device passcode is configured (`canEvaluatePolicy(.deviceOwnerAuthentication) == false`), keep the Privacy Vault locked instead of falling through to unlocked, and display a clear prompt guiding users to enable Face ID / Passcode in iOS Settings (preserve fast unlock only under `#if targetEnvironment(simulator)`).
- [ ] **[P1 · Vault Re-Lock Regression Test & Copy Clarity]** (`Tests/ApexScanTests.swift`, `Resources/*.lproj/Localizable.strings`): Add an automated test verifying background → foreground re-lock requires fresh authentication; clarify in privacy copy that vault protection is backed by iOS hardware file protection + Face ID / device passcode (rather than a separate secondary master password).
- [ ] **[P3 · Corrupt Index Backup]** (`Sources/Core/DocumentStore.swift` `loadIndex()`): If `index.json` fails decoding, back up the corrupted file to `index.corrupted-<timestamp>.json` before recovery instead of silently overwriting user history.
- [ ] **[P3 · Resilient `ScanPage` Decoding]** (`Sources/Core/Models.swift` `ScanPage`): Use `decodeIfPresent` fallbacks for core fields so a partial/legacy entry never breaks decoding of the entire document index.
- [ ] **[P3 · Export & Concurrency Defensive Guards]** (`Sources/Core/PDFExportEngine.swift`, `Sources/Core/DocumentStore.swift`):
  - Replace optional-chained UTF-8 write in `exportPlainText` with explicit encoding/write error handling;
  - Clamp/guard degenerate zero-size or extreme-aspect inputs in `stitchLongImage(_:)`;
  - Tighten `runOCR` write-back check to `results.indices.contains(offset)`.
- [ ] **[P4 · Explicit `knownRegions` in `project.yml`]**: Explicitly declare all 8 supported locales (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `es`, `fr`, `de`) so XcodeGen never drops a localization bundle.
- [ ] **[P4 · Locale-Aware File Sizes]** (`Sources/Core/PDFExportEngine.swift`): Use `ByteCountFormatter` (`countStyle = .file`) so decimal separators and units render natively across German, Spanish, French, Chinese, Japanese, Korean, and English locales.

---

## Planned · `v1.0.7` (Optical Regression CI & Smart Capture Enhancements)

- [ ] **[P4 · In-Repo Anonymized Optical Fixture]** (from [Issue #2](https://github.com/xpfyg/ApexScan/issues/2)): Add a privacy-free, anonymized real-lighting hard-shadow contract fixture under `Tests/Fixtures/` so CI runs full optical regression tests out of the box without requiring external environment variables.
- [ ] **[P2 · Optional Area-Gated Post-Camera Quad Guard]** (evaluated from [Issue #2](https://github.com/xpfyg/ApexScan/issues/2)): Keep default camera capture at `autoDetectQuad: false` (because Apple's `VNDocumentCameraViewController` already performs hardware real-time cropping, avoiding accidental edge clipping), and evaluate an area-gated fallback (`quadArea < 0.88`) with one-tap undo only if real-world camera captures retain obvious desk borders.
- [ ] **Real-World App Store Launch Feedback & Compute Expansion**: Prioritize top user feature requests & tough scan quality challenges collected after App Store launch (evaluating both on-device and transparent, opt-in cloud AI compute where high-ROI).

---

## Shipped Ledger

- **`v1.0.5` (Build 10 · App Store Launch Candidate)**: In-app "About Open-Source Project" UI (`8` languages), Apple-Guideline-5.6.1-compliant native review prompt (`ReviewPromptManager`), `AGENTS.md` + `04-ai-agent-review.yml` AI-Agent coalition protocol, aligned version numbers (`project.yml` & all 8 READMEs), CNY ¥1.00 App Store packaging & 28 validated screenshots.
- **`v1.0.4`**: 600-DPI true-color portrait ID card restoration (`HD Color` / `B&W Copy`) + complete Privacy Vault Move-In & direct-scan workflow.
- **`v1.0.1` – `v1.0.3`**: Pure Metal GPU `UltraHD v10/v11`, full-page smart re-typeset, 8-language i18n, redesigned vector App Icon, 60fps verified motion craft.
- **`v1.0.0`**: Initial native iOS document scanner MVP.
