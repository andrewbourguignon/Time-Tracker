# Time Tracker (macOS)

A local-first macOS app for tracking foreground app time, running app time, idle time, and manual timers.

## Core features

- Automatic foreground app tracking
- Running app time estimation
- Idle detection
- Manual timers
- Weekly summary
- CSV export
- Menu bar controls
- Launch-at-login toggle
- Close dashboard window while keeping background tracking active
- Reset-all-data action with confirmation

## Minimal background behavior

- Sampling every 20 seconds
- Timer tolerance enabled to reduce wakeups
- Batched persistence (not every sample)

## Run in development

```bash
swift run --disable-sandbox
```

## Build a native `.app` bundle

```bash
./scripts/build-app.sh
```

Output:

- `dist/TimeTracker.app`

## Permissions

- Accessibility permission is optional and only needed for focused window titles.

## Data location

- `~/Library/Application Support/TimeTracker/tracker-data.json`
