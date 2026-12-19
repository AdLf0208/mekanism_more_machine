//! The machines' glue: one block entity Part per machine, each block's
//! container and energy declarations, the saved state and the `/mekmm` command
//! bodies.
//!
//! Every rule lives in [`crate::runtime`]; this file reads the game, calls it
//! and writes the result back. It has no rules of its own, so its tests pin what
//! it *declares* (a grid per machine, one input and one output per process, an
//! input-only buffer sized by the machine), that the state written to the saved
//! compound reads back, and the exact lines `/mekmm` prints.
use mod_api::{
    self, BlockDropsEvent, BlockEntityEvent, BlockEntityPart, BlockEntityTickEvent,
    BlockEntityTickReply, BlockEntityTicksEvent, BlockEntityTypeKey, BlockPart, Compound, Host,
    HostTransaction, ItemKey, ItemPart, ItemStack, LevelSide, ModContainer, ModEnergyBuffer,
    OnBlockPlacedByEvent, OnDestroyedByPlayerEvent, ServerHost, Tag,
};

use crate::runtime::{
    Factory, ItemCount, MACHINE_STORAGE, Machine, RECYCLER_TICKS, RECYCLING_OPERATION, Recycler,
    SCRAP, Tick, Tier, active, carried_slot_in, clamp_energy, factory_tick, output_changed,
    recycling, restored_count,
};

/// The slots a machine's container holds: the smallest vanilla chest grid that
/// holds `2 * processes` working slots and upstream's energy slot.
///
/// `minecraft:generic_3x3` is 9, `generic_9x2` 18 and `generic_9x3` 27
/// (`containers::MOD_MENUS`), and a mod container's menu must show exactly its
/// slot count.
#[must_use]
pub(crate) fn grid(machine: Machine) -> usize {
    match machine {
        Machine::Factory(Tier::Basic) | Machine::Recycler => 9,
        Machine::Factory(Tier::Advanced | Tier::Elite) => 18,
        Machine::Factory(Tier::Ultimate) => 27,
    }
}

/// The menu a machine's container opens: the grid of [`grid`].
#[must_use]
pub(crate) fn menu(machine: Machine) -> &'static str {
    match grid(machine) {
        9 => "minecraft:generic_3x3",
        18 => "minecraft:generic_9x2",
        _ => "minecraft:generic_9x3",
    }
}

/// A process's input slot: the processes come first (`0..processes`).
#[must_use]
pub(crate) fn input_slot(process: usize) -> usize {
    process
}

/// A process's output slot, after every input (`processes..2 * processes`).
#[must_use]
pub(crate) fn output_slot(machine: Machine, process: usize) -> usize {
    machine.processes() + process
}

/// Upstream's energy slot (an energy tablet goes there), after the outputs.
/// This slice has no item energy, so it is declared and left unused.
#[must_use]
pub(crate) fn energy_slot(machine: Machine) -> usize {
    2 * machine.processes()
}

/// The saved key of the harness's chance override.
const CHANCE_KEY: &str = "test_chance";

/// The saved key of a broken machine's container contents while they wait for
/// the drop: the break moves them aside under it and the placed item restores
/// them from it. Namespaced like every key of this port's compound.
const CARRIED_KEY: &str = "mekmm:carried";

/// The vanilla component that puts a block entity's saved data on an item:
/// `BlockItem.updateCustomBlockEntityTag` applies it on placing.
const BLOCK_ENTITY_DATA: &str = "minecraft:block_entity_data";

/// The block state property that stands for upstream's `active`: the barrel
/// template's `open`, which nothing else ever sets (the port's block entity is
/// not a vanilla barrel entity, so its lid code never runs).
const ACTIVE_PROPERTY: &str = "open";

/// The item key of `mekmm:scrap`, resolved once in `Hooks::register`: the
/// runtime's recipe table names items by id, and an output stack needs the key.
static SCRAP_KEY: std::sync::OnceLock<ItemKey> = std::sync::OnceLock::new();

/// The five machine items, resolved once in `Hooks::register`: a block's item
/// has the block's id, and `block_drops` gets only a level host, which
/// cannot resolve a key.
static MACHINE_ITEMS: std::sync::OnceLock<Vec<(Machine, ItemKey)>> = std::sync::OnceLock::new();

/// A break's contents, waiting for the block's own drop: the block entity's
/// saved data as the break read it (with the contents under [`CARRIED_KEY`]),
/// the level and position it came from, and when. `block_drops` takes it in the
/// same tick; the next push or lookup drops anything older than
/// [`STASH_LIFETIME`], so a break whose drop never runs cannot be attached to a
/// later break at the same position.
struct Stash {
    dimension: &'static str,
    pos: [i32; 3],
    data: Compound,
    at: std::time::Instant,
}

/// How long an unconsumed break stash is kept.
const STASH_LIFETIME: std::time::Duration = std::time::Duration::from_secs(2);

/// The stashes of the breaks whose drops have not been built yet. Transient by
/// design: a break is answered in the same tick, and nothing survives a relaunch.
static STASHES: std::sync::Mutex<Vec<Stash>> = std::sync::Mutex::new(Vec::new());

/// The stash list, with a poisoned lock treated as a list (a panic in another
/// mod must not take this port's breaks with it).
fn stashes() -> std::sync::MutexGuard<'static, Vec<Stash>> {
    STASHES.lock().unwrap_or_else(|e| e.into_inner())
}

