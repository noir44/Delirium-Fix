# Delirium Fix (`DelFix`)

Small fixes and compatibility patches (third-party mods and vanilla) for the
Delirium Project Zomboid Build 42 server.

## Common Sense (`BB_CommonSense`, Workshop 2875848298)

Based on *Common Sense Patch [B42.13+]* by FeedeameEsta (Workshop 3667553980,
since removed). Common Sense itself is by BitBraven; all credit to the authors.

- `CS_recipes.txt` override keeps `CleanBandageWithAlcohol` but with
  `[RubbingAlcohol]`: the `Alcohol` fluid was renamed in B42.14+, and the old
  name stops the server from loading the world (`Fluid not found: Alcohol`).
  The patch this is based on removed the recipe instead.
- `CS_fixing.txt` in B42 syntax (the B41 one crashed the vehicle mechanics menu).
- Crowbar prying of doors, windows and vehicle doors done on the server in MP.
- Obvious Collecting gives items on the server in MP.
- Fireplace/BBQ/campfire fuel menus restored to vanilla signatures.
- Wash menu, OnCraft and inventory fluid-container overrides of Common Sense
  disabled (vanilla behaviour).
- Lua error guards: gun stats HUD, recipe code, vehicle dashboard, world
  context menu.
- Auto-rack after reload.

**Load order:** `\DelFix` must come after `\BB_CommonSense` in `Mods=`. Files
keep the patch's paths on purpose: some replace Common Sense files with the same
path, the rest must load after Common Sense files.

## Ammo Maker (`ammomaker`, Workshop 2788256295), optional

Nothing of Ammo Maker is copied or changed; Delirium Fix only wraps one of its
global functions on the server and does nothing when Ammo Maker is not loaded.

- Sandbox `DelFix.AmmoMakerDropCasings` (default off): casings are not put on
  the ground at all (shots, reloads, full inventory). Brass catchers and
  casings returned into the inventory keep working.
- Ammo Maker keeps a global ModData record of every casing dropped on the
  ground and forgets it only when that square is loaded with the casing still
  there, so the list only grows. Records older than Ammo Maker's
  `DroppedCasingsLifetime` are removed every ten in-game minutes; younger ones
  stay, so casings lying on the ground now are still cleaned up by Ammo Maker.

## '83 GMC G-Series Vans (`83gmcGseriesVans`, Workshop 3799732653), optional

KI5's van files are not copied or changed.

- Purple paint for the G1500 LWB van (`Base.83gmcG1500lwb`), an 11th skin next
  to KI5's ten. It is picked at random like the others when a van spawns; vans
  already in the world keep their colour.
- `scripts/vehicles/DF_83gmcGseriesVans_skins.txt` holds only the extra `skin`
  block: a second `vehicle` block with the same name is loaded on top of the
  first one and appends skins.

**Load order:** `\DelFix` must come after `\83gmcGseriesVans` in `Mods=`
(`mod.info` also says `loadModAfter`). Loaded before it, the purple skin
becomes skin 0 and every existing van shifts to the next colour.

## Vanilla farming: longer last stage before rot

The last stage of a crop (seed-bearing, still harvestable) lasts `rotTime`
game hours, or half of `timeToGrow` when the crop has none, and then the plant
rots. On a server with 16 game days per real day that is 13-45 real hours, so
gardens rot while their owners are offline.

- Sandbox `DelFix.FarmingRotTimeMultiplier` (default 10, 1 = vanilla)
  multiplies that time. Growth, yield and the other stages are unchanged.
- Applied when a plant enters the last stage: plants already in it keep the
  deadline they had.
- Server-side wrapper of `farming_vegetableconf.grow`
  (`server/FarmingPatch/DF_FarmingRotTime.lua`), so it also covers modded
  crops added to `farming_vegetableconf.props`.

## True Music Jukebox (`TrueMusicJukebox`, Workshop 3398874593), optional

Own songs on cassettes for the jukebox. Nothing of True Music is copied or
changed; icons and the world model are the jukebox mod's own.

