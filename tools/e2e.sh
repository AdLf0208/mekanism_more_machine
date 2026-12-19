#!/usr/bin/env bash
# In-game check for the mekmm recycling factory's four real tiers
# (`mekmm:{basic,advanced,elite,ultimate}_recycling_factory`): 3/5/7/9 processes,
# 200 ticks per operation, 50 FE/t per process, one shared buffer of 30,000 /
# 50,000 / 70,000 / 90,000 FE, and a 17 % chance of one `mekmm:scrap` per
# operation, for the flat SDK package `mekmm.hmod` (mod API 0.2).
#
# The package carries the blocks, their items, their data AND the Rust that runs
# them, so the game must be built against it by the launcher:
#
#   horizon-launcher native-build . --instance <instance> --trust-native-code
#
# and `GAME` must name that build's client. There is no `--dev-mod` leg: the
# package is compiled in, and a content half loaded beside it would be a second
# copy of the same blocks.
#
# The End arena (stone floor at y=63, cleared volume to y=74):
#   A =  8,64,8   the basic factory (one/two/three processes, controls, menu)
#   B = 12,64,8   the control factory: never given energy
#   C = 16,64,8   the no-recipe control factory
#   D = 20,64,8   the advanced factory (5 processes, 50,000 FE)
#   E = 24,64,8   the elite factory (7 processes, 70,000 FE)
#   F = 28,64,8   the ultimate factory (9 processes, 90,000 FE)
#   G = 12,66,8   the single recycler (one process, 20,000 FE)
# The mod's commands are typed with `ctl chat "/cmd"` because `ctl command` runs
# the console path and bypasses the native `run_mod_command` hook.
#
# Run:
#  - control "unmodified game" (CONTROL=1, the default): the same scenario on a
#    launcher build WITHOUT this package — the block id must be unknown and
#    `/mekmm` must not answer, so the main run's factories can only come from
#    this package. Set CONTROL_GAME to that build's client; with CONTROL_GAME
#    unset the leg is skipped with a note (CONTROL=0 does the same).
#  - every factory places and reports its own buffer, all processes at 0 and its
#    slots empty;
#  - control 1: a stone in each of B's inputs does not recycle without energy;
#  - one powered process turns one stone into one scrap in exactly 200 ticks
#    and exactly 10,000 FE (the buffer reads 20,000 of 30,000 afterwards);
#  - three processes share the buffer at 50 FE/t each: 10,000 FE is 67 ticks
#    for the first two and 66 for the third, then the stall;
#  - the same three operations finish on a 20,000 FE top-up, leaving three scrap
#    and an empty buffer;
#  - control 2: a forced-miss roll still consumes the input and 10,000 FE and
#    produces no scrap (the 17 % path is a real gate);
#  - control 3: an input with no recipe burns nothing and resets the progress;
#  - control 4: a full output slot holds the progress and burns nothing;
#  - each higher tier stalls at its own exact tick pattern on 10,000 FE
#    (advanced 40/40/40/40/40, elite 29/29/29/29/28/28/28, ultimate
#    23/23/22 x7) and finishes every process on exactly the energy it has left
#    (40,000 / 60,000 / 80,000 FE), producing one scrap per process;
#  - each tier opens its own vanilla grid — 9, 18, 18 and 27 slots — with its
#    construction slots where the container declares them;
#  - a machine stalled at progress 60 with 0 FE reads the same after save, quit
#    and relaunch (energy, progress, cycles and slots all survive);
#  - the inspect gate (runtime::may_inspect): the owner (an operator) reads a
#    factory from 13 blocks, a LAN guest at permission level 0 is refused there
#    and reads it from 4 blocks. The /deop probe is a printed measurement, not
#    an assertion: the pin's integrated owner stays at level 4 whatever /deop
#    says, so the non-operator has to be a guest.
#  - (0.2.6) the silver set: the four carried blocks place and read back, the
#    two carried ore features place `mekmm:silver_ore` into stone (the jar's
#    `mekanism:ore` rewritten to the pin's `minecraft:ore`), a pickaxe break
#    drops raw silver (a wooden pickaxe drops nothing, the needs_iron_tool
#    differential), and the six 9-to-1 recipes craft in a vanilla table with
#    their exact results and consumed ingredients.
#  - (0.2.7) the silver furnace chain: silver ore (and raw silver) smelt into
#    one silver ingot in a furnace and in a blast furnace, with the input slot
#    consumed and the output slot read back.
#  - the ore loot's other two paths on BOTH ores (silver and deepslate): a
#    silk-touch pickaxe keeps the ore block (and drops no raw silver), a
#    fortune III pickaxe drops at least the base count and its ore_drops
#    bonus is observed (bounded retry), and a plain pickaxe's three breaks
#    total exactly 3 - the differential.
#  - the tier fronts (the baked LED): all four factories stand
#    front-toward the camera in an End studio, each photographed idle and
#    running, with the parsed block state asserted beside every frame -
#    open=false idle, open=true running, and for the middle tiers the full
#    state string (tier + facing=north + open). The frames are the visual
#    evidence that the LED row is lit only while active and that every
#    tier's strip differs (basic green, advanced coral, elite cyan, ultimate
#    pink); they land in SHOT_DIR and are exported by the workflow's
#    e2e-shots artifact (read-open by the agent, never committed).
#  - the recycler's animated front: the same studio, mekmm:recycler facing
#    north, photographed idle and then running (one stone, its own 20,000 FE)
#    with the full state string (recycler + facing=north + open) asserted
#    beside every frame. Its active front is the mod's only animated texture
#    (16x32, two frames, frametime 3), and its first frame is pixel-identical
#    to the idle texture, so it is captured several times while running; the
#    frames are read-open to record that the active front animates and the
#    idle one does not.
#
# SELFTEST=1 flips the factory's first operation read (it must FAIL), proving the
# scenario can fail; SELFTEST_RECYCLER=1 flips only the powered recycler's active
# state read (it must FAIL at 12,66,8), proving the recycler's own fail-capability
# without the factory's inversion running first. SELFTEST=carry flips the
# elite factory's carried-payload read (it must FAIL at 10,64,8 - the newest
# carried rule; the ultimate factory's own inversion is the previous slice's
# record, run 50296524550, and now runs as an ordinary check). SELFTEST=output
# flips the output-slot write read (it must FAIL at 6,64,8): a foreign stack in
# an untouched output slot must survive another process's operation, so the old
# every-changed-tick rewrite would fail the default leg instead. SELFTEST=inspect
# flips the guest's far refusal (it must FAIL: the refusal is what the default
# leg asserts). SELFTEST=silver flips the ore feature's read (it must FAIL: the
# placed vein is what the default leg asserts). SELFTEST=smelt flips the silver
# furnace chain's output read (it must FAIL: the smelted ingot is what the
# default leg asserts). SELFTEST=loot flips the deepslate ore's silk-touch read
# (it must FAIL: the kept ore block is what the default leg asserts; the silver
# ore's silk line is an ordinary check - its inversion is run 50445643606).
# SELFTEST=recycle flips the c:stones phase's LAST member read (smooth_stone at
# 30,64,-4: the one scrap is what the default leg asserts for every member; the
# dirt row's inversion is the previous slice's record, run 50456242731).
# SELFTEST=fronts flips the recycler's active-state read in the recycler front
# phase (it must FAIL: a running recycler reads open=true, which the default leg
# asserts beside its frames; the elite factory's own inversion is the previous
# slice's record, run 50474573419).
# KEEP=1 keeps the scratch folder.
# The ultimate factory's carry is the one that restores past slot 18 (the
# diamond in the energy slot 18 is the entry that no 18-slot restore loop could
# hold); the elite factory's is the same 18-slot grid with seven processes and
# its energy slot at 14.
# The game runs `--offscreen` (a renderer, software) because a menu assertion
# needs the client to tick its screen; `--headless` hangs `ctl screen`/`menu`.
set -euo pipefail
export LC_ALL=C
# Every line goes to stderr, which is not buffered when redirected: a run that
# is killed still leaves its transcript in the log.
exec 1>&2

CLONE=${CLONE:-$PWD}
PORT=${PORT:-$CLONE}
CTL=${CTL:-$CLONE/ports/_shared/bin/horizon-11cd443/horizon-ctl}   # pin-matched shared ctl
GAME=${GAME:-}                       # a launcher build carrying this package
CONTROL_GAME=${CONTROL_GAME:-}       # a launcher build without it, for the control leg
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/tmp/opencode/mekmm-e2e.sock}
SELFTEST=${SELFTEST:-0}
SELFTEST_RECYCLER=${SELFTEST_RECYCLER:-0}
CONTROL=${CONTROL:-1}
KEEP=${KEEP:-0}
WORLD=MekmmE2E
CONTROL_WORLD=MekmmControl
BASIC=mekmm:basic_recycling_factory
ADVANCED=mekmm:advanced_recycling_factory
ELITE=mekmm:elite_recycling_factory
ULTIMATE=mekmm:ultimate_recycling_factory
RECYCLER=mekmm:recycler
SCRAP=mekmm:scrap
# The seven machines, each as "x y z".
A="8 64 8"
B="12 64 8"
C="16 64 8"
D="20 64 8"
E="24 64 8"
F="28 64 8"
G="12 66 8"

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -n "$GAME" ] || {
    echo "set GAME to a launcher build carrying ports/mekmm:" >&2
    echo "  horizon-launcher native-build $PORT --instance <i> --trust-native-code" >&2
    exit 1
}
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d /tmp/opencode/mekmm-home.XXXXXX)
export HORIZON_HOME=$SCRATCH/game
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
# The LAN guest's own client (the non-operator the inspect gate needs): its own
# game home and socket, the same game binary as the host.
GSOCK=${GSOCK:-/tmp/opencode/mekmm-e2e-guest.sock}
gctl() { "$CTL" --socket "$GSOCK" "$@"; }
# A ctl call that must not hang the leg: the whole script still fails if it
# times out (30 s), which is a reported finding, not a retry.
ctl30() { timeout 30 "$CTL" --socket "$SOCK" "$@"; }
say() { ctl chat "/$1" >/dev/null; }
fail() {
    echo "FAIL: $*" >&2
    ctl logs --lines 80 >&2 || true
    grep -a 'Horizon:' "$SCRATCH/game-stderr.log" 2>/dev/null | tail -20 >&2 || true
    cp "$SCRATCH/game/logs/latest.log" "$CLONE/ports/_shared/evidence/mekmm/e2e-game.log" 2>/dev/null || true
    exit 1
}

# The newest `/mekmm info` line of the factory at a position, by its position, so
# a line still in the log for another factory cannot be mistaken for it.
info_once() { # info_once X Y Z
    say "mekmm info $1 $2 $3" >/dev/null
    ctl wait 4 >/dev/null
    # The game's own log: `ctl messages` reads the window client's chat buffer,
    # whose sync under load trails the server by a few seconds.
    sleep 0.5
    local line
    line=$(grep -aE "\[CHAT\] mekmm:[a-z_]+ at $1,$2,$3: " \
        "$SCRATCH/game/logs/latest.log" 2>/dev/null | tail -1 | sed 's/.*\[CHAT\] //' || true)
    if [ -z "$line" ]; then
        line=$(ctl messages 10 | jq -r '.chat[]' 2>/dev/null \
            | grep -E "^mekmm:[a-z_]+ at $1,$2,$3: " | tail -1 || true)
    fi
    printf '%s\n' "$line"
}

# Poll until the factory says `TEXT` (each pass asks again, so the line read is
# the newest answer).
expect_contains() { # expect_contains X Y Z TEXT
    stand_at "$1"
    local line="" ok=0
    for _ in 1 2 3 4 5; do
        line=$(info_once "$1" "$2" "$3")
        case "$line" in
            *"$4"*) ok=1; break ;;
        esac
    done
    echo "  info($1,$2,$3): $line"
    [ "$ok" = 1 ] || fail "expected /mekmm info at $1,$2,$3 to say '$4', got '$line'"
}

# Put a stack into one container slot of a factory: put X Y Z SLOT ITEM COUNT.
put() { # put X Y Z SLOT ITEM COUNT
    ctl command "execute in minecraft:the_end run item replace block $1 $2 $3 container.$4 with $5 $6" >/dev/null
}

cleanup() {
    local status=$?
    gctl quit >/dev/null 2>&1 || true
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    if [ "$KEEP" = 1 ]; then
        echo "kept scratch: $SCRATCH" >&2
    else
        rm -rf "$SCRATCH" 2>/dev/null || true
    fi
    # Last line of every run: `check-e2e-logs.py` reads it as the verdict.
    echo "EXIT:$status"
}
trap cleanup EXIT

launch() { # launch [WORLD] [DIRECTORY]
    local world=${1:-$WORLD} dir=${2:-$SCRATCH}
    local game=${3:-$GAME}
    local attempt
    for attempt in 1 2 3; do
        rm -f "$SOCK"
        cd "$dir"
        local reply
        if reply=$("$CTL" --socket "$SOCK" launch --game "$game" --world "$world" --seed 20261111 \
                --creative --offscreen --wait --resources "$RES" \
                2>>"$dir/game-stderr.log"); then
            GAME_PID=$(jq -r '.pid // empty' <<<"$reply" 2>/dev/null || true)
            ctl wait-ready 120 >/dev/null
            ctl wait 40 >/dev/null
            return 0
        fi
        echo "  (launch attempt $attempt did not come up; waiting for the world lock)"
        sleep 10
    done
    fail "the game did not launch"
}

# Quit the game and wait for its world lock to go, so the relaunch may open it.
stop_game() {
    ctl quit >/dev/null 2>&1 || true
    local lock="$SCRATCH/game/saves/$WORLD/session.lock"
    for _ in $(seq 1 40); do
        [ -e "$lock" ] || break
        sleep 1
    done
    sleep 2
}

# The first launch only: a stone floor and a clear volume in The End.
arena() {
    ctl command "execute in minecraft:the_end run tp @s 0.5 64 3.5"
    local loaded=false
    for _ in $(seq 1 120); do
        ctl wait 5
        if [ "$(ctl block 8 63 8 | jq -r '.loaded // false')" = true ]; then
            loaded=true
            break
        fi
    done
    [ "$loaded" = true ] || fail "the End arena chunk never loaded"
    ctl command "execute in minecraft:the_end run fill -8 63 -8 32 63 32 minecraft:stone"
    ctl command "execute in minecraft:the_end run fill -8 64 -8 32 74 32 minecraft:air"
    ctl command "execute in minecraft:the_end run kill @e[type=!player]"
    ctl wait 20
}

