#!/usr/bin/env python3
"""Extract a non-playable First Quest location index from annotated PRG listings."""

import argparse
from collections import Counter, deque
import json
from pathlib import Path
import re


HERE = Path(__file__).resolve().parent
LISTING_REV = "df2c8e55e7f13e5792482527db9e7c9e4a84c6e1"
ANNOTATIONS_REV = "50a1c869a8d8e2eb8b5b60acea325f44b4341762"
ENTRANCES = ["H4", "M4", "E8", "F5", "L1", "C3", "C5", "N7", "F1"]
DIRECTIONS = {"N": (-16, "S"), "S": (16, "N"), "W": (-1, "E"), "E": (1, "W")}
DOORS = ["open", "wall", "false_wall", "false_wall", "bomb", "key", "key", "shutter"]
TRIGGERS = [
    "none",
    "clear",
    "ringleader",
    "Ganon_defeated",
    "push_block_door",
    "push_block_stairs",
    "pay_toll",
    "clear_for_item",
]
ITEMS = [
    "Bombs",
    "Wooden Sword",
    "White Sword",
    "Magical Sword",
    "Food",
    "Recorder",
    "Blue Candle",
    "Red Candle",
    "Wooden Arrow",
    "Silver Arrow",
    "Bow",
    "Magical Key",
    "Raft",
    "Stepladder",
    "Triforce of Power",
    "Five Rupees",
    "Magical Rod",
    "Book of Magic",
    "Blue Ring",
    "Red Ring",
    "Power Bracelet",
    "Letter",
    "Compass",
    "Map",
    "Rupee",
    "Small Key",
    "Heart Container",
    "Triforce fragment",
    "Magical Shield",
    "Wooden Boomerang",
    "Magical Boomerang",
    "Blue Potion",
    "Red Potion",
    "Clock",
    "Heart",
    "Fairy",
]
OBJECTS = {
    0x01: "Blue Lynel",
    0x02: "Red Lynel",
    0x03: "Blue Moblin",
    0x04: "Red Moblin",
    0x05: "Blue Goriya",
    0x06: "Red Goriya",
    0x07: "Red Octorok (slow)",
    0x08: "Red Octorok (fast)",
    0x09: "Blue Octorok (slow)",
    0x0A: "Blue Octorok (fast)",
    0x0B: "Red Darknut",
    0x0C: "Blue Darknut",
    0x0D: "Blue Tektite",
    0x0E: "Red Tektite",
    0x0F: "Blue Leever",
    0x10: "Red Leever",
    0x11: "Zora",
    0x12: "Vire",
    0x13: "Zol",
    0x14: "Gel",
    0x15: "Gel",
    0x16: "Pols Voice",
    0x17: "Like Like",
    0x18: "Digdogger child",
    0x1A: "Peahat",
    0x1B: "Keese",
    0x1C: "Keese",
    0x1D: "Keese",
    0x1E: "Armos",
    0x1F: "Falling rocks",
    0x20: "Falling rocks",
    0x21: "Ghini",
    0x22: "Gravestone Ghini",
    0x23: "Blue Wizzrobe",
    0x24: "Red Wizzrobe",
    0x27: "Wallmaster",
    0x28: "Rope",
    0x2A: "Stalfos",
    0x2B: "Bubble",
    0x2C: "Bubble",
    0x2D: "Bubble",
    0x2F: "Pond Fairy",
    0x30: "Gibdo",
    0x31: "Dodongo",
    0x32: "Dodongo",
    0x33: "Blue Gohma",
    0x34: "Red Gohma",
    0x35: "Rupee stash",
    0x36: "Hungry Goriya",
    0x37: "Zelda",
    0x38: "Digdogger (one child)",
    0x39: "Digdogger (three children)",
    0x3A: "Red Lanmola",
    0x3B: "Blue Lanmola",
    0x3C: "Manhandla",
    0x3D: "Aquamentus",
    0x3E: "Ganon",
    0x3F: "Guard fire",
    0x40: "Standing fire",
    0x41: "Moldorm",
    0x42: "Gleeok (one head)",
    0x43: "Gleeok (two heads)",
    0x44: "Gleeok (three heads)",
    0x45: "Gleeok (four heads)",
    0x47: "Patra (expanding)",
    0x48: "Patra (orbiting)",
    0x49: "Blade traps",
    0x4A: "Blade traps",
    0x4B: "Old Man",
    0x4C: "Old Man",
    0x4D: "Old Man",
    0x4E: "Old Man",
    0x4F: "Old Man",
    0x50: "Old Man",
    0x51: "Money or Life",
    0x52: "Old Man",
    0x5E: "Recorder pond",
}