/// The block entity type declared for a machine's block, built in
/// `Hooks::register`.
pub(crate) fn declare(
    registrar: &mut dyn mod_api::Registrar,
    machine: Machine,
) -> BlockEntityTypeKey {
    registrar
        .block_entity_type(machine.id())
        .blocks(&[machine.id()])
        .build()
}

/// A machine's container: its grid's slots, every face reaching all of them,
/// with the first `2 * processes` split into that process's input and output
/// (the retired bundle's `native_block_entity_container`).
pub(crate) fn container(machine: Machine) -> ModContainer {
    let slots = grid(machine);
    let all: Vec<usize> = (0..slots).collect();
    let processes = machine.processes();
    debug_assert!(
        energy_slot(machine) < slots,
        "the energy slot must be inside the grid"
    );
    ModContainer {
        slots,
        faces: [
            all.clone(),
            all.clone(),
            all.clone(),
            all.clone(),
            all.clone(),
            all,
        ],
        inputs: (0..processes).map(input_slot).collect(),
        outputs: (0..processes)
            .map(|process| output_slot(machine, process))
            .collect(),
        menu: Some(menu(machine).to_owned()),
    }
}

/// A machine's buffer: its capacity that a side may fill and none may drain,
/// as upstream's input-only `MachineEnergyContainer`.
pub(crate) fn battery(machine: Machine) -> ModEnergyBuffer {
    let capacity = machine.capacity();
    ModEnergyBuffer {
        capacity,
        max_insert: capacity,
        max_extract: 0,
        insert_faces: [true; 6],
        extract_faces: [false; 6],
    }
}

/// A saved int, 0 when absent or of another type.
fn int(saved: &Tag, key: &str) -> i32 {
    match saved.get(key) {
        Some(Tag::Int(value)) => *value,
        _ => 0,
    }
}

/// A saved IntArray, padded to `processes`.
fn array(saved: &Tag, key: &str, processes: usize) -> Vec<i32> {
    let mut out = vec![0; processes];
    if let Some(Tag::IntArray(values)) = saved.get(key) {
        for (slot, value) in out.iter_mut().zip(values) {
            *slot = *value;
        }
    }
    out
}

/// The harness override of the chance roll: `test_chance` 0 never produces, 1
/// always does; absent means the real 17 % roll.
pub(crate) fn forced_chance(saved: &Tag) -> Option<bool> {
    match saved.get(CHANCE_KEY) {
        Some(Tag::Int(0)) => Some(false),
        Some(Tag::Int(1)) => Some(true),
        _ => None,
    }
}

/// The factory saved in a block entity's compound: `energy`, `progress` and
/// `cycles`, padded and clamped as the pure core does.
pub(crate) fn read(saved: &Tag, tier: Tier) -> Factory {
    let processes = tier.processes();
    Factory::from_saved(
        tier,
        &array(saved, "progress", processes),
        &array(saved, "cycles", processes),
        int(saved, "energy"),
    )
}

/// Write the tick's result back: the buffer's amount (`energy`, the int the
/// energy capability reads) and the two IntArrays per process.
pub(crate) fn write(saved: &mut Tag, factory: &Factory) {
    let Tag::Compound(nbt) = saved else {
        return;
    };
    nbt.insert(
        "energy".into(),
        Tag::Int(clamp_energy(factory.energy, factory.capacity())),
    );
    nbt.insert("progress".into(), Tag::IntArray(factory.progress_saved()));
    nbt.insert("cycles".into(), Tag::IntArray(factory.cycles_saved()));
}

/// The recycler saved in a block entity's compound: `energy`, `progress` and
/// `cycles` (one element each, the same keys and shapes a factory writes).
pub(crate) fn read_recycler(saved: &Tag) -> Recycler {
    Recycler::from_saved(
        array(saved, "progress", 1)[0],
        array(saved, "cycles", 1)[0],
        int(saved, "energy"),
    )
}

/// Write the recycler's state back, in the factory's saved shape.
pub(crate) fn write_recycler(saved: &mut Tag, recycler: &Recycler) {
    let Tag::Compound(nbt) = saved else {
        return;
    };
    nbt.insert(
        "energy".into(),
        Tag::Int(clamp_energy(recycler.energy, MACHINE_STORAGE)),
    );
    nbt.insert("progress".into(), Tag::IntArray(vec![recycler.progress]));
    nbt.insert(
        "cycles".into(),
        Tag::IntArray(vec![i32::try_from(recycler.cycles).unwrap_or(i32::MAX)]),
    );
}