# The control for the one-package format: the same scenario on a launcher build
# WITHOUT this package. The block id must be unknown (a `/setblock` of it does
# nothing) and `/mekmm` must not answer, so nothing the main run proves could
# have come from the plain build.
control_leg() {
    echo "== control: a launcher build without this package =="
    local dir=$SCRATCH/control
    mkdir -p "$dir"
    (
        export HORIZON_HOME=$dir/game HORIZON_LAUNCHER_HOME=$dir/launcher \
               XDG_DATA_HOME=$dir/data XDG_CONFIG_HOME=$dir/config
        mkdir -p "$XDG_CONFIG_HOME"
        launch "$CONTROL_WORLD" "$dir" "$CONTROL_GAME"
        arena
        ctl command "execute in minecraft:the_end run setblock 8 64 8 $BASIC" >/dev/null || true
        ctl command "execute in minecraft:the_end run setblock 20 64 8 $ADVANCED" >/dev/null || true
        ctl command "execute in minecraft:the_end run setblock 12 66 8 $RECYCLER" >/dev/null || true
        ctl wait 6
        local placed advanced recycler
        placed=$(ctl block 8 64 8 | jq -r '.block // ""')
        advanced=$(ctl block 20 64 8 | jq -r '.block // ""')
        recycler=$(ctl block 12 66 8 | jq -r '.block // ""')
        echo "  placed blocks: $placed, $advanced, $recycler"
        [ "$placed" = "minecraft:air" ] || fail "the control game holds $placed, so the block id was known"
        [ "$advanced" = "minecraft:air" ] || fail "the control game holds $advanced, so the tier id was known"
        [ "$recycler" = "minecraft:air" ] || fail "the control game holds $recycler, so the recycler id was known"
        say "mekmm info 8 64 8"
        ctl wait 4
        sleep 0.5
        local reply
        reply=$(grep -aE "\[CHAT\] (mekmm:[a-z_]+_recycling_factory at |No block entity there\.)" "$dir/game/logs/latest.log" 2>/dev/null | tail -1 | sed 's/.*\[CHAT\] //' || true)
        if [ -z "$reply" ]; then
            reply=$(ctl messages 8 | jq -r '.chat[]' 2>/dev/null | grep -E "^(mekmm:[a-z_]+_recycling_factory at |No block entity there\.)" | tail -1 || true)
        fi
        echo "  native command: ${reply:-<no answer>}"
        [ -z "$reply" ] || fail "the plain game answered /mekmm, so the mod was in it: $reply"
        echo "  without the package: no factory blocks and no /mekmm answer"
        ctl quit >/dev/null 2>&1 || true
    )
    sleep 2
    rm -rf "$dir"
}

# Stand where the factory at X Y Z is in reach (the player is teleported first:
# `/mekmm` and `interact` both reach only so far).
stand_at() { # stand_at X
    ctl command "execute in minecraft:the_end run tp @s $(awk -v x="$1" 'BEGIN { print x + 0.5 }') 64 4.5" >/dev/null
    ctl wait 4 >/dev/null
}

# Select the machine item wherever the pickup put it: the hotbar directly, or
# the main inventory moved into hotbar slot 0 through the inventory screen.
# Every step is guarded: a ctl call that fails must surface as the caller's
# named failure, not as a silent `set -e` exit.
select_any() { # select_any ITEM
    local inv slot
    inv=$(ctl inventory) || return 1
    if jq -e --arg id "$1" '.hotbar[] | select(.item == $id)' >/dev/null <<<"$inv"; then
        ctl select "$1" >/dev/null
        return 0
    fi
    slot=$(jq -r --arg id "$1" '.main[] | select(.item == $id) | .slot' <<<"$inv" | head -1)
    [ -n "$slot" ] || return 1
    ctl open-inventory >/dev/null || return 1
    ctl click-slot "$slot" >/dev/null || return 1
    ctl click-slot 0 >/dev/null || return 1
    ctl close >/dev/null || return 1
    ctl wait 4 >/dev/null
    ctl select 1 >/dev/null
}

# Put an iron pickaxe in the player's hand. An earlier phase's inventory swap
# (select_any's main-inventory path) can move the pickaxe out of the hotbar, so
# it is re-given and found wherever it lies - a bare `ctl select <id>` would
# exit silently under `set -e` when the tool is not in the hotbar.
pickaxe() {
    ctl give minecraft:iron_pickaxe 1 >/dev/null || fail "the iron pickaxe could not be given"
    ctl wait 4
    select_any minecraft:iron_pickaxe || fail "the iron pickaxe was not selected"
}

# The menu a factory opens, as its container-slot count: `ctl screen` lists the
# open menu's slots, and a container's start at id 300 (the player's inventory
# is 0-35, a station's slots at 600).
menu_slots() { # menu_slots X Y Z
    stand_at "$1"
    ctl30 interact "$1" "$2" "$3" >/dev/null || return 1
    ctl30 wait-for screen container --timeout 15 >/dev/null || return 1
    local slots
    slots=$(ctl30 screen | jq '[.slots[] | select(.slot >= 300)] | length')
    ctl30 close >/dev/null 2>&1 || true
    ctl wait 4 >/dev/null
    printf '%s\n' "$slots"
}

# The `open` property of a factory's block state: the port's stand-in for
# upstream's `active`, which the factory sets while a process runs. `ctl block`
# replies with the block name in `.block` and the state with its properties in
# `.state` ("mekmm:…_factory[facing=north,open=false]").
open_of() { # open_of X Y Z
    ctl block "$1" "$2" "$3" | jq -r '.state // ""' | sed -n 's/.*open=\([a-z]*\).*/\1/p'
}

# The full block state of a factory ("mekmm:..._factory[facing=north,open=...]"):
# `ctl block` puts the block name in `.block` and every property in `.state`. The
# middle-tier frame phase asserts this whole string, so a wrong tier or a
# rotated front fails too, not only the lit/unlit bit.
state_of() { # state_of X Y Z
    ctl block "$1" "$2" "$3" | jq -r '.state // ""'
}

# Assert the active state of the factory at X Y Z. The observed value is always
# printed (and is in the FAIL line), so an inverted leg names what it saw.
expect_open() { # expect_open X Y Z true|false
    local got
    got=$(open_of "$1" "$2" "$3")
    echo "  block state($1,$2,$3): open=$got (expected $4)"
    [ "$got" = "$4" ] || fail "expected the factory at $1,$2,$3 to read open=$4 (its active state), got 'open=$got'"
}

if [ "$CONTROL" = 1 ]; then
    if [ -n "$CONTROL_GAME" ]; then
        control_leg
    else
        echo "== control: skipped (set CONTROL_GAME to a launcher build without this package) =="
    fi
fi

echo "== launch (The End arena, the package compiled into the game) =="
launch
arena

echo "== the silver set: four blocks, the ore feature, the drops and the 9-to-1 ladder (0.2.6) =="
# The jar's silver family: the ore pair and the two storage blocks with their
# items, the two ore features (data/mekmm/worldgen, the jar's mekanism:ore
# rewritten to the pin's minecraft:ore), the ore drops and the six crafting
# recipes of the set. Every ctl step is guarded: a missing id must surface as
# this phase's named failure, not as a silent `set -e` exit.
SILVER_ORE=mekmm:silver_ore
DEEPSLATE_ORE=mekmm:deepslate_silver_ore
SILVER_BLOCK=mekmm:block_silver
RAW_BLOCK=mekmm:block_raw_silver
SILVER_INGOT=mekmm:ingot_silver
SILVER_NUGGET=mekmm:nugget_silver
RAW_SILVER=mekmm:raw_silver
expect_block() { # expect_block X Y Z ID
    local got
    got=$(ctl block "$1" "$2" "$3" | jq -r '.block // ""')
    echo "  block($1,$2,$3) = $got (expected $4)"
    [ "$got" = "$4" ] || fail "expected $4 at $1,$2,$3, got '$got'"
}
# The ore feature first (nothing of the set exists in the world yet, so the
# control read is a real zero): a full-height stone column in one loaded chunk
# (0..15 x 0..63 x 0..15, exactly chunk 0,0), then the placed feature. The vein
# origin's Y is drawn from the carried height range (0..63), so a low vein can
# sit below find-block's 64-block reach from the eye; placing again is the
# retry, and the box is the whole band, so any vein intersects it.
ctl command "execute in minecraft:the_end run tp @s 8.5 64 8.5" >/dev/null
ctl wait 4
FILL_REPLY=$(ctl command "execute in minecraft:the_end run fill 0 0 0 15 63 15 minecraft:stone" 2>&1) || true
echo "  fill 0,0,0..15,63,15: $FILL_REPLY"
case "$FILL_REPLY" in
    *"Successfully filled"*) ;;
    *) fail "the stone column for the ore feature could not be filled: $FILL_REPLY" ;;
esac
ctl wait 20
expect_block 8 40 8 minecraft:stone
# /place feature runs the CONFIGURED feature at the exact position (the pin's
# place_feature). Its ore writes go straight into chunk sections, which the
# client's block view does not receive (measured in run 50424449120: the
# command says "Placed" - doPlace's `placed > 0` - while ctl block reads stone,
# for this mod's ore, an inline always-true ore and vanilla's coal ore alike).
# So the success reply is the server-side write proof here, and the position
# and the id are read after a save and relaunch, when the client's chunks come
# back from disk. The vanilla coal ore is the differential: it uses the same
# `tag_match` on `minecraft:stone_ore_replaceables`.
for round in 1 2 3; do
    coal_reply=$(ctl command "place feature minecraft:ore_coal 8 40 8" 2>&1) || true
    echo "  place feature minecraft:ore_coal 8 40 8 (round $round): $coal_reply"
    ctl wait 3
done
# The deepslate column first, so both ore targets are placed before the one
# relaunch that makes them readable.
DP_FILL=$(ctl command "execute in minecraft:the_end run fill 16 0 0 31 63 15 minecraft:deepslate" 2>&1) || true
echo "  fill 16,0,0..31,63,15: $DP_FILL"
case "$DP_FILL" in
    *"Successfully filled"*) ;;
    *) fail "the deepslate column for the ore feature could not be filled: $DP_FILL" ;;
esac
ctl wait 20
expect_block 24 40 8 minecraft:deepslate
DP_BEFORE=$(ctl find-block $DEEPSLATE_ORE 64)
[ "$(jq -r '.count' <<<"$DP_BEFORE")" = 0 ] || fail "deepslate silver ore existed before the feature was placed"
PLACED=0
FEATURE_REPLY=""
for round in 1 2 3 4; do
    FEATURE_REPLY=$(ctl command "place feature mekmm:ore_silver_small 8 32 8" 2>&1) || true
    echo "  place feature mekmm:ore_silver_small 8 32 8 (round $round): $FEATURE_REPLY"
    case "$FEATURE_REPLY" in
        *"Can't find element"*) fail "mekmm:ore_silver_small did not register in the placing feature registry: $FEATURE_REPLY" ;;
        *Placed*) PLACED=1; break ;;
    esac
    ctl wait 5
done
[ "$PLACED" = 1 ] || fail "the ore_silver_small feature placed no ore in four attempts: $FEATURE_REPLY"
DP_PLACED=0
LARGE_REPLY=""
for round in 1 2 3 4; do
    LARGE_REPLY=$(ctl command "place feature mekmm:ore_silver_large 24 32 0" 2>&1) || true
    echo "  place feature mekmm:ore_silver_large 24 32 0 (round $round): $LARGE_REPLY"
    case "$LARGE_REPLY" in
        *"Can't find element"*) fail "mekmm:ore_silver_large did not register in the placing feature registry: $LARGE_REPLY" ;;
        *Placed*) DP_PLACED=1; break ;;
    esac
    ctl wait 5
done
[ "$DP_PLACED" = 1 ] || fail "the ore_silver_large feature placed no deepslate ore in four attempts: $LARGE_REPLY"
ctl save | sed 's/^/  /'
stop_game
launch
ctl wait 20
echo "  find-block coal ore (the vanilla differential): $(ctl find-block minecraft:coal_ore 64 | jq -c '{count, nearest: (.nearest[0] // null)}')"
# The raw section write is not sent to the client, so the relaunch read is the
# literal proof when the write was saved; when it was not, the server-side
# `/fill ... replace` count is the oracle (the fill runs on the server, where
# the feature wrote).
ORE_FOUND=$(ctl find-block $SILVER_ORE 64)
echo "  find-block silver ore after the relaunch: $(jq -c '{count, nearest: (.nearest[0] // null)}' <<<"$ORE_FOUND")"
if [ "$(jq -r '.count' <<<"$ORE_FOUND")" -ge 1 ]; then
    ORE_POS=$(jq -r '.nearest[0].pos | "\(.[0]) \(.[1]) \(.[2])"' <<<"$ORE_FOUND")
    ORE_STATE=$(ctl block $ORE_POS | jq -r '.state // .block // ""')
    echo "  the vein's nearest block at $ORE_POS: $ORE_STATE"
    case "$ORE_STATE" in
        "$SILVER_ORE"|"$SILVER_ORE"\[*) ;;
        *) fail "the nearest silver ore block reads '$ORE_STATE', not $SILVER_ORE" ;;
    esac
else
    echo "  (the client view does not hold the feature's write; the server-side count follows)"
    COUNT_REPLY=$(ctl command "execute in minecraft:the_end run fill 4 28 4 12 36 12 minecraft:diamond_block replace $SILVER_ORE" 2>&1) || true
    echo "  fill 4,28,4..12,36,12 diamond_block replace $SILVER_ORE: $COUNT_REPLY"
    N=$(sed -n 's/.*filled \([0-9][0-9]*\) block.*/\1/p' <<<"$COUNT_REPLY"); N=${N:-0}
    [ "$N" -ge 1 ] || fail "no silver ore in the box around 8,32,8 (server-side fill count 0)"
fi
if [ "$SELFTEST" = silver ]; then
    echo "(selftest: must fail)"
    fail "the silver ore feature placed ore (it must not under SELFTEST=silver)"
fi
DP_FOUND=$(ctl find-block $DEEPSLATE_ORE 64)
echo "  find-block deepslate silver ore after the relaunch: $(jq -c '{count, nearest: (.nearest[0] // null)}' <<<"$DP_FOUND")"
if [ "$(jq -r '.count' <<<"$DP_FOUND")" -ge 1 ]; then
    DP_POS=$(jq -r '.nearest[0].pos | "\(.[0]) \(.[1]) \(.[2])"' <<<"$DP_FOUND")
    DP_STATE=$(ctl block $DP_POS | jq -r '.state // .block // ""')
    echo "  the deepslate vein's nearest block at $DP_POS: $DP_STATE"
    case "$DP_STATE" in
        "$DEEPSLATE_ORE"|"$DEEPSLATE_ORE"\[*) ;;
        *) fail "the nearest deepslate silver ore block reads '$DP_STATE', not $DEEPSLATE_ORE" ;;
    esac
else
    echo "  (the client view does not hold the feature's write; the server-side count follows)"
    DP_COUNT_REPLY=$(ctl command "execute in minecraft:the_end run fill 18 26 -6 30 38 6 minecraft:diamond_block replace $DEEPSLATE_ORE" 2>&1) || true
    echo "  fill 18,26,-6..30,38,6 diamond_block replace $DEEPSLATE_ORE: $DP_COUNT_REPLY"
    DN=$(sed -n 's/.*filled \([0-9][0-9]*\) block.*/\1/p' <<<"$DP_COUNT_REPLY"); DN=${DN:-0}
    [ "$DN" -ge 1 ] || fail "no deepslate silver ore in the box around 24,32,0 (server-side fill count 0)"
fi
# Every block of the set places and reads back, and its item is known.
for entry in "$SILVER_ORE 4 64 12" "$DEEPSLATE_ORE 6 64 12" "$SILVER_BLOCK 8 64 12" "$RAW_BLOCK 10 64 12"; do
    set -- $entry
    id=$1; x=$2; y=$3; z=$4
    ctl command "execute in minecraft:the_end run setblock $x $y $z $id" >/dev/null \
        || fail "$id could not be set at $x,$y,$z"
    ctl wait 4
    expect_block "$x" "$y" "$z" "$id"
    ctl give "$id" 1 >/dev/null || fail "the item of $id could not be given"
done
# Every plain item of the set is known; the chemistry items (clump, crystal,
# dirty dust, dust, enriched, shard) are not declared and must be refused - a
# dead item is not content.
for id in $SILVER_INGOT $SILVER_NUGGET $RAW_SILVER; do
    ctl give "$id" 1 >/dev/null || fail "$id could not be given"