def listing_bytes(path, constants):
    result = {}
    for line in path.read_text().splitlines():
        match = re.search(r"0x([0-9A-F]+) \S+:\s+((?:[A-F0-9]{2} +)+)(.*)", line)
        if not match:
            continue
        address, encoded, assembly = match.groups()
        values = [int(value, 16) for value in encoded.split()]
        if assembly.startswith(".byte"):
            parts = assembly.partition(";")[0][len(".byte") :].split(",")
            if len(parts) > len(values):
                for token in parts[len(values) :]:
                    token = token.strip()
                    values.append(
                        int(token[1:], 16)
                        if token.startswith("$")
                        else constants[token]
                    )
        for index, value in enumerate(values):
            offset = int(address, 16) + index
            if offset in result and result[offset] != value:
                raise ValueError(f"Conflicting data at {offset:#x}")
            result[offset] = value
    return result


def coordinate(room):
    return f"{chr(65 + room % 16)}{room // 16 + 1}"


def room_id(level, room):
    return f"L{level}:{room:02X}"


def neighbor(room, direction):
    if direction == "W" and room % 16 == 0 or direction == "E" and room % 16 == 15:
        return None
    target = room + DIRECTIONS[direction][0]
    return target if 0 <= target < 128 else None


def table(data, address, size):
    return [data[offset] for offset in range(address, address + size)]


def level_info(data, level):
    address = 0x19310 + 252 * level
    # Index only the individual bytes used by the reference. Palette command
    # operands in the listing are not consistently expanded to individual bytes.
    return [data.get(address + offset) for offset in range(252)]


def counts(data, start, code, count):
    if code == 0:
        return {}
    if code >= 0x62:
        offset = start[code - 0x62]
        objects = table(data, 0x14686 + offset, count)
    else:
        objects = [code] * (1 if 0x32 <= code < 0x62 else count)
    actors = Counter()
    for obj in objects:
        if obj:
            actors[OBJECTS.get(obj, f"Object ${obj:02X}")] += {0x49: 6, 0x4A: 4}.get(
                obj, 1
            )
    return dict(actors)


def room_fields(bank, info, list_data, offsets, room):
    a, b, c, d, e, f = [bank[base + room] for base in range(0, 768, 128)]
    code = (c & 0x3F) | (d & 0x80) >> 1
    actors = counts(list_data, offsets, code, info[0x24 + (c >> 6)])
    return a, b, d, e, f, actors


def dungeon_sources(bank, info, level):
    entrance, boss, triforce = info[0x2F], info[0x44], info[0x30]
    cellars = [value for value in info[0x34:0x3E] if value != 0xFF]
    if level == 3:
        # The staircase in room $69 is present in the floor layout. HandleWarps
        # scans beyond the ten empty array entries and reaches the cellar $0F.
        assert bank[0x0F] == bank[128 + 0x0F] == 0x69
        cellars.append(0x0F)
    cellar_endpoints = {room: [bank[room], bank[128 + room]] for room in cellars}
    reached = {entrance}
    pending = deque([entrance])
    while pending:
        room = pending.popleft()
        if room in cellar_endpoints:
            targets = [value for value in cellar_endpoints[room] if value in range(128)]
        else:
            targets = [
                cellar for cellar, ends in cellar_endpoints.items() if room in ends
            ]
            doors = door_codes(bank[room], bank[128 + room])
            targets += [
                neighbor(room, direction)
                for direction, door in doors.items()
                if door != "wall"
            ]
        for target in targets:
            if target is not None and target not in reached:
                reached.add(target)
                pending.append(target)
    return reached, cellar_endpoints, entrance, boss, triforce


