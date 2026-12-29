# The Legend of Zelda (NES) · First Quest reference

This folder contains the enumeration for a low-risk progression search. It covers all 128 overworld screens and all nine dungeons. The dungeon index includes 236 main rooms and 20 separate cellar or passage records. It works with the unmodified North American NES First Quest, using PRG0 as the reference.

| Start here                                                    | Contents                                                                                                                                                                                                         |
| ------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [PLAN.md](PLAN.md)                                            | The agreed enumeration plan                                                                                                                                                                                      |
| [INDEX.md](INDEX.md)                                          | Every indexed pickup, merchant and price, 14 hidden Rupee payouts, five overworld Heart Containers, Fairy refills, gambling, farm candidates, all overworld screens, and dungeon rooms for each pickup           |
| [APPROACHES.md](APPROACHES.md)                                | Local paths that trade risk, keys, bombs, gear, and distance. Includes early key dips, dungeon boss and Triforce options, ways back out after an item, and routes from the Fairies to selected overworld targets |
| [ROOM-RISK.md](ROOM-RISK.md)                                  | Enemy counts, important tactics and heart and gear estimates for crossing, interacting, clearing, or fighting a boss. Each action has no-potion, blue-potion, and red-potion cases                               |
| [inventory.json](inventory.json)                              | Screen and room records, directional connections, pickup prerequisites, drop tables, and Recorder destinations                                                                                                   |
| [approaches.json](approaches.json) and [risk.json](risk.json) | Search inputs, ordered actions, resource accounting, on-path resupply, typical and conservative health traces, and the room estimates                                                                            |

## Local findings