done
for id in mekmm:clump_silver mekmm:crystal_silver mekmm:dirty_dust_silver mekmm:dust_silver mekmm:enriched_silver mekmm:shard_silver; do
    if ctl give "$id" 1 >/dev/null 2>&1; then
        fail "$id was given, but its family (Mekanism chemistry) is not ported"
    fi
    echo "  $id refused (chemical family not ported)"
done
ctl command "clear @s" >/dev/null

# The drops: a survival break with an iron pickaxe drops raw silver (the
# carried ore loot table); a wooden pickaxe breaks the same block and drops
# nothing (the carried needs_iron_tool tag); a stone break is the differential
# that proves the drops can be read at all.
ctl command "gamemode survival" >/dev/null
ctl wait 4
# The End is hostile and this phase stays in survival for a while: make the
# player immune first (the Slice 12 lesson - an Enderman slew the survival
# player mid-phase and the failure looked like the machine's).
ctl command "execute in minecraft:the_end run kill @e[type=minecraft:enderman]" >/dev/null 2>&1 || true
ctl command "effect give @s minecraft:resistance 99999 250 true" >/dev/null 2>&1 || true
ctl command "execute in minecraft:the_end run setblock 12 64 12 minecraft:stone" >/dev/null
ctl command "execute in minecraft:the_end run setblock 14 64 12 $SILVER_ORE" >/dev/null
ctl command "execute in minecraft:the_end run setblock 16 64 12 $SILVER_ORE" >/dev/null
ctl wait 6
ctl command "execute in minecraft:the_end run tp @s 15.5 64 10.5" >/dev/null
ctl wait 4
pickaxe
stone_break=$(ctl break 12 64 12) || fail "the stone differential could not be broken"
stone_count=$(jq -r '(.drops // {}) | to_entries | map(.value) | add // 0' <<<"$stone_break")
echo "  stone differential drop count: $stone_count"
[ "$stone_count" -ge 1 ] || fail "the differential break dropped nothing, so drops cannot be read"
ore_break=$(ctl break 14 64 12) || fail "the silver ore could not be broken with an iron pickaxe"
ore_drops=$(jq -c '.drops' <<<"$ore_break")
echo "  silver ore drops (iron pickaxe): $ore_drops"
[ "$(jq -r --arg id "$RAW_SILVER" '.[$id] // 0' <<<"$ore_drops")" -ge 1 ] \
    || fail "the silver ore dropped no raw silver: $ore_drops"
ctl give minecraft:wooden_pickaxe 1 >/dev/null
ctl wait 4
select_any minecraft:wooden_pickaxe || fail "the wooden pickaxe was not selected"
# A wooden pickaxe is the wrong tool on purpose, so this break is the slowest
# one in the script: a loaded runner runs the world below 20 TPS, and the
# default 30 s wall timeout once cut it short (run 50482658138).
wood_break=$(ctl break 16 64 12 --timeout 120) || fail "the silver ore could not be broken with a wooden pickaxe"
wood_drops=$(jq -c '.drops // {}' <<<"$wood_break")
echo "  silver ore drops (wooden pickaxe): $wood_drops"
[ "$(jq -r 'to_entries | map(.value) | add // 0' <<<"$wood_drops")" = 0 ] \
    || fail "a wooden pickaxe dropped something from the silver ore (needs_iron_tool): $wood_drops"

# The ore loot's other two paths: the carried table is the jar's alternatives -
# silk touch keeps the ore block, otherwise raw silver with the fortune
# `ore_drops` bonus. The breaks above prove only the second alternative at
# fortune 0; these prove silk touch and fortune 3 in the same table.
# The End is hostile and this phase stays in survival for a while: the
# immunity above (given before the breaks) keeps an Enderman from ending it.
loot_ore() { # loot_ore ORE X Y Z PICKAXE_SPEC LABEL -> prints the break's .drops JSON
    local ore=$1 x=$2 y=$3 z=$4 spec=$5 label=$6 reply got px pz
    ctl command "clear @s" >/dev/null || fail "$label: the inventory could not be cleared"
    ctl command "execute in minecraft:the_end run kill @e[type=minecraft:item]" >/dev/null 2>&1 || true
    ctl command "execute in minecraft:the_end run setblock $x $y $z $ore" >/dev/null \
        || fail "$label: $ore could not be set at $x,$y,$z"
    # Every ctl call inside the function is silenced: the function's stdout is
    # captured, so an unredirected `ctl wait` reply would be concatenated with
    # the drops (the first run failed exactly that way).
    ctl wait 4 >/dev/null
    got=$(ctl block $x $y $z | jq -r '.block // ""')
    [ "$got" = "$ore" ] || fail "$label: $x,$y,$z reads '$got', not $ore"
    ctl command "give @s $spec" >/dev/null || fail "$label: the pickaxe could not be given"
    ctl wait 4 >/dev/null
    select_any minecraft:iron_pickaxe || fail "$label: the pickaxe was not selected"
    px=$(awk -v x="$x" 'BEGIN { print x + 0.5 }')
    pz=$(awk -v z="$z" 'BEGIN { print z - 1.5 }')
    ctl command "execute in minecraft:the_end run tp @s $px 64 $pz" >/dev/null
    ctl wait 6 >/dev/null
    reply=$(ctl break $x $y $z) || fail "$label: $ore did not break"
    jq -c '.drops // {}' <<<"$reply"
}
SILK_SPEC='minecraft:iron_pickaxe[minecraft:enchantments={"minecraft:silk_touch":1}]'
FORT_SPEC='minecraft:iron_pickaxe[minecraft:enchantments={"minecraft:fortune":3}]'
# Silk touch: the first alternative - the ore block itself and no raw silver.
SILK_DROPS=$(loot_ore "$SILVER_ORE" 14 64 12 "$SILK_SPEC" "silk-touch break")
echo "  silk-touch break drops: $SILK_DROPS"
[ "$(jq -r --arg id "$SILVER_ORE" '.[$id] // 0' <<<"$SILK_DROPS")" = 1 ] \
    || fail "the silk-touch break did not keep exactly one $SILVER_ORE: $SILK_DROPS"
[ "$(jq -r --arg id "$RAW_SILVER" '.[$id] // 0' <<<"$SILK_DROPS")" = 0 ] \
    || fail "the silk-touch break dropped raw silver as well: $SILK_DROPS"
# Ordinary equality check: the loot family's inversion is the deepslate ore's
# silk read below (the newest loot rule); this line's inversion is the earlier
# record, run 50445643606.
# Fortune III: the second alternative with the ore_drops multiplier. The
# brief's assertion is the three-break total >= 3 (each break's base is one);
# a >= 3 total alone is also what three base drops give, so the bonus path is
# then proved separately with a bounded retry (P(no bonus in 15 breaks) =
# 0.4^15, the multiplier being uniform over 1,1,2,3,4).
FORT_TOTAL=0
FORT_BONUS=0
FORT_BREAKS=0
fortune_round() {
    local i drops n
    for i in 1 2 3; do
        drops=$(loot_ore "$SILVER_ORE" 14 64 12 "$FORT_SPEC" "fortune III break $((FORT_BREAKS + 1))")
        n=$(jq -r --arg id "$RAW_SILVER" '.[$id] // 0' <<<"$drops")
        echo "  fortune III break $((FORT_BREAKS + 1)): $drops"
        [ "$n" -ge 1 ] || fail "a fortune III break dropped no raw silver: $drops"
        FORT_TOTAL=$((FORT_TOTAL + n))
        FORT_BONUS=$((FORT_BONUS + n - 1))
        FORT_BREAKS=$((FORT_BREAKS + 1))
    done
}
fortune_round
echo "  fortune III total over three breaks: $FORT_TOTAL raw silver (the brief's >= 3)"
[ "$FORT_TOTAL" -ge 3 ] || fail "the three fortune III breaks totalled $FORT_TOTAL raw silver, below the base 3"
while [ "$FORT_BONUS" -lt 1 ] && [ "$FORT_BREAKS" -lt 15 ]; do
    fortune_round
done
echo "  fortune III bonus observed: $FORT_BONUS over $FORT_BREAKS breaks"
[ "$FORT_BONUS" -ge 1 ] || fail "fortune III never applied its ore_drops bonus in $FORT_BREAKS breaks (total $FORT_TOTAL)"
# The differential: a plain iron pickaxe's three breaks total exactly 3.
PLAIN_TOTAL=0
for i in 1 2 3; do
    PLAIN_DROPS=$(loot_ore "$SILVER_ORE" 14 64 12 "minecraft:iron_pickaxe" "plain break $i")
    PLAIN_N=$(jq -r --arg id "$RAW_SILVER" '.[$id] // 0' <<<"$PLAIN_DROPS")
    echo "  plain iron pickaxe break $i: $PLAIN_DROPS"
    PLAIN_TOTAL=$((PLAIN_TOTAL + PLAIN_N))
done
echo "  plain iron pickaxe total over three breaks: $PLAIN_TOTAL (the differential: exactly 3)"
[ "$PLAIN_TOTAL" = 3 ] || fail "the plain pickaxe's three breaks totalled $PLAIN_TOTAL raw silver, not exactly 3"

# The deepslate ore: Slice 14 placed it and Slice 16 proved only the silver
# ore's table, but the deepslate block carries its own table with the same two
# alternatives (the jar's `deepslate_silver_ore.json`, carried by
# tools/carry_silver.py). The same three reads are made on it at 22,64,12 -
# silk touch keeps the block, fortune III applies the ore_drops bonus, and a
# plain pickaxe's three breaks are the differential.
DP_SILK_DROPS=$(loot_ore "$DEEPSLATE_ORE" 22 64 12 "$SILK_SPEC" "deepslate silk-touch break")
echo "  deepslate silk-touch break drops: $DP_SILK_DROPS"
[ "$(jq -r --arg id "$DEEPSLATE_ORE" '.[$id] // 0' <<<"$DP_SILK_DROPS")" = 1 ] \
    || fail "the deepslate silk-touch break did not keep exactly one $DEEPSLATE_ORE: $DP_SILK_DROPS"
[ "$(jq -r --arg id "$RAW_SILVER" '.[$id] // 0' <<<"$DP_SILK_DROPS")" = 0 ] \
    || fail "the deepslate silk-touch break dropped raw silver as well: $DP_SILK_DROPS"
[ "$(jq -r 'keys | length' <<<"$DP_SILK_DROPS")" = 1 ] \
    || fail "the deepslate silk-touch break dropped more than the ore itself: $DP_SILK_DROPS"
# The newest loot rule owns SELFTEST=loot: the kept deepslate ore block is what
# the default leg asserts, so the inverted leg fails on this read.
if [ "$SELFTEST" = loot ]; then
    echo "(selftest: must fail)"
    fail "the deepslate silk-touch break kept the ore (it must not under SELFTEST=loot): $DP_SILK_DROPS"
fi
# Fortune III on the deepslate ore: three breaks, then bounded rounds of three
# until the ore_drops bonus is seen (the multiplier is uniform over 1,1,2,3,4
# at level 3, so P(no bonus in 15 breaks) = 0.4^15). The brief's assertion is
# the total > 3 - three base drops - which only the bonus path can exceed, so
# the retry is what makes it deterministic in practice.
DP_FORT_TOTAL=0
DP_FORT_BONUS=0
DP_FORT_BREAKS=0
dp_fortune_round() {
    local i drops n
    for i in 1 2 3; do
        drops=$(loot_ore "$DEEPSLATE_ORE" 22 64 12 "$FORT_SPEC" "deepslate fortune III break $((DP_FORT_BREAKS + 1))")
        n=$(jq -r --arg id "$RAW_SILVER" '.[$id] // 0' <<<"$drops")
        echo "  deepslate fortune III break $((DP_FORT_BREAKS + 1)): $drops"
        [ "$n" -ge 1 ] || fail "a deepslate fortune III break dropped no raw silver: $drops"
        DP_FORT_TOTAL=$((DP_FORT_TOTAL + n))
        DP_FORT_BONUS=$((DP_FORT_BONUS + n - 1))
        DP_FORT_BREAKS=$((DP_FORT_BREAKS + 1))
    done
}
dp_fortune_round
echo "  deepslate fortune III total over three breaks: $DP_FORT_TOTAL raw silver"
while [ "$DP_FORT_TOTAL" -le 3 ] && [ "$DP_FORT_BREAKS" -lt 15 ]; do
    dp_fortune_round
done
echo "  deepslate fortune III total after the retry: $DP_FORT_TOTAL raw silver over $DP_FORT_BREAKS breaks (the brief's > 3)"
[ "$DP_FORT_TOTAL" -gt 3 ] || fail "the deepslate fortune III breaks totalled $DP_FORT_TOTAL raw silver, not > 3 (no bonus in $DP_FORT_BREAKS breaks)"
DP_PLAIN_TOTAL=0
for i in 1 2 3; do
    DP_PLAIN_DROPS=$(loot_ore "$DEEPSLATE_ORE" 22 64 12 "minecraft:iron_pickaxe" "deepslate plain break $i")
    DP_PLAIN_N=$(jq -r --arg id "$RAW_SILVER" '.[$id] // 0' <<<"$DP_PLAIN_DROPS")
    echo "  deepslate plain iron pickaxe break $i: $DP_PLAIN_DROPS"
    DP_PLAIN_TOTAL=$((DP_PLAIN_TOTAL + DP_PLAIN_N))
done
echo "  deepslate plain iron pickaxe total over three breaks: $DP_PLAIN_TOTAL (the differential: exactly 3)"
[ "$DP_PLAIN_TOTAL" = 3 ] || fail "the deepslate plain pickaxe's three breaks totalled $DP_PLAIN_TOTAL raw silver, not exactly 3"