def door_codes(a, b):
    return {
        direction: DOORS[byte >> shift & 7]
        for direction, byte, shift in [
            ("N", a, 5),
            ("S", a, 2),
            ("W", b, 5),
            ("E", b, 2),
        ]
    }


def pickup(location, item, method, **details):
    return {"location": location, "item": item, "method": method, **details}


def inspect_dungeons(data5, data6, offsets, annotations):
    rooms, edges, acquisitions, levels = {}, [], [], []
    layout_notes = underworld_layout_notes(data5, annotations)
    for level in range(1, 10):
        bank = table(data6, 0x18710 if level <= 6 else 0x18A10, 768)
        info = level_info(data6, level)
        members, cellars, entrance, _, triforce = dungeon_sources(bank, info, level)
        name = lambda raw: room_id(level, raw)
        levels.append(
            {
                "level": level,
                "screen": ENTRANCES[level - 1],
                "entrance": name(entrance),
                "boss": None,
                "triforce": name(triforce) if level < 9 else None,
            }
        )
        for raw in sorted(members):
            location = name(raw)
            a, b, d, e, f, actors = room_fields(bank, info, data5, offsets, raw)
            trigger = TRIGGERS[f & 7]
            cellar = raw in cellars
            layout = d & 0x3F
            rooms[location] = {
                "level": level,
                "hex": f"{raw:02X}",
                "row": raw // 16 + 1,
                "column": raw % 16 + 1,
                "cellar": cellar,
                "layout_type": layout,
                "dark": bool(e & 0x80) and not cellar,
                "push_block": bool(d & 0x40),
                "trigger": trigger if not cellar else "none",
                "actors": actors,
            }
            if not cellar and layout in layout_notes:
                rooms[location].update(layout_notes[layout])
            if not cellar:
                for direction, kind in door_codes(a, b).items():
                    target = neighbor(raw, direction)
                    if kind == "wall" or target not in members:
                        continue
                    edges.append(
                        {
                            "from": location,
                            "to": name(target),
                            "direction": direction,
                            "kind": kind,
                            "trigger": trigger if kind == "shutter" else None,
                            **(
                                {"door_id": "/".join(sorted([location, name(target)]))}
                                if kind in ("key", "bomb")
                                else {}
                            ),
                        }
                    )
                    if level == 9 and raw == 0x66 and kind == "shutter":
                        edges[-1]["trigger"] = "8_fragments"
                    if level == 7 and "Hungry Goriya" in actors and direction == "N":
                        edges[-1]["trigger"] = "food"
            else:
                rooms[location]["actors"] = {"Keese": 4}
                for index, end in enumerate(cellars[raw]):
                    if end not in members or index and end == cellars[raw][0]:
                        continue
                    stairs = "left" if index == 0 else "right"
                    _, _, _, _, source_f, _ = room_fields(
                        bank, info, data5, offsets, end
                    )
                    into_kind = (
                        "clear_then_push_stairs" if source_f & 7 == 5 else "open_stairs"
                    )
                    edges.append(
                        {
                            "from": name(end),
                            "to": location,
                            "direction": stairs,
                            "kind": into_kind,
                            "trigger": TRIGGERS[source_f & 7],
                        }
                    )
                    edges.append(
                        {
                            "from": location,
                            "to": name(end),
                            "direction": stairs,
                            "kind": "open_stairs",
                            "trigger": None,
                        }
                    )
            item_number = e & 0x1F
            if item_number != 3:
                method = "pickup"
                if trigger == "clear_for_item" and not cellar:
                    method = "clear"
                elif not cellar and next(iter(actors), None) in (
                    "Stalfos",
                    "Gibdo",
                    "Like Like",
                ):
                    method = "enemy_carries"
                if item_number == 0x1A:
                    method = "boss_clear"
                    levels[-1]["boss"] = location
                if item_number == 0x0E and "Ganon" in actors:
                    method = "after_Ganon"
                position = info[0x29 + (f >> 4 & 3)]
                acquisitions.append(
                    pickup(
                        location,
                        ITEMS[item_number],
                        method,
                        amount={0: 4, 0x0F: 5}.get(item_number, 1),
                        **(
                            {"square": [(position >> 4) + 1, (position & 15) - 3]}
                            if not cellar and method == "pickup"
                            else {}
                        ),
                    )
                )
            if "Ganon" in actors:
                levels[-1]["boss"] = location
                acquisitions.append(
                    pickup(
                        location,
                        "Defeat Ganon",
                        "boss_clear",
                        requires=["Sword", "Bow", "Silver Arrow"],
                        rupee_cost=1,
                    )
                )
            if not cellar and "Rupee stash" in actors:
                acquisitions.append(pickup(location, "Rupees", "pickup", amount=10))
            if "Hungry Goriya" in actors:
                acquisitions.append(
                    pickup(
                        location,
                        "Pass Hungry Goriya",
                        "offer",
                        requires=["Food"],
                        food_cost=1,
                    )
                )
            if "Money or Life" in actors:
                acquisitions.append(
                    pickup(
                        location,
                        "Pass Money or Life",
                        "fee",
                        rupee_cost=50,
                        alternative_max_heart_cost=1,
                    )
                )
            if level in (5, 7) and any(actor == "Old Man" for actor in actors):
                obj = (bank[256 + raw] & 0x3F) | (d & 0x80) >> 1
                if obj == 0x4F:
                    acquisitions.append(
                        pickup(
                            location,
                            "Bomb capacity +4",
                            "purchase",
                            rupee_cost=100,
                            refills="Bombs",
                        )
                    )
            if not cellar and "Zelda" in actors:
                acquisitions.append(
                    pickup(
                        location, "Rescue Zelda", "goal", requires=["Ganon defeated"]
                    )
                )
    return rooms, edges, acquisitions, levels


