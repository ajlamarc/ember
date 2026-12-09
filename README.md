<div align="center">
  <img src="assets/ember-icon.png" alt="Ember Logo" width="120" height="120" />
  <h1>Ember</h1>
  <p><strong>Circadian display protection for macOS — deep Kelvin control, Pure Red mode, zero-PWM software dimming, and offline solar scheduling.</strong></p>

  <p>
    <a href="https://github.com/ajlamarc/ember/releases/latest"><img src="https://img.shields.io/github/v/release/ajlamarc/ember?color=ff6b1a&label=Download&style=flat-square" alt="Latest Release" /></a>
    <img src="https://img.shields.io/badge/macOS-14.0%2B-1a1110?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
    <img src="https://img.shields.io/badge/Arch-Apple%20Silicon%20%2B%20Intel-1a1110?style=flat-square" alt="Universal Binary" />
    <img src="https://img.shields.io/badge/Swift-6-f05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
  </p>

  <p>
    <a href="#installation">Install</a> ·
    <a href="#why-ember-vs-macos-night-shift">Why Ember?</a> ·
    <a href="#automatic-solar-schedule--presets">Solar Schedule</a> ·
    <a href="#setup-for-zero-pwm-dimming">Zero-PWM Setup</a>
  </p>

  <br />

  <img src="assets/ember-demo.gif" alt="Ember cycling through Day (3400K), Evening (1900K), Night (1200K), and Pure Red modes" width="760" />
</div>

<br />

Inspired by Dr. Jack Kruse's circadian / quantum biology protocols, Iris, and Tap Zap — built natively in Swift with zero external dependencies, offline solar calculations, and instant multi-monitor support.

---

## Why Ember vs. macOS Night Shift?

macOS Night Shift is built for mild visual comfort, not strict circadian protection. Ember addresses the three biggest gaps Night Shift leaves open:

| Feature | macOS Night Shift | Ember |
| :--- | :--- | :--- |
| **Warmest color temperature** | ~2700K–3000K (still emits blue & green) | **1000K** + **Pure Red (`G = 0, B = 0`)** |
| **Zero-PWM software dimming** | None (relies on hardware backlight) | **10% – 100%** gamma LUT dimming |
| **Daytime indoor protection** | Off during the day (~6500K default) | **3400K Day mode** to blunt indoor blue spike |
| **Circadian progression** | Single on/off sunset shift | 4-stage solar curve (**Day → Evening → Night → Pure Red**) |
| **Blue & green elimination** | Partial blue reduction only | **0% blue** at ≤1900K; **0% blue & green** in Pure Red |

### The Science in Short
1. **Isolated Blue & Green Light:** Standard displays default to ~6500K with a sharp ~450–480 nm blue spike and no balancing natural infrared/UV. Even green wavelengths (~500–550 nm) suppress melatonin after dark. Ember progressively strips blue and green across the evening and eliminates both channels completely in Pure Red mode.
2. **PWM Backlight Flicker:** Many laptops and external monitors dim their backlight using **Pulse Width Modulation (PWM)**—rapidly strobing the LEDs on and off at lower brightness levels. Even when invisible to the conscious eye, PWM flicker contributes to eye strain, headaches, and neurological fatigue. Ember lets you keep your hardware backlight high (flicker-free) and dim purely in software.

---

## Automatic Solar Schedule & Presets

Ember calculates local sunrise and sunset offline and automatically steps your display through four Kruse-aligned stages:

| Preset | Schedule Window | Color Temp | Software Brightness | Purpose |
| :--- | :--- | :--- | :--- | :--- |
| **Day** | Sunrise → 1h before sunset | `3400K` | `100%` | Blunts harsh indoor 6500K blue spike |
| **Evening** | 1h before sunset → 1h after sunset | `1900K` | `85%` | Candlelight warmth; cuts blue channel to 0 |
| **Night** | 1h after sunset → 2.5h after sunset | `1200K` | `65%` | Deep amber; suppresses blue & most green |
| **Pure Red** | 2.5h after sunset → Sunrise | `Red only` (`G=0, B=0`) | `50%` | Strict zero-blue, zero-green pre-sleep mode |

