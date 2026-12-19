# Mekanism: MoreMachine for Horizon — the recycling factory's four tiers, the recycler and the silver set

A native Horizon mod package (`.hmod`, mod API **0.2**) carrying its own content, for
Mekanism: MoreMachine (mekmm) 1.4.2 (MIT, `lostmyself8/Mekanism-MoreMachine`, tag
`v1.4.2-1.21.1`), the exact ATM10 jar `mekmm-1.21.1-1.4.2.jar`, an add-on of Mekanism.

This slice is the **recycling family**: the factory at every tier the mod registers without
Evolved Mekanism, and the single recycler:

| block | processes | buffer | slots (grid) |
|---|---:|---:|---|
| `mekmm:basic_recycling_factory` | 3 | 30,000 FE | 9 (3×3) |
| `mekmm:advanced_recycling_factory` | 5 | 50,000 FE | 18 (9×2) |
| `mekmm:elite_recycling_factory` | 7 | 70,000 FE | 18 (9×2) |
| `mekmm:ultimate_recycling_factory` | 9 | 90,000 FE | 27 (9×3) |
| `mekmm:recycler` | 1 | 20,000 FE | 9 (3×3) |

Every process runs **200 ticks** at **50 FE/t**, so one operation costs **10,000 FE** however
many run in parallel; a factory's buffer is upstream's
`max(storage × 0.5, usage) × processes` (`MoreMachineFactory.setMachineData`), the recycler's
is the machine's own `StorageConfig.recycler`. Each process has
one input and one output slot and produces `mekmm:scrap` ×1 on the jar's **17 %** chance roll.
No energy, no recipe, too few items, a full output slot and a missed roll all behave as
upstream's `CachedRecipe` does. `/mekmm info` prints a machine's energy, its per-process
progresses and cycle counters and its working slots; the container opens the smallest vanilla
chest grid that holds its slots. A broken machine's own item carries its energy, progress,
cycles and contents as vanilla's `minecraft:block_entity_data` component (the container is
stashed aside and restored on placing, never spilled), so a place-back reads the same line
upstream's `copy_components` restores.

One flat package holds both halves: `assets/` and `data/` are the carried blocks, items, models,
textures, lang, loot tables, tags and creative tab, and `src/` is the Rust — one
`impl mod_api::Hooks`, one block entity Part per machine and the declarations beside the pure
runtime. `src/runtime.rs` is the port's logic (the machines, the process tick, the roll, the
recipe table, the carried-payload clamps) with its tests; `src/recycling_factory.rs` is the glue.

(0.2.6) The **silver set** rides the same package: `mekmm:silver_ore` and
`mekmm:deepslate_silver_ore` (dropping raw silver, silk touch keeping the ore), the two
storage blocks `mekmm:block_silver`/`mekmm:block_raw_silver` and the `ingot_silver`,
`nugget_silver` and `raw_silver` items with the jar's `c:` tags, the six 9-to-1 crafting
recipes (block ↔ ingots, ingot ↔ nuggets, raw block ↔ raw) and the jar's four
smelting/blasting recipes (silver ore or raw silver → one silver ingot). The jar's two ore
features are
carried as the pin's vanilla `minecraft:ore` feature over the same targets (the jar's
`mekanism:ore` type and its config-driven placement are the parent mod's and are not in this
package; the port uses the vanilla modifiers with fixed constants — notes.md records the exact
difference). `tools/carry_silver.py` derives every silver asset and data file from the jar and
`--check`s them.

```sh
# The ladder and the in-game check run hosted via ports/tools/gh-slice.sh
# (Tier G primary) on test/github-actions-mekmm; the workflow runs
# fmt/clippy/test, builds the package twice byte-identically, runs check/fits
# and the e2e (default + inverted SELFTEST), and uploads hmod-package-<runid>.
# No local cargo/build/test/e2e runs on the dev host (owner ruling).
ports/tools/gh-slice.sh prepare mekmm
ports/tools/gh-slice.sh dispatch mekmm   # -f selftest_name=carry for the carry inversion
ports/tools/gh-slice.sh mirror mekmm <run-id>
```

Read [notes.md](notes.md) for the slice boundary, the deviations, the coverage table and the gap
list, [FINDINGS.md](FINDINGS.md) for the upstream analysis (where every number came from) and
[VALIDATION.md](VALIDATION.md) for the ladder evidence.

## Licence and status

Mekanism: MoreMachine is **MIT** (read from the jar's `META-INF/neoforge.mods.toml`); this port
is a clean-room Rust rewrite of its behaviour, not a translation. Local-only until the
maintainer approves publishing.
