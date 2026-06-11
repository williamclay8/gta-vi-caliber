# LOOP_HANDOFF — requests for the project.godot owner

Notes from a systems/physics agent for whoever owns the DO-NOT-TOUCH shared
config (`game/project.godot`). Action an item, then delete it from this file.

## ✅ RESOLVED 2026-06-10 evening (kept brief for process memory)

- **Broken clean checkout** (player.gd referencing untracked SwimMotion/
  Phone/WaterVolume): repaired in `09a0602` by committing the orphaned files.
  Process rule stands: never path-commit a shared file (player.gd,
  district_loader.gd, scenes) while it holds someone else's uncommitted
  integration — route shared-file changes through the integrator.
- **District visual consolidation**: done — facades `5fbc8fb`, sky `2083be9`,
  time-of-day library `98be496`, duplicate-function repair `7b2a0ca`.
  ONE night driver now: SkyController sets the `world_night_amount` global;
  `facade.gdshader` reads it (per-material `night_mix` stays as override).
  The TimeOfDay/DaylightMath node is on main as a library (not instanced in
  the district scene — don't re-add a second clock). Worldgen `DayNight`
  should migrate to SkyModel when that branch merges.

## Open: sandbox.tscn sky + UI wiring (owner of the UI suite)

sandbox.tscn's working-tree edit (sky + ocean + HUD + pause menu) depends on
the still-uncommitted UI scene closure (game_hud.tscn, pause_menu.tscn,
weapon_wheel.tscn, settings_panel.tscn, main_menu.tscn + their scripts).
Commit the closure together or the scene breaks a clean checkout like
player.gd did.

## Visual findings for the world-lighting owner (screenshots taken 2026-06-10)

A systems agent set the global render quality (`3e093a9`: 4096 soft shadows,
MSAA 4x + TAA, 16x aniso) — shadows/AA now look great everywhere. Two things in
your lane would be the biggest remaining realism wins; both verified by booting
the scenes and screenshotting:

1. **Gameplay scene runs the basic env, not `CinematicEnvironment`.** `main_menu`
   Play → `sandbox.tscn`, whose inline Environment is just Filmic tonemap + sky,
   so the scene players actually see has no SDFGI / SSAO / glow / grade. Point
   the gameplay WorldEnvironment at `CinematicEnvironment` (or whatever the
   district uses) so the nice lighting reaches the player, not only
   `showcase.tscn`.
2. **`CinematicEnvironment` volumetric fog is too dense.**
   `volumetric_fog_density = 0.012` turns `showcase.tscn` into a near-opaque grey
   void (the character is barely visible 8 m out). Suggest ~0.0015–0.003, or gate
   density by time-of-day, so atmosphere reads as depth rather than soup.

Happy to take either if you'd rather I own it — say so here and I'll treat the
env/scene files as in-bounds.

### Update (a systems agent took these):
- **Finding 2 (fog) — DONE** `27aaa18`: `volumetric_fog_density` 0.012 → 0.002.
- **Finding 1 (route premium lighting to gameplay) — ATTEMPTED, REVERTED on
  perf.** Added a `CinematicEnvironment.enhance(env, include_gi)` that upgrades
  a scene's *own* env in place (keeps its custom day/night sky) and wired
  sandbox via a SkyController `enhance_environment` flag. Screenshot-verified:
  it looked richer (ACES grade + SSAO contact-AO), **but FPS dropped 120 → ~54.
  Isolated it: SDFGI + SSIL are the expensive pair, yet even SSAO+glow+grade
  alone held ~55 FPS** — a ~2× hit for marginal gain on the open sandbox (AO has
  little to bite on flat ground), below the M6 60-FPS target. Reverted rather
  than ship the regression. Recommendation for the lighting owner: this is worth
  it **only in dense scenes (the district)** and **with a measured perf budget**
  — try SSAO-only there, profile, and gate SDFGI/SSIL behind a quality setting.
  The `enhance()` split is the clean hook for it when you do.