/// Moves a break's contents aside and empties the container - so the engine's
/// own spill of a mod container finds nothing to scatter - and remembers the
/// saved data for [`carry_machine`], which puts it on the block's own drop.
///
/// The stacks are written in vanilla's `Items` shape (`ItemStack::to_nbt` plus
/// `Slot`), which is what the engine's own list is. One transaction: a refused
/// write leaves the container as it was. The same compound also stays in the
/// block entity's saved data, so a removal the level refuses (the block stays)
/// loses nothing.
fn stash_carried(host: &mut dyn ServerHost, pos: [i32; 3]) {
    let dimension = host.dimension();
    let Some(level) = host.level(dimension) else {
        return;
    };
    let Some(entity) = host.block_entity(level, pos) else {
        return;
    };
    let Some(id) = level.block(&*host, pos).map(|block| block.id(&*host)) else {
        return;
    };
    let Some(machine) = Machine::from_block(&id) else {
        return;
    };
    let Some(saved) = entity.data(&*host) else {
        return;
    };
    let mut entries = Vec::new();
    let mut filled = Vec::new();
    for slot in 0..grid(machine) {
        let index = u32::try_from(slot).unwrap_or(u32::MAX);
        let Some(stack) = entity.item_slot(&*host, index).ok().flatten() else {
            continue;
        };
        let Some(mut entry) = stack.to_nbt(&*host) else {
            continue;
        };
        let Ok(slot) = i8::try_from(slot) else {
            continue;
        };
        entry.insert("Slot".into(), Tag::Byte(slot));
        entries.push(Tag::Compound(entry));
        filled.push(index);
    }
    if entries.is_empty() {
        return;
    }
    let list = Tag::List(entries);
    let mut carried = saved;
    carried.insert(CARRIED_KEY.into(), list.clone());
    let mut stash = Compound::new();
    stash.insert(CARRIED_KEY.into(), list);
    let written = host
        .transaction(|host, tx| -> Result<(), ()> {
            entity.merge_data(host, stash.clone()).map_err(|_| ())?;
            for slot in filled {
                entity.set_item_slot(host, tx, slot, None).map_err(|_| ())?;
            }
            let _ = entity.set_changed(host);
            Ok(())
        })
        .is_ok();
    if written {
        remember(dimension, pos, carried);
    }
}

/// Keeps `data` for the drop of the break that just happened at `pos`.
fn remember(dimension: &'static str, pos: [i32; 3], data: Compound) {
    let mut guard = stashes();
    guard.retain(|stash| stash.at.elapsed() < STASH_LIFETIME);
    guard.push(Stash {
        dimension,
        pos,
        data,
        at: std::time::Instant::now(),
    });
}

/// The stash of the break at `pos` in `dimension`, consumed.
fn take_carried(dimension: &str, pos: [i32; 3]) -> Option<Compound> {
    let mut guard = stashes();
    guard.retain(|stash| stash.at.elapsed() < STASH_LIFETIME);
    let index = guard
        .iter()
        .position(|stash| stash.dimension == dimension && stash.pos == pos)?;
    Some(guard.remove(index).data)
}

/// `block_drops`: a broken machine's own item carries its saved state and its
/// contents, so placing it restores them (upstream's `copy_components` moving
/// the machine's data onto its item).
///
/// The event's own saved data is not the break's: the engine snapshots it
/// *before* the removal, so it holds the container as it stood, `Items`
/// included. What travels is the stash [`stash_carried`] left for this break.
pub(crate) fn carry_machine(event: &mut BlockDropsEvent<'_>, machine: Machine, pos: [i32; 3]) {
    let Some(saved) = take_carried(event.dimension.key().id(), pos) else {
        return;
    };
    let Some(patch) = carried_payload(&Tag::Compound(saved), machine.block()) else {
        return;
    };
    let Some(item) = machine_item(machine) else {
        return;
    };
    for drop in event.drops.iter_mut() {
        if drop.stack.item() == item {
            let _ = drop.stack.apply_components(&patch);
        }
    }
}

/// The `minecraft:block_entity_data` patch a broken machine's item carries: the
/// machine's saved compound, tagged with its block entity type id, with the
/// engine's own `Items` list and identity keys stripped (a mod container's
/// stacks are the engine's to spill; the break stashed them under
/// [`CARRIED_KEY`] instead) and `None` when the break moved nothing aside.
#[must_use]
pub(crate) fn carried_payload(saved: &Tag, type_id: &str) -> Option<Compound> {
    let Some(Tag::List(entries)) = saved.get(CARRIED_KEY) else {
        return None;
    };
    if entries.is_empty() {
        return None;
    }
    let Tag::Compound(base) = saved else {
        return None;
    };
    let mut payload = base.clone();
    payload.retain(|key, _| {
        let key = key.to_string_lossy();
        key != "Items" && key != "id" && key != "x" && key != "y" && key != "z"
    });
    payload.insert("id".into(), Tag::String(type_id.into()));
    let mut patch = Compound::new();
    patch.insert(BLOCK_ENTITY_DATA.into(), Tag::Compound(payload));
    Some(patch)
}

/// Puts a carried payload's stacks back into the machine's slots and clears the
/// carried key, so the contents travel once.
///
/// [`restored_count`] and [`carried_slot_in`] clamp it: an item doctored through
/// `/give` may name any count in any slot, and the block keeps at most what its
/// container holds.
fn restore_carried(host: &mut dyn ServerHost, pos: [i32; 3]) {
    let Some(level) = host.level(host.dimension()) else {
        return;
    };
    let Some(entity) = host.block_entity(level, pos) else {
        return;
    };
    let Some(data) = entity.data(&*host) else {
        return;
    };
    let data = Tag::Compound(data);
    let Some(Tag::List(entries)) = data.get(CARRIED_KEY) else {
        return;
    };
    if entries.is_empty() {
        return;
    }
    let Some(id) = level.block(&*host, pos).map(|block| block.id(&*host)) else {
        return;
    };
    let Some(machine) = Machine::from_block(&id) else {
        return;
    };
    let slots = grid(machine);
    let mut placed = Vec::new();
    for entry in entries {
        let Tag::Compound(entry) = entry else {
            continue;
        };
        let Some(slot) = field(entry, "Slot")
            .and_then(number)
            .and_then(|slot| u32::try_from(slot).ok())
        else {
            continue;
        };
        if !carried_slot_in(slots, slot) {
            continue;
        }
        let Some(mut stack) = ItemStack::from_nbt(&*host, entry) else {
            continue;
        };
        let max = host.max_stack_size(stack.item()).unwrap_or(64);
        let count = restored_count(stack.count(), max);
        if count == 0 || stack.set_count(count).is_err() {
            continue;
        }
        placed.push((slot, stack));
    }
    let mut consumed = Compound::new();
    consumed.insert(CARRIED_KEY.into(), Tag::List(Vec::new()));
    let _ = host.transaction(|host, tx| -> Result<(), ()> {
        for (slot, stack) in placed {
            entity
                .set_item_slot(host, tx, slot, Some(stack))
                .map_err(|_| ())?;
        }
        entity.merge_data(host, consumed.clone()).map_err(|_| ())?;
        let _ = entity.set_changed(host);
        Ok(())
    });
}

