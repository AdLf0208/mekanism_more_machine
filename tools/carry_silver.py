#!/usr/bin/env python3
"""Carry the silver ore/block/item set from the jar, reproducibly.

The family is the one the `## Gaps` line names (*"the silver ore/block/item
set ... and the compat recipes are not ported"*): the four blocks
`mekmm:{silver_ore,deepslate_silver_ore,block_silver,block_raw_silver}`, their
items, the three metal items (`ingot_silver`, `nugget_silver`, `raw_silver`)
and the four `c:` tags the jar declares for them.

What this tool owns (every file whose bytes come from the jar, plus the two
mechanical 1.21.1 -> 26.3 re-shapes the pin needs):

- assets: the four blockstates, the four block models, the seven item models
  and the seven textures, the jar's exact bytes;
- `assets/mekmm/items/<id>.json`: the 26.3 item definitions the 1.21.4 format
  moved item models behind (the port-pack carry tool generates the same file);
- loot tables: the jar's silk-touch/fortune ore drops and self-drops, in the
  26.3 dialect (`minecraft:tool/can_silk_touch`, `modifier`, a pool
  `condition`);
- `c:` tags: the jar's own nine files (ores/storage blocks, ingots, nuggets,
  raw materials), exact membership;
- `minecraft:needs_iron_tool`: the four blocks, as the jar's own tag lists
  them;
- crafting recipes: the six vanilla-table recipes of the set (block <->
  ingots, ingot <-> nuggets, raw block <-> raw), the jar's ingredients and
  results in the 26.3 dialect (ingredients are ids or `#tag` strings);
- cooking recipes: the jar's four smelting/blasting recipes (ore pair and raw
  silver -> one ingot each), the same dialect (the compound ore list is an
  array of ids);
- and it verifies (not writes) the three merges into hand-owned files: the
  seven `en_us` names, the four `mineable/pickaxe` entries and the seven
  creative-tab entries.

What stays hand-authored beside it (judgement, not jar bytes): the block and
item declarations under `data/mekmm/horizon/`, and the two ore features
`data/mekmm/worldgen/{feature,placed_feature}/ore_silver_{small,large}.json`
with the biome modifier - the jar's `mekanism:ore` type and
`mekanism:configurable*` placement are the parent mod's, rewritten to the
pin's vanilla `minecraft:ore` and its placement modifiers (notes.md records
the semantic difference).

Usage:
  python3 tools/carry_silver.py [--jar PATH] [--check]

`--check` re-derives every file and fails when the committed bytes differ.
"""
import argparse
import json
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_JAR = ROOT.parent / "_shared" / "licence-cache" / "mekmm-1.21.1-1.4.2.jar"

# The blocks this slice registers (the ore pair and the two storage blocks),
# and the plain items of the set. The jar also holds clump/crystal/dirty dust/
# dust/enriched/shard models and textures: those items are made by Mekanism's
# chemical machines, which this port does not have, so they are not declared
# and their files are not carried (a texture without its item is dead data).
BLOCKS = ["silver_ore", "deepslate_silver_ore", "block_silver", "block_raw_silver"]
ITEMS = ["ingot_silver", "nugget_silver", "raw_silver"]

# The jar's model path per block (the blockstate names it).
BLOCK_MODELS = {
    "silver_ore": "ore/silver",
    "deepslate_silver_ore": "deepslate_ore/silver",
    "block_silver": "storage/silver",
    "block_raw_silver": "storage/raw_silver",
}
# The texture each model names, as the jar path under assets/mekmm/textures/.
BLOCK_TEXTURES = {
    "silver_ore": "block/silver_ore",
    "deepslate_silver_ore": "block/deepslate_silver_ore",
    "block_silver": "block/storage/silver",
    "block_raw_silver": "block/storage/raw_silver",
}
ITEM_TEXTURES = {
    "ingot_silver": "item/ingot_silver",
    "nugget_silver": "item/nugget_silver",
    "raw_silver": "item/raw_silver",
}

# The jar's loot tables of the set: the two ores drop raw silver (silk touch
# keeps the ore), the two storage blocks drop themselves.
LOOT = BLOCKS

# The jar's own c: tag files this set declares, and the entries each holds.
C_TAGS = {
    "data/c/tags/block/ores/silver.json": [
        "mekmm:silver_ore",
        "mekmm:deepslate_silver_ore",
    ],
    "data/c/tags/block/storage_blocks/silver.json": ["mekmm:block_silver"],
    "data/c/tags/block/storage_blocks/raw_silver.json": ["mekmm:block_raw_silver"],
    "data/c/tags/item/ingots/silver.json": ["mekmm:ingot_silver"],
    "data/c/tags/item/nuggets/silver.json": ["mekmm:nugget_silver"],
    "data/c/tags/item/ores/silver.json": [
        "mekmm:silver_ore",
        "mekmm:deepslate_silver_ore",
    ],
    "data/c/tags/item/raw_materials/silver.json": ["mekmm:raw_silver"],
    "data/c/tags/item/storage_blocks/silver.json": ["mekmm:block_silver"],
    "data/c/tags/item/storage_blocks/raw_silver.json": ["mekmm:block_raw_silver"],
}