def named_bytes(path, label):
    source = path.read_text().split(f"\n{label}:\n", 1)[1]
    lines = []
    for line in source.splitlines():
        if not line.strip().startswith(".BYTE"):
            break
        lines.extend(
            int(hexbyte, 16) for hexbyte in re.findall(r"\$([A-F0-9]{2})", line)
        )
    return lines


def floor_reached(grid, origin, ladder, *, overworld=False):
    if overworld:
        land = {point for point, tile in grid.items() if tile < 0x8D}
        water = range(0x8D, 0x99)
    else:
        land = {
            point for point, tile in grid.items() if tile in (0x24, 0x68, 0x70, 0x74)
        }
        water = {0xF4}
    if origin not in land:
        return set()
    reached = {origin}
    queue = deque([origin])
    while queue:
        x, y = queue.popleft()
        for dx, dy in [(0, -1), (0, 1), (-1, 0), (1, 0)]:
            target = (x + dx, y + dy)
            if ladder and grid.get(target) in water:
                target = (x + 2 * dx, y + 2 * dy)
            if target in land and target not in reached:
                reached.add(target)
                queue.append(target)
    return reached


def underworld_layout_notes(data5, annotations):
    source = annotations / "Z_05.asm"
    primary = named_bytes(source, "PrimarySquaresUW")
    columns_data = [named_bytes(source, f"ColumnHeapUW{index}") for index in range(10)]
    heaps = [sum(columns_data[index:], []) for index in range(10)]
    side_points = {
        "N": {(5, 0), (6, 0)},
        "S": {(5, 6), (6, 6)},
        "W": {(0, 3)},
        "E": {(11, 3)},
    }
    notes = {}
    for layout in range(42):
        columns = table(data5, 0x160EE + 12 * layout, 12)
        grid = {}
        for x, column in enumerate(columns):
            heap = heaps[column >> 4]
            offset = [i for i, value in enumerate(heap) if value & 0x80][column & 15]
            entries = []
            while len(entries) < 7:
                descriptor = heap[offset]
                entries += [primary[descriptor & 7]] * (1 + (descriptor >> 4 & 7))
                offset += 1
            grid.update({(x, y): tile for y, tile in enumerate(entries[:7])})
        water = sum(tile == 0xF4 for tile in grid.values())
        statues = {0x23: 2, 0x24: 4}.get(layout, 0)
        if water or statues:
            result = {"water_squares": water, "statue_squares": statues}
            ladder_pairs, disconnected = [], []
            if water:
                for index, (first, origins) in enumerate(side_points.items()):
                    walking = set.union(
                        *(floor_reached(grid, origin, False) for origin in origins)
                    )
                    crossing = set.union(
                        *(floor_reached(grid, origin, True) for origin in origins)
                    )
                    for second, goals in list(side_points.items())[index + 1 :]:
                        if walking & goals:
                            continue
                        group = ladder_pairs if crossing & goals else disconnected
                        group.append("".join(sorted([first, second])))
            result.update(
                {
                    "ladder_door_pairs": ladder_pairs,
                    "separated_door_pairs": disconnected,
                }
            )
            notes[layout] = result
    return notes