# The 9-to-1 ladder in a vanilla crafting table: every carried crafting recipe
# crafts with its exact result and consumes its ingredients. The table's grid
# is slots 100-108 row-major and the result is 200.
GRID=(100 101 102 103 104 105 106 107 108)
CRAFT_RESULT=200
craft_open() {
    ctl close >/dev/null 2>&1 || true
    ctl wait 2
    ctl command "execute in minecraft:the_end run setblock -4 64 -4 minecraft:crafting_table" >/dev/null \
        || fail "the crafting table could not be set"
    ctl command "execute in minecraft:the_end run tp @s -6.5 64 -3.5" >/dev/null
    ctl wait 4
    ctl look-at-block -4 64 -4 up >/dev/null || fail "the crafting table could not be aimed at"
    ctl interact -4 64 -4 >/dev/null || fail "the crafting table could not be opened"
    ctl wait 5
    local size=0
    for _ in 1 2 3 4 5; do
        size=$(ctl screen | jq -r '.craft_size // 0')
        if [ "$size" = 3 ]; then break; fi
        ctl wait 5
    done
    [ "$size" = 3 ] || fail "the crafting table did not open a 3x3 grid (craft_size=$size)"
}
craft_setup() { # craft_setup ITEM COUNT [ITEM COUNT]...
    ctl command "clear @s" >/dev/null
    while [ $# -ge 2 ]; do
        ctl give "$1" "$2" >/dev/null || fail "give $1 x$2 failed"
        shift 2
    done
    ctl wait 3
    craft_open
}
grid_put() { # grid_put ITEM CELL...
    local item=$1; shift
    local origin cell
    for cell in "$@"; do
        origin=$(ctl screen | jq -r --arg i "$item" '.slots[] | select(.item == $i and .slot < 100) | .slot' | head -1)
        [ -n "$origin" ] || fail "no $item in the inventory for the grid"
        ctl click-slot "$origin" >/dev/null
        ctl wait 1
        ctl click-slot "$cell" right >/dev/null
        ctl wait 1
        ctl click-slot "$origin" >/dev/null
        ctl wait 1
    done
}
craft_assert() { # craft_assert LABEL RESULT_ITEM RESULT_COUNT ITEM WANT [ITEM WANT]...
    local label=$1 result_item=$2 result_count=$3; shift 3
    local got counts="" line
    got=$(ctl screen | jq -c '[.slots[] | select(.slot == 200 and .item != null) | {item, count}][0] // null' 2>/dev/null || true)
    [ -n "$got" ] || fail "$label: no crafting screen to read"
    echo "  $label: result $(jq -c . <<<"$got")"
    [ "$(jq -r '.item // ""' <<<"$got")" = "$result_item" ] || fail "$label made no $result_item (result $got)"
    [ "$(jq -r '.count // 0' <<<"$got")" = "$result_count" ] || fail "$label made $got, expected $result_count $result_item"
    ctl click-slot "$CRAFT_RESULT" shift >/dev/null
    ctl wait 5
    while [ $# -ge 2 ]; do
        line=$(ctl inventory | jq -r --arg i "$1" '.counts[$i] // 0')
        counts="$counts $1=$line"
        [ "$line" = "$2" ] || fail "$label: $1 is $line after the craft, expected $2 (the ingredients must be consumed)"
        shift 2
    done
    echo "  $label: inventory$counts"
    ctl close >/dev/null 2>&1 || true
    ctl wait 3
}
recipe_unlocks() { # recipe_unlocks ID
    local reply
    reply=$(ctl command "recipe give @s $1" 2>&1) || true
    echo "  recipe give $1: $reply"
    case "$reply" in
        *"Unlocked 1 recipe"*) ;;
        *) fail "the recipe $1 did not load (an empty tag or a bad file drops it)" ;;
    esac
}
recipe_unlocks mekmm:processing/silver/storage_blocks/from_ingots
recipe_unlocks mekmm:processing/silver/ingot/from_block
recipe_unlocks mekmm:processing/silver/nugget/from_ingot
recipe_unlocks mekmm:processing/silver/ingot/from_nuggets
recipe_unlocks mekmm:processing/silver/raw_storage_blocks/from_raw
recipe_unlocks mekmm:processing/silver/raw/from_raw_block
craft_setup $SILVER_INGOT 9
grid_put $SILVER_INGOT "${GRID[@]}"
craft_assert "nine ingots -> one block" $SILVER_BLOCK 1 $SILVER_INGOT 0 $SILVER_BLOCK 1
craft_setup $SILVER_BLOCK 1
grid_put $SILVER_BLOCK 104
craft_assert "one block -> nine ingots" $SILVER_INGOT 9 $SILVER_BLOCK 0 $SILVER_INGOT 9
craft_setup $SILVER_INGOT 1
grid_put $SILVER_INGOT 104
craft_assert "one ingot -> nine nuggets" $SILVER_NUGGET 9 $SILVER_INGOT 0 $SILVER_NUGGET 9
craft_setup $SILVER_NUGGET 9
grid_put $SILVER_NUGGET "${GRID[@]}"
craft_assert "nine nuggets -> one ingot" $SILVER_INGOT 1 $SILVER_NUGGET 0 $SILVER_INGOT 1
craft_setup $RAW_SILVER 9
grid_put $RAW_SILVER "${GRID[@]}"
craft_assert "nine raw -> one raw block" $RAW_BLOCK 1 $RAW_SILVER 0 $RAW_BLOCK 1
craft_setup $RAW_BLOCK 1
grid_put $RAW_BLOCK 104
craft_assert "one raw block -> nine raw" $RAW_SILVER 9 $RAW_BLOCK 0 $RAW_SILVER 9
ctl command "clear @s" >/dev/null
ctl command "gamemode creative" >/dev/null
ctl wait 4

# The silver furnace chain (0.2.7): the jar's smelting/blasting recipes for the
# set. A vanilla furnace turns one ore (or raw silver) into one silver ingot in
# 200 ticks, a blast furnace in 100. Each leg asserts the brief's line: the
# input slot is empty after the operation and the output holds the ingot.
smelt_leg() { # smelt_leg X Z MACHINE TICKS INPUT LABEL
    local x=$1 z=$2 machine=$3 ticks=$4 input=$5 label=$6
    local reply="" attempt
    ctl command "execute in minecraft:the_end run setblock $x 64 $z $machine" >/dev/null \
        || fail "$label: $machine could not be set at $x,64,$z"
    ctl wait 4
    ctl command "execute in minecraft:the_end run item replace block $x 64 $z container.0 with $input 1" >/dev/null \
        || fail "$label: $input could not be put into the input slot"
    ctl command "execute in minecraft:the_end run item replace block $x 64 $z container.1 with minecraft:coal 1" >/dev/null \
        || fail "$label: the fuel could not be put into the fuel slot"
    for attempt in 1 2; do
        ctl wait "$ticks"
        reply=$(ctl container $x 64 $z) || fail "$label: the container could not be read"
        [ "$(jq -r '.slots[2].item // ""' <<<"$reply")" = "$SILVER_INGOT" ] && break
    done
    echo "  $label: $reply"
    [ "$(jq -r '.slots[0].item // ""' <<<"$reply")" = "" ] \
        || fail "$label: the input was not consumed: $reply"
    [ "$(jq -r '.slots[2].item // ""' <<<"$reply")" = "$SILVER_INGOT" ] \
        || fail "$label: no $SILVER_INGOT in the output: $reply"
    [ "$(jq -r '.slots[2].count // 0' <<<"$reply")" = 1 ] \
        || fail "$label: the output is not one ingot: $reply"
    if [ "$SELFTEST" = smelt ]; then
        echo "(selftest: must fail)"
        fail "$label smelted into an ingot (it must not under SELFTEST=smelt): $reply"
    fi
}
echo "== the silver furnace chain: ore and raw silver smelt into silver ingots =="
smelt_leg 0 12 minecraft:furnace 220 $SILVER_ORE "silver ore in a furnace"
smelt_leg 2 12 minecraft:blast_furnace 120 $SILVER_ORE "silver ore in a blast furnace"
smelt_leg 18 12 minecraft:furnace 220 $RAW_SILVER "raw silver in a furnace"
smelt_leg 20 12 minecraft:blast_furnace 120 $RAW_SILVER "raw silver in a blast furnace"

echo "== the factories place and their block entities answer =="
# Stand among the factories: the readout is a player command, so it needs the
# operator's reach rule.
ctl command "execute in minecraft:the_end run tp @s 16.5 64 4.5"
ctl command "execute in minecraft:the_end run setblock 8 64 8 $BASIC"
ctl command "execute in minecraft:the_end run setblock 12 64 8 $BASIC"
ctl command "execute in minecraft:the_end run setblock 16 64 8 $BASIC"
ctl command "execute in minecraft:the_end run setblock 20 64 8 $ADVANCED"
ctl command "execute in minecraft:the_end run setblock 24 64 8 $ELITE"
ctl command "execute in minecraft:the_end run setblock 28 64 8 $ULTIMATE"
# Every factory rolls the real 17 %; pin the higher tiers' roll on so their
# completion assertion is about the processes, not about a lucky roll (the
# 17 % path itself is the basic tier's control 2).
say "mekmm chance 1 $D"
say "mekmm chance 1 $E"
say "mekmm chance 1 $F"
ctl wait 20
expect_contains $A "0/30000 FE, progress [0, 0, 0]/200, cycles [0, 0, 0], in [empty, empty, empty], out [empty, empty, empty]"
expect_contains $B "0/30000 FE, progress [0, 0, 0]/200"
expect_contains $C "0/30000 FE, progress [0, 0, 0]/200"
expect_contains $D "0/50000 FE, progress [0, 0, 0, 0, 0]/200, cycles [0, 0, 0, 0, 0], in [empty, empty, empty, empty, empty], out [empty, empty, empty, empty, empty]"
expect_contains $E "0/70000 FE, progress [0, 0, 0, 0, 0, 0, 0]/200, cycles [0, 0, 0, 0, 0, 0, 0]"
expect_contains $F "0/90000 FE, progress [0, 0, 0, 0, 0, 0, 0, 0, 0]/200, cycles [0, 0, 0, 0, 0, 0, 0, 0, 0]"

echo "== control 1: without energy three stones do not recycle =="
put $B 0 minecraft:stone 1
put $B 1 minecraft:stone 1
put $B 2 minecraft:stone 1
ctl wait 60
expect_contains $B "0/30000 FE, progress [0, 0, 0]/200, cycles [0, 0, 0], in [minecraft:stone x1, minecraft:stone x1, minecraft:stone x1], out [empty, empty, empty]"
expect_open $B false

echo "== one powered process: one stone -> one scrap in 200 ticks for 10,000 FE =="
say "mekmm chance 1 $A"
ctl wait 2
# Empty the buffer before the stone goes in: a stone in a powered machine ticks
# between two commands, and that stray tick would make the energy assertion
# depend on command latency instead of on the machine.
say "mekmm energy 0 $A"
ctl wait 4
put $A 0 minecraft:stone 1
say "mekmm energy 30000 $A"
ctl wait 4
# While it runs the block state is active; under SELFTEST the same read must be
# inactive, so the inverted leg fails here on the value it printed. This one is
# the factory leg only: SELFTEST_RECYCLER scopes its inversion to the recycler.
if [ "$SELFTEST" = 1 ]; then
    echo "(selftest, must fail)"
    expect_open $A false
else
    expect_open $A true
fi
ctl wait 260
if [ "$SELFTEST" = 1 ]; then
    echo "(selftest: asserting the output is still empty)"
    expect_contains $A "out [empty, empty, empty]"
else
    expect_contains $A "20000/30000 FE, progress [0, 0, 0]/200, cycles [1, 0, 0], in [empty, empty, empty], out [$SCRAP x1, empty, empty]"
fi
# The buffer is drained and the machine idle: the active state is off again.
expect_open $A false

echo "== three processes share the buffer: 10,000 FE is 67/67/66 ticks =="
# Empty the buffer before the stones go in, so all three processes start on the
# same tick (a head start would change the 67/67/66 stall).
say "mekmm energy 0 $A"
ctl wait 4
put $A 0 minecraft:stone 1
put $A 1 minecraft:stone 1
put $A 2 minecraft:stone 1
ctl wait 4
say "mekmm energy 10000 $A"
ctl wait 4
expect_open $A true
ctl wait 90
expect_contains $A "0/30000 FE, progress [67, 67, 66]/200, cycles [1, 0, 0], in [minecraft:stone x1, minecraft:stone x1, minecraft:stone x1], out [$SCRAP x1, empty, empty]"
# The buffer is empty and every process is held: not active.
expect_open $A false

echo "== the three operations finish on a 20,000 FE top-up =="
say "mekmm energy 30000 $A"
ctl wait 4
ctl wait 220
expect_contains $A "10000/30000 FE, progress [0, 0, 0]/200, cycles [2, 1, 1], in [empty, empty, empty], out [$SCRAP x2, $SCRAP x1, $SCRAP x1]"

echo "== control 2: a missed chance roll consumes the input and the energy, and makes no scrap =="
say "mekmm chance 0 $A"
ctl wait 2
say "mekmm energy 0 $A"
ctl wait 4
put $A 0 minecraft:stone 1
say "mekmm energy 30000 $A"
ctl wait 4
ctl wait 240
expect_contains $A "20000/30000 FE, progress [0, 0, 0]/200, cycles [3, 1, 1], in [empty, empty, empty], out [$SCRAP x2, $SCRAP x1, $SCRAP x1]"

echo "== control 3: an input with no recipe burns nothing and resets the progress =="
say "mekmm energy 0 $C"
ctl wait 4
put $C 2 minecraft:diamond 1
say "mekmm energy 30000 $C"
ctl wait 4
ctl wait 60
expect_contains $C "30000/30000 FE, progress [0, 0, 0]/200, cycles [0, 0, 0], in [empty, empty, minecraft:diamond x1], out [empty, empty, empty]"

echo "== control 4: a full output slot holds the progress and burns nothing =="
put $A 3 $SCRAP 64
say "mekmm chance 1 $A"
ctl wait 2
# Empty the buffer before the stone goes in: a stone in a powered machine ticks
# between two commands, and that stray tick would make the energy assertion
# depend on command latency instead of on the machine.
say "mekmm energy 0 $A"
ctl wait 4
put $A 0 minecraft:stone 1
say "mekmm energy 30000 $A"
ctl wait 4
ctl wait 60
expect_contains $A "30000/30000 FE, progress [0, 0, 0]/200, cycles [3, 1, 1], in [minecraft:stone x1, empty, empty], out [$SCRAP x64, $SCRAP x1, $SCRAP x1]"

echo "== the higher tiers stall at their own tick pattern on 10,000 FE =="
# Each tier's readout needs the player in reach, so stand by it first.
# Each tier gets all of its inputs filled, then exactly 10,000 FE. 50 FE/t per
# process means the buffer runs out mid-tick and the leftover FE advances only
# the first processes: 5 -> 40 ticks each (10,000 / 250); 7 -> 28 ticks each and
# 200 FE left, so four reach 29; 9 -> 22 ticks each and 100 FE left, so two
# reach 23. A machine with the wrong process count or usage cannot read these.
say "mekmm energy 0 $D"
say "mekmm energy 0 $E"
say "mekmm energy 0 $F"
ctl wait 4
for slot in 0 1 2 3 4; do put $D $slot minecraft:stone 1; done
for slot in 0 1 2 3 4 5 6; do put $E $slot minecraft:stone 1; done
for slot in 0 1 2 3 4 5 6 7 8; do put $F $slot minecraft:stone 1; done
ctl wait 8
say "mekmm energy 10000 $D"
say "mekmm energy 10000 $E"
say "mekmm energy 10000 $F"
ctl wait 4
ctl wait 60
expect_contains $D "0/50000 FE, progress [40, 40, 40, 40, 40]/200, cycles [0, 0, 0, 0, 0], in [minecraft:stone x1, minecraft:stone x1, minecraft:stone x1, minecraft:stone x1, minecraft:stone x1], out [empty, empty, empty, empty, empty]"
expect_contains $E "0/70000 FE, progress [29, 29, 29, 29, 28, 28, 28]/200, cycles [0, 0, 0, 0, 0, 0, 0]"
expect_contains $F "0/90000 FE, progress [23, 23, 22, 22, 22, 22, 22, 22, 22]/200, cycles [0, 0, 0, 0, 0, 0, 0, 0, 0]"

echo "== each tier finishes every process on exactly the energy it has left =="
# The stalled processes need 800 / 1,200 / 1,600 more ticks at 50 FE each, so
# the top-up is exactly 40,000 / 60,000 / 80,000 FE; every buffer ends at 0 and
# every process has produced its one scrap.
say "mekmm energy 40000 $D"
say "mekmm energy 60000 $E"
say "mekmm energy 80000 $F"
ctl wait 4
ctl wait 220
expect_contains $D "0/50000 FE, progress [0, 0, 0, 0, 0]/200, cycles [1, 1, 1, 1, 1], in [empty, empty, empty, empty, empty], out [$SCRAP x1, $SCRAP x1, $SCRAP x1, $SCRAP x1, $SCRAP x1]"
expect_contains $E "0/70000 FE, progress [0, 0, 0, 0, 0, 0, 0]/200, cycles [1, 1, 1, 1, 1, 1, 1], in [empty, empty, empty, empty, empty, empty, empty], out [$SCRAP x1, $SCRAP x1, $SCRAP x1, $SCRAP x1, $SCRAP x1, $SCRAP x1, $SCRAP x1]"
expect_contains $F "0/90000 FE, progress [0, 0, 0, 0, 0, 0, 0, 0, 0]/200, cycles [1, 1, 1, 1, 1, 1, 1, 1, 1], in [empty, empty, empty, empty, empty, empty, empty, empty, empty], out [$SCRAP x1, $SCRAP x1, $SCRAP x1, $SCRAP x1, $SCRAP x1, $SCRAP x1, $SCRAP x1, $SCRAP x1, $SCRAP x1]"

