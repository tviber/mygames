# Android export

The project contains a validated Godot 4.7.2 Android export preset and a
working local toolchain (Godot 4.7.2 export templates, Temurin JDK 17, Android
SDK Platform 36 and Build-Tools 36.1.0). A debug APK builds successfully with
the commands below.

## Preset summary

File: `export_presets.cfg`

| Setting | Value |
|---|---|
| Preset name | `Android` |
| Output | `build/demon-castle.apk` |
| Format | APK |
| Package | `com.demoncastle.bloodsummon` |
| Display name | `Blood Summon HD` |
| Version | `0.1.1` / code `2` |
| Architectures | `arm64-v8a` only |
| Gradle build | disabled |
| Renderer | GL Compatibility (from `project.godot`) |
| Texture import | ETC2/ASTC enabled (Android requirement) |
| Screen | immersive, edge-to-edge disabled |
| SDK defaults | min 24, target 36 |
| Launch icon | `res://assets/ui/key-art.png` |
| Splash icon | `res://assets/ui/key-art.png` |
| Data backup | disabled |

Godot 4.7 requires ETC2/ASTC texture import for Android exports. The project
enables it in `project.godot` under
`rendering/textures/vram_compression/import_etc2_astc`. If the toolchain is
incomplete, headless export instead reports missing export templates, a missing
Java SDK, or a missing Android SDK `platform-tools` / `build-tools`.

## Landscape requirement

Godot's Android exporter reads screen orientation from
`display/window/handheld/orientation`; there is no orientation field in the
Android preset.

The current `project.godot` value is `0`, which is **Landscape** in the Godot 4
`DisplayServer.ScreenOrientation` enum. Keep it at `0` for the intended fixed
landscape release, or use `4` for sensor landscape. Do not ship an APK until the
device checklist below passes.

## Prerequisites

### 1. Godot export templates

Install templates matching **exactly** 4.7.2 stable from
`Editor > Manage Export Templates`.

Expected Windows paths:

```text
%APPDATA%\Godot\export_templates\4.7.2.stable\android_debug.apk
%APPDATA%\Godot\export_templates\4.7.2.stable\android_release.apk
```

Do not mix 4.7.1 or a custom build's templates with the 4.7.2 editor.

### 2. Java

Install a 64-bit OpenJDK 17 distribution. In Godot:

```text
Editor Settings > Export > Android > Java SDK Path
```

Set it to the JDK root, not the `bin` directory.

### 3. Android SDK

Use Android Studio SDK Manager or the command-line SDK tools. Install:

- Android SDK Platform 36 (Godot 4.7 default target)
- Android SDK Build-Tools (current 36.x is appropriate)
- Android SDK Platform-Tools
- Android SDK Command-line Tools

In Godot set:

```text
Editor Settings > Export > Android > Android SDK Path
```

The selected directory must contain `platform-tools/adb` and at least one
`build-tools/<version>/apksigner`.

### 4. Device tools

For device testing:

- enable developer options and USB debugging
- accept the host RSA fingerprint
- verify with `adb devices`

## Export commands

Create the output directory once:

```powershell
New-Item -ItemType Directory -Force -Path godot\build | Out-Null
```

Debug APK:

```powershell
& .\.tools\godot\Godot_v4.7.2-stable_win64_console.exe `
  --headless --path godot --export-debug "Android" `
  "$((Get-Location).Path)\godot\build\demon-castle-debug.apk"
```

Release APK:

```powershell
& .\.tools\godot\Godot_v4.7.2-stable_win64_console.exe `
  --headless --path godot --export-release "Android" `
  "$((Get-Location).Path)\godot\build\demon-castle-release.apk"
```

Install a debug build:

```powershell
adb install -r godot\build\demon-castle-debug.apk
```

## Signing

The preset has `package/signed=true`. Debug exports can use Godot's debug
keystore. For a release build:

1. Create or obtain a release keystore.
2. Fill the release keystore path, alias and passwords in the Android preset UI.
3. Keep the keystore and credentials outside version control.
4. Back up the signing key; losing it prevents in-place upgrades.
5. Increment `version/code` for every uploaded build.

Godot can store secret preset fields in `.godot/export_credentials.cfg`; `.godot/`
is ignored by this project.

## Validation

Import and parse:

```powershell
& .\.tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --path godot --editor --quit
```

Preset smoke test:

```powershell
& .\.tools\godot\Godot_v4.7.2-stable_win64_console.exe `
  --headless --path godot --export-debug "Android" `
  "$((Get-Location).Path)\godot\build\demon-castle-debug.apk"
```

On this machine the command writes `godot/build/demon-castle-debug.apk` and
exits 0. A successful debug build is roughly 300 MB because it is arm64-only
and ships debug assets.

Device checklist:

- launch in landscape at 1280x720 design resolution
- verify touch controls, safe areas and Android back navigation
- verify save/load after killing and relaunching the app
- verify music/SFX volume and focus-loss behavior
- test arm64 hardware, not only an emulator
- verify Google Play target SDK or sideload requirements

## Known limitations

- A debug APK has been built, but it has not been installed or tested on a
  physical device.
- The project is configured for fixed landscape (`orientation=0`).
- `key-art.png` is 1920x1080, not a square launcher icon. Android tooling may
  crop or scale it. A dedicated 512x512 launcher icon and 432x432 adaptive icon
  layer are recommended for release.
- Gradle builds are disabled. Enable them if Android plugins, custom manifest
  entries or non-default permissions become necessary.
- The preset deliberately exports only arm64. Add `armeabi-v7a` only if 32-bit
  device support is required.
- Release signing is not configured.