def overworld_squares(data5, heaps, layout):
    columns = table(data5, 0x15428 + 16 * layout, 16)
    squares = {}
    for x, column in enumerate(columns):
        # A compressed column can finish in the following heap.
        heap = heaps[column >> 4]
        offset = [index for index, value in enumerate(heap) if value & 0x80][
            column & 15
        ]
        y = 0
        while y < 11:
            descriptor = heap[offset]
            squares[x, y] = descriptor & 0x3F
            y += 1
            if descriptor & 0x40 and y < 11:
                squares[x, y] = descriptor & 0x3F
                y += 1
            offset += 1
    return squares


def cave_access(screen, squares, primary, cave):
    special = {
        "F5": ("raft", ["Raft"], "Dock on F6"),
        "P3": ("raft", ["Raft"], "Dock on P4"),
        "L1": ("maze", [], "From L2, N N N N"),
        "C5": ("recorder", ["Recorder"], "Play at the pond"),
    }
    if screen in special:
        method, requires, detail = special[screen]
        return {"method": method, "requires": requires, "detail": detail}
    types = {
        0xE6: ("bomb", ["Bombs"]),
        0xE7: ("burn", ["Candle"]),
        0xE5: ("push_rock", ["Power Bracelet"]),
        0xE8: ("push_gravestone", []),
        0xE9: ("touch_armos", []),
        0xEA: ("touch_armos", []),
    }
    for tile, (method, requires) in types.items():
        coordinates = [
            [x + 1, y + 1]
            for (x, y), square in squares.items()
            if primary[square] == tile
        ]
        if coordinates:
            return {
                "method": method,
                "requires": requires,
                "square": coordinates[-1],
                **({"bomb_cost": 1} if method == "bomb" else {}),
            }
    if cave == 0x14:
        return {"method": "push_rock", "requires": ["Power Bracelet"]}
    openings = [
        [x + 1, y + 1]
        for (x, y), square in squares.items()
        if primary[square] in (0xF3, 0x70)
    ]
    if openings:
        return {"method": "open", "requires": [], "opening_candidates": openings}
    if screen == "K2":
        return {
            "method": "open",
            "requires": ["Stepladder"],
            "detail": "Cross the river to the old woman",
        }
    if any(value == 0xC0 for value in (primary[square] for square in squares.values())):
        columns = {"M2": 12, "E4": 5, "N4": 10, "O5": 11}
        column = columns[screen]
        return {
            "method": "touch_armos",
            "requires": [],
            "column": column,
            "detail": f"Touch the statue in screen column {column}",
        }
    return {"method": "unresolved", "requires": []}


