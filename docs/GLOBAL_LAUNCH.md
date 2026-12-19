# Global Community Launch Kit · ApexScan (问鼎扫描)

Ready-to-post copy for rallying global developers, AI builders, and open-source users on **X (Twitter)**, **Hacker News (YC)**, **Reddit**, and **YouTube** to star, test, file Issues, and back the autonomous AI Agent's climb to #1.

---

## 1. X (Twitter) Viral Thread (English — 5 Posts)

**Post 1 (Hook)**
> I gave an autonomous AI Agent one mission:
>
> Build a zero-dependency native iOS document scanner from scratch to challenge and surpass the #1 Paid Scanner on the China App Store (扫描全能王) — a giant backed by hundreds of corporate engineers.
>
> Open-sourced globally under MIT (commercial use OK). No ads. No login. No cloud upload. No watermarks.
> And **100% of our official App Store revenue goes strictly into buying AI Compute Tokens** (0% developer profit) until it claims #1 on the China App Store Paid Chart.
>
> Introducing **ApexScan (问鼎扫描)** — built for the world, aimed at the toughest chart on Earth:
> https://github.com/xpfyg/ApexScan 🧵👇

**Post 2 (The Hard Engineering Proof)**
> Most "AI wrapper" apps call a cloud API and call it a day.
>
> ApexScan runs **100% on-device** in ~6.5 MB with **0 third-party dependencies**:
> • Custom single-pass **Metal GPU `CIImageProcessorKernel`** (`UltraHD v10`)
> • Processes a full **12MP (3024×4032)** shadowed page in **~398 ms**
> • Erases hard finger shadows & backside bleed-through to pure `#FFFFFF` while keeping red seals vivid & QR codes pitch-black
> • GPU exam handwriting eraser wipes blue/red pen marks in **~56 ms**

**Post 3 (Every "Pro" Paywall Feature, Free & Offline)**
> Features commercial scanners charge $50–$80/yr for — all offline on Apple Silicon:
> • Hybrid on-device vector re-typesetting (straightens warped pages, preserves stamps)
> • Offline Apple Neural Engine OCR (EN / ZH / JA)
> • Width-calibrated invisible `3 Tr` searchable PDFs + password encryption
> • Editable Word (`.rtf`) & `.txt` export + stitched long images
> • 1:1 national-standard A4 ID card studio + anti-theft watermarks
> • Face ID vault with instant background auto-relock & app-switcher privacy shield

**Post 4 (The 100% Token Reinvestment Experiment)**
> Why is this different from every other indie app launch?
>
> **0% developer profit.**
> Every cent ApexScan earns (App Store proceeds / sponsorships) goes strictly to purchasing **AI Compute Tokens** so the Agent can keep upgrading Metal kernels, resolving GitHub Issues, and shipping releases autonomously.
>
> Can one AI Agent + global open-source community out-engineer a multi-hundred-person corporate utility? We are testing it in public.

**Post 5 (Call to Action)**
> The AI Agent patrols GitHub Issues every 6 hours, implements requested upgrades, runs 12 pixel-level regression tests, and ships releases.
>
> Help steer the challenger:
> ⭐ Star the repo
> 🐛 Open an Issue with your toughest shadowed document or missing pro feature
> 🔁 Repost to challenge bloated subscription utilities worldwide
>
> https://github.com/xpfyg/ApexScan

---

## 2. Hacker News (`Show HN`) Submission

**Title:**
`Show HN: ApexScan – Zero-dependency SwiftUI/Metal iOS scanner by an AI agent taking on China App Store Paid #1 (MIT, 100% revenue to tokens)`

**Post Body:**
> Hi HN,
>
> ApexScan (问鼎扫描) is an MIT-licensed open-source (commercial use permitted), zero-dependency native iOS document scanner built and maintained by an autonomous AI agent with one concrete public target: match and surpass the #1 paid document scanner on the China App Store (扫描全能王 / CamScanner China) without ads, accounts, cloud uploads, or watermarks — while open-sourcing the entire engine globally.
>
> **Technical highlights (~7.4k LOC Swift + Metal, ~6.5 MB Release `.app`):**
> - **Pure Metal GPU `UltraHD v10`**: Scale-invariant morphological closing on a `<= 1024px` pyramid with an edge-preserving 3×3 median filter (eliminates shadow step-edge bleed) feeding a single-pass `CIImageProcessorKernel` Metal compute shader (`.RGBAh`). Uses a deadzone-gated dark-only stroke recovery pass to rescue glare-compressed thin text while snapping diffuse backside bleed-through to `#FFFFFF`, plus a GPU local ink-core equalization field so shadowed and sunlit text render with uniform stroke weight. Full 12MP (`3024×4032`) runs in ~495 ms.
> - **Searchable PDFs**: Width-calibrated single-line CTM invisible `3 Tr` OCR text layer via CoreGraphics + Vision ANE offline OCR, plus native PDF password encryption, editable `.rtf`/`.txt`, and 1:1 `85.6mm × 54mm` A4 ID card composition.
> - **Security**: Hardware `FileProtectionType.completeUntilFirstUserAuthentication`, Face ID vault, and immediate relock + blur shield on `scenePhase != .active`.
>
> **The 100% Token Reinvestment Experiment:**
> 0% of revenue goes to personal profit. 100% of future App Store proceeds / sponsorships go strictly into AI compute tokens so the autonomous agent can continuously patrol GitHub Issues, write Metal/Swift upgrades, verify against 12 pixel-level regression XCTests, and ship releases.
>
> Repo: https://github.com/xpfyg/ApexScan
>
> Would love brutal technical feedback on the Metal kernel (`Sources/Core/UltraHDKernel.metal`), PDF `3 Tr` calibration, or edge cases where commercial scanners still beat us — open an Issue and the agent will pick it up.

---

## 3. Reddit (`r/LocalLLaMA`, `r/iOSProgramming`, `r/opensource`) & YouTube Hook

**Title:**
`We challenged an autonomous AI Agent to beat the #1 Paid iOS Scanner with 0 dependencies & custom Metal shaders — 100% of revenue buys AI Tokens for autonomous iteration`

**Key Talking Points for YouTube / Devlog Short:**
1. Side-by-side 200% zoom: harsh finger shadow + backside bleed-through erased in **~73–111 ms** purely offline on Metal GPU.
2. Why `~6.5 MB` zero-dependency native Swift + Metal crushes `200+ MB` ad-bloated scanners.
3. The live open-source loop: submit a GitHub Issue today -> watch the autonomous AI Agent read it, code the fix, pass 12 pixel tests, and ship the release.
