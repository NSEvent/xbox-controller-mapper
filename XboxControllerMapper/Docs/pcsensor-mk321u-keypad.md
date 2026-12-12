# PCsensor 3-Key Mini Keypad — MK321U probe

Observed on Kevin's wired keypad, 2026-12-11 (Amazon "PCsensor 3-Key Mini
Keypad USB Type C Wired Mechanical Gaming Keyboard", ordered 2025-08-03).
Left, middle and right verified with labelled physical presses.

## Identity

- Product `MK321U`, manufacturer `PCsensor`, transport `USB`, 12 Mb/s.
- Vendor/product: `0x3553:0xC011` (13651:49169). No serial number.
- One USB device, three HID interfaces sharing one location ID:

| Interface | Primary usage | Max in | Role |
| --- | --- | --- | --- |
| A | `0x01:0x06` keyboard (+ consumer, mouse pairs) | 9 | Boot keyboard, report IDs 1–3 |
| B | `0x01:0x00` vendor | 16 | Configuration channel (ElfKey / PCsensor "footswitch" software) |
| C | `0x01:0x06` keyboard | 27 | NKRO bitmap, no report ID |

## Descriptors

Interface A:

```text
05010906a1018501050719e029e71500250175019508810295017508810195037501050819012903910295057501910195067508150025ff0507190029ff8100c0050c0901a1018503050109810982750195028102950675018103050c9501751019002a2e02262e028100c005010902a10185020901a1000509190129051500250195057501810295017503810305010930093109381581257f750895038106c0c0
```

| Report | Bytes (with ID) | Meaning |
| --- | --- | --- |
| 1 | 9 | Modifiers E0–E7, reserved, six keycodes; LED output report |
| 2 | 5 | Mouse: five buttons, X, Y, wheel |
| 3 | 4 | System Control 0x81/0x82 bits, one 16-bit Consumer usage |

Interface B: `05010900a10185010901150025ff95087508810209019102c005010900a10185020901150025ff950f75088102c0`
(report 1: 8 bytes in/out; report 2: 15 bytes in).

Interface C: `05010906a1010507190429dc15002501750195d88102c0` — bit `n` is
Keyboard usage `0x04 + n`.

## Verified keys

Every press arrived on interface A, report 1, with macOS keeping the report-ID
byte. Interface C stayed silent.

| Physical key | Report | Usage |
| --- | --- | --- |
| Left | `01 00 00 04 00 00 00 00 00` | `0x04` (A) |
| Middle | `01 00 00 05 00 00 00 00 00` | `0x05` (B) |
| Right | `01 00 00 06 00 00 00 00 00` | `0x06` (C) |

Release: `01 00 00 00 00 00 00 00 00`. A 1.37 s hold on Left produced one
press and one release, no repeats. All three together rolled into one report
(`05`, then `05 06`, then `05 06 04` within 10 ms) and released one at a time.
Raw trace: `pcsensor-mk321u-capture-2026-12-11.jsonl`.

The keys are reprogrammable (key combos, mouse buttons, strings, media keys,
macros) with PCsensor's software. ControllerKeys identifies keys by their
output, so it expects this A/B/C programming.

## Access on macOS

- Seizing either keyboard interface fails with `0xE00002C1` (NotPrivileged)
  without root; shared opens succeed. The vendor interface can be seized.
- Karabiner-Elements grabs the keypad by default (shared open of interface C
  failed with `0xE00002C5`, ExclusiveAccess). An ignore entry for
  `13651:49169` (keyboard, and keyboard + pointing device) releases it.
- With a shared open, the keypad's native typing is turned off by mapping
  every Keyboard-page usage to Keyboard Undefined in the `UserKeyMapping`
  property of its own two keyboard services (TN2450). Both services carried
  one pre-existing entry, which is preserved and restored.

Probe: `Scripts/probe-pcsensor-keypad.swift` (bounded, exact-device, blocks
native output while running and restores it on exit).