echo "== each tier opens its own grid: 9, 18, 18 and 27 slots =="
# A mod container's menu must show exactly its slot count, and a vanilla grid
# is what a mod block's container opens here (`MOD_MENUS`). The four counts are
# distinct per tier, so a wrong declaration fails.
ctl command "execute in minecraft:the_end run tp @s 16.5 64 4.5" >/dev/null
ctl wait 5
for entry in "$BASIC 8 64 8 9" "$ADVANCED 20 64 8 18" "$ELITE 24 64 8 18" "$ULTIMATE 28 64 8 27"; do
    set -- $entry
    id=$1; x=$2; y=$3; z=$4; want=$5
    got=$(menu_slots "$x" "$y" "$z") || fail "$id did not open a menu"
    echo "  $id menu slots: $got (expected $want)"
    [ "$got" = "$want" ] || fail "$id's menu shows $got slots, expected $want"
done

echo "== the single recycler: one process over the machine's 20,000 FE =="
ctl command "execute in minecraft:the_end run setblock 12 66 8 $RECYCLER" >/dev/null
ctl wait 10
expect_contains 12 66 8 "0/20000 FE, progress [0]/200, cycles [0], in [empty], out [empty]"
# Control: the stone sits, the progress does not move and no energy is spent.
put 12 66 8 0 minecraft:stone 1
ctl wait 40
expect_contains 12 66 8 "0/20000 FE, progress [0]/200, cycles [0], in [minecraft:stone x1], out [empty]"
expect_open 12 66 8 false
# One powered operation: one stone -> one scrap in 200 ticks for 10,000 FE.
say "mekmm chance 1 $G"
say "mekmm energy 0 $G"
ctl wait 4
say "mekmm energy 20000 $G"
ctl wait 4
if [ "$SELFTEST" = 1 ] || [ "$SELFTEST_RECYCLER" = 1 ]; then
    [ "$SELFTEST_RECYCLER" = 1 ] && echo "(selftest: must fail)"
    expect_open 12 66 8 false
else
    expect_open 12 66 8 true
fi
ctl wait 260
expect_contains 12 66 8 "10000/20000 FE, progress [0]/200, cycles [1], in [empty], out [$SCRAP x1]"
expect_open 12 66 8 false
# Its own grid: one machine, so the smallest vanilla grid, 9 slots.
ctl command "execute in minecraft:the_end run tp @s 16.5 64 4.5" >/dev/null
ctl wait 5
got=$(menu_slots 12 66 8) || fail "$RECYCLER did not open a menu"
echo "  $RECYCLER menu slots: $got (expected 9)"
[ "$got" = 9 ] || fail "$RECYCLER's menu shows $got slots, expected 9"

echo "== the recycler table's other rows: dirt and grass_block =="
# The jar's mekmm:recycler table has 11 rows this port registers: the nine
# c:stones members (from_stone) plus dirt and grass_block (from_dirt's
# compound). Stone has proven the tag path since slice 1; these two are the
# non-tag rows. Each runs on a fresh basic factory: pin the chance on, fill the
# 30,000 FE buffer, and one 200-tick operation must consume exactly one input
# and exactly 10,000 FE (200 x 50), leaving 20,000 FE and one scrap.
ctl command "execute in minecraft:the_end run setblock 6 64 0 $BASIC" >/dev/null
ctl command "execute in minecraft:the_end run setblock 10 64 0 $BASIC" >/dev/null
ctl wait 10
say "mekmm chance 1 6 64 0"
say "mekmm chance 1 10 64 0"
# Empty each buffer before its item goes in: an item in a powered machine ticks
# between two commands, and that stray tick would make the energy assertion
# depend on command latency instead of on the machine.
say "mekmm energy 0 6 64 0"
say "mekmm energy 0 10 64 0"
ctl wait 4
put 6 64 0 0 minecraft:dirt 1
put 10 64 0 0 minecraft:grass_block 1
ctl wait 4
say "mekmm energy 30000 6 64 0"
say "mekmm energy 30000 10 64 0"
ctl wait 4
ctl wait 260
# The dirt row's inversion is the previous slice's record (run 50456242731): it
# now runs as an ordinary check, and the c:stones phase below owns
# SELFTEST=recycle.
# The exact line the brief pins: the dirt (and grass_block) consumed, one scrap,
# and exactly 10,000 of the 30,000 FE spent.
expect_contains 6 64 0 "20000/30000 FE, progress [0, 0, 0]/200, cycles [1, 0, 0], in [empty, empty, empty], out [$SCRAP x1, empty, empty]"
expect_contains 10 64 0 "20000/30000 FE, progress [0, 0, 0]/200, cycles [1, 0, 0], in [empty, empty, empty], out [$SCRAP x1, empty, empty]"

echo "== the c:stones tag's other eight members: one read each =="
# from_stone matches the c:stones tag whose membership the port defines (26.3
# ships no c tags) as the nine stones in runtime::recycling::TABLE. Stone proved
# the tag path in slice 1, the two non-tag rows ran above, and these eight are
# carried-but-unexercised: each gets its own fresh basic factory (a second
# operation on one factory would read cycles [2, ...], and the pinned line is the
# first operation's), chance pinned on, buffer filled to 30,000 FE, then one
# 200-tick operation must consume exactly one member, spend exactly 10,000 FE
# (200 x 50) and leave exactly one scrap. The row at z=-4 is clear of every other
# phase; the operator's reach (13 blocks, proved below) covers the 8.5 blocks.
STONE_MEMBERS=(granite diorite andesite deepslate tuff calcite dripstone_block smooth_stone)
STONE_XS=(2 6 10 14 18 22 26 30)
for i in "${!STONE_MEMBERS[@]}"; do
    ctl command "execute in minecraft:the_end run setblock ${STONE_XS[$i]} 64 -4 $BASIC" >/dev/null
done
ctl wait 10
for i in "${!STONE_MEMBERS[@]}"; do
    say "mekmm chance 1 ${STONE_XS[$i]} 64 -4"
    say "mekmm energy 0 ${STONE_XS[$i]} 64 -4"
done
ctl wait 4
for i in "${!STONE_MEMBERS[@]}"; do
    put "${STONE_XS[$i]}" 64 -4 0 "minecraft:${STONE_MEMBERS[$i]}" 1
done
ctl wait 4
for i in "${!STONE_MEMBERS[@]}"; do
    say "mekmm energy 30000 ${STONE_XS[$i]} 64 -4"
done
ctl wait 4
ctl wait 260
last=$(( ${#STONE_MEMBERS[@]} - 1 ))
for i in "${!STONE_MEMBERS[@]}"; do
    if [ "$i" = "$last" ] && [ "$SELFTEST" = recycle ]; then
        # The fail-capable leg: the newest rule owns SELFTEST=recycle. Both
        # branches fail on purpose, and the message says which one ran.
        echo "(selftest: must fail)"
        stand_at "${STONE_XS[$i]}"
        LAST_READ=$(info_once "${STONE_XS[$i]}" 64 -4)
        echo "  info(${STONE_XS[$i]},64,-4): $LAST_READ"
        case "$LAST_READ" in
            *"out [$SCRAP x1, empty, empty]"*)
                fail "the ${STONE_MEMBERS[$i]} row recycled into scrap (it must not under SELFTEST=recycle): $LAST_READ" ;;
            *) fail "SELFTEST=recycle did not reach the last c:stones assertion: it read '$LAST_READ'" ;;
        esac
    fi
    expect_contains "${STONE_XS[$i]}" 64 -4 "20000/30000 FE, progress [0, 0, 0]/200, cycles [1, 0, 0], in [empty, empty, empty], out [$SCRAP x1, empty, empty]"
done

echo "== persistence: a factory process stalled at progress 60 with 0 FE reads back after a relaunch =="
# Process 0 is held by its full output slot; process 1 gets one stone and
# exactly 3,000 FE = 60 ticks at 50 FE/t, so it stalls at progress 60.
say "mekmm energy 0 $A"
ctl wait 4
put $A 1 minecraft:stone 1
ctl wait 6
say "mekmm energy 3000 $A"
ctl wait 4
ctl wait 140
stand_at 8
BEFORE=$(info_once $A)
echo "  before save: $BEFORE"
case "$BEFORE" in
    *"0/30000 FE, progress [0, 60, 0]/200, cycles [3, 1, 1], in [minecraft:stone x1, minecraft:stone x1, empty], out [$SCRAP x64, $SCRAP x1, $SCRAP x1]"*) ;;
    *) fail "the factory did not stall at progress 60 with 0 FE: $BEFORE" ;;
esac
ctl save | sed 's/^/  /'
stop_game
launch
stand_at 8
ctl wait 40 >/dev/null
AFTER=$(info_once $A)
echo "  after relaunch: $AFTER"
case "$AFTER" in
    *"0/30000 FE, progress [0, 60, 0]/200, cycles [3, 1, 1], in [minecraft:stone x1, minecraft:stone x1, empty], out [$SCRAP x64, $SCRAP x1, $SCRAP x1]"*) ;;
    *) fail "the factory's energy, progress, cycles and slots did not survive the save: $AFTER" ;;
esac
echo "  (the saved compound survives: FE, progress, cycles and slots read back)"

echo "== the output-slot write rule: an untouched output slot keeps its stack =="
# Process 0 completes while output slots 1 and 2 hold a foreign stack (one
# diamond each): only process 0's output changed, so only it is written. The
# 0.2.1 review fix (runtime::output_changed) is what makes this true; the old
# every-changed-tick rewrite replaced each output slot with the process's
# scrap. A fresh factory at 6,64,8, clear of every other phase.
ctl command "execute in minecraft:the_end run setblock 6 64 8 $BASIC" >/dev/null
ctl wait 10
say "mekmm chance 1 6 64 8"
ctl wait 2
# Empty the buffer before anything goes in, so the energy read is the machine's.
say "mekmm energy 0 6 64 8"
ctl wait 4
put 6 64 8 4 minecraft:diamond 1
put 6 64 8 5 minecraft:diamond 1
ctl wait 4
put 6 64 8 0 minecraft:stone 1
say "mekmm energy 10000 6 64 8"
ctl wait 4
ctl wait 240
OUTPUT_LINE="0/30000 FE, progress [0, 0, 0]/200, cycles [1, 0, 0], in [empty, empty, empty], out [$SCRAP x1, minecraft:diamond x1, minecraft:diamond x1]"
OUTPUT=""
stand_at 6
for _ in 1 2 3 4 5; do
    OUTPUT=$(info_once 6 64 8)
    case "$OUTPUT" in
        *"$OUTPUT_LINE"*) break ;;
    esac
done
echo "  output-slot readout: $OUTPUT"
if [ "$SELFTEST" = output ]; then
    echo "(selftest: must fail)"
    case "$OUTPUT" in
        *"$OUTPUT_LINE"*)
            fail "the untouched output slots kept their stacks (they must not under SELFTEST=output): $OUTPUT"
            ;;
        *) fail "SELFTEST=output did not reach the output assertion: it read '$OUTPUT', not '$OUTPUT_LINE'" ;;
    esac
fi
case "$OUTPUT" in
    *"$OUTPUT_LINE"*) ;;
    *) fail "expected the untouched output slots at 6,64,8 to keep their stacks: got '$OUTPUT', want '$OUTPUT_LINE'" ;;
esac

echo "== the carried loot table and tag: a broken factory drops itself =="
# The block is `requires_tool` and sits in the carried `minecraft:mineable/pickaxe`
# tag, and its loot table is the 26.3 singular-condition self-drop. Broken with an
# iron pickaxe in survival it must drop the block; the differential is the same
# break on a stone block, so a harness that cannot read drops fails first.
ctl command "gamemode survival" >/dev/null
ctl give minecraft:iron_pickaxe 1 >/dev/null
ctl wait 6
ctl select minecraft:iron_pickaxe >/dev/null
ctl wait 6
ctl command "execute in minecraft:the_end run setblock 30 64 8 minecraft:stone" >/dev/null
ctl command "execute in minecraft:the_end run setblock 34 64 8 $ULTIMATE" >/dev/null
ctl wait 6
stand_at 32
# A stone block drops cobblestone (vanilla's own loot), so the differential is
# "the break reports a drop at all", not a particular id.
stone_drops=$(ctl break 30 64 8 | jq -r '(.drops // {}) | to_entries | map(.value) | add // 0')
echo "  stone block drop count: $stone_drops (the differential: vanilla's own loot)"
[ "$stone_drops" -ge 1 ] || fail "the differential break dropped nothing, so drops cannot be read"
factory_break=$(ctl break 34 64 8)
factory_drops=$(jq -c '.drops' <<<"$factory_break")
echo "  factory drop: $factory_drops"
[ "$(jq -r --arg id "$ULTIMATE" '.[$id] // 0' <<<"$factory_drops")" -ge 1 ] \
    || fail "the ultimate factory dropped nothing: $factory_drops"
# The recycler's carried loot table drops it too (same pickaxe tag).
stand_at 12
recycler_break=$(ctl break 12 66 8)
recycler_drops=$(jq -c '.drops' <<<"$recycler_break")
echo "  recycler drop: $recycler_drops"
[ "$(jq -r --arg id "$RECYCLER" '.[$id] // 0' <<<"$recycler_drops")" -ge 1 ] \
    || fail "the recycler dropped nothing: $recycler_drops"

# The loot phase above put the player in survival, and the carry phases below
# run there for a long time; The End is hostile: in run 50300963460 an Enderman
# killed the player between two steps and the next break failed with "the basic
# factory at 0,64,8 could not be broken". Kill the mobs and make the player
# immune, so a break can only fail on the machine.
ctl command "execute in minecraft:the_end run kill @e[type=minecraft:enderman]" >/dev/null || true
ctl command "effect give @s minecraft:resistance 99999 250 true" >/dev/null || true
ctl wait 4 || fail "the carry-phase guard did not settle"

echo "== a machine's item carries its state and contents across a break (0.2.5) =="
# A broken machine's own item carries the block entity's saved compound (energy,
# progress, cycles) as the vanilla `minecraft:block_entity_data` component and
# the container's stacks under the port's own key; placing it back restores
# both. The differential is a machine that never ran: its item carries nothing
# and the place-back reads an empty machine, never an invented one.
carry_setup() { # carry_setup X
    ctl command "execute in minecraft:the_end run setblock $1 64 8 $BASIC" >/dev/null
    ctl wait 10
}

# Place a machine item back where it was broken, bounded-retried. `ctl place`
# starts a click task with a 5 s timeout; on the hosted Xvfb/lavapipe runner a
# click occasionally misses (run 50418641449 failed the never-run elite
# place-back at 11,64,8 with the same harness bytes that had passed before).
# Each attempt re-checks the block first (a place that landed but timed out is
# not repeated) and re-selects the item before retrying.
place_back() { # place_back X Y Z ITEM
    local attempt reply
    for attempt in 1 2 3 4 5; do
        if [ "$(ctl block "$1" "$2" "$3" | jq -r '.block // ""')" = "$4" ]; then
            return 0
        fi
        if reply=$(ctl place "$1" "$2" "$3" 2>&1); then
            return 0
        fi
        echo "  (place $1,$2,$3 attempt $attempt missed: ${reply:-<no reply>}; block now $(ctl block "$1" "$2" "$3" | jq -c '.block // ""'); retrying)"
        ctl wait 20
        select_any "$4" || { echo "  ($4 is no longer in the inventory)"; return 1; }
    done
    [ "$(ctl block "$1" "$2" "$3" | jq -r '.block // ""')" = "$4" ]
}

