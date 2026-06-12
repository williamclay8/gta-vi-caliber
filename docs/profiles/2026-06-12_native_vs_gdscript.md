# Profile: native worldcore modules vs GDScript kernels - 2026-06-12

Captured evidence for the optional `engine/worldcore` GDExtension modules on the
fidelity branch. The benchmark runs through the same GDScript-facing APIs the
game would call, so native timings include GDExtension call overhead rather than
pure C++ kernel time.

- **Base:** `origin/feat/fidelity-engine-sprints`
  (`7795a8e58a7ba3a50be76bde4b90e39d0ec70dd3`)
- **Hardware:** Mac mini, Apple M4, 10 cores (4 performance, 6 efficiency),
  16 GB memory, macOS 26.3 (25D125)
- **Godot:** 4.6.3 stable (`7d41c59c4`), headless
- **Native build:** `tools/build_engine.sh`
- **Harness:** `godot --headless --path game --script res://tests/native_vs_gdscript_profile.gd -- --iterations=200`
- **Output:** one `native_profile` row per implementation and one
  `native_profile_compare` row per module

## Commands

Build native module once:

```bash
tools/build_engine.sh
```

Run the measurement command for each module row:

```bash
godot --headless --path game --script res://tests/native_vs_gdscript_profile.gd -- --iterations=200
```

The single run emits rows for `TileStreamer`, `SpatialHash`, `CrowdSteering`,
`Impostor`, and `TrafficModel`. The GDScript side is a local mirror kernel in
the harness for the same workload, because the production game does not yet
carry exact GDScript implementations for every native API.

## Results

| Module | Same workload | Iterations | GDScript avg | Native avg | Native speedup | Checksum note |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| TileStreamer | desired tile priority + unload hysteresis | 800 | 57.267 us | 8.455 us | 6.77x | exact |
| SpatialHash | rebuild 256 points + 32 radius queries | 200 | 170.885 us | 51.370 us | 3.33x | exact |
| CrowdSteering | steer + arrive + avoid force calls | 10000 | 3.497 us | 1.021 us | 3.43x | accumulated float sum differs by 0.014 over 1.72M |
| Impostor | octahedral atlas cell + projected-radius LOD | 40000 | 0.873 us | 0.486 us | 1.80x | exact |
| TrafficModel | IDM acceleration call | 200000 | 0.473 us | 0.242 us | 1.95x | exact |

Raw compare lines:

```text
native_profile_compare module=TileStreamer iterations=800 gdscript_avg_us=57.267 native_avg_us=8.455 native_speedup=6.773
native_profile_compare module=SpatialHash iterations=200 gdscript_avg_us=170.885 native_avg_us=51.370 native_speedup=3.327
native_profile_compare module=CrowdSteering iterations=10000 gdscript_avg_us=3.497 native_avg_us=1.021 native_speedup=3.425
native_profile_compare module=Impostor iterations=40000 gdscript_avg_us=0.873 native_avg_us=0.486 native_speedup=1.796
native_profile_compare module=TrafficModel iterations=200000 gdscript_avg_us=0.473 native_avg_us=0.242 native_speedup=1.952
```

## Reading

- `TileStreamer` is the clearest script-hotspot win here: the native API is
  about 6.8x faster even after returning sorted tile arrays through GDScript.
- `SpatialHash` and `CrowdSteering` both clear a 3x win on workloads shaped like
  crowd/traffic inner loops. That supports keeping neighbour queries and force
  composition in native code once agent counts climb.
- `Impostor` and `TrafficModel` still win, but not by a dramatic margin. Their
  value is strongest when called many times per frame or paired with native-side
  batching later; a handful of calls would not justify native code by itself.
- The `CrowdSteering` checksum difference is an accumulated floating-point
  drift across 10000 iterations. The harness performs sample parity checks
  before timing and fails the run if native/GDScript vectors diverge beyond the
  tolerance.
- Production fallback caveat: exact GDScript gameplay fallbacks do not yet exist
  for the full `TileStreamer`, `SpatialHash`, `CrowdSteering`, `Impostor`, and
  `TrafficModel` APIs. This profile provides fair comparison kernels in
  `game/tests/native_vs_gdscript_profile.gd`; it does not wire those kernels
  into runtime fallback paths.
