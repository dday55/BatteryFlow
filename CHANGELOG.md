# Changelog

## [Unreleased]

## [1.1.2] - 2026-12-29

### Fixed

- macOS 27: charging control now uses the system's built-in charge limit (PowerUI manual charge limit). macOS 27 removed the `bfF0`/`bfD0`/`bfE0` SMC keys, so the privileged helper could never write them and the app kept showing an Install button after every relaunch. The native path needs no helper or admin approval, restricts the slider to the limits the Mac offers (80–100% here), and clears the limit for 100% or Full charge.
- Charge-control failures are no longer hidden when a helper is configured, and the Install button only appears when a helper is actually missing rather than for any SMC write failure.
- Battery health: macOS 27 moved `AppleRawMaxCapacity`, `AppleRawCurrentCapacity` and `DesignCapacity` into the nested `BatteryData` dictionary. Reading them only from the top level returned nil, so the health tile showed “—”. The telemetry reader now falls back to `BatteryData`.
- Full-charge mode now moves the threshold slider to 100%. Leaving it (or dragging the slider below 100%) restores the previously chosen threshold, which is persisted across relaunches.
- `build.sh`: fall back to an older installed SDK when the default macOS 27.3 SDK is newer than the installed clang and fails to link, and stamp the app with the declared macOS 13 deployment target so LaunchServices can open it.

## [1.1.1] - 2026-12-09

### Fixed

- Sankey junction: the reverse battery-discharge band was drawn inside the forward system band at the mixed-supply node, so the two translucent fills composited into a muddy smear right where the flows merge. Each flow now leaves the mixed-supply card from its own slice of the node edge, flush against its neighbour, so the fills sit edge to edge instead of on top of each other and the junction reads exactly like the charging state.

## [1.1.0] - 2026-11-24

### Added

- Launch at login: a footer toggle registers a per-user LaunchAgent, so BatteryFlow starts automatically after login. The item follows the app if it is moved, and warns when the app runs from a temporary (translocated) path.

### Fixed

- Idle CPU: the hidden menu-bar panel no longer keeps the display link alive. The Sankey bubble timeline is capped at 20 fps and paused when the panel is closed, and value springs settle inside the 1 s sampling interval (a 2.4 s spring never settled). Closed-panel CPU drops from ~13% to ~0.3%.
- Sampling follows visibility: 1 s SMC reads while the panel is open, 5 s IOPS-only polling while it is closed, so charge limiting still reacts to plug and percentage changes without paying for 1 Hz SMC round trips off-screen.

## [1.0.0] - 2026-10-23

### Added

- Menu bar battery monitor with 1s SMC telemetry.
- Dual-branch power-flow Sankey view.
- Charge limiting on recent macOS via a minimal privileged helper.
- English / Chinese UI that follows the system language.
- Hardware details panel for voltage, current, power, temperature and capacity.