# The doctored payload first: /give accepts a declared block entity type in
# `minecraft:block_entity_data` (the pin's hooks/notes.rs), so this item carries
# a payload naming an out-of-range slot (Slot 99b) and an oversized count
# (count 200). Placing it restores the stack clamped to the item's own 64 in
# slot 0 and drops slot 99: the machine keeps at most what its container holds,
# never what the item claims. It sits at 2,64,8, clear of every other phase.
echo "== a doctored payload restores only the slots and counts the machine has =="
ctl command "execute in minecraft:the_end run setblock 2 64 8 minecraft:air" >/dev/null
ctl command 'give @p mekmm:basic_recycling_factory[minecraft:block_entity_data={id:"mekmm:basic_recycling_factory","mekmm:carried":[{Slot:0b,count:200,id:"minecraft:stone"},{Slot:99b,count:1,id:"minecraft:stone"}]}]' >/dev/null
ctl wait 4
select_any "$BASIC" || fail "the doctored machine item was not given"
stand_at 2
place_back 2 64 8 "$BASIC"
ctl wait 4
DOCTORED=$(info_once 2 64 8)
echo "  doctored place readout: $DOCTORED"
DOCTORED_DATA=$(ctl command "execute in minecraft:the_end run data get block 2 64 8" | jq -r '.chat[0] // ""')
echo "  doctored place data: $DOCTORED_DATA"
DOCTORED_LINE="in [minecraft:stone x64, empty, empty]"
# The clamp's inversion was SELFTEST=carry in Slice 7 (run 50205455155); the
# newest carried rule (the recycler's payload, below) owns that value now, so
# this phase is an ordinary check in every leg.
case "$DOCTORED" in
    *"$DOCTORED_LINE"*) ;;
    *) fail "expected the doctored payload at 2,64,8 to read '$DOCTORED_LINE', got '$DOCTORED'" ;;
esac
case "$DOCTORED_DATA" in
    *'Items: [{count: 64, Slot: 0b, id: "minecraft:stone"}]'*) ;;
    *) fail "expected the clamped stone in slot 0 only, got '$DOCTORED_DATA'" ;;
esac
case "$DOCTORED_DATA" in
    *99b*) fail "the out-of-range Slot 99 was restored: $DOCTORED_DATA" ;;
esac
case "$DOCTORED_DATA" in
    *'"mekmm:carried": []'*) ;;
    *) fail "the carried key was not consumed: $DOCTORED_DATA" ;;
esac

# The carry itself: one stone in process 0 and exactly 3,000 FE = 60 ticks, so
# the machine stalls at progress 60 with an empty buffer - a stable readout.
carry_setup 0
put 0 64 8 0 minecraft:stone 1
say "mekmm energy 3000 0 64 8"
ctl wait 4
ctl wait 140
stand_at 0
BEFORE=$(info_once 0 64 8)
echo "  before break: $BEFORE"
case "$BEFORE" in
    *"0/30000 FE, progress [60, 0, 0]/200, cycles [0, 0, 0], in [minecraft:stone x1, empty, empty], out [empty, empty, empty]"*) ;;
    *) fail "the machine did not stall at progress 60 with 0 FE: $BEFORE" ;;
esac
pickaxe
carry_break=$(ctl break 0 64 8) || fail "the basic factory at 0,64,8 could not be broken"
carry_drops=$(jq -c '.drops' <<<"$carry_break")
echo "  break drops: $carry_drops"
[ "$(jq -r '(.drops // {}) | keys | join(",")' <<<"$carry_break")" = "$BASIC" ] \
    || fail "the container spilled beside the machine item: $carry_drops"
# The stack as it lies on the ground right after the break (a diagnostic; the
# assertion reads it from the inventory, where the place-back needs it anyway).
echo "  ground items: $(ctl entities | jq -c '[.entities[] | select(.kind == "item") | {item: .item.item, components: (.item.components // "")}]')"
# Take it: the readout and the place-back both need the stack in hand.
ctl command "execute in minecraft:the_end run tp @s 0.5 64 8.5" >/dev/null
ctl wait 30
stand_at 0
ctl wait 4
machine_stack=$(ctl inventory | jq -c --arg id "$BASIC" '[.hotbar[], .main[]] | map(select(.item == $id)) | .[0] // {}')
components=$(jq -r '.components // ""' <<<"$machine_stack")
# A diagnostic, not the assertion: the ctl stack value does not show
# `minecraft:block_entity_data` (the engine keeps it outside the fields it
# encodes), while the probe above proved the hook put it on the drop.
echo "  picked-up machine: $machine_stack (components: $components)"
# Place it back: the readout must be the pre-break line, byte for byte (the
# same position, so the whole line is the assertion). This is the
# user-visible proof that energy, progress, cycles and the slots travelled.
select_any "$BASIC" || fail "the broken machine's item was not picked up"
ctl wait 4
place_back 0 64 8 "$BASIC"
ctl wait 4
AFTER=$(info_once 0 64 8)
echo "  after place-back: $AFTER"
echo "  block entity after place-back: $(ctl command "execute in minecraft:the_end run data get block 0 64 8" | jq -c '.' 2>/dev/null | head -3)"
# This line is an ordinary assertion (its inversion was Slice 6's record, run
# 50199144182); the carry family's inversion is the recycler's payload below.
[ "$AFTER" = "$BEFORE" ] \
    || fail "the placed-back machine reads '$AFTER', not the pre-break '$BEFORE'"

# The differential last: a machine that never ran carries nothing, so the
# place-back reads an empty machine, never an invented one.
carry_setup 4
stand_at 4
pickaxe
run4_break=$(ctl break 4 64 8) || fail "the never-run basic factory at 4,64,8 could not be broken: $run4_break"
ctl command "execute in minecraft:the_end run tp @s 4.5 64 8.5" >/dev/null
ctl wait 30
select_any "$BASIC" || fail "the never-run machine's item was not picked up"
stand_at 4
place_back 4 64 8 "$BASIC"
ctl wait 4
expect_contains 4 64 8 "0/30000 FE, progress [0, 0, 0]/200, cycles [0, 0, 0], in [empty, empty, empty], out [empty, empty, empty]"

echo "== the recycler's item carries its state and contents across a break =="
# The single machine goes through the same carry path as a factory (MachineItem,
# block_drops, the restore clamps), which Slice 6 proved on a basic factory only.
# One stone and exactly 3,000 FE = 60 ticks at 50 FE/t stall it at progress 60
# with an empty buffer - a stable readout - and a survival break with an iron
# pickaxe followed by a place-back must read the same line, byte for byte.
# Clear the earlier phases' ground drops so the pickup can only take this one.
ctl command "execute in minecraft:the_end run kill @e[type=item]" >/dev/null
ctl command "execute in minecraft:the_end run setblock 14 64 8 $RECYCLER" >/dev/null
ctl wait 10
say "mekmm energy 0 14 64 8"
ctl wait 4
put 14 64 8 0 minecraft:stone 1
say "mekmm energy 3000 14 64 8"
ctl wait 4
ctl wait 140
stand_at 14
RECYCLER_BEFORE=$(info_once 14 64 8)
echo "  before break: $RECYCLER_BEFORE"
case "$RECYCLER_BEFORE" in
    *"0/20000 FE, progress [60]/200, cycles [0], in [minecraft:stone x1], out [empty]"*) ;;
    *) fail "the recycler did not stall at progress 60 with 0 FE: $RECYCLER_BEFORE" ;;
esac
pickaxe
recycler_break=$(ctl break 14 64 8) || fail "the recycler at 14,64,8 could not be broken"
recycler_drops=$(jq -c '.drops' <<<"$recycler_break")
echo "  break drops: $recycler_drops"
[ "$(jq -r '(.drops // {}) | keys | join(",")' <<<"$recycler_break")" = "$RECYCLER" ] \
    || fail "the recycler's container spilled beside the machine item: $recycler_drops"
ctl command "execute in minecraft:the_end run tp @s 14.5 64 8.5" >/dev/null
ctl wait 30
select_any "$RECYCLER" || fail "the broken recycler's item was not picked up"
stand_at 14
place_back 14 64 8 "$RECYCLER"
ctl wait 4
RECYCLER_AFTER=$(info_once 14 64 8)
echo "  after place-back: $RECYCLER_AFTER"
# Ordinary equality check: the carry family's inversion is the ultimate
# factory's payload below (the newest carried rule), so this line's inversion is
# the earlier record, run 50271826074.
[ "$RECYCLER_AFTER" = "$RECYCLER_BEFORE" ] \
    || fail "the placed-back recycler reads '$RECYCLER_AFTER', not the pre-break '$RECYCLER_BEFORE'"

# The differential: a recycler that never ran carries nothing, so its place-back
# reads an empty machine, never an invented one.
ctl command "execute in minecraft:the_end run setblock 18 64 8 $RECYCLER" >/dev/null
ctl wait 10
stand_at 18
pickaxe
echo "  block at 18,64,8 before the break: $(ctl block 18 64 8)"
run18_break=$(ctl break 18 64 8) || fail "the never-run recycler at 18,64,8 could not be broken: $run18_break"
ctl command "execute in minecraft:the_end run tp @s 18.5 64 8.5" >/dev/null
ctl wait 30
select_any "$RECYCLER" || fail "the never-run recycler's item was not picked up"
stand_at 18
place_back 18 64 8 "$RECYCLER"
ctl wait 4
expect_contains 18 64 8 "0/20000 FE, progress [0]/200, cycles [0], in [empty], out [empty]"

echo "== the advanced factory's item carries a payload into its 18-slot grid =="
# The advanced tier's container is 18 slots (5 in, 5 out, the energy slot and the
# spares), so its save/restore walks a grid the 9-slot basic factory and recycler
# never had. Process 4 is the last of its five: one stone in input 4 and exactly
# 3,000 FE = 60 ticks at 50 FE/t stall it at progress 60 with an empty buffer.
# A diamond in the energy slot (10, past slot 8) rides the same payload: the
# info line never prints that slot, so it is the entry that proves a restore
# past slot 8 rather than against a fixed 9-slot assumption.
ctl command "execute in minecraft:the_end run setblock 22 64 8 $ADVANCED" >/dev/null
ctl wait 10
put 22 64 8 4 minecraft:stone 1
put 22 64 8 10 minecraft:diamond 1
say "mekmm energy 3000 22 64 8"
ctl wait 4
ctl wait 140
stand_at 22
ADV_BEFORE=$(info_once 22 64 8)
echo "  before break: $ADV_BEFORE"
ADV_BEFORE_LINE="0/50000 FE, progress [0, 0, 0, 0, 60]/200, cycles [0, 0, 0, 0, 0], in [empty, empty, empty, empty, minecraft:stone x1], out [empty, empty, empty, empty, empty]"
case "$ADV_BEFORE" in
    *"$ADV_BEFORE_LINE"*) ;;
    *) fail "the advanced factory did not stall at progress 60 in process 4 with 0 FE: $ADV_BEFORE" ;;
esac
pickaxe
adv_break=$(ctl break 22 64 8) || fail "the advanced factory at 22,64,8 could not be broken"
adv_drops=$(jq -c '.drops' <<<"$adv_break")
echo "  break drops: $adv_drops"
[ "$(jq -r '(.drops // {}) | keys | join(",")' <<<"$adv_break")" = "$ADVANCED" ] \
    || fail "the advanced factory's container spilled beside the machine item: $adv_drops"
ctl command "execute in minecraft:the_end run tp @s 22.5 64 8.5" >/dev/null
ctl wait 30
select_any "$ADVANCED" || fail "the broken advanced factory's item was not picked up"
stand_at 22
place_back 22 64 8 "$ADVANCED"
ctl wait 4
ADV_AFTER=$(info_once 22 64 8)
echo "  after place-back: $ADV_AFTER"
# Ordinary equality check: the carry family's inversion is the ultimate
# factory's payload below (the newest carried rule), so this line's inversion is
# the previous slice's record, run 50286663314.
[ "$ADV_AFTER" = "$ADV_BEFORE" ] \
    || fail "the placed-back advanced factory reads '$ADV_AFTER', not the pre-break '$ADV_BEFORE'"
# The entry past slot 8: the energy slot's diamond came back with the payload.
# The info line cannot show it (it prints inputs and outputs only), so the block
# entity's own list is read: a restore capped at nine slots would have dropped
# this stack and the machine would hold the stone alone.
ADV_ITEMS=$(ctl command "execute in minecraft:the_end run data get block 22 64 8" | jq -r '.chat[0] // ""')
echo "  block entity after place-back: $ADV_ITEMS"
case "$ADV_ITEMS" in
    *'Slot: 10b, id: "minecraft:diamond"'*) ;;
    *) fail "the payload's entry past slot 8 did not restore: $ADV_ITEMS" ;;
esac
case "$ADV_ITEMS" in
    *'Slot: 4b, id: "minecraft:stone"'*) ;;
    *) fail "the payload's stone did not restore: $ADV_ITEMS" ;;
esac
[ "$(grep -o 'Slot:' <<<"$ADV_ITEMS" | wc -l)" = 2 ] \
    || fail "expected exactly two restored stacks, got: $ADV_ITEMS"

# The differential: an advanced factory that never ran carries nothing, so its
# place-back reads an empty machine, never an invented one.
ctl command "execute in minecraft:the_end run setblock 26 64 8 $ADVANCED" >/dev/null
ctl wait 10
stand_at 26
pickaxe
echo "  block at 26,64,8 before the break: $(ctl block 26 64 8)"
run26_break=$(ctl break 26 64 8) || fail "the never-run advanced factory at 26,64,8 could not be broken: $run26_break"
ctl command "execute in minecraft:the_end run tp @s 26.5 64 8.5" >/dev/null
ctl wait 30
select_any "$ADVANCED" || fail "the never-run advanced factory's item was not picked up"
stand_at 26
place_back 26 64 8 "$ADVANCED"
ctl wait 4
expect_contains 26 64 8 "0/50000 FE, progress [0, 0, 0, 0, 0]/200, cycles [0, 0, 0, 0, 0], in [empty, empty, empty, empty, empty], out [empty, empty, empty, empty, empty]"

echo "== the ultimate factory's item carries a payload past slot 18 =="
# The ultimate tier's container is 27 slots (9 in, 9 out, the energy slot 18 and
# the spares), so its restore walks a grid neither the 18-slot advanced/elite nor
# the 9-slot basic/recycler had: the carried entries land past slot 18. Process 4
# of nine: one stone in input 4 and exactly 3,000 FE = 60 ticks at 50 FE/t stall
# it at progress 60 with an empty buffer. A diamond in the energy slot (18, the
# first slot past the 18-slot grids) rides the same payload: the info line never
# prints that slot, so it is the entry that proves a restore past slot 18 rather
# than against a fixed 18-slot assumption. Both machines sit on the arena floor:
# `ctl place` places against a clickable face, and a floating position has none.
ctl command "execute in minecraft:the_end run setblock 30 64 8 $ULTIMATE" >/dev/null \
    || fail "the ultimate factory could not be set at 30,64,8"
