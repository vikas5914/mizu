# 水 Mizu

**Mizu** is a native SwiftUI iOS hydration app built for night-shift and gym schedules. It helps you build water intake early in your waking window (such as 4:00 PM to 11:00 PM), stops every alert at your hard 6.0 L safety cap, and stays silent while you sleep.

<p align="center">
  <img src="docs/screenshots/welcome.png" alt="Mizu Welcome Screen" width="280" />
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="docs/screenshots/dashboard.png" alt="Mizu Home Dashboard" width="280" />
</p>

## Key Features

- **Night-shift hydration cycles:** Tracks wake-to-sleep cycles instead of resetting blindly at midnight, so late-night gym sessions keep your day's progress intact.
- **Cup-size adaptive pacing:** Pick your everyday cup (`150`, `200`, `250`, `350`, `500 ml`, or custom `25 ml` steps) plus a gym bottle (`750 ml`). Mizu adapts reminder intervals to fit your cup size and never forces oversized gulps.
- **Priority window pacing:** Uses tighter intervals during your configured priority window (default `4:00 PM – 11:00 PM`) with a live pace rail so you do not have to catch up late at night.
- **Three alert modes (switchable in Settings):**
  - **Both (Smart Escalation):** Sends a quiet Time Sensitive notification first, a follow-up at 10 minutes, and rings an iOS **AlarmKit** alarm at 20 minutes only if you miss both.
  - **Repeating Alerts:** Time Sensitive notifications with quick-log actions.
  - **AlarmKit Alarms:** Ringing system alarms that override Silent Mode and Focus.
- **Hard 6.0 L upper limit:** Cancels every pending alarm and notification the moment you reach your upper limit (locked at a 6.0 L ceiling).
- **WHOOP via Apple Health:** Reads finished WHOOP sleep sessions (3+ hours, ignoring short naps) and workouts from HealthKit with background delivery, and writes logged water back to Apple Health (removing matching samples on Undo).
- **Sleep safety:** Includes a backup morning quiet window (`8:00 AM – 3:30 PM`), a safe Wake/Sleep menu, Gym Mode (quiet 20-minute sip notifications with alarms paused), and Apple Shortcuts actions (`Pause Mizu for Sleep` and `Start Mizu Awake Mode`) for automatic Sleep Focus control.
- **ProMotion liquid UI:** Single-canvas elapsed-time spring liquid physics with directional pour slosh, rising bubbles, a 6-step animated onboarding flow, and a 7-cycle history view.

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

1. **WHOOP → Apple Health:** In the WHOOP app, open **More → App Settings → Integrations → Apple Health** and enable **Sleep** and **Workouts**.
2. **Onboarding:** Open **Mizu** and follow the 6-step setup to configure your shift schedule, cup size, daily target, and alert permissions.
3. **Sleep Focus Automation (Apple Shortcuts):**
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
│   ├── HealthKitManager.swift    # WHOOP sleep/workout observers & Apple Health water sync/undo
│   ├── HydrationStore.swift      # @Observable state, persistence & 14-cycle archive
│   └── MizuAppIntents.swift      # AlarmKit LiveActivityIntents & Apple Shortcuts actions
└── Views/
    ├── OnboardingFlowView.swift  # 6-step animated arrival, setup & exit wave curtain
    ├── CupSizePickerView.swift   # Live animated cup & gym bottle selector
    ├── LiquidVesselView.swift    # ProMotion elapsed-time spring liquid renderer
    ├── ContentView.swift         # Home dashboard, pace rail & quick-log controls
    ├── SettingsView.swift        # Alert modes, targets, schedule & WHOOP diagnostics
    └── HistorySheetView.swift    # 7-cycle bar chart & drink log
```

## License

MIT — see [LICENSE](LICENSE).
