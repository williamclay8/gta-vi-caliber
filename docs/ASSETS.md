# Asset policy & provenance ledger

One illegitimate asset can poison the entire project. These rules are strict
because they have to be.

## The rules

1. **Original work, CC0, or CC-BY only.** No exceptions, no "temporary"
   rips, no AI generations prompted to imitate a specific copyrighted work.
   Content from any Grand Theft Auto product (or any other commercial game)
   is banned outright — models, textures, audio, fonts, logos, map layouts.
2. **Every asset has a ledger row** (below) added in the same PR that adds
   the file. PRs with unledgered binaries are closed.
3. **CC-BY attribution** is collected in this file and shipped in the game's
   credits screen.
4. **Size:** nothing over 50 MB per file. Source files (.blend, .psd) stay
   out of the repo unless they are the canonical editable original and under
   the cap; prefer linking a source archive in the ledger.
5. Binary formats route through **Git LFS** automatically via
   `.gitattributes` — verify with `git lfs status` before pushing.
6. Use the **Asset submission** issue template before producing large work,
   so style direction is agreed first (see style notes below).

## Style direction (short version)

Sun-bleached contemporary coastal city: saturated daylight, neon-wet nights,
worn concrete + stucco + palms. Realistic proportions; the stylization budget
is spent on lighting and color rather than shapes. Study reference goes in
`reference/` (gitignored — **never** commit study footage; see
`reference/README.md`).

## AI-generated assets

Allowed only if: the generator's terms permit redistribution under CC BY 4.0,
the prompt did not target a specific artist/game/franchise, and the ledger
row marks it `AI (<tool>)`. Maintainers may reject anything that looks too
close to existing commercial work regardless of provenance.

### PBR material sets (the texture → game-ready pipeline)

A generated *image* is not yet a material. The drop-in convention that turns an
AI texture set into a correctly-wired `StandardMaterial3D` is:

```
game/assets/materials/<name>/
  albedo.png      # base color (sRGB)
  normal.png      # tangent-space normal map (optional)
  roughness.png   # grayscale, red channel (optional)
  metallic.png    # grayscale, red channel (optional)
  ao.png          # grayscale ambient occlusion (optional)
  emission.png    # emissive mask (optional)
```

Build it in code with `PbrMaterial.from_set("res://assets/materials/<name>")`
(`scripts/world/pbr_material.gd`) — missing maps are skipped, and `triplanar`
is available for large surfaces (ground/terrain). This is what a contributor or
agent should call after a GPT-image → texture-set step, so generated assets
render consistently instead of each one being hand-configured. Every map still
needs a ledger row and must be original (not an imitation of a specific work).

## Provenance ledger

| Path | Description | Author | Source | License |
| --- | --- | --- | --- | --- |
| `game/icon.svg` | Project icon (sun over road) | project contributors | original | CC BY 4.0 |
| `game/assets/textures/skin_albedo.png` | Tileable photoreal human-skin albedo for the character skin material (close-up pores/tone; no face, no franchise) | AI (OpenAI Codex image gen) | original — generic prompt | CC BY 4.0 |
| `game/assets/textures/denim.png` | Tileable indigo denim fabric albedo (character trousers) | AI (OpenAI Codex image gen) | original — generic prompt | CC BY 4.0 |
| `game/assets/textures/cotton.png` | Tileable heather-grey cotton-jersey albedo (character shirts; tinted per character) | AI (OpenAI Codex image gen) | original — generic prompt | CC BY 4.0 |
| `game/assets/textures/leather.png` | Tileable worn leather-hide albedo (jackets) | AI (OpenAI Codex image gen) | original — generic prompt | CC BY 4.0 |
| `game/assets/textures/asphalt_albedo.png` | Tileable weathered dark-asphalt road albedo (aggregate + faint cracks/oil; no markings) — modulates the procedural road shader | AI (OpenAI Codex imagegen) | original — generic prompt | CC BY 4.0 |
| `game/assets/characters/char_hunyuan.glb` | **EVALUATION ONLY — license review pending.** 3D character mesh image-to-3D'd from the Codex/GPT character reference via the Hunyuan3D-2 HF space. Untextured/unrigged proof-of-concept for the GPT-image→3D pipeline. Do NOT ship until re-generated under a permissive model (e.g. TRELLIS, MIT) or relicensed. | AI (Hunyuan3D-2, from OpenAI Codex image) | tencent/Hunyuan3D-2 (Hugging Face) | ⚠️ Tencent Hunyuan license — NOT yet CC-BY-4.0-cleared |
| `game/assets/characters/char_textured.glb` | **EVALUATION ONLY — license review pending.** The Hunyuan3D mesh with the Codex/GPT photoreal character reference projected on as albedo (Blender front-projection + rembg edge-extend). Drives the preview scene `scenes/world/char3d_preview.tscn`. Unrigged. | AI (Hunyuan3D-2 mesh + OpenAI Codex image texture) | tencent/Hunyuan3D-2 + OpenAI Codex | ⚠️ Hunyuan license — NOT yet CC-BY-4.0-cleared |
| `game/assets/map/florida_full_map.png` | 3840x2160 full-screen Florida state map render, including the Florida Keys, generated from official state boundary geometry without non-uniform stretch | project contributors, derived from U.S. Census Bureau data | https://www2.census.gov/geo/tiger/GENZ2024/shp/cb_2024_us_state_500k.zip | CC0-compatible public domain (U.S. Census Bureau) |
| `game/assets/map/florida_full_map.svg` | Editable SVG source for the full-screen Florida state map render | project contributors, derived from U.S. Census Bureau data | https://www2.census.gov/geo/tiger/GENZ2024/shp/cb_2024_us_state_500k.zip | CC0-compatible public domain (U.S. Census Bureau) |
| `game/assets/world/*.json` (5 Miami districts + `districts.json` index) | Building footprints/heights + road centerlines for Miami districts (`downtown_miami`, `brickell`, `south_beach`, `mid_beach`, `wynwood`), extracted via `tools/osm/fetch_district.py` | © OpenStreetMap contributors | https://www.openstreetmap.org/copyright | ODbL 1.0 (data only; attribution embedded in each file and credits) |

*(Append one row per asset. Path relative to repo root. "Source" is `original`
or a URL. License must be CC0, CC-BY-4.0, or CC-BY-4.0-compatible. Exception:
**geodata** — factual map data such as OpenStreetMap extracts is accepted under
ODbL 1.0; it must keep its attribution embedded in the file, get a credits-screen
entry, and stay in `game/assets/world/`. ODbL share-alike applies to the data
files themselves, not to the game's code or rendered output.)*