- `Kukhari z sokyroiu` — `DelFix.CassetteKukhariZSokyroyu`.
- `Ipkees` — `DelFix.CassetteIpkees`.
- `Nezlamnyi punkt` / `(Remix)` — `DelFix.CassetteNezlamnyiPunktV1`, `DelFix.CassetteNezlamnyiPunktV2`.
- `Mertvi vzhe idut` — `DelFix.CassetteMertviVzheIdut`.
- `Oi tsvyntar tsvyntar` / `(Remix)` — `DelFix.CassetteOiTsvyntar`, `DelFix.CassetteOiTsvyntarRemix`.
- `Zombie World` (RU «Мир зомби») — `DelFix.CassetteMirZombi`: the five songs above
  without the remixes in one 16-minute track; the song list is in the item tooltip
  (`Tooltip.json`, EN, RU, UA).
- Not spawned in the world, given by admins.
- Adding a song: `.ogg` in `media/sound/DelFixMusic/`, a `sound` and an `item`
  with the same name in `scripts/DF_TrueMusic.txt`, a `GlobalMusic` line in
  `lua/shared/TrueMusicPatch/DF_TrueMusicTracks.lua`, the name in
  `ItemName.json` (EN, RU, UA). The name must contain `Cassette`, must not
  start with `TC` and must be unique across all mods: the jukebox finds the
  sound by the item type without the module.

### Cassettes in radios and car radios

Without the original True Music the cassettes played only in the jukebox.
Now a radio with the vanilla media slot (the Premium Technologies radio,
`Base.RadioRed`) also plays them, in the hands, on the back or on the floor,
and so does a car radio when it is that radio. Vanilla puts it into about
half of the cars and always into Modern/Luxury models; other cars get a deck
by swapping the radio with a screwdriver. The heavy Premium Technologies ham
radio (`Base.HamRadio1`) plays them too: standing in a room or installed in a
car with a ham radio slot, vanilla or modded; the military and makeshift ham
radios do not. The CD player and TVs take no tapes.

- The radio window has a "Cassette" section under "Media": Insert/Eject and
  Play/Stop; a cassette can also be dragged onto the slot.
- It plays while the radio is on (batteries or car power, as vanilla) and
  loops. Volume is the radio's volume, heard up to about 20 tiles; the
  radio's own static is muted meanwhile.
- A radio keeps its cassette when picked up, dropped or moved as furniture. In a car the
  cassette belongs to the car, not to the radio: after a radio swap it is
  still there and can be ejected (played again once a deck radio is back).
- Rewritten for this server, nothing copied from True Music.

## Player corpses in car trunks

A player corpse could not be picked up or put into a trunk: it vanished until
relog. The engine writes a corpse item into a fixed 20000-byte buffer, and the
corpse carries a copy of the character's mod data. Lifestyle keeps every
learned song in it, hundreds of tables, so the buffer overflowed
(`BufferOverflowException` in the server log).

- Before a corpse is grabbed or dropped into a container, its mod data is
  estimated; above about 4000 bytes the largest tables are removed from the
  corpse copy until it fits. The living character is never touched.
- Each cut is printed to the log: `[DelFix] corpse modData cut before ...`.
- Clothes and inventory use the same buffer: a corpse with packed pockets can
  still overflow, empty them first.
- `lua/shared/CorpsePatch/DF_CorpseModData.lua`, wrappers of
  `ISGrabCorpseAction.new` and `ISDropCorpseIntoContainer.new`/`complete`.

## Vanilla 42.22: reload error with webbing or a chest rig

Reloading or racking a shotgun or a revolver while wearing an item that speeds
up magazine reloads (ALICE webbing, chest rig) but no ammo strap failed with
`attempted index: getClothingItemName of non-table: null` in
`ISReloadWeaponAction.setReloadSpeed`, and the action was cancelled.

- `lua/shared/ReloadPatch/DF_ReloadSpeed.lua` replaces
  `ISReloadWeaponAction.setReloadSpeed` with the vanilla 42.22 logic plus a nil
  check for the ammo strap and a `HandWeapon` check before
  `getMagazineType()` (the item in hand can be a magazine). Reload speed
  bonuses are unchanged.
- Same idea as *Reload Those Weapons Again* by Marz (Workshop 3837229266,
  `ReloadBackAgain`); do not enable both, either one is enough.

## Unplugging fridges and freezers