/// The tag under `key` in a compound, if any (a `Compound` is a map keyed by
/// `JavaString`, which this port cannot name).
fn field<'a>(map: &'a Compound, key: &str) -> Option<&'a Tag> {
    for (name, value) in map {
        if name.to_string_lossy() == key {
            return Some(value);
        }
    }
    None
}

/// A numeric NBT tag as an integer: `Slot` is written as a byte here, and a
/// doctored payload may use any numeric tag.
fn number(tag: &Tag) -> Option<i64> {
    match tag {
        Tag::Byte(n) => Some(i64::from(*n)),
        Tag::Short(n) => Some(i64::from(*n)),
        Tag::Int(n) => Some(i64::from(*n)),
        Tag::Long(n) => Some(*n),
        _ => None,
    }
}

/// What `/mekmm info` prints about one block entity.
pub(crate) struct Sight {
    pub(crate) id: String,
    pub(crate) capacity: i32,
    pub(crate) pos: [i32; 3],
    pub(crate) energy: i32,
    pub(crate) progress: Vec<i32>,
    pub(crate) cycles: Vec<i32>,
    pub(crate) inputs: Vec<ItemCount>,
    pub(crate) outputs: Vec<ItemCount>,
    pub(crate) forced: Option<bool>,
}

impl Sight {
    /// The report line the in-game check asserts on.
    pub(crate) fn line(&self) -> String {
        let mut text = format!(
            "{} at {},{},{}: {}/{} FE, progress {}/{RECYCLER_TICKS}, cycles {}, in [{}], out [{}]",
            self.id,
            self.pos[0],
            self.pos[1],
            self.pos[2],
            self.energy,
            self.capacity,
            numbers(&self.progress),
            numbers(&self.cycles),
            stacks(&self.inputs),
            stacks(&self.outputs),
        );
        if let Some(forced) = self.forced {
            text.push_str(&format!(", chance forced({forced})"));
        }
        text
    }
}

/// `[a, b, c]`, one entry per process.
fn numbers(values: &[i32]) -> String {
    format!(
        "[{}]",
        values
            .iter()
            .map(i32::to_string)
            .collect::<Vec<_>>()
            .join(", ")
    )
}

/// A process's stacks as `item xN`, or `empty`.
fn stacks(stacks: &[ItemCount]) -> String {
    stacks
        .iter()
        .map(|stack| {
            if stack.is_empty() {
                "empty".to_owned()
            } else {
                format!("{} x{}", stack.item, stack.count)
            }
        })
        .collect::<Vec<_>>()
        .join(", ")
}

/// A block position's roll seed, mixed with the dimension so the same
/// coordinates in two levels do not share a sequence.
fn position_seed(dimension: &str, pos: [i32; 3]) -> u64 {
    let mut hash = 0xCBF2_9CE4_8422_2325_u64; // FNV-1a
    for byte in dimension.as_bytes() {
        hash ^= u64::from(*byte);
        hash = hash.wrapping_mul(0x0000_0100_0000_01B3);
    }
    let x = u64::from(pos[0] as u32);
    let y = u64::from(pos[1] as u32);
    let z = u64::from(pos[2] as u32);
    hash ^ (x << 42) ^ (y << 21) ^ z
}

/// A slot as the pure core's stack, empty when the slot is empty.
fn slot_stack(host: &dyn Host, slot: Option<&ItemStack>) -> ItemCount {
    match slot {
        Some(stack) => ItemCount::new(&stack.item().id(host), stack.count()),
        None => ItemCount::default(),
    }
}

/// Write the pure core's output stack back into `slot`, keeping the previous
/// stack's components when it is the same item. Only this mod's result item is
/// ever written: a different stack in the slot is not ours to replace, so the
/// writer leaves it alone instead of turning it into scrap (the review finding).
fn write_output(items: &mut [Option<ItemStack>], slot: usize, value: &ItemCount, key: ItemKey) {
    let Some(cell) = items.get_mut(slot) else {
        return;
    };
    match cell {
        Some(current) => {
            if current.item() != key {
                return;
            }
            if value.is_empty() {
                *cell = None;
            } else {
                let _ = current.set_count(value.count);
            }
        }
        None if !value.is_empty() => {
            *cell = ItemStack::new(key, value.count);
        }
        None => {}
    }
}

