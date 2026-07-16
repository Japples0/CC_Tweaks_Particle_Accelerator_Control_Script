# Oritech Particle Accelerator Controller

Version 0.2

ComputerCraft scripts for an Oritech particle accelerator using CC:Tweaked,
Advanced Peripherals, a block reader, and either a directly modemmed flux gate
or energy detectors.

## Included Programs

- `startup.lua`: launches the controller on a monitor attached to the computer's left side.
- `control.lua`: automated crafting, monitor controls, flux-gate power control, and incursion protection.
- `accelerator_stress_test.lua`: standalone first-run benchmark. It does not move items or pulse an injector.
- `flux_gate_methods.lua` and `flux_gate_test.lua`: flux-gate discovery and method diagnostics.
- `dump.lua`, `errorcheck.lua`, and `unlock_energy.lua`: small peripheral and recovery utilities.

## Controller Setup

1. Attach a modem to the block reader, source inventory, power controller, speaker, and redstone relay as needed.
2. Configure the values near the top of `control.lua`, especially the inventory name, injector relay side, and flux-gate names when auto-detection is ambiguous.
3. Keep the injector relay output separate from any power-control or STOP-hopper output.
4. Reboot the ComputerCraft computer. `startup.lua` launches `control.lua` on the left monitor in the background.

The monitor has compact power controls and a `MAN` page for relay, drain, and manual power controls. Monitor taps are supported directly.

## Incursion Protection

Recipes whose final entry in `recipes` is `true` are treated as blacklisted incursion risks. On detection, the controller:

- cuts accelerator power;
- opens the configured flux drain;
- disables automatic and manual injector output;
- plays a 10-second speaker countdown;
- remains locked until either item is removed.

The optional STOP-hopper pulse is configured with these settings in `control.lua`:

```lua
local incursion_failsafe_enabled = false
local incursion_failsafe_relay_name = nil
local incursion_failsafe_relay_side = "front"
local incursion_failsafe_speed_margin = 100
```

Leave it disabled until the STOP circuit has been tested. `nil` reuses the first detected redstone relay. In the current controller configuration, `front` is also the normal injector side, so do not enable this exact combination unless the STOP circuit is intentionally isolated from that output. Prefer a separate relay or an unused relay side. Once enabled, a blacklisted recipe at `target speed - 100` emits one STOP pulse; a 15,000 target therefore fires at 14,900.

This is a software-triggered backup. A true crash-proof last line of defense needs a direct hardware threshold signal wired independently of the ComputerCraft computer and block reader.

## First-Run Stress Test

Run `accelerator_stress_test` before using a new accelerator build.

1. Load one harmless particle manually.
2. Empty the secondary chamber and remove all injector items.
3. Choose the correct flux gate when prompted.
4. Let the script ramp through 25%, 50%, 75%, and 100% power.

The default test ceiling is 12,000 speed. It cuts power when that ceiling is reached and writes the measured stage peaks and rise rates to `accelerator_stress_report.txt`. Adjust its configuration header only after confirming the setup is safe.

## Safety Notes

- Never test with an incursion recipe or with a loaded secondary injector.
- Confirm flux-gate auto-detection on the controller boot screen before running unattended.
- The STOP output is intentionally disabled by default.
- `Ctrl+T` ends a timed stress-test stage and cuts test power.