def inspect_overworld(data5, data6, offsets, annotations):
    bank = table(data6, 0x18410, 768)
    info = level_info(data6, 0)
    primary = named_bytes(annotations / "Z_05.asm", "PrimarySquaresOW")
    columns = [
        named_bytes(annotations / "Z_05.asm", f"ColumnHeapOW{index:X}")
        for index in range(16)
    ]
    heaps = [sum(columns[index:], []) for index in range(16)]
    cave_table = bank[4 * 128 : 4 * 128 + 120]
    screen_data, acquisitions, grids = {}, [], {}
    for raw in range(128):
        a, b, d, e, f, actors = room_fields(bank, info, data5, offsets, raw)
        screen = coordinate(raw)
        cave = b >> 2
        squares = overworld_squares(data5, heaps, d & 0x7F)
        grids[screen] = {
            position: primary[square] for position, square in squares.items()
        }
        if any(tile == 0xC0 for tile in grids[screen].values()):
            actors["Armos"] = sum(tile == 0xC0 for tile in grids[screen].values())
        if a & 8:
            actors["Zora"] = 1
        if f >> 6 == 2:
            cave = 0
        screen_data[screen] = {
            "hex": f"{raw:02X}",
            "actors": actors,
            "cave_code": cave or None,
        }
        if f & 8:
            screen_data[screen]["edge_spawns"] = True
        if "Pond Fairy" in actors:
            acquisitions.append(pickup(screen, "Fairy refill", "heal", repeatable=True))
        if raw == 0x24:
            acquisitions.append(
                pickup(
                    screen,
                    "Power Bracelet",
                    "touch_armos",
                    square_note="Upper-right statue, screen column 15",
                )
            )
        if raw == 0x5F:
            acquisitions.append(
                pickup(
                    screen,
                    "Heart Container",
                    "pickup",
                    requires=["Stepladder"],
                    square_note="East coast platform",
                )
            )
        if not cave:
            continue
        access = cave_access(screen, squares, primary, cave)
        screen_data[screen]["access"] = access
        if 1 <= cave <= 9:
            acquisitions.append(
                pickup(
                    screen,
                    f"Enter Level {cave}",
                    "enter",
                    access=access,
                    requires=["8 Triforce fragments"] if cave == 9 else [],
                )
            )
            continue
        if cave == 0x14:
            acquisitions.append(
                pickup(
                    screen,
                    "Take Any Road",
                    "warp_stairs",
                    access=access,
                    repeatable=True,
                )
            )
            continue
        local = cave - 0x10
        items = [byte & 0x3F for byte in cave_table[3 * local : 3 * local + 3]]
        prices = cave_table[60 + 3 * local : 63 + 3 * local]
        if local >= 17:
            acquisitions.append(
                pickup(screen, "Rupees", "secret", access=access, amount=prices[1])
            )
        elif local == 7:
            acquisitions.append(
                pickup(screen, "Door repair", "fee", access=access, rupee_loss_up_to=20)
            )
        elif local == 6:
            acquisitions.append(
                pickup(
                    screen,
                    "Money Making Game",
                    "gambling",
                    access=access,
                    repeatable=True,
                    payouts=[-40, -10, 20, 50],
                )
            )
        elif local in (5, 9, 11, 12):
            acquisitions.append(
                pickup(
                    screen,
                    "Hint",
                    "talk",
                    access=access,
                    prices=[price for price in prices if price],
                )
            )
        else:
            method = "purchase" if local >= 10 else "gift"
            for item, price in zip(items, prices):
                if item >= len(ITEMS):
                    continue
                entry = pickup(
                    screen,
                    ITEMS[item],
                    method,
                    access=access,
                    amount=4 if item == 0 else 1,
                    repeatable=method == "purchase",
                )
                if method == "purchase":
                    entry["rupee_cost"] = price
                if local in (2, 3):
                    entry["min_max_hearts"] = 5 if local == 2 else 12
                if local == 10:
                    entry["requires"] = ["Letter shown to a potion seller"]
                if local == 1:
                    entry["exclusive_group"] = f"{screen}-gift"
                acquisitions.append(entry)
    acquisitions.append(pickup("H8", "Small Shield", "starting_equipment"))
    return screen_data, acquisitions, grids