/// `ItemStack.shrink`: an input slot only ever loses items, so its stack keeps
/// its components and only the count moves.
fn write_input(items: &mut [Option<ItemStack>], slot: usize, value: &ItemCount) {
    match items.get_mut(slot) {
        Some(cell) if value.is_empty() => *cell = None,
        Some(Some(current)) if current.count() != value.count => {
            let _ = current.set_count(value.count);
        }
        _ => {}
    }
}

/// The result item's stack size, for the output-room check (`SCRAP` is the only
/// result the recipe table has).
fn max_stack(host: &dyn Host) -> u32 {
    SCRAP_KEY
        .get()
        .copied()
        .and_then(|key| host.max_stack_size(key))
        .unwrap_or(64)
        .max(1)
}

/// One machine: a block entity, ticked on the server.
pub(crate) struct MachinePart {
    pub(crate) machine: Machine,
}

#[mod_api::horizon_part]
impl BlockPart for MachinePart {
    /// A player's break that will drop the block (`IBlockExtension.onDestroyedByPlayer`,
    /// asked before the removal): the contents move aside into the block
    /// entity's saved data, so the engine's container spill finds an empty
    /// container, and [`carry_machine`] puts them on the block's own drop.
    ///
    /// A break that drops nothing (a creative break, a tool the block refuses)
    /// keeps the vanilla spill: the contents are not put on an item that will
    /// not be there.
    fn on_destroyed_by_player(
        &self,
        host: &mut dyn ServerHost,
        event: &mut OnDestroyedByPlayerEvent<'_>,
    ) -> Option<bool> {
        if event.will_harvest {
            stash_carried(host, event.pos);
        }
        None
    }
}

#[mod_api::horizon_part]
impl BlockEntityPart for MachinePart {
    /// `EntityBlock.newBlockEntity`: an empty saved compound; the tick fills it.
    fn block_entity(
        &self,
        _level: LevelSide,
        _event: &mut BlockEntityEvent<'_>,
    ) -> Option<Compound> {
        Some(Compound::new())
    }

    /// `EntityBlock.getTicker`: it ticks. Never clear a value an earlier mod set.
    fn block_entity_ticks(&self, _host: &dyn Host, event: &mut BlockEntityTicksEvent<'_>) {
        event.ticks = true;
    }

    /// One server tick: the machine's processes over one buffer. The payload is
    /// left `Changed` only when something moved, so an idle machine does not
    /// dirty its chunk every tick (the retired bundle's `mark_modified`
    /// condition).
    fn block_entity_tick(&self, host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
        let machine = self.machine;
        let processes = machine.processes();
        let slots = grid(machine);
        let pos = event.pos;
        let resized = event.entity.items.len() != slots;
        if resized {
            event.entity.items.resize(slots, None);
        }
        let mut saved = Tag::Compound(std::mem::take(&mut event.entity.nbt));
        let mut inputs: Vec<ItemCount> = (0..processes)
            .map(|process| slot_stack(&*host, event.entity.items[input_slot(process)].as_ref()))
            .collect();
        let mut outputs: Vec<ItemCount> = (0..processes)
            .map(|process| {
                slot_stack(
                    &*host,
                    event.entity.items[output_slot(machine, process)].as_ref(),
                )
            })
            .collect();
        let before_inputs = inputs.clone();
        let before_outputs = outputs.clone();
        let tick = Tick {
            operation: RECYCLING_OPERATION,
            max_stack: max_stack(&*host),
            seed: position_seed(host.dimension(), pos),
            forced_chance: forced_chance(&saved),
            lookup: &recycling::lookup,
        };
        // The two machines are the same operation with a different process
        // count and buffer: the factory runs a tier's processes, the recycler
        // its one.
        let (outcomes, state_changed) = match machine {
            Machine::Factory(tier) => {
                let before = read(&saved, tier);
                let mut factory = before.clone();
                let outcomes = factory_tick(&mut factory, &tick, &mut inputs, &mut outputs);
                let changed = factory != before;
                if changed {
                    write(&mut saved, &factory);
                }
                (outcomes, changed)
            }
            Machine::Recycler => {
                let before = read_recycler(&saved);
                let mut recycler = before.clone();
                let outcome = recycler.tick(&tick, &mut inputs[0], &mut outputs[0]);
                let changed = recycler != before;
                if changed {
                    write_recycler(&mut saved, &recycler);
                }
                (vec![outcome], changed)
            }
        };
        let changed =
            resized || state_changed || inputs != before_inputs || outputs != before_outputs;
        if let Tag::Compound(nbt) = saved {
            event.entity.nbt = nbt;
        }
        // Upstream's `active` block state, lit while a process runs and dark
        // when the machine idles or stalls. Set every tick: the game refuses an
        // unchanged state before it does any work, so only a flip updates
        // neighbours and clients.
        host.set_block_property(
            pos,
            ACTIVE_PROPERTY,
            if active(&outcomes) { "true" } else { "false" },
        );
        if !changed {
            *event.reply = BlockEntityTickReply::Unchanged;
            return;
        }
        if let Some(key) = SCRAP_KEY.get().copied() {
            for process in 0..processes {
                write_input(
                    &mut event.entity.items,
                    input_slot(process),
                    &inputs[process],
                );
                // Only a slot the tick changed is written: an untouched slot
                // (including one holding another item) stays exactly as it was.
                if output_changed(&before_outputs[process], &outputs[process]) {
                    write_output(
                        &mut event.entity.items,
                        output_slot(machine, process),
                        &outputs[process],
                        key,
                    );
                }
            }
        }
    }
}