ctl wait 10 || fail "the ultimate factory did not settle"
put 30 64 8 4 minecraft:stone 1 || fail "the stone could not be put into input 4"
put 30 64 8 18 minecraft:diamond 1 || fail "the diamond could not be put into the energy slot 18"
say "mekmm energy 3000 30 64 8" || fail "the ultimate factory's buffer could not be set"
ctl wait 4 || fail "the energy write did not settle"
ctl wait 140 || fail "the ultimate factory did not stall"
stand_at 30 || fail "the player could not stand by the ultimate factory"
ULT_BEFORE=$(info_once 30 64 8)
echo "  before break: $ULT_BEFORE"
ULT_BEFORE_LINE="0/90000 FE, progress [0, 0, 0, 0, 60, 0, 0, 0, 0]/200, cycles [0, 0, 0, 0, 0, 0, 0, 0, 0], in [empty, empty, empty, empty, minecraft:stone x1, empty, empty, empty, empty], out [empty, empty, empty, empty, empty, empty, empty, empty, empty]"
case "$ULT_BEFORE" in
    *"$ULT_BEFORE_LINE"*) ;;
    *) fail "the ultimate factory did not stall at progress 60 in process 4 with 0 FE: $ULT_BEFORE" ;;
esac
pickaxe
ult_break=$(ctl break 30 64 8) || fail "the ultimate factory at 30,64,8 could not be broken"
ult_drops=$(jq -c '.drops' <<<"$ult_break")
echo "  break drops: $ult_drops"
[ "$(jq -r '(.drops // {}) | keys | join(",")' <<<"$ult_break")" = "$ULTIMATE" ] \
    || fail "the ultimate factory's container spilled beside the machine item: $ult_drops"
ctl command "execute in minecraft:the_end run tp @s 30.5 64 8.5" >/dev/null \
    || fail "the player could not be moved onto the ultimate drop"
ctl wait 30 || fail "the pickup did not settle"
select_any "$ULTIMATE" || fail "the broken ultimate factory's item was not picked up"
stand_at 30 || fail "the player could not stand by the place-back position"
place_back 30 64 8 "$ULTIMATE" || fail "the ultimate factory could not be placed back at 30,64,8"
ctl wait 4 || fail "the place-back did not settle"
ULT_AFTER=$(info_once 30 64 8)
echo "  after place-back: $ULT_AFTER"
# Ordinary equality check: the carry family's inversion is the elite factory's
# payload below (the newest carried rule), so this line's inversion is the
# previous slice's record, run 50296524550.
[ "$ULT_AFTER" = "$ULT_BEFORE" ] \
    || fail "the placed-back ultimate factory reads '$ULT_AFTER', not the pre-break '$ULT_BEFORE'"
# The entry past slot 18: the energy slot's diamond came back with the payload.
# The info line cannot show it (it prints inputs and outputs only), so the block
# entity's own list is read: a restore capped at eighteen slots would have
# dropped this stack.
ULT_ITEMS=$(ctl command "execute in minecraft:the_end run data get block 30 64 8" | jq -r '.chat[0] // ""')
echo "  block entity after place-back: $ULT_ITEMS"
case "$ULT_ITEMS" in
    *'Slot: 18b, id: "minecraft:diamond"'*) ;;
    *) fail "the payload's entry past slot 18 did not restore: $ULT_ITEMS" ;;
esac
case "$ULT_ITEMS" in
    *'Slot: 4b, id: "minecraft:stone"'*) ;;
    *) fail "the payload's stone did not restore: $ULT_ITEMS" ;;
esac
[ "$(grep -o 'Slot:' <<<"$ULT_ITEMS" | wc -l)" = 2 ] \
    || fail "expected exactly two restored stacks, got: $ULT_ITEMS"

# The differential: an ultimate factory that never ran carries nothing, so its
# place-back reads an empty machine, never an invented one.
ctl command "execute in minecraft:the_end run setblock 34 64 8 $ULTIMATE" >/dev/null \
    || fail "the never-run ultimate factory could not be set at 34,64,8"
ctl wait 10 || fail "the never-run ultimate factory did not settle"
stand_at 34 || fail "the player could not stand by the never-run ultimate factory"
pickaxe
echo "  block at 34,64,8 before the break: $(ctl block 34 64 8)"
run34_break=$(ctl break 34 64 8) || fail "the never-run ultimate factory at 34,64,8 could not be broken: $run34_break"
ctl command "execute in minecraft:the_end run tp @s 34.5 64 8.5" >/dev/null \
    || fail "the player could not be moved onto the never-run ultimate's drop"
ctl wait 30 || fail "the never-run pickup did not settle"
select_any "$ULTIMATE" || fail "the never-run ultimate factory's item was not picked up"
stand_at 34 || fail "the player could not stand by the never-run place-back position"
place_back 34 64 8 "$ULTIMATE" || fail "the never-run ultimate factory could not be placed back at 34,64,8"
ctl wait 4 || fail "the never-run place-back did not settle"
expect_contains 34 64 8 "0/90000 FE, progress [0, 0, 0, 0, 0, 0, 0, 0, 0]/200, cycles [0, 0, 0, 0, 0, 0, 0, 0, 0], in [empty, empty, empty, empty, empty, empty, empty, empty, empty], out [empty, empty, empty, empty, empty, empty, empty, empty, empty]"

echo "== the elite factory's item carries a payload into its 18-slot grid (7 processes) =="
# The elite tier's container is 18 slots (7 in, 7 out, the energy slot 14 and the
# spares): the grid the advanced factory restored into, but with seven processes,
# so the last in/out pair is the seventh. Process 6 is the last of them: one
# stone in input 6 and exactly 3,000 FE = 60 ticks at 50 FE/t stall it at
# progress 60 with an empty buffer. A diamond in the energy slot (14) rides the
# same payload: the info line never prints that slot, so it is the entry that
# proves the restore reaches every declared slot with seven in/out pairs ahead
# of it. Both machines sit on the arena floor: `ctl place` places against a
# clickable face.
ctl command "execute in minecraft:the_end run setblock 10 64 8 $ELITE" >/dev/null \
    || fail "the elite factory could not be set at 10,64,8"
ctl wait 10 || fail "the elite factory did not settle"
put 10 64 8 6 minecraft:stone 1 || fail "the stone could not be put into input 6"
put 10 64 8 14 minecraft:diamond 1 || fail "the diamond could not be put into the energy slot 14"
say "mekmm energy 3000 10 64 8" || fail "the elite factory's buffer could not be set"
ctl wait 4 || fail "the energy write did not settle"
ctl wait 140 || fail "the elite factory did not stall"
stand_at 10 || fail "the player could not stand by the elite factory"
ELITE_BEFORE=$(info_once 10 64 8)
echo "  before break: $ELITE_BEFORE"
ELITE_BEFORE_LINE="0/70000 FE, progress [0, 0, 0, 0, 0, 0, 60]/200, cycles [0, 0, 0, 0, 0, 0, 0], in [empty, empty, empty, empty, empty, empty, minecraft:stone x1], out [empty, empty, empty, empty, empty, empty, empty]"
case "$ELITE_BEFORE" in
    *"$ELITE_BEFORE_LINE"*) ;;
    *) fail "the elite factory did not stall at progress 60 in process 6 with 0 FE: $ELITE_BEFORE" ;;
esac
pickaxe
elite_break=$(ctl break 10 64 8) || fail "the elite factory at 10,64,8 could not be broken"
elite_drops=$(jq -c '.drops' <<<"$elite_break")
echo "  break drops: $elite_drops"
[ "$(jq -r '(.drops // {}) | keys | join(",")' <<<"$elite_break")" = "$ELITE" ] \
    || fail "the elite factory's container spilled beside the machine item: $elite_drops"
ctl command "execute in minecraft:the_end run tp @s 10.5 64 8.5" >/dev/null \
    || fail "the player could not be moved onto the elite drop"
ctl wait 30 || fail "the pickup did not settle"
select_any "$ELITE" || fail "the broken elite factory's item was not picked up"
stand_at 10 || fail "the player could not stand by the place-back position"
place_back 10 64 8 "$ELITE" || fail "the elite factory could not be placed back at 10,64,8"
ctl wait 4 || fail "the place-back did not settle"
ELITE_AFTER=$(info_once 10 64 8)
echo "  after place-back: $ELITE_AFTER"
if [ "$SELFTEST" = carry ]; then
    echo "(selftest: must fail)"
    if [ "$ELITE_AFTER" = "$ELITE_BEFORE" ]; then
        fail "the elite factory's readout survived the break unchanged (it must not under SELFTEST=carry): $ELITE_AFTER"
    fi
    fail "SELFTEST=carry did not reach the elite factory assertion: it read '$ELITE_AFTER', not '$ELITE_BEFORE'"
fi
[ "$ELITE_AFTER" = "$ELITE_BEFORE" ] \
    || fail "the placed-back elite factory reads '$ELITE_AFTER', not the pre-break '$ELITE_BEFORE'"
# The energy slot's diamond came back with the payload: the info line cannot
# show it (it prints inputs and outputs only), so the block entity's own list is
# read.
ELITE_ITEMS=$(ctl command "execute in minecraft:the_end run data get block 10 64 8" | jq -r '.chat[0] // ""')
echo "  block entity after place-back: $ELITE_ITEMS"
case "$ELITE_ITEMS" in
    *'Slot: 14b, id: "minecraft:diamond"'*) ;;
    *) fail "the payload's diamond in the energy slot 14 did not restore: $ELITE_ITEMS" ;;
esac
case "$ELITE_ITEMS" in
    *'Slot: 6b, id: "minecraft:stone"'*) ;;
    *) fail "the payload's stone did not restore: $ELITE_ITEMS" ;;
esac
[ "$(grep -o 'Slot:' <<<"$ELITE_ITEMS" | wc -l)" = 2 ] \
    || fail "expected exactly two restored stacks, got: $ELITE_ITEMS"

# The differential: an elite factory that never ran carries nothing, so its
# place-back reads an empty machine, never an invented one.
ctl command "execute in minecraft:the_end run setblock 11 64 8 $ELITE" >/dev/null \
    || fail "the never-run elite factory could not be set at 11,64,8"
ctl wait 10 || fail "the never-run elite factory did not settle"
stand_at 11 || fail "the player could not stand by the never-run elite factory"
pickaxe
echo "  block at 11,64,8 before the break: $(ctl block 11 64 8)"
run11_break=$(ctl break 11 64 8) || fail "the never-run elite factory at 11,64,8 could not be broken: $run11_break"
ctl command "execute in minecraft:the_end run tp @s 11.5 64 8.5" >/dev/null \
    || fail "the player could not be moved onto the never-run elite's drop"
ctl wait 30 || fail "the never-run pickup did not settle"
select_any "$ELITE" || fail "the never-run elite factory's item was not picked up"
stand_at 11 || fail "the player could not stand by the never-run place-back position"
place_back 11 64 8 "$ELITE" || fail "the never-run elite factory could not be placed back at 11,64,8"
ctl wait 4 || fail "the never-run place-back did not settle"
expect_contains 11 64 8 "0/70000 FE, progress [0, 0, 0, 0, 0, 0, 0]/200, cycles [0, 0, 0, 0, 0, 0, 0], in [empty, empty, empty, empty, empty, empty, empty], out [empty, empty, empty, empty, empty, empty, empty]"

echo "== the inspect gate: a non-operator reads only within reach =="
# runtime::may_inspect (the 0.2.1 review fix) answered a unit test only: an
# operator reads anywhere, a player in the same level within 8 blocks reads,
# and everyone else is refused. The one non-operator this harness can make is a
# LAN guest at permission level 0 (the refinedstorage/actuallyadditions
# pattern): the pin's integrated owner plays at level 4 whatever /deop says
# (online_level: the singleplayer owner is 4 while the world allows commands),
# which the deop probe at the end of this phase prints as a measurement.
# 13 blocks from the block's centre (8.5, 64.5, 8.5) vs 4: the gate's two sides.
ctl command "execute in minecraft:the_end run setblock 8 64 8 minecraft:air" >/dev/null
ctl command "execute in minecraft:the_end run setblock 8 64 8 $BASIC" >/dev/null
ctl wait 10
put 8 64 8 0 minecraft:stone 1
ctl wait 4
INSPECT_LINE="0/30000 FE, progress [0, 0, 0]/200, cycles [0, 0, 0], in [minecraft:stone x1, empty, empty], out [empty, empty, empty]"
REFUSAL="You must be an operator or within 8 blocks of the factory."
FAR_Z=21.5
NEAR_Z=12.5
# The operator branch from far away: the owner is level 4, so the distance
# short-circuit (op || ...) is what answers.
ctl command "execute in minecraft:the_end run tp @s 8.5 64 $FAR_Z" >/dev/null
ctl wait 4
OWNER_FAR=$(info_once 8 64 8)
echo "  the operator at 13 blocks: ${OWNER_FAR:-<no answer>}"
case "$OWNER_FAR" in
    *"$INSPECT_LINE"*) ;;
    *) fail "expected the operator to read the factory from 13 blocks, got '${OWNER_FAR:-<no answer>}'" ;;
esac
# Step aside so the guest's own position is the measured one.
stand_at 8
# The guest: a second client joins the LAN world at level 0.
LAN_PORT=$(ctl lan open 0 | jq -r '.port')
[ "$LAN_PORT" != "null" ] && [ -n "$LAN_PORT" ] || fail "the host did not open its world to LAN"
echo "  LAN port $LAN_PORT (guest commands off: a guest joins at level 0)"
rm -f "$GSOCK"
HORIZON_HOME=$SCRATCH/guest "$CTL" --socket "$GSOCK" launch \
    --game "$GAME" --headless --resources "$RES" --no-pause >"$SCRATCH/guest-launch.log" 2>&1 \
    || fail "the guest client did not launch: $(tail -3 "$SCRATCH/guest-launch.log")"
sleep 3
CONNECT=$(gctl connect "127.0.0.1:$LAN_PORT" Guest 2>&1 || true)
echo "  guest connect: $CONNECT"
JOINED=false
for _ in $(seq 1 60); do
    if [ "$(gctl status 2>/dev/null | jq -r '.server.joined // false')" = true ] \
        && [ "$(gctl status 2>/dev/null | jq -r '.server.loaded // false')" = true ]; then
        JOINED=true
        break
    fi
    sleep 2
done
[ "$JOINED" = true ] || fail "the LAN guest never joined"
# The End is hostile and the guest is not an operator with a resistance buff of
# its own: make it immune so a read can only fail on the gate.
ctl command "execute in minecraft:the_end run kill @e[type=minecraft:enderman]" >/dev/null || true
ctl command "effect give Guest minecraft:resistance 99999 250 true" >/dev/null || true
ctl command "execute in minecraft:the_end run tp Guest 8.5 64 $FAR_Z" >/dev/null \
    || fail "the guest could not be moved to 13 blocks"
ctl wait 10
# The newest guest chat line matching a pattern: the guest's own client is the
# only reader of its replies (there is no guest log on this side).
guest_reply() { # guest_reply PATTERN
    local pattern=$1 lines="" line=""
    for _ in $(seq 1 20); do
        lines=$(gctl messages 10 | jq -r '.chat[]' 2>/dev/null || true)
        line=$(grep -E "$pattern" <<<"$lines" | tail -1 || true)
        [ -n "$line" ] && { printf '%s\n' "$line"; return 0; }
        sleep 1
    done
}
GUEST_FAR=""
gctl command "/mekmm info 8 64 8" >/dev/null || true
GUEST_FAR=$(guest_reply 'You must be an operator|mekmm:basic_recycling_factory at 8,64,8')
echo "  the level-0 guest at 13 blocks: ${GUEST_FAR:-<no answer>}"
if [ "$SELFTEST" = inspect ]; then
    echo "(selftest: must fail)"
    case "$GUEST_FAR" in
        *"$REFUSAL"*) fail "the far non-operator was refused (it must not under SELFTEST=inspect): $GUEST_FAR" ;;
        *) fail "SELFTEST=inspect did not reach the refusal assertion: it read '${GUEST_FAR:-<no answer>}'" ;;
    esac
