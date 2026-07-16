# Changelog

## v0.2 - 2026-07-16

- Added monitor-aware manual controls for power, relay output, and flux drain control.
- Increased and validated relay pulse handling for the hopper injector.
- Added direct flux-gate control and configurable drain-gate behavior.
- Added blacklisted-recipe incursion detection with a speaker countdown, power cut, drain, and injector lockout.
- Added an optional threshold-triggered STOP-hopper pulse for blacklisted recipes.
- Added `accelerator_stress_test.lua`, a no-injection first-run benchmark with a saved report.
- Added peripheral diagnostics and recovery helper scripts to the package.
- Updated startup to run the controller on the left monitor in the background.