/// The machines' items: placing one takes back the state and contents a broken
/// machine carried on it (`minecraft:block_entity_data`), as upstream's
/// `copy_components` moves them onto the item.
pub(crate) struct MachineItem;

#[mod_api::horizon_part]
impl ItemPart for MachineItem {
    /// `BlockItemExtension.onBlockPlacedBy`, after the engine applied the
    /// item's `minecraft:block_entity_data` to the new block entity: write the
    /// carried stacks back into its slots, clamped, and clear the key so they
    /// travel once.
    fn on_block_placed_by(&self, host: &mut dyn ServerHost, event: &mut OnBlockPlacedByEvent<'_>) {
        let block = event.state.block().id(&*host);
        if Machine::from_block(&block).is_none() {
            return;
        }
        restore_carried(host, event.pos);
    }
}

/// The machine at `pos` when what stands there is one of this mod's blocks: a
/// foreign block entity is not a machine (a chest must not be reported at 0 FE).
pub(crate) fn machine_at(
    host: &mut dyn ServerHost,
    pos: [i32; 3],
) -> Option<(Machine, mod_api::BlockEntityRef)> {
    let level = host.level(host.dimension())?;
    let id = level.block(&*host, pos)?.id(&*host);
    let machine = Machine::from_block(&id)?;
    host.block_entity(level, pos)
        .map(|entity| (machine, entity))
}

/// The per-process readout of a machine's saved state: its progresses and
/// cycle counters, one element per process.
fn state_of(saved: &Tag, machine: Machine) -> (Vec<i32>, Vec<i32>) {
    match machine {
        Machine::Factory(tier) => {
            let factory = read(saved, tier);
            (factory.progress_saved(), factory.cycles_saved())
        }
        Machine::Recycler => {
            let recycler = read_recycler(saved);
            (
                vec![recycler.progress],
                vec![i32::try_from(recycler.cycles).unwrap_or(i32::MAX)],
            )
        }
    }
}

/// `/mekmm info <pos>`: the report line, or `None` when no machine stands there.
pub(crate) fn info_line(host: &mut dyn ServerHost, pos: [i32; 3]) -> Option<String> {
    let level = host.level(host.dimension())?;
    let id = level.block(&*host, pos)?.id(&*host);
    let machine = Machine::from_block(&id)?;
    let entity = host.block_entity(level, pos)?;
    let saved = Tag::Compound(entity.data(&*host)?);
    let processes = machine.processes();
    let (progress, cycles) = state_of(&saved, machine);
    let mut inputs = vec![ItemCount::default(); processes];
    let mut outputs = vec![ItemCount::default(); processes];
    for process in 0..processes {
        inputs[process] = slot_stack(
            &*host,
            entity
                .item_slot(&*host, input_slot(process) as u32)
                .ok()
                .flatten()
                .as_ref(),
        );
        outputs[process] = slot_stack(
            &*host,
            entity
                .item_slot(&*host, output_slot(machine, process) as u32)
                .ok()
                .flatten()
                .as_ref(),
        );
    }
    let sight = Sight {
        id,
        capacity: machine.capacity(),
        pos,
        // The raw saved int, not the clamped read (the 0.1.0 readout).
        energy: int(&saved, "energy"),
        progress,
        cycles,
        inputs,
        outputs,
        forced: forced_chance(&saved),
    };
    Some(sight.line())
}

/// `/mekmm energy <amount> <pos>`: set the buffer's amount, the harness control
/// the in-game check uses. Answers with the amount it stored, or `None` when no
/// machine stands there.
pub(crate) fn set_energy(host: &mut dyn ServerHost, pos: [i32; 3], amount: i32) -> Option<i32> {
    let (machine, entity) = machine_at(host, pos)?;
    let energy = clamp_energy(amount, machine.capacity());
    let mut patch = Compound::new();
    patch.insert("energy".into(), Tag::Int(energy));
    // `merge_data` is `/data merge block`: it loads the patch and marks the chunk
    // changed, which is the `setChanged` the retired bundle had to fake.
    entity.merge_data(host, patch).ok().map(|_| energy)
}

/// `/mekmm chance <0|1|2> <pos>`: pin the roll off, on, or back to the real one.
/// Answers with the state it set, or `None` when no machine stands there.
pub(crate) fn set_chance(host: &mut dyn ServerHost, pos: [i32; 3], forced: i32) -> Option<String> {
    let (_machine, entity) = machine_at(host, pos)?;
    let mut data = entity.data(&*host)?;
    let state = match forced {
        0 | 1 => {
            data.insert(CHANCE_KEY.into(), Tag::Int(forced));
            format!("forced({})", forced == 1)
        }
        _ => {
            // Back to the real 17 % roll: the key is absent, as in 0.1.0.
            data.retain(|key, _| key.to_string_lossy() != CHANCE_KEY);
            "the real 17 % roll".to_owned()
        }
    };
    entity.replace_data(host, data).ok().map(|_| state)
}

/// `/mekmm progress <pos>`: the machine's progresses and cycle counters.
pub(crate) fn progress_line(host: &mut dyn ServerHost, pos: [i32; 3]) -> Option<String> {
    let (machine, entity) = machine_at(host, pos)?;
    let saved = Tag::Compound(entity.data(&*host)?);
    let (progress, cycles) = state_of(&saved, machine);
    Some(format!(
        "Progress {}/{RECYCLER_TICKS}, cycles {}.",
        numbers(&progress),
        numbers(&cycles)
    ))
}