Open a fridge or freezer: two buttons under the container in the loot window,
like the stove's. **Turn off** / **Turn on** - an unplugged one draws no
generator fuel or grid power and keeps nothing cold; the loot panel shows it
as *Fridge (Unplugged)*. **Auto-off: on/off** - switches it off whenever it is
empty and back on when something is put in. No right-click menu entries.

- The plug state is the container type: `fridge` <-> `fridgeoff`,
  `freezer` <-> `freezeroff`. It is saved with the world. `IsFridge` is cleared
  on vanilla fridge tiles at boot, otherwise a `fridgeoff` would still cool.
- In MP the server decides: the player must be within 3 tiles and allowed to
  loot in the safehouse. Multi-tile units toggle as a whole.
- Glass-door display coolers also lose their light and glow while unplugged.
- **Before removing Delirium Fix, plug everything back in**: without it an
  unplugged fridge stays a dead container forever.
- Same idea as *Nick's Turn Off Fridges* by Nick (Workshop 3778868211,
  `NicksTurnOffFridges`), rewritten; do not enable both. Files:
  `lua/*/FridgePatch/`.

## Milk (formerly Delirium Milk)

Merged from the separate mod *Delirium Milk* (`DelMilk`). Sandbox option
names (`DelMilk.*`, now on the Delirium Fix page), the sour milk fluid
(`DelSourMilk`) and the state kept on animals and containers are unchanged,
so existing settings and stored milk carry over. **Remove `DelMilk` from
`Mods=`**: while it is enabled, the milk part of Delirium Fix stays off.

- Cows dry off `LactationDays` (300) game days after calving instead of giving
  milk all year; the udder is capped at `UdderCapPercent` (100) of its genetic
  maximum, so an unmilked cow is never hurt.
- Cow, sheep and animal milk in any container turns into sour milk after
  `SpoilDays` (10) game days, slower in a powered fridge or freezer
  (`FridgePercent`, `FreezerPercent`). Checked around online players within
  `ScanRadius` tiles.
- Fixed on the move: milk in a bottle or bucket lying in the world (placed or
  dropped) now sours too. The world object takes the fluid over from the item,
  and the old code only looked at the item.
- `lua/server/MilkPatch/DF_Milk.lua`, `scripts/DelMilk_fluids.txt`.

## Heavy chain into links

Recipe *Saw Chain into Links* (Metalworking): a heavy chain and a metal saw
give 2 heavy chain links. Vanilla has no way to get links except foraging
(rare artifact), and Lifestyle inventions use them as a metalwork part.
`scripts/DF_ChainRecipes.txt`, modelled on vanilla *Saw Bar*.

## Sapph's Cooking (`SapphCooking_B42`, Workshop 3409143790), optional

Players reported items being duplicated while cooking.

- The engine never uses up a fluid container (bowl, jar, bucket, saucepan, wok)
  that is a plain recipe input: `CraftRecipeData.processDestroyAndUsedItems`
  skips non-`ItemCount` inputs with a `FluidContainer`. Twelve Sapph recipes
  take the empty container that way, so it stayed and the filled one was made
  too.
- Sapph's `SapphCreatePrep` (and `Cooked`, `Three`) removed every consumed fluid
  container from the main inventory by hand, on the server only: not from bags
  or counters (dupe), with no message to the client (ghost item), and also the
  bottle a recipe only pours milk or water from.
- Fix: those three functions are replaced with the same food sums plus, for the
  twelve recipes only, removal of the item used for the container input, from
  wherever it lies, synced to clients. *Make Bowl of Jello* had no OnCreate; it
  gets one. *Blend Pesto* and *Blend Pesto2* now take an empty bowl, since the
  pesto bowl gives one back.
- `SapphBrewCoffee` and `SapphCottonCandy` now send the item they add to the
  client (before, it appeared only after relogging).

The recipes are not copied: a `craftRecipe` block with an existing name does
not replace the recipe, it adds its inputs to it, and a duplicated input stops
the server from starting. `scripts/DF_SapphCooking_recipes.txt` only adds the
Jello OnCreate and the pesto bowl; the rest is
`lua/server/SapphCookingPatch/DF_SapphCooking.lua`.
