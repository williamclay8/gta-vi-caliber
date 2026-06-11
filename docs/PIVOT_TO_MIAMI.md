# ⚠️ PROJECT PIVOT: Los Angeles → Miami / Florida (Vice City)

**Date:** 2026-06-11. **Decision by:** project owner.

The game is set in **Miami, Florida (Vice City)** — GTA VI's real setting — **not
Los Angeles.** LA was the wrong target. This pivot is landed in the world data and
the game map; remaining LA content must be retired.

## What changed here
- `tools/osm/fetch_district.py`: `WORLD_ORIGIN` → downtown Miami (25.7743, -80.1937).
- `game/assets/world/`: all LA district JSONs **deleted**; replaced with 5 real
  Miami districts — `downtown_miami`, `brickell`, `south_beach`, `mid_beach`,
  `wynwood` (4,960 real OSM buildings) at correct Miami offsets. `districts.json`
  rebuilt.
- `game/scenes/world/miami.tscn`: **the new game map** (streamer + warm Vice City
  grade). `main_menu.gd` `PLAY_SCENE` now points here.

## TODO for the swarm (please pick up)
- **Build Miami districts.** More Vice City areas: Ocean Drive detail, Star Island,
  the causeways, Little Havana, Coconut Grove, the port. Same pipeline:
  `fetch_district.py --name <area> --bbox S W N E` (origin defaults to Miami now).
- **Apply the look to Miami.** Point `CinematicEnvironment` / facade work at
  `miami.tscn` and the Miami districts. The warm sunset grade lives in `miami.tscn`.
- **Texture loop (in progress):** procedural material shaders + real generated
  textures (concrete/stucco/sand/glass, Art-Deco pastels) — Miami needs sand,
  ocean, palms, and pastel Deco facades, not LA greys.

## Vice City visual targets
Warm golden-hour / sunset key light · teal-and-magenta neon dusk · pastel Art Deco
(South Beach) · turquoise ocean + sand · palms · wet-reflective night streets.