You can also click any preset or drag the **Color Temperature**, **Pure Red**, and **Zero-PWM Brightness** sliders manually at any time, then toggle **Solar Schedule** back on to resume automatic transitions.

---

## Setup for Zero-PWM Dimming

To get true zero-PWM dimming, your monitor's hardware backlight must stay above its PWM threshold while Ember handles all dimming in software:

### 1. MacBook / iMac / Apple Displays
1. Turn your display's hardware brightness up to **100%** (press the brightness-up key or drag the slider in Control Center to max).
2. Open **System Settings → Displays** and turn **off**:
   - **Automatically adjust brightness** (prevents macOS from quietly dropping hardware brightness back into PWM range).
   - **Night Shift** (prevents macOS from conflicting with Ember's color table).
   - *(Optional)* **True Tone** for consistent color temperature.
3. Use Ember's **Zero-PWM Brightness** slider (or solar presets) to dim the screen to a comfortable level.

### 2. External Monitors
1. Open your monitor's physical on-screen display (OSD) menu.
2. Set hardware **Brightness to 100%** — or above your specific panel's flicker-free threshold (you can look up your monitor's PWM threshold on RTINGS / Notebookcheck, or point a smartphone camera in slow-motion / fast shutter mode at a white screen: if rolling dark bands appear as you lower monitor brightness, raise it until the bands disappear).
3. Leave hardware brightness there and control screen luminance with Ember's **Zero-PWM Brightness** slider.

> **Note:** On LCD screens, software filtering cannot block 100% of backlight bleed through the liquid crystal layer. For strictest circadian protection after dark, pair Ember with blue-blocking glasses and warm/red ambient lighting.

---

## Installation

### Option 1: Download Prebuilt Release (Recommended)

No Xcode or developer tools required. Supports both Apple Silicon (`arm64`) and Intel (`x86_64`) Macs on **macOS 14.0 (Sonoma)** or later.

1. Download **`Ember.dmg`** from the [latest GitHub Release](https://github.com/ajlamarc/ember/releases/latest).
2. Open `Ember.dmg` and drag **Ember.app** into your **Applications** folder.
3. Launch **Ember** from Applications.

> **First-launch macOS Gatekeeper note:** Because Ember is ad-hoc signed rather than notarized with a paid Apple Developer ID, macOS will block the first launch. To allow it:
> - **Via System Settings:** Try opening Ember once, then go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
> - **Or via Terminal:**
>   ```bash
>   xattr -cr /Applications/Ember.app
>   open /Applications/Ember.app
>   ```

### Option 2: Build from Source

Requires **macOS 14.0+** and Xcode Command Line Tools (`xcode-select --install`).

```bash
# 1. Clone the repository
git clone https://github.com/ajlamarc/ember.git
cd ember

# 2. Build and bundle Ember.app (release build, ad-hoc signed)
./scripts/bundle.sh

# 3. Install into /Applications
cp -R Ember.app /Applications/

# 4. Launch Ember
open /Applications/Ember.app
```

### First Launch
1. Look for the **flame icon** in your macOS menu bar (Ember runs as a menu-bar-only app with no Dock icon).
2. *(Optional)* Allow **Location Services** when prompted so Ember calculates exact local sunrise and sunset times. If you decline, Ember automatically falls back to an offline timezone-based solar estimate.
3. Check **Launch at Login** in the Ember popover if you want it to start automatically.

---

## Development & Releases

```bash
# Run unit tests (color temperature math, Pure Red, solar calculator, schedule transitions)
swift test

# Build a debug bundle
./scripts/bundle.sh debug

# Build a universal release bundle + DMG locally
./scripts/bundle.sh release --universal --dmg
```

### Publishing a GitHub Release
Pushing a `v*` tag triggers [`.github/workflows/release.yml`](.github/workflows/release.yml) on GitHub Actions, which runs tests, builds a universal `Ember.dmg` + `Ember.zip` + `SHA256SUMS.txt`, and publishes a GitHub Release automatically:

```bash
git tag v1.0.0
git push origin v1.0.0
```

Quitting Ember or toggling it off automatically restores macOS's native ColorSync display profile.