/// Resolve `mekmm:scrap` once, during registration, for the output stacks.
pub(crate) fn remember_scrap(registrar: &mut dyn mod_api::Registrar) {
    let key = registrar.item_key(SCRAP);
    let _ = SCRAP_KEY.set(key);
}

/// Remember the five machine items, resolved during registration: `block_drops`
/// gets only a [`LevelHost`], so the table is its only way to know which item a
/// machine drops.
pub(crate) fn remember_machine_items(items: Vec<(Machine, ItemKey)>) {
    let _ = MACHINE_ITEMS.set(items);
}

/// The item a machine's block drops.
fn machine_item(machine: Machine) -> Option<ItemKey> {
    for (candidate, item) in MACHINE_ITEMS.get()? {
        if *candidate == machine {
            return Some(*item);
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_machine_opens_the_smallest_vanilla_grid_that_holds_its_slots() {
        for (machine, slots, menu, processes) in [
            (Machine::Factory(Tier::Basic), 9, "minecraft:generic_3x3", 3),
            (
                Machine::Factory(Tier::Advanced),
                18,
                "minecraft:generic_9x2",
                5,
            ),
            (
                Machine::Factory(Tier::Elite),
                18,
                "minecraft:generic_9x2",
                7,
            ),
            (
                Machine::Factory(Tier::Ultimate),
                27,
                "minecraft:generic_9x3",
                9,
            ),
            (Machine::Recycler, 9, "minecraft:generic_3x3", 1),
        ] {
            let container = container(machine);
            assert_eq!(grid(machine), slots, "{machine:?} grid");
            assert_eq!(container.slots, slots, "{machine:?} container slots");
            assert_eq!(container.menu, Some(menu.to_owned()), "{machine:?} menu");
            assert_eq!(
                container.inputs,
                (0..processes).collect::<Vec<_>>(),
                "{machine:?}: one input per process"
            );
            assert_eq!(
                container.outputs,
                (processes..2 * processes).collect::<Vec<_>>(),
                "{machine:?}: one output per process, after the inputs"
            );
            assert!(
                energy_slot(machine) < slots,
                "{machine:?}: the energy slot is inside the grid"
            );
            assert_eq!(
                container.faces,
                std::array::from_fn(|_| (0..slots).collect::<Vec<_>>()),
                "{machine:?}: automation reaches every slot from every face"
            );
        }
    }

    #[test]
    fn every_machine_declares_its_own_input_only_buffer() {
        for machine in Machine::ALL {
            let buffer = battery(machine);
            assert_eq!(buffer.capacity, machine.capacity(), "{machine:?} capacity");
            assert_eq!(
                buffer.max_insert,
                machine.capacity(),
                "{machine:?}: a side may fill it at the buffer's own rate"
            );
            assert_eq!(buffer.max_extract, 0, "{machine:?}: nothing may drain it");
            assert_eq!(buffer.insert_faces, [true; 6]);
            assert_eq!(buffer.extract_faces, [false; 6]);
        }
        assert_eq!(battery(Machine::Recycler).capacity, MACHINE_STORAGE);
    }

    #[test]
    fn a_fresh_compound_is_an_empty_machine() {
        for tier in Tier::ALL {
            assert_eq!(
                read(&Tag::Compound(Compound::new()), tier),
                Factory::new(tier),
                "{tier:?}"
            );
        }
        assert_eq!(
            read_recycler(&Tag::Compound(Compound::new())),
            Recycler::default(),
            "the recycler"
        );
        assert_eq!(forced_chance(&Tag::Compound(Compound::new())), None);
    }

    #[test]
    fn the_recycler_s_state_reads_back_from_the_compound_it_wrote() {
        let mut saved = Tag::Compound(Compound::new());
        let recycler = Recycler {
            energy: 7_500,
            progress: 42,
            cycles: 3,
        };
        write_recycler(&mut saved, &recycler);
        assert_eq!(read_recycler(&saved), recycler, "round-trip");
        assert_eq!(
            saved.get("energy"),
            Some(&Tag::Int(7_500)),
            "the buffer is the int `energy` the energy capability reads"
        );
        assert_eq!(
            saved.get("progress"),
            Some(&Tag::IntArray(vec![42])),
            "one progress element, the factory's shape"
        );
        assert_eq!(
            saved.get("cycles"),
            Some(&Tag::IntArray(vec![3])),
            "so is the roll's counter"
        );
    }

    #[test]
    fn the_tick_s_state_reads_back_from_the_compound_it_wrote() {
        let mut saved = Tag::Compound(Compound::new());
        let factory = Factory {
            tier: Tier::Advanced,
            energy: 10_000,
            progress: vec![0, 60, 199, 0, 3],
            cycles: vec![3, 1, 0, 2, 5],
        };
        write(&mut saved, &factory);
        assert_eq!(
            read(&saved, Tier::Advanced),
            factory,
            "energy, progress and cycles round-trip"
        );
        assert_eq!(
            saved.get("energy"),
            Some(&Tag::Int(10_000)),
            "the buffer is the int `energy` the energy capability reads"
        );
        assert_eq!(
            saved.get("progress"),
            Some(&Tag::IntArray(vec![0, 60, 199, 0, 3])),
            "the progress is upstream's IntArray"
        );
        assert_eq!(
            saved.get("cycles"),
            Some(&Tag::IntArray(vec![3, 1, 0, 2, 5])),
            "so is the roll's counter"
        );
    }

    #[test]
    fn the_chance_override_is_only_the_two_pinned_values() {
        let mut saved = Tag::Compound(Compound::new());
        for (value, expected) in [(0, Some(false)), (1, Some(true)), (2, None)] {
            if let Tag::Compound(nbt) = &mut saved {
                nbt.insert(CHANCE_KEY.into(), Tag::Int(value));
            }
            assert_eq!(forced_chance(&saved), expected, "test_chance {value}");
        }
    }

    #[test]
    fn the_info_line_names_the_tier_and_its_own_buffer() {
        let sight = Sight {
            id: Tier::Basic.block().to_owned(),
            capacity: Tier::Basic.storage(),
            pos: [8, 64, 8],
            energy: 10_000,
            progress: vec![0, 0, 0],
            cycles: vec![1, 0, 0],
            inputs: vec![ItemCount::default(); 3],
            outputs: vec![
                ItemCount::new("mekmm:scrap", 1),
                ItemCount::default(),
                ItemCount::default(),
            ],
            forced: Some(true),
        };
        assert_eq!(
            sight.line(),
            "mekmm:basic_recycling_factory at 8,64,8: 10000/30000 FE, progress [0, 0, 0]/200, \
             cycles [1, 0, 0], in [empty, empty, empty], out [mekmm:scrap x1, empty, empty], \
             chance forced(true)"
        );
        let plain = Sight {
            forced: None,
            ..sight
        };
        assert!(
            plain.line().ends_with("out [mekmm:scrap x1, empty, empty]"),
            "the real roll adds no suffix"
        );

        let advanced = Sight {
            id: Tier::Ultimate.block().to_owned(),
            capacity: Tier::Ultimate.storage(),
            energy: 0,
            progress: vec![0; 9],
            cycles: vec![0; 9],
            inputs: vec![ItemCount::default(); 9],
            outputs: vec![ItemCount::default(); 9],
            forced: None,
            ..plain
        };
        assert_eq!(
            advanced.line(),
            "mekmm:ultimate_recycling_factory at 8,64,8: 0/90000 FE, progress \
             [0, 0, 0, 0, 0, 0, 0, 0, 0]/200, cycles [0, 0, 0, 0, 0, 0, 0, 0, 0], in [empty, \
             empty, empty, empty, empty, empty, empty, empty, empty], out [empty, empty, empty, \
             empty, empty, empty, empty, empty, empty]"
        );
    }

    #[test]
    fn the_info_line_names_the_recycler_and_its_buffer() {
        let sight = Sight {
            id: "mekmm:recycler".to_owned(),
            capacity: Machine::Recycler.capacity(),
            pos: [12, 66, 8],
            energy: 10_000,
            progress: vec![0],
            cycles: vec![1],
            inputs: vec![ItemCount::default()],
            outputs: vec![ItemCount::new("mekmm:scrap", 1)],
            forced: Some(true),
        };
        assert_eq!(
            sight.line(),
            "mekmm:recycler at 12,66,8: 10000/20000 FE, progress [0]/200, cycles [1], \
             in [empty], out [mekmm:scrap x1], chance forced(true)"
        );
    }

    #[test]
    fn the_carried_payload_is_the_vanilla_block_entity_data_without_the_engine_s_items() {
        let type_id = Machine::Factory(Tier::Basic).block();
        let mut saved = Compound::new();
        saved.insert("energy".into(), Tag::Int(0));
        saved.insert("progress".into(), Tag::IntArray(vec![60, 0, 0]));
        saved.insert("cycles".into(), Tag::IntArray(vec![0, 0, 0]));
        saved.insert(
            "Items".into(),
            Tag::List(vec![Tag::Compound(Compound::new())]),
        );
        saved.insert("id".into(), Tag::String(type_id.into()));
        saved.insert("x".into(), Tag::Int(3));
        saved.insert(
            CARRIED_KEY.into(),
            Tag::List(vec![Tag::Compound(Compound::new())]),
        );
        let patch = carried_payload(&Tag::Compound(saved), type_id)
            .expect("a break with contents carries a payload");
        let mut expected = Compound::new();
        expected.insert("energy".into(), Tag::Int(0));
        expected.insert("progress".into(), Tag::IntArray(vec![60, 0, 0]));
        expected.insert("cycles".into(), Tag::IntArray(vec![0, 0, 0]));
        expected.insert(
            CARRIED_KEY.into(),
            Tag::List(vec![Tag::Compound(Compound::new())]),
        );
        expected.insert("id".into(), Tag::String(type_id.into()));
        assert_eq!(
            Tag::Compound(patch).get(BLOCK_ENTITY_DATA),
            Some(&Tag::Compound(expected)),
            "the vanilla component carries the saved compound tagged with the type id, \
             never the engine's own Items or identity keys"
        );
        assert_eq!(
            carried_payload(&Tag::Compound(Compound::new()), type_id),
            None,
            "a break that moved nothing aside carries no payload"
        );
        let mut emptied = Compound::new();
        emptied.insert(CARRIED_KEY.into(), Tag::List(Vec::new()));
        assert_eq!(
            carried_payload(&Tag::Compound(emptied), type_id),
            None,
            "an empty carried list is no payload either"
        );
    }
}