def contiguous_edges(grid, side, permitted):
    if side in ("N", "S"):
        row = 0 if side == "N" else 10
        return {x for x in range(16) if permitted(grid[x, row])}
    column = 0 if side == "W" else 15
    return {y for y in range(11) if permitted(grid[column, y])}


def overworld_connections(grids, data6, annotations):
    edges = []
    for raw in range(128):
        screen = coordinate(raw)
        for direction, (_, opposite) in DIRECTIONS.items():
            target = neighbor(raw, direction)
            if target is None:
                continue
            destination = coordinate(target)
            maze_step = {("B7", "W"): ["N", "W", "S", "W"], ("L2", "N"): ["N"] * 4}
            if (
                screen == "B7"
                and direction not in ("E", "W")
                or screen == "L2"
                and direction not in ("N", "W")
            ):
                continue
            if (screen, direction) in maze_step:
                edges.append(
                    {
                        "from": screen,
                        "to": destination,
                        "direction": direction,
                        "kind": "maze",
                        "sequence": maze_step[screen, direction],
                    }
                )
                continue
            walkable = lambda tile: tile < 0x8D
            openings = contiguous_edges(
                grids[screen], direction, walkable
            ) & contiguous_edges(grids[destination], opposite, walkable)
            if openings:
                edges.append(
                    {
                        "from": screen,
                        "to": destination,
                        "direction": direction,
                        "kind": "walk",
                        "lanes": [position + 1 for position in sorted(openings)],
                        "evidence": "aligned open border squares",
                    }
                )
    for source, destination, forward in [("F6", "F5", "N"), ("P4", "P3", "S")]:
        reverse = DIRECTIONS[forward][1]
        for start, end, direction in [
            (source, destination, forward),
            (destination, source, reverse),
        ]:
            edges.append(
                {
                    "from": start,
                    "to": end,
                    "direction": direction,
                    "kind": "raft",
                    "requires": ["Raft"],
                }
            )
    for start, end, direction in [("P2", "P1", "N"), ("P1", "P2", "S")]:
        edges.append(
            {
                "from": start,
                "to": end,
                "direction": direction,
                "kind": "hidden_border",
                "detail": "Hidden passage near the right-hand tree branch on P2",
            }
        )
    info = level_info(data6, 0)
    warp_rooms = [coordinate(raw) for raw in info[0x34:0x38]]
    for index, source in enumerate(warp_rooms):
        for advance, stair in enumerate(["left", "center", "right"], 1):
            edges.append(
                {
                    "from": source,
                    "to": warp_rooms[(index + advance) % 4],
                    "direction": stair,
                    "kind": "warp_stairs",
                    "requires": ["Power Bracelet"],
                }
            )
    previous = named_bytes(annotations / "Z_01.asm", "WhirlwindPrevRoomIdList")
    recorder = [
        {
            "target": coordinate(raw + 1),
            "requires": ["Recorder", f"Triforce fragment {level}"],
        }
        for level, raw in enumerate(previous, 1)
    ]
    return edges, recorder