# The six crafting recipes of the set, by the jar's own path under
# data/mekmm/recipe/.
RECIPES = [
    "processing/silver/ingot/from_block.json",
    "processing/silver/storage_blocks/from_ingots.json",
    "processing/silver/nugget/from_ingot.json",
    "processing/silver/ingot/from_nuggets.json",
    "processing/silver/raw_storage_blocks/from_raw.json",
    "processing/silver/raw/from_raw_block.json",
]

# The jar's four cooking recipes of the set: smelting and blasting for the ore
# pair and for raw silver, each -> one ingot. 26.3 reads the jar's compound ore
# ingredient as an array of ids.
COOKING = [
    "processing/silver/ingot/from_ore_smelting.json",
    "processing/silver/ingot/from_ore_blasting.json",
    "processing/silver/ingot/from_raw_smelting.json",
    "processing/silver/ingot/from_raw_blasting.json",
]

# The hand-owned files this tool only verifies.
LANG = "assets/mekmm/lang/en_us.json"
LANG_KEYS = {
    "block.mekmm.silver_ore": "Silver Ore",
    "block.mekmm.deepslate_silver_ore": "Deepslate Silver Ore",
    "block.mekmm.block_silver": "Block of Silver",
    "block.mekmm.block_raw_silver": "Block of Raw Silver",
    "item.mekmm.ingot_silver": "Silver Ingot",
    "item.mekmm.nugget_silver": "Silver Nugget",
    "item.mekmm.raw_silver": "Raw Silver",
}
PICKAXE = "data/minecraft/tags/block/mineable/pickaxe.json"
CREATIVE_TAB = "data/mekmm/horizon/creative_tab/main.json"


def pretty(value) -> bytes:
    return (json.dumps(value, indent=2) + "\n").encode()


def read(jar: zipfile.ZipFile, name: str) -> bytes:
    return jar.read(name)


def loot_table(raw: bytes) -> bytes:
    """The jar's 1.21.1 loot table in the 26.3 dialect.

    The shape is vanilla 26.3's own iron ore table (read from the prepared
    26.3 resources): the silk-touch alternative is `minecraft:tool/can_silk_touch`,
    the entries' `functions` are `modifier`, and a pool condition is one
    `condition` object. Nothing is added or dropped: the fortune ore-drop
    bonus and the explosion decay stay, so the ore's drop is the jar's.
    """
    table = json.loads(raw)
    for pool in table.get("pools", []):
        pool.pop("bonus_rolls", None)
        conditions = pool.pop("conditions", None)
        if conditions:
            (condition,) = conditions
            pool["condition"] = {"type": condition["condition"]}
        for entry in pool.get("entries", []):
            entry.pop("conditions", None)
            if "functions" in entry:
                entry["modifier"] = entry.pop("functions")
            for modifier in entry.get("modifier", []):
                modifier["type"] = modifier.pop("function")
            for child in entry.get("children", []):
                if "conditions" in child:
                    (condition,) = child.pop("conditions")
                    enchants = condition["predicate"]["predicates"]["minecraft:enchantments"]
                    if (
                        condition["condition"] != "minecraft:match_tool"
                        or [e["enchantments"] for e in enchants]
                        != ["minecraft:silk_touch"]
                    ):
                        raise SystemExit(f"unexpected loot condition: {condition}")
                    child["condition"] = "minecraft:tool/can_silk_touch"
                if "functions" in child:
                    child["modifier"] = child.pop("functions")
                for modifier in child.get("modifier", []):
                    modifier["type"] = modifier.pop("function")
    return pretty(table)


def ingredient(entry) -> str:
    if "item" in entry:
        return entry["item"]
    if "tag" in entry:
        return "#" + entry["tag"]
    raise SystemExit(f"unexpected ingredient: {entry}")


def recipe(raw: bytes) -> bytes:
    """The jar's 1.21.1 crafting recipe in the 26.3 dialect.

    Ingredients and key values are plain strings (`id` or `#tag`) in 26.3;
    the type, the pattern and the result are unchanged.
    """
    value = json.loads(raw)
    if "ingredients" in value:
        value["ingredients"] = [ingredient(e) for e in value["ingredients"]]
    if "key" in value:
        value["key"] = {k: ingredient(v) for k, v in value["key"].items()}
    return pretty(value)


