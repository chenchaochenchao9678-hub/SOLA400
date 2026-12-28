# AGENTS.md — SOLA 400 (Native iOS Film Camera & Darkroom App)

This repository is a complete, zero-dependency native iOS app (**SwiftUI + Apple Metal + AVFoundation + PhotosUI**) designed for personal use on iPhone (iOS 16.0+), replicating the workflow and calibrated color science of an analog film camera darkroom.

## 1. Mission on macOS
This codebase was authored on Windows without `xcodebuild`. Your primary job on macOS is to:
1. Verify and compile the project cleanly with Xcode / `xcodebuild` (fixing any Swift/Metal/SDK version compiler errors or warnings on the local Xcode version).
2. Ensure `SOLA400.xcodeproj` (or regenerated via `xcodegen generate` from `project.yml`) builds cleanly for `iphoneos` (real iPhone device) with automatic signing.
3. Preserve all calibrated color-science invariants and UI/UX design choices listed below.

## 2. Project Map
```text
SOLA400/
├── SOLA400.xcodeproj/project.pbxproj   # Pre-generated Xcode project (objectVersion 56, iOS 16+, Swift 5)
├── project.yml                         # XcodeGen spec (backup to regenerate .xcodeproj cleanly)
├── AGENTS.md                           # This Codex instruction file
├── CODEX_HANDOFF.md                    # Detailed technical spec & calibrated math invariants
├── README_Mac安装指南.md               # End-user Mac Xcode signing & install steps
└── SOLA400/
    ├── SOLA400App.swift                # @main entry point (.preferredColorScheme(.light))
    ├── Info.plist                      # Camera / Photos / Location usage strings + DisplayName
    ├── Models/
    │   └── FilmRecipe.swift            # FilmStock (5 stocks), FilmRecipe, CustomLUT, DialParameter, DevelopedPhoto
    ├── Engine/
    │   ├── FilmShaders.metal           # 4-pass Metal compute pipeline + aspect-fill MTKView blit + C-41 negative kernel
    │   └── MetalFilmEngine.swift       # 3D .cube LUT loader, 60fps CVMetalTextureCache preview, high-res still render, Contact Sheet
    ├── Camera/
    │   └── CameraManager.swift         # AVFoundation virtual multi-cam (13/26/35/52mm + 23mm front), ProRAW/HEIF, flash, AWB, tap focus, GPS
    ├── Storage/
    │   └── DarkroomStore.swift         # Local sandbox roll (Documents/SolaRoll) + custom .cube LUTs (Documents/SolaLUTs) + Photos auto-save
    ├── Views/
    │   ├── Theme.swift                 # Youthful warm-cream (#EEE7D7) + matte-slate (#3F3E49) + Kodak-yellow (#F9BA1E) palette + Taptic
    │   ├── MetalPreviewView.swift      # MTKView UIViewRepresentable + tap-to-focus bridge
    │   ├── MechanicalDialView.swift    # Knurled horizontal rotary One Dial with per-step haptic ticks
    │   ├── DevelopingOverlayView.swift # 35mm C-41 amber negative -> golden developing wave -> drop into bottom-left Light Table
    │   ├── CameraView.swift            # Main viewfinder, focal pills, grip deck, slide-up One Dial + .cube LUT importer, settings
    │   └── LightTableView.swift        # Date-grouped Light Table, PhotosPicker import, Contact Sheet export, non-destructive Detail Darkroom
    └── Resources/
        ├── lumi400_fitted.cube         # Calibrated 33x33x33 3D LUT (fitted across 4 real scenes: daylight, sunset, portrait, sakura)
        └── Assets.xcassets/            # AppIcon (1024x1024) + AccentColor (#F9BA1E)
```

## 3. Critical Color-Science Invariants (DO NOT BREAK)
1. **Do NOT convert Display-P3 to sRGB before applying `lumi400_fitted.cube`**:
   - `lumi400_fitted.cube` was calibrated directly on raw iPhone pixel RGB values (`CGColorSpaceCreateDeviceRGB()`). Converting P3 -> sRGB before the LUT causes a `-18` Blue channel drop on warm indoor skin tones (yellow face cast).
2. **Half-texel 3D LUT sampling**:
   - Keep `lutUv = clamp(preLut, 0.0, 1.0) * (32.0 / 33.0) + (0.5 / 33.0)` for `lumiLut`, and dynamic `((dim - 1.0) / dim) + (0.5 / dim)` for `customLut`.
3. **Soft Pre-LUT Linear Highlight Knee**:
   - Keep `over = max(0, lin - 0.85); linSoft = 0.85 + 0.15 * (1 - exp(-over / 0.35))` before `lumiLut`. This lets underexposed dusk photos pushed `+3.7 EV` roll off smoothly into creamy sunset tones without clipping.
4. **Auto Print Exposure Metering (`computeAutoPrintEV`)**:
   - Formula: `hlLum = -2.2 * log2(max(0.15, p98) / 0.96); ev = 1.42 * hlLum - 2.60 * (p10 - 0.16)`, snapped to `0.0` when `|ev| < 0.14`, clamped to `[-0.8, 3.75]`.
5. **Skin De-yellowing & Halation Threshold**:
   - Keep `SOLA 400` default `skin = 32` (`-G / +RB` in saturation band `0.14..0.90`, sparing `>0.95` orange walls) and bright-pass halation threshold `0.80` (so halation never stains white clothes or skin yellow).
6. **Swift <-> Metal Uniform Struct Parity**:
   - `FilmUniforms` in `MetalFilmEngine.swift` and `FilmShaders.metal` MUST stay byte-for-byte identical (including field order and `Int32`/`Float`/`SIMD2<Float>` alignment).

## 4. Build & Verify Commands on macOS
```bash
# 1. Quick Metal shader syntax check
xcrun -sdk iphoneos metal -c SOLA400/Engine/FilmShaders.metal -o /tmp/FilmShaders.air

# 2. Build for iOS Simulator / Generic iOS Device (no code signing required for CI compile check)
xcodebuild -project SOLA400.xcodeproj -scheme SOLA400 \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build

# 3. Optional: if Xcode reports project.pbxproj issues and xcodegen is installed:
xcodegen generate
```

## 5. Known First-Build Checklist on Xcode
- **Scheme**: If `SOLA400.xcodeproj` does not have a shared `.xcscheme`, Xcode creates one automatically on open (or pass `-target SOLA400` to `xcodebuild`).
- **Swift 6 strict concurrency**: Project uses `SWIFT_VERSION = 5.0`. If upgraded to Swift 6, add `@unchecked Sendable` or `@MainActor` annotations on `LiveMetalBridge` / `CameraManager` / `MetalFilmEngine`.
- **Camera orientation on live MTKView**: Verify on real iPhone hardware that `AVCaptureVideoDataOutput` portrait rotation (`videoRotationAngle = 90` on iOS 17+) matches `blitFragment` UVs upright without 90° rotation or mirroring issues on both rear and front cameras.
- **UI Palette**: Keep the youthful warm-cream (`#EEE7D7`), matte-slate (`#3F3E49`), and sunny Kodak-yellow (`#F9BA1E`) visual identity — do not revert to generic all-black UI.