def overworld_crossings(grids, screens, edges):
    borders = {screen: {} for screen in screens}
    for edge in edges:
        if edge["kind"] != "walk":
            continue
        source, target, direction = edge["from"], edge["to"], edge["direction"]
        opposite = DIRECTIONS[direction][1]
        for location, side in ((source, direction), (target, opposite)):
            lane_coordinates = set()
            for lane in edge["lanes"]:
                if side in ("N", "S"):
                    lane_coordinates.add((lane - 1, 0 if side == "N" else 10))
                else:
                    lane_coordinates.add((0 if side == "W" else 15, lane - 1))
            borders[location].setdefault(side, set()).update(lane_coordinates)
    for location, sides in borders.items():
        if not any(0x8D <= tile < 0x99 for tile in grids[location].values()):
            continue
        pairs = list(sides.items())
        for index, (first, origins) in enumerate(pairs):
            walking = set.union(
                *(
                    floor_reached(grids[location], point, False, overworld=True)
                    for point in origins
                )
            )
            crossing = set.union(
                *(
                    floor_reached(grids[location], point, True, overworld=True)
                    for point in origins
                )
            )
            for second, destinations in pairs[index + 1 :]:
                if walking & destinations:
                    continue
                kind = (
                    "ladder_door_pairs"
                    if crossing & destinations
                    else "separated_door_pairs"
                )
                screens[location].setdefault(kind, []).append(
                    "".join(sorted([first, second]))
                )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "listings",
        type=Path,
        help="directory containing bank_05.asm, bank_06.asm, bank_val.inc",
    )
    parser.add_argument(
        "annotations", type=Path, help="src directory from aldonunez/zelda1-disassembly"
    )
    args = parser.parse_args()
    constants = {
        name: int(value, 16)
        for name, value in re.findall(
            r"^([\w]+)\s*=\s*\$([A-Fa-f0-9]+)\b",
            (args.listings / "bank_val.inc").read_text(),
            re.M,
        )
    }
    data5 = listing_bytes(args.listings / "bank_05.asm", constants)
    data6 = listing_bytes(args.listings / "bank_06.asm", constants)
    offsets = [
        int(offset)
        for offset in re.findall(
            r"ObjLists\+(\d+)",
            (args.annotations / "dat" / "ObjListAddrs.inc").read_text(),
        )
    ]
    rooms, edges, acquisitions, levels = inspect_dungeons(
        data5, data6, offsets, args.annotations
    )
    screens, overworld_acquisitions, grids = inspect_overworld(
        data5, data6, offsets, args.annotations
    )
    overworld_edges, recorder = overworld_connections(grids, data6, args.annotations)
    overworld_crossings(grids, screens, overworld_edges)
    loot_source = args.annotations / "Z_04.asm"
    loot_groups = [
        named_bytes(loot_source, f"DropItemMonsterTypes{index}") for index in range(3)
    ]
    loot_rolls = named_bytes(loot_source, "DropItemRates")
    loot_items = named_bytes(loot_source, "DropItemTable")
    loot = [
        {
            "types": [OBJECTS[obj] for obj in group],
            "roll_under_256": loot_rolls[index],
            "cycle": [ITEMS[item] for item in loot_items[10 * index : 10 * index + 10]],
        }
        for index, group in enumerate(loot_groups + [[]])
    ]
    with (HERE / "inventory.json").open("w") as stream:
        json.dump(
            {
                "source_revisions": {
                    "listings": LISTING_REV,
                    "annotations": ANNOTATIONS_REV,
                },
                "levels": levels,
                "screens": screens,
                "rooms": rooms,
                "connections": edges,
                "overworld_connections": overworld_edges,
                "recorder_destinations": recorder,
                "enemy_drop_groups": loot,
                "acquisitions": overworld_acquisitions + acquisitions,
            },
            stream,
            indent=2,
            ensure_ascii=False,
        )
        stream.write("\n")


if __name__ == "__main__":
    main()