- Level 1 can export two keys with zero keys and zero bombs on entry. The Keese room [`L1:72`](ROOM-RISK.md#l1-72) lies west of the entrance. A Stalfos in [`L1:74`](ROOM-RISK.md#l1-74) carries the east-room key. Level 2 also has a zero-cost two-key dip. Its free key is at [`L2:6C`](ROOM-RISK.md#l2-6c) and its entrance-side fight for a key is at [`L2:7E`](ROOM-RISK.md#l2-7e).
- Level 5’s tunnels and bomb walls can cut exposure on the way to the Recorder, but its own staircase calls for a six–Blue Darknut clear in [`L5:05`](ROOM-RISK.md#l5-05). Level 6 has a route to the Red Gohma Heart Container with two starting keys and one Bomb, and a route with three keys and zero Bombs. Gohma takes one arrow through the open eye. The approach is where the Wizzrobes and health reserves matter.
- Both indexed approaches to the Magical Key pass Blue Gohma in [`L8:1E`](ROOM-RISK.md#l8-1e). The smaller key budget costs two additional Bombs. Treat the stair after Gohma, the earlier Darknut rooms, and the way back to the entrance as part of the same item dip.

## How to read a location or budget

- `H8` is the starting screen. Letters run west to east. Numbers run north to south. A location such as `L5:05` uses the level number and a hexadecimal room ID from one of the game’s two 16-by-8 dungeon room grids. Rows and columns in the machine-readable files are one-based. An overworld secret’s column and row refer to its 16-by-11 visible play area, excluding the status bar.
- Entering, crossing, and clearing a room are distinct actions. `L5:05`, for example, requires clearing the Blue Darknuts before pushing the block for the Recorder stairs. The Raft stairs in `L3:69` are already present. The Bombs in that same room appear after a clear.
- `minimum_entry` is the largest cumulative shortfall _before_ each required spend. `net_change` is the total gain or spend. By default, the only guaranteed pickup credited is the named target. `with_on_path_pickups` shows optional en-route pickup trades and includes any extra combat. The early key dips already include every key they claim. Their budgets start from an unvisited dungeon.
- A locked door spends one shared Small Key on first opening, unless Link has the Magical Key. A cracked wall takes one Bomb and usually stays open from both sides. A shutter can have a different rule in each direction. A plain false wall uses a sustained push in the indexed direction. A dungeon push block activates after the foes that count for the clear are gone.
- Link starts with three hearts and a Small Shield. A White Sword needs five maximum hearts, and a Magical Sword needs twelve. Rings reduce incoming damage to one-half (Blue) or one-quarter (Red). A Heart Container adds one maximum heart and one current heart. A Triforce fragment provides a full refill and returns Link to the entrance. A Fairy pool can be revisited. The Letter only has to be shown once to unlock medicine shops. A Blue Potion provides one full refill for 40 Rupees. A Red Potion provides two for 68 Rupees.
- Bomb packs give four, up to capacity. The two 100-Rupee bomb upgrades in `L5:17` and `L7:48` each raise capacity by four and refill the supply. A plan that uses the upgrade as a refill should apply that state change explicitly. Arrows spend one Rupee per shot. Boss ammo in the budget is the indicated minimum with clean hits and the ordinary method. Bring a miss allowance for a practical attempt. The Blue Gohma allowance uses Wooden Arrows. One Silver Arrow also works.
- For a later route search, carry opened doors, one-time pickups and cave reveals, maximum and current hearts, shared keys, inventory and consumables, and Triforce progress. Track the two-item Heart Container or potion gifts as mutually exclusive. Cap the purse at 255. Keep ordinary enemy drops optional, and treat the door-repair charge as an automatic debit capped by the Rupees on hand.

## Risk and verification

The local ratings use a five-point scale from routine to severe. They assume a player who recognizes the room and can execute ordinary positioning. The route estimates carry health through the actual ordered actions. They start at full health, test a one-heart-short entry separately, and give both Red Potion doses their own state. Before counting a heal in the conservative case, the model looks for a safe moment at the previous transition. Boss attack cycles, blocks, traps and shop interactions can produce different risks even with the same enemy count. A negative estimated margin indicates that this model ran out of health before the next reliable recovery. It is an estimate from compounded exposure, never a measured death probability.

The paths were checked against the extracted room graph and selected guide routes. The overworld walk graph comes from alignments of traversable border squares, with documented hidden borders, warps, rafts and maze moves. Internal overworld positioning remains approximate. Dungeon water gates use a room-floor model for the recorded entry and exit sides. The Level 3 Raft has an explicit cellar entry because the game’s stairs lookup can scan past the nominal empty cellar list. Room enemies represent fresh entries. The model uses a short recent-clear window, so verify enemy persistence when planning a long retreat. A full emulator playthrough, exact low-health potion reaction windows, and every candidate border crossing remain unverified.

The local search compares a handful of cost preferences and a bounded set of key pickups. The next phase can use the reference data and event records to choose a global dungeon order, schedule purchases and compare side trips.

### Sources

- Names, combat basics, potions, ammo, and Triforce recovery. [Nintendo instruction booklet](https://www.nintendo.co.jp/clv/manuals/en/pdf/CLV-P-NAANE.pdf)
- PRG0 program-flow annotations for door types, stairs, room items, cave logic, and the drop tables. [Aldo Núñez’s disassembly at the indexed revision](https://github.com/aldonunez/zelda1-disassembly/tree/50a1c869a8d8e2eb8b5b60acea325f44b4341762)
- Annotated bank listings for the numeric location, room, and enemy data. [Cyneprepou4uk’s source at the indexed revision](https://github.com/cyneprepou4uk/NES-Games-Disassembly/tree/df2c8e55e7f13e5792482527db9e7c9e4a84c6e1/The%20Legend%20of%20Zelda)
- Independent checks of the dungeon room counts, fixed items, enemy groups, and cave coordinates. [Mt. Wildwood labyrinths](https://zelda.mtwildwood.net/legend-of-zelda-nes/labyrinths/), [Mt. Wildwood overworld](https://zelda.mtwildwood.net/legend-of-zelda-nes/overworld/), [ZeldaCollection First Quest interactive map](https://zeldacollection.de/en/walkthroughs/the-legend-of-zelda/the-legend-of-zelda-interactive-map-first-and-second-quests/)
- The concealed north edge from `P2` into `P1` is a manual map correction. [First Quest overworld map notes](https://en.wikibooks.org/wiki/The_Legend_of_Zelda/Overworld/Quest_1), [First Quest shops and money field guide](https://pixelguides.org/the-legend-of-zelda/shops-and-money/)

### Rebuild and check

The Python scripts use only the standard library. Keep the source checkouts outside this folder. Pass the directory containing `bank_05.asm`, `bank_06.asm`, and `bank_val.inc`, followed by the `src` directory from the PRG0 annotations. Use the revisions above. The generated reference requires no ROM to rebuild or read.

```sh
python3 -B build_inventory.py /path/to/bank-listings /path/to/zelda1-disassembly/src
python3 -B build_approaches.py
python3 -B build_reference.py
```

The final command checks coverage and internal references before regenerating the three readable indexes. It checks every dungeon’s main room and fixed Small Key totals, the permanent equipment, Maps and Compasses, all 13 Heart Containers, all eight Triforce fragments, the Rupee caches and potion shops, and that every indexed target has a path in the model.
