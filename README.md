# 水 Mizu

**Mizu** is a native SwiftUI iOS hydration app built for night-shift and gym schedules. It helps you build water intake early in your waking window (such as 4:00 PM to 11:00 PM), stops every alert at your hard 6.0 L safety cap, and stays silent while you sleep.

<p align="center">
  <img src="docs/screenshots/welcome.png" alt="Mizu Welcome Screen" width="280" />
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="docs/screenshots/dashboard.png" alt="Mizu Home Dashboard" width="280" />
</p>

## Key Features

- **Night-shift hydration cycles:** Tracks wake-to-sleep cycles instead of resetting blindly at midnight, so late-night gym sessions keep your day's progress intact.
- **Cup-size adaptive pacing & manual drink logger:** Pick your everyday cup (`150`, `200`, `250`, `350`, `500 ml`, or custom `25 ml` steps) plus a gym bottle (`750 ml`). Tap **+ Custom** on Home to type any exact amount (`25–2000 ml`), choose a drink type (**Water**, **Electrolytes**, **Protein**, **Tea**, **Coffee**, or **Other** with optional hydration credit), and log past drinks with a custom timestamp.
- **Priority window pacing:** Uses tighter intervals during your configured priority window (default `4:00 PM – 11:00 PM`) with a live pace rail so you do not have to catch up late at night.
- **Three alert modes (switchable in Settings):**
  - **Both (Smart Escalation):** Sends a quiet Time Sensitive notification first, a follow-up at 10 minutes, and rings an iOS **AlarmKit** alarm at 20 minutes only if you miss both.
  - **Repeating Alerts:** Time Sensitive notifications with quick-log actions.
  - **AlarmKit Alarms:** Ringing system alarms that override Silent Mode and Focus.
- **Hard 6.0 L upper limit:** Cancels every pending alarm and notification the moment you reach your upper limit (locked at a 6.0 L ceiling).
- **Universal Apple Health sync:** Works with any wearable or sleep app that writes to Apple Health (Apple Watch, iPhone built-in Sleep Schedule, Oura, Garmin, AutoSleep, WHOOP, and more) — and writes logged water back to Apple Health (removing matching samples on Undo).
- **Sleep safety:** Includes a backup morning quiet window (`8:00 AM – 3:30 PM`), a safe Wake/Sleep menu, Gym Mode (quiet 20-minute sip notifications with alarms paused), and Apple Shortcuts actions (`Pause Mizu for Sleep` and `Start Mizu Awake Mode`) for automatic Sleep Focus control.
- **ProMotion liquid UI:** Single-canvas elapsed-time spring liquid physics with directional pour slosh, rising bubbles, a 6-step animated onboarding flow, and a 7-cycle history view.

## Sleep & Wearable Support (Better with WHOOP, Works Without It)

**WHOOP is completely optional.** Mizu connects to standard **Apple HealthKit**, so it works across almost any setup:

| Setup | How Mizu Works |
|---|---|
| **WHOOP (Best automatic experience)** | When WHOOP syncs to Apple Health, Mizu prioritizes WHOOP's physiological sleep end and workout logs with background delivery. Finished sleeps (3+ hours, ignoring short naps) automatically start each new hydration cycle, and gym workouts can trigger an optional hydration goal bonus (always capped at 6.0 L). |
| **Apple Watch, Oura, Garmin, AutoSleep, or other wearables** | Works automatically out of the box. Any app writing `Asleep` samples or workouts to Apple Health triggers wake-up detection and cycle rollover. |
| **iPhone only (Apple Health Sleep Schedule — no wearable)** | Still works automatically. When no `Asleep` samples exist, Mizu falls back to Apple Health `In Bed` sessions (3+ hours) from iPhone's built-in Sleep Schedule, paired with iOS Sleep Focus Shortcuts. |
| **No Apple Health sync at all** | Still works fully. Use the Sleep Focus Shortcuts automation, the backup Quiet Window (`8:00 AM – 3:30 PM`), and the top-left **Awake / Sleeping** menu to control alerts manually. |

## Requirements

- **iOS:** 26.0 or newer (uses `AlarmKit`, `HealthKit`, `AppIntents`, and `SwiftUI`)
- **Xcode:** 26 / 27 with Swift 6

## Build an Unsigned `.ipa`

Run the included build script to compile a Release `arm64` binary and package `dist/Mizu-unsigned.ipa`:

```bash
./scripts/build-ipa.sh
```

Sign `dist/Mizu-unsigned.ipa` with your provisioning profile and certificate (for example via `zsign` or Xcode). To enable Apple Health and Time Sensitive notifications on device, ensure your provisioning profile includes:

- `com.apple.developer.healthkit`
- `com.apple.developer.healthkit.background-delivery`
- `com.apple.developer.usernotifications.time-sensitive`

## First-Time Setup on iPhone

1. **Onboarding:** Open **Mizu** and follow the 6-step setup to configure your shift schedule, cup size, daily target, and alert permissions.
2. **Apple Health (Optional, works with any tracker):** Grant Apple Health access during onboarding.
   - *Using WHOOP?* Open the WHOOP app → **More → App Settings → Integrations → Apple Health** and enable **Sleep** and **Workouts** for the best automatic wake-up and gym detection.
   - *Using Apple Watch, iPhone Sleep Schedule, Oura, Garmin, or another app?* Make sure it writes **Sleep** (and optionally **Workouts**) to Apple Health — Mizu reads it automatically.
3. **Sleep Focus Automation (Apple Shortcuts — Recommended for everyone):**
   - Open **Shortcuts → Automation → New → Sleep**.
   - **When Turning On** → select **Run Immediately** → run **Pause Mizu for Sleep**.
   - **When Turning Off** → select **Run Immediately** → run **Start Mizu Awake Mode**.

## Project Structure

```text
Mizu/
├── MizuApp.swift                 # App entry point, root onboarding switch, notification actions
├── Models/
│   ├── HydrationModels.swift     # Settings, cup presets, cycles, backward-compatible Codable
│   └── MizuTheme.swift           # Obsidian Liquid Minimal palette, motion tokens, button styles
├── Services/
│   ├── HydrationEngine.swift     # Pure adaptive pacing, smart escalation, rollover & safety math
│   ├── AlertScheduler.swift      # Revision-locked AlarmKit + UNUserNotificationCenter coordinator
│   ├── HealthKitManager.swift    # Universal Apple Health sleep/workout observers (Asleep + In Bed fallback, WHOOP priority)
│   ├── HydrationStore.swift      # @Observable state, persistence & 14-cycle archive
│   └── MizuAppIntents.swift      # AlarmKit LiveActivityIntents & Apple Shortcuts actions
└── Views/
    ├── OnboardingFlowView.swift  # 6-step animated arrival, setup & exit wave curtain
    ├── CupSizePickerView.swift   # Live animated cup & gym bottle selector
    ├── LiquidVesselView.swift    # ProMotion elapsed-time spring liquid renderer
    ├── ContentView.swift         # Home dashboard, pace rail & quick-log controls
    ├── SettingsView.swift        # Alert modes, targets, schedule & Apple Health diagnostics
    └── HistorySheetView.swift    # 7-cycle bar chart & drink log
```

## License

MIT — see [LICENSE](LICENSE).