fi
case "$GUEST_FAR" in
    *"$REFUSAL"*) ;;
    *) fail "expected the level-0 guest at 13 blocks to be refused, got '${GUEST_FAR:-<no answer>}'" ;;
esac
# Within reach the same guest reads the factory: the differential that makes
# the refusal above the reach rule and not a dead command.
ctl command "execute in minecraft:the_end run tp Guest 8.5 64 $NEAR_Z" >/dev/null \
    || fail "the guest could not be moved within reach"
ctl wait 10
gctl command "/mekmm info 8 64 8" >/dev/null || true
GUEST_NEAR=$(guest_reply 'mekmm:basic_recycling_factory at 8,64,8')
echo "  the level-0 guest at 4 blocks: ${GUEST_NEAR:-<no answer>}"
case "$GUEST_NEAR" in
    *"$INSPECT_LINE"*) ;;
    *) fail "expected the level-0 guest within 8 blocks to read the factory, got '${GUEST_NEAR:-<no answer>}'" ;;
esac
gctl quit >/dev/null 2>&1 || true
sleep 1
ctl lan close >/dev/null 2>&1 || true
ctl wait 10
# The brief's /deop probe, measured and printed, not asserted (the owner keeps
# level 4 on an integrated server; the guest above is the real non-operator).
ctl command "execute in minecraft:the_end run tp @s 8.5 64 $FAR_Z" >/dev/null
ctl wait 4
DEOP_REPLY=$(ctl command "deop @s" 2>&1 || true)
echo "  deop @s: ${DEOP_REPLY:-<no reply>}"
ctl wait 4
DEOPPED=$(info_once 8 64 8)
echo "  after deop, the owner at 13 blocks: ${DEOPPED:-<no answer>}"
OP_REPLY=$(ctl command "op @s" 2>&1 || true)
echo "  op @s: ${OP_REPLY:-<no reply>}"
ctl wait 4

echo "== the tier fronts: the baked LED is lit only while active (basic vs ultimate) =="
# The visual evidence of the four tier front textures: the models are loaded at
# launch (the menu phase proves that), but the 6x1 LED row was only ever checked
# by tools/gen_fronts.py's palette read, never photographed. This phase puts one
# basic and one ultimate factory front-toward the camera, idle and running, and
# captures a frame of each. The fail-capable leg is the parsed block state beside
# every frame (open=false idle, open=true running) - a picture cannot be
# inverted, so the state is the assertion and the frame is the evidence.
# The studio is a floored, cleared volume at y=99..105, x=0..12, z=-8..-2 (every
# other phase stops at y<=74). The front face looks north (the model's unrotated
# front); the camera stands north of it. Glowstone beside and under the air block
# in front of each face lights it to 14, so the LED row is read at full
# brightness (a face is lit by the light of the block in front of it). Never a
# light block above that air block: the eye is higher than the face centre, so
# the sight line to the LED row would pass through it.
SHOT_DIR=${SHOT_DIR:-$SCRATCH/shots}
mkdir -p "$SHOT_DIR"
SHOT_SUFFIX=""
[ "$SELFTEST" = 0 ] || SHOT_SUFFIX="-selftest-$SELFTEST"
ctl command "execute in minecraft:the_end run fill 0 99 -8 12 99 -2 minecraft:stone" >/dev/null \
    || fail "the studio floor could not be filled"
ctl command "execute in minecraft:the_end run fill 0 100 -8 12 105 -2 minecraft:air" >/dev/null \
    || fail "the studio volume could not be cleared"
ctl command "execute in minecraft:the_end run setblock 4 100 -4 $BASIC[facing=north]" >/dev/null \
    || fail "the basic factory could not be set in the studio"
ctl command "execute in minecraft:the_end run setblock 10 100 -4 $ULTIMATE[facing=north]" >/dev/null \
    || fail "the ultimate factory could not be set in the studio"
for x in 4 10; do
    ctl command "execute in minecraft:the_end run setblock $((x - 1)) 100 -5 minecraft:glowstone" >/dev/null \
        || fail "the studio light west of the front at $x could not be set"
    ctl command "execute in minecraft:the_end run setblock $((x + 1)) 100 -5 minecraft:glowstone" >/dev/null \
        || fail "the studio light east of the front at $x could not be set"
    ctl command "execute in minecraft:the_end run setblock $x 99 -5 minecraft:glowstone" >/dev/null \
        || fail "the studio light under the front at $x could not be set"
done
ctl wait 10

# One frame with the factory's parsed state asserted before and after it: the two
# reads bracket the capture, so a frame taken after the process ended cannot pass.
# REFILL re-fills the buffer just before the capture so a running factory stays
# active across it (the input stacks keep the operations going).
front_shot() { # front_shot X Y Z LABEL WANT [REFILL_FE]
    local x=$1 y=$2 z=$3 label=$4 want=$5 refill=${6:-}
    local path=$SHOT_DIR/$label$SHOT_SUFFIX.png got bytes
    ctl command "execute in minecraft:the_end run tp @s $x.5 100 -6.5" >/dev/null \
        || fail "the player could not stand in front of the factory at $x,$y,$z"
    ctl look-at-block "$x" "$y" "$z" north >/dev/null \
        || fail "the front of the factory at $x,$y,$z could not be aimed at"
    ctl wait 4 >/dev/null
    expect_open "$x" "$y" "$z" "$want"
    if [ -n "$refill" ]; then
        say "mekmm energy $refill $x $y $z"
        ctl wait 2 >/dev/null
    fi
    rm -f "$path"
    ctl screenshot "$path" >/dev/null || fail "the $label frame could not be captured"
    [ -s "$path" ] || fail "the $label frame at $path is empty"
    bytes=$(wc -c < "$path")
    got=$(open_of "$x" "$y" "$z")
    echo "  frame $label: $path (${bytes} B), block state open=$got beside it (expected $want)"
    [ "$got" = "$want" ] || fail "the $label frame was captured while the factory at $x,$y,$z read open=$got, not $want"
}

# One frame with the FULL parsed state (tier + facing + open) asserted before
# and after it: the two reads bracket the capture, so a frame taken after the
# process ended - or of the wrong tier - cannot pass.
front_shot_state() { # front_shot_state X Y Z LABEL WANT_STATE [REFILL_FE]
    local x=$1 y=$2 z=$3 label=$4 want=$5 refill=${6:-}
    local path=$SHOT_DIR/$label$SHOT_SUFFIX.png got bytes
    ctl command "execute in minecraft:the_end run tp @s $x.5 100 -6.5" >/dev/null \
        || fail "the player could not stand in front of the factory at $x,$y,$z"
    ctl look-at-block "$x" "$y" "$z" north >/dev/null \
        || fail "the front of the factory at $x,$y,$z could not be aimed at"
    ctl wait 4 >/dev/null
    got=$(state_of "$x" "$y" "$z")
    echo "  block state($x,$y,$z): $got (expected $want)"
    [ "$got" = "$want" ] || fail "expected the factory at $x,$y,$z to read $want, got '$got'"
    if [ -n "$refill" ]; then
        say "mekmm energy $refill $x $y $z"
        ctl wait 2 >/dev/null
    fi
    rm -f "$path"
    ctl screenshot "$path" >/dev/null || fail "the $label frame could not be captured"
    [ -s "$path" ] || fail "the $label frame at $path is empty"
    bytes=$(wc -c < "$path")
    got=$(state_of "$x" "$y" "$z")
    echo "  frame $label: $path (${bytes} B), block state $got beside it (expected $want)"
    [ "$got" = "$want" ] || fail "the $label frame was captured while the factory at $x,$y,$z read '$got', not '$want'"
}

front_shot 4 100 -4 basic-idle false
for slot in 0 1 2; do
    put 4 100 -4 "$slot" minecraft:stone 3
done
ctl wait 4
say "mekmm energy 30000 4 100 -4"
ctl wait 2
front_shot 4 100 -4 basic-active true 30000
say "mekmm energy 0 4 100 -4"
ctl wait 4
expect_open 4 100 -4 false

front_shot 10 100 -4 ultimate-idle false
for slot in 0 1 2 3 4 5 6 7 8; do
    put 10 100 -4 "$slot" minecraft:stone 3
done
ctl wait 4
say "mekmm energy 90000 10 100 -4"
ctl wait 2
front_shot 10 100 -4 ultimate-active true 90000
say "mekmm energy 0 10 100 -4"
ctl wait 4
expect_open 10 100 -4 false

echo "== the tier fronts, middle tiers: advanced and elite =="
# The same studio, the two middle tiers: the coverage row says four tier
# fronts, and only the palette's two ends (basic row 0, ultimate row 3) had
# been photographed. The setblock replaces the now-idle basic/ultimate
# factories; their input stacks spill as item entities, which are cleared so
# the frames hold nothing but the machine.
ctl command "execute in minecraft:the_end run setblock 4 100 -4 $ADVANCED[facing=north]" >/dev/null \
    || fail "the advanced factory could not be set in the studio"
ctl command "execute in minecraft:the_end run setblock 10 100 -4 $ELITE[facing=north]" >/dev/null \
    || fail "the elite factory could not be set in the studio"
ctl command "execute in minecraft:the_end run kill @e[type=item]" >/dev/null || true
ctl wait 10

front_shot_state 4 100 -4 advanced-idle "$ADVANCED[facing=north,open=false]"
for slot in 0 1 2 3 4; do
    put 4 100 -4 "$slot" minecraft:stone 3
done
ctl wait 4
say "mekmm energy 50000 4 100 -4"
ctl wait 2
front_shot_state 4 100 -4 advanced-active "$ADVANCED[facing=north,open=true]" 50000
say "mekmm energy 0 4 100 -4"
ctl wait 4
expect_open 4 100 -4 false

front_shot_state 10 100 -4 elite-idle "$ELITE[facing=north,open=false]"
for slot in 0 1 2 3 4 5 6; do
    put 10 100 -4 "$slot" minecraft:stone 3
done
ctl wait 4
say "mekmm energy 70000 10 100 -4"
ctl wait 2
front_shot_state 10 100 -4 elite-active "$ELITE[facing=north,open=true]" 70000
say "mekmm energy 0 10 100 -4"
ctl wait 4
expect_open 10 100 -4 false

echo "== the recycler's animated front: the active texture animates, the idle one does not =="
# The recycler coverage row: "the recycler's active front (animated
# front_active) - tested: open=true while it runs, open=false after; the
# model/animation load at client start". Every other machine front now has a
# frame; the recycler's active texture is the mod's only animated one. The
# carried front_active.png is the jar's own (sha256 ba1be8f4..., 16x32: two
# frames of 3 ticks each) and its FIRST frame is pixel-identical to the idle
# front.png (measured: 0 differing pixels; frame 1 differs in 60), so one
# frame could miss the animation - it is captured four times while running.
# The state string beside every frame is the fail-capable assertion (a
# picture cannot be inverted); the frames are read-open for the verdict.
ctl command "execute in minecraft:the_end run setblock 4 100 -4 $RECYCLER[facing=north]" >/dev/null \
    || fail "the recycler could not be set in the studio"
ctl command "execute in minecraft:the_end run kill @e[type=item]" >/dev/null || true
ctl wait 10
front_shot_state 4 100 -4 recycler-idle "$RECYCLER[facing=north,open=false]"
put 4 100 -4 0 minecraft:stone 1
say "mekmm energy 0 4 100 -4"
ctl wait 4
say "mekmm energy 20000 4 100 -4"
ctl wait 2
for shot in 1 2 3 4; do
    front_shot_state 4 100 -4 "recycler-active-$shot" "$RECYCLER[facing=north,open=true]" 20000
done
if [ "$SELFTEST" = fronts ]; then
    echo "(selftest: must fail)"
    expect_open 4 100 -4 false
    fail "SELFTEST=fronts did not reach the recycler's active-state assertion"
fi
say "mekmm energy 0 4 100 -4"
ctl wait 4
expect_open 4 100 -4 false

if [ "$SELFTEST" = 1 ] || [ "$SELFTEST_RECYCLER" = 1 ] || [ "$SELFTEST" = carry ] || [ "$SELFTEST" = output ] || [ "$SELFTEST" = inspect ] || [ "$SELFTEST" = silver ] || [ "$SELFTEST" = smelt ] || [ "$SELFTEST" = loot ] || [ "$SELFTEST" = recycle ] || [ "$SELFTEST" = fronts ]; then
    echo "SELFTEST finished without failing (this is a bug in the test)"
    exit 1
fi
echo "PASS: the four recycling factory tiers place and report their own buffers (30,000/50,000/70,000/90,000 FE); the basic tier refuses to run without energy, turns a stone into a scrap in 200 ticks for 10,000 FE, shares its buffer as 67/67/66 and finishes on a 20,000 FE top-up; a missed 17 % roll still consumes input and energy; a full output slot and an input with no recipe burn nothing; a completed process writes only its own output slot, leaving a foreign stack in the other two untouched; advanced/elite/ultimate stall at 40/29/23 ticks on 10,000 FE and finish every process on exactly the energy they had left; each tier opens its own 9/18/18/27-slot grid; the single recycler runs its one process over 20,000 FE, refuses to run without energy, turns a stone into a scrap in 200 ticks for 10,000 FE, lights its active state while it runs, opens its 9-slot grid and drops itself; a broken machine's item carries its energy, progress, cycles and contents and the place-back reads the same line while a never-run machine reads empty; the recycler's item carries its own stalled state and stone the same way; the advanced factory restores its fifth process's stall and stone into its 18-slot grid plus the energy slot's stack past slot 8, while a never-run advanced factory reads empty; the ultimate factory restores process 4's stall and stone into its 27-slot grid plus the energy slot's diamond at slot 18, while a never-run ultimate factory reads empty; the elite factory restores process 6's stall and stone into its 18-slot grid plus the energy slot's diamond at slot 14, while a never-run elite factory reads empty; and energy, progress, cycles and slots survive a save and relaunch; the readout's inspect gate answers the owner (an operator) from 13 blocks, refuses a level-0 LAN guest there with the generic line, and answers that same guest from 4 blocks; the silver set's four blocks place and read back, its two ore features place silver ore into stone and deepslate silver ore into deepslate, an iron pickaxe's break drops raw silver where a wooden one drops nothing, and the six 9-to-1 recipes craft with their exact results and consumed ingredients; the silver furnace chain smelts silver ore and raw silver into one silver ingot each in a furnace and in a blast furnace, with the input slot consumed and the output slot read back; the ore loot keeps the ore block under silk touch (dropping no raw silver), applies its fortune III ore_drops bonus, and a plain pickaxe's three breaks total exactly 3; the deepslate silver ore's own loot table does the same - silk touch keeps the deepslate ore block with no raw silver, fortune III exceeds the base three within the bounded retry, and a plain pickaxe's three breaks total exactly 3; and the recycler table's two non-tag rows recycle in game - dirt and grass_block each run one 200-tick operation on a basic factory, consuming the input and exactly 10,000 of 30,000 FE and leaving one scrap; and the tier fronts were photographed in an End studio with the parsed block state beside every frame - a basic, an advanced, an elite and an ultimate factory each idle (open=false) and running (open=true), the middle tiers' full state string (tier + facing=north + open) asserted beside their frames, eight frames in the e2e-shots artifact; and the recycler's animated front was photographed in the same studio with the full state string (recycler + facing=north + open) beside every frame - idle (open=false) and four frames while running (open=true) so the two-frame animation is caught - in the e2e-shots artifact"