def cooking(raw: bytes) -> bytes:
    """The jar's 1.21.1 cooking recipe in the 26.3 dialect.

    The ingredient is a plain id, a `#tag` or an array of ids in 26.3 (the
    jar's `{"item": id}` entries and its compound ore list become one string
    or an array of strings); the type, category, experience, cooking time and
    result are unchanged.
    """
    value = json.loads(raw)
    entry = value["ingredient"]
    value["ingredient"] = (
        [ingredient(e) for e in entry] if isinstance(entry, list) else ingredient(entry)
    )
    return pretty(value)


def derive(jar: zipfile.ZipFile) -> dict[str, bytes]:
    files: dict[str, bytes] = {}
    # Assets: the jar's own bytes, at the jar's own paths.
    for block in BLOCKS:
        files[f"assets/mekmm/blockstates/{block}.json"] = read(
            jar, f"assets/mekmm/blockstates/{block}.json"
        )
    for block, model in BLOCK_MODELS.items():
        files[f"assets/mekmm/models/block/{model}.json"] = read(
            jar, f"assets/mekmm/models/block/{model}.json"
        )
    for name in BLOCKS + ITEMS:
        files[f"assets/mekmm/models/item/{name}.json"] = read(
            jar, f"assets/mekmm/models/item/{name}.json"
        )
        # The 26.3 item definition (1.21.4 moved the model behind it).
        files[f"assets/mekmm/items/{name}.json"] = pretty(
            {"model": {"type": "minecraft:model", "model": f"mekmm:item/{name}"}}
        )
    for block, texture in BLOCK_TEXTURES.items():
        files[f"assets/mekmm/textures/{texture}.png"] = read(
            jar, f"assets/mekmm/textures/{texture}.png"
        )
    for item, texture in ITEM_TEXTURES.items():
        files[f"assets/mekmm/textures/{texture}.png"] = read(
            jar, f"assets/mekmm/textures/{texture}.png"
        )
    # Data: the loot tables and recipes in the 26.3 dialect, the tags verbatim.
    for block in LOOT:
        files[f"data/mekmm/loot_table/blocks/{block}.json"] = loot_table(
            read(jar, f"data/mekmm/loot_table/blocks/{block}.json")
        )
    for path in RECIPES:
        files[f"data/mekmm/recipe/{path}"] = recipe(
            read(jar, f"data/mekmm/recipe/{path}")
        )
    for path in COOKING:
        files[f"data/mekmm/recipe/{path}"] = cooking(
            read(jar, f"data/mekmm/recipe/{path}")
        )
    for path, values in C_TAGS.items():
        files[path] = pretty({"values": values})
    needs_iron = json.loads(
        read(jar, "data/minecraft/tags/block/needs_iron_tool.json")
    )
    ours = [v for v in needs_iron["values"] if v.split(":")[-1] in BLOCKS]
    if sorted(ours) != sorted(f"mekmm:{b}" for b in BLOCKS):
        raise SystemExit(f"unexpected needs_iron_tool membership: {needs_iron}")
    files[
        "data/minecraft/tags/block/needs_iron_tool.json"
    ] = pretty({"values": ours})
    return files


def verify_merges() -> list[str]:
    """The hand-owned files must hold this set's entries; returns failures."""
    failures = []
    lang = json.loads((ROOT / LANG).read_text())
    for key, text in LANG_KEYS.items():
        if lang.get(key) != text:
            failures.append(f"{LANG}: {key} is {lang.get(key)!r}, expected {text!r}")
    pickaxe = json.loads((ROOT / PICKAXE).read_text())["values"]
    for block in BLOCKS:
        if f"mekmm:{block}" not in pickaxe:
            failures.append(f"{PICKAXE}: mekmm:{block} is missing")
    tab = json.loads((ROOT / CREATIVE_TAB).read_text())["items"]
    for name in BLOCKS + ITEMS:
        if f"mekmm:{name}" not in tab:
            failures.append(f"{CREATIVE_TAB}: mekmm:{name} is missing")
    return failures


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jar", type=Path, default=DEFAULT_JAR)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with zipfile.ZipFile(args.jar) as jar:
        files = derive(jar)
    problems = []
    if args.check:
        for name, wanted in files.items():
            path = ROOT / name
            if not path.exists():
                problems.append(f"missing: {name}")
            elif path.read_bytes() != wanted:
                problems.append(f"differs: {name}")
        problems.extend(verify_merges())
        for problem in problems:
            print(problem, file=sys.stderr)
        print(f"{len(files)} carried file(s) checked, {len(problems)} problem(s)")
        return 1 if problems else 0
    for name, content in files.items():
        path = ROOT / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
    problems.extend(verify_merges())
    for problem in problems:
        print(problem, file=sys.stderr)
    print(f"{len(files)} carried file(s) written, {len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    raise SystemExit(main())
