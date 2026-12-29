#!/usr/bin/env python3
"""Write the human-readable indexes and audit their machine-readable inputs."""

from collections import Counter, defaultdict
import json
from pathlib import Path


HERE = Path(__file__).resolve().parent
POTION_ORDER = ("none", "blue", "red")
POT_LABELS = ("No potion", "Blue potion", "Red potion")
KEY_CHECK_COUNTS = [6, 4, 5, 4, 7, 5, 4, 6, 4]
MAIN_ROOM_COUNTS = [17, 18, 18, 20, 23, 25, 33, 25, 57]
ACCESS_LABEL = {
    "bomb": "Bomb",
    "burn": "Burn a bush",
    "open": "Open entrance",
    "push_rock": "Push rock",
    "push_gravestone": "Push gravestone",
    "maze": "Maze",
    "raft": "Raft",
    "recorder": "Recorder",
    "touch_armos": "Touch Armos",
}
ACTION_LABELS = {
    "transit": "Cross",
    "interact": "Interact",
    "clear": "Clear",
    "boss": "Boss fight",
    "carrier": "Take from carrier",
    "safe": "Safe interaction",
}


def section(lines, title):
    lines.extend(["", title, ""])


def table(lines, headers, rows):
    headers = list(headers)
    lines.extend(
        [
            "| " + " | ".join(headers) + " |",
            "| " + " | ".join("---" for _ in headers) + " |",
        ]
    )
    for row in rows:
        lines.append(
            "| " + " | ".join(str(entry).replace("|", "\\|") for entry in row) + " |"
        )


def write(path, lines):
    (HERE / path).write_text("\n".join(lines) + "\n")


def join(items):
    return ", ".join(items) if items else "—"


def loc_anchor(location):
    return location.lower().replace(":", "-")


def risk_link(location):
    return f"[{location}](ROOM-RISK.md#{loc_anchor(location)})"


def actors_list(room):
    return join([f"{number} {kind}" for kind, number in room["actors"].items()])


def access_text(item):
    entry = item.get("access", {})
    method = entry.get("method")
    gear = sorted(set(item.get("requires", []) + entry.get("requires", [])))
    clauses = [ACCESS_LABEL.get(method, method) or item["method"].replace("_", " ")]
    if detail := entry.get("detail"):
        clauses.append(detail)
    if square := entry.get("square"):
        clauses.append(f"screen column {square[0]}, row {square[1]}")
    elif len(entry.get("opening_candidates", [])) == 1:
        x, y = entry["opening_candidates"][0]
        clauses.append(f"opening at column {x}, row {y}")
    if gear:
        clauses.append("requires " + join(gear))
    if hearts := item.get("min_max_hearts"):
        clauses.append(f"{hearts} maximum hearts")
    if note := item.get("square_note"):
        clauses.append(note)
    if item.get("exclusive_group"):
        clauses.append("one choice, permanently")
    return ". ".join(clauses)


def acquisition_text(item):
    amount = item.get("amount", 1)
    label = item["item"]
    if label in ("Rupees", "Bombs"):
        label = f"{amount} {label}"
    if "rupee_cost" in item:
        label += f" for {item['rupee_cost']} Rupees"
    if "rupee_loss_up_to" in item:
        label += f" (automatic fee up to {item['rupee_loss_up_to']} Rupees)"
    if "alternative_max_heart_cost" in item:
        label += " or one maximum heart"
    if item.get("food_cost"):
        label += " for one Food"
    if item.get("prices"):
        label += " for " + "/".join(str(price) for price in item["prices"]) + " Rupees"
    return label


def costs(budget):
    return join(
        [f"{number} {resource}" for resource, number in budget.items() if number]
    )


def path_str(steps, overworld=False):
    if not steps:
        return "—"
    if overworld:
        return " → ".join(steps)
    return " → ".join(location.split(":")[1] for location in steps)


def survival(health):
    return " / ".join(
        str(health[case]["capacity_for_one_heart_margin_from_near_full"] or "—")
        for case in POTION_ORDER
    )


def index(data, approaches):
    by_location = defaultdict(list)
    for item in data["acquisitions"]:
        by_location[item["location"]].append(item)
    lines = [
        "# First Quest location and resource index",
        "",
        "See [README.md](README.md) for provenance and model limits, [APPROACHES.md](APPROACHES.md) for paths and [ROOM-RISK.md](ROOM-RISK.md) for encounter ratings. Prices use Rupees. Dungeon room IDs use hexadecimal on the game’s shared room grid.",
    ]
    section(lines, "## Overworld inventory")
    table(
        lines,
        ["Screen", "Item or service", "Access or price condition"],
        (
            (risk_link(location), acquisition_text(item), access_text(item))
            for location in data["screens"]
            for item in by_location[location]
        ),
    )
    section(lines, "## Rupee cache and shop lookup")
    secrets = defaultdict(list)
    for item in data["acquisitions"]:
        if item["method"] == "secret":
            secrets[item["amount"]].append(item["location"])
    table(
        lines,
        ["Payout", "Locations", "Count"],
        (
            (amount, join(locations), len(locations))
            for amount, locations in sorted(secrets.items(), reverse=True)
        ),
    )
    section(lines, "### Shop types")
    seller_groups = defaultdict(list)
    for location in data["screens"]:
        goods = tuple(
            acquisition_text(item)
            for item in by_location[location]
            if item["method"] == "purchase"
        )
        if goods:
            seller_groups[goods].append(location)
    table(
        lines,
        ["Wares and prices", "Screens"],
        ((join(wares), join(sites)) for wares, sites in seller_groups.items()),
    )
    section(lines, "### Repeatable income and bombs")
    lines.extend(
        [
            "The screen list below includes light farming as well as riskier options. The estimated Rupees per clear average the ordinary drop table and assume an evenly sampled kill-cycle phase. Actual drops depend on the shared cycle and random roll. No ordinary drop income is guaranteed.",
            "",
            "The example loops visit six other screens before returning to a fully cleared room. An immediate exit and return can leave the room empty. All screen candidates, estimated income and example loops are in the `farming` section of [approaches.json](approaches.json).",
        ]
    )
    examples = {
        row["at"]: row["conservative_respawn_loop"]
        for row in approaches["farming"]["example_loops"]
    }
    section(lines, "### Example farm circuits")
    table(
        lines,
        [
            "Screen",
            "Kill targets",
            "Can drop bombs",
            "Rupees per clear (rough)",
            "Clear rating",
            "Respawn loop",
        ],
        (
            (
                risk_link(option["at"]),
                actors_list({"actors": option["enemies_to_clear"]}),
                option["bomb_eligible_enemies"],
                option["rough_rupees_per_clear"],
                option["clear_rating"],
                path_str(examples[option["at"]], overworld=True),
            )
            for option in approaches["farming"]["screen_options"]
            if option["at"] in examples
        ),
    )
    section(lines, "## Entrances, stairs, and Recorder")
    table(
        lines,
        ["Level", "Overworld", "Entrance", "Boss", "Triforce"],
        (
            (
                row["level"],
                risk_link(row["screen"]),
                risk_link(row["entrance"]),
                risk_link(row["boss"]),
                risk_link(row["triforce"]) if row["triforce"] else "—",
            )
            for row in data["levels"]
        ),
    )
    lines.extend(
        [
            "",
            "Use the Power Bracelet to push open a Take Any Road cave. The stair destinations are relative to the cave you entered. The Recorder’s whirlwind cycles through Levels 1–8 for which you have collected the matching Triforce fragment. Face north or east for the forward cycle, south or west for the reverse cycle, then step into the whirlwind. Playing at the Level 7 pond opens the entrance. The Level 9 gate itself requires all eight fragments.",
        ]
    )
    warps = defaultdict(dict)
    for edge in data["overworld_connections"]:
        if edge["kind"] == "warp_stairs":
            warps[edge["from"]][edge["direction"]] = edge["to"]
    lines.append("")
    table(
        lines,
        ["From", "Left stair", "Center stair", "Right stair"],
        (
            (site, *(options[side] for side in ("left", "center", "right")))
            for site, options in warps.items()
        ),
    )
    section(lines, "## Dungeon pickups by level")
    for meta in data["levels"]:
        level = meta["level"]
        section(lines, f"### Level {level}")
        level_rows = [
            item
            for item in data["acquisitions"]
            if item["location"].startswith(f"L{level}:")
        ]
        table(
            lines,
            ["Room", "Item", "Collection", "Occupants or hazard"],
            (
                (
                    risk_link(item["location"]),
                    acquisition_text(item),
                    access_text(item),
                    actors_list(data["rooms"][item["location"]]),
                )
                for item in level_rows
            ),
        )
    section(lines, "## All overworld screens")
    edges = defaultdict(list)
    for edge in data["overworld_connections"]:
        suffix = (
            f" ({edge['kind'].replace('_', ' ')})" if edge["kind"] != "walk" else ""
        )
        edges[edge["from"]].append(edge["to"] + suffix)
    table(
        lines,
        [
            "Screen",
            "Enemies and interactive actors",
            "Recorded exits",
            "Items and services",
        ],
        (
            (
                risk_link(location),
                actors_list(room),
                join(edges[location]),
                join([item["item"] for item in by_location[location]]),
            )
            for location, room in data["screens"].items()
        ),
    )
    write("INDEX.md", lines)


def approaches(data, routes):
    lines = [
        "# Local approaches, shortcuts, and key dips",
        "",
        "Room numbers are hexadecimal and local to the stated level. Paths show movement in order. A room appears in the hazard list when the action needs attention even if its exit is open. The full action list, resource accounting, and health traces are in [approaches.json](approaches.json).",
        "",
        "The starting budget assumes the named pickup is the objective. It credits extra keys or bombs only in the explicitly shown on-path resupply variants. Numbers under **Hearts** are the model’s required maximum hearts for a one-heart conservative margin when entering one heart below full with the suggested gear. They are in no-potion / blue / red order. A dash means this envelope found no such margin within 16 hearts. For a boss heart, the fragment variant includes the trip onward to the Triforce and ends at the entrance after the refill.",
    ]
    section(lines, "## Exportable Small Keys, Levels 1–4")
    lines.append(
        "These are repeatable plan comparisons against a fresh dungeon state. Each actual key can only be collected once. The starting stock is available, and the gained column deducts the keys spent. Use the route source in JSON to inspect every cost and encounter."
    )
    lines.append("")
    table(
        lines,
        [
            "Level",
            "Keys / bombs available",
            "Net keys gained",
            "Pickups and outward moves",
            "Gear gate",
            "Hearts N / B / R",
        ],
        (
            (
                entry["level"],
                f"{entry['starting_keys_available']} / {entry['starting_bombs_available']}",
                option["net_keys"],
                " → ".join(
                    f"{event['at'].split(':')[1]}{' +K' if event.get('collect') else ''}"
                    for event in option["steps"] + [{"at": option["steps"][-1]["to"]}]
                ),
                join(option["budget"]["required_gear"]),
                survival(option["health"]),
            )
            for entry in routes["early_key_dips"]
            if (entry["starting_keys_available"], entry["starting_bombs_available"])
            in ((0, 0), (0, 2))
            for option in entry["options"]
        ),
    )
    for level in range(1, 10):
        section(lines, f"## Level {level} approaches")
        for result in routes["dungeon_targets"]:
            if not result["location"].startswith(f"L{level}:"):
                continue
            section(lines, f"### {result['location']} · {result['target']}")
            if not result["approaches"]:
                lines.append("No approach was found in the current topology model.")
                continue
            rows = []
            for route in result["approaches"]:
                options = []
                if alternative := route.get("with_on_path_pickups"):
                    pickups = [
                        event
                        for event in alternative["steps"]
                        if event.get("collect") in ("Small Key", "Bombs")
                        and event["at"] != result["location"]
                    ]
                    options.append(
                        "With "
                        + join(
                            [
                                f"{event['collect']} at {event['at'].split(':')[1]}"
                                for event in pickups
                            ]
                        )
                        + f" start with {costs(alternative['budget']['minimum_entry'])}"
                    )
                if finish := route.get("finish_instead_of_return"):
                    last = finish["steps"][-1]["at"].split(":")[1]
                    options.append(
                        f"Take the fragment at {last}. Start with {costs(finish['budget']['minimum_entry'])}. Hearts {survival(finish['health'])}"
                    )
                outbound_challenges = route["outbound_budget"]["challenging_steps"]
                rows.append(
                    (
                        join([tag.replace("_", " ") for tag in route["preferences"]]),
                        path_str(route["outbound"]),
                        path_str(route["return"]),
                        costs(route["budget"]["minimum_entry"]),
                        join(route["outbound_budget"]["required_gear"]),
                        survival(route["health"]),
                        join(
                            [
                                f"{risk_link(event['at'])} {ACTION_LABELS[event['action']].lower()}"
                                for event in outbound_challenges
                            ]
                        ),
                        "<br>".join(options) or "—",
                    )
                )
            table(
                lines,
                [
                    "Preference",
                    "Out",
                    "Return",
                    "Start with",
                    "Gear gate on the way in",
                    "Hearts",
                    "Outward hazards",
                    "Other options",
                ],
                rows,
            )
    section(lines, "## Overworld approaches from a full refill")
    lines.append(
        "These independent approaches begin at the named Fairy. They give a regional starting point for the dangerous approach to a sword, potion shop, dungeon, or the northeastern cache. The full overworld target list has start-screen approaches and a comparison using available warp stairs."
    )
    lines.append("")
    table(
        lines,
        [
            "Screen and target",
            "Refill",
            "Approach",
            "Requirements",
            "Hearts N / B / R",
            "Hazards",
        ],
        (
            (
                f"{risk_link(location)} {row['target']}",
                row["refill"],
                path_str(row["approach"]["outbound"], overworld=True),
                join(row["approach"]["budget"]["required_gear"]),
                survival(row["approach"]["health"]),
                join(
                    [
                        risk_link(site)
                        for site in dict.fromkeys(
                            event["at"]
                            for event in row["approach"]["budget"]["challenging_steps"]
                        )
                    ]
                ),
            )
            for location, rows in routes["from_fairy_refill"].items()
            for row in rows
        ),
    )
    write("APPROACHES.md", lines)


def ratings(data, evaluated):
    lines = [
        "# Room and screen risk",
        "",
        "The three potion columns show the estimated difficulty from 1 (routine) to 5 (severe), then practical-minimum and very-low-risk heart counts with equipment. These are local recommendations for a rested player. For health carried through several rooms, use the path results and conservative trace in [approaches.json](approaches.json). Even a score of 1 can add exposure during a long approach.",
    ]
    for location, room in (data["screens"] | data["rooms"]).items():
        section(lines, f"### {location.replace(':', '-')}")
        traits = []
        for flag, label in [
            ("cellar", "side-view cellar"),
            ("dark", "dark"),
            ("push_block", "push block"),
        ]:
            if room.get(flag):
                traits.append(label)
        if room.get("statue_squares"):
            traits.append(f"{room['statue_squares']} shooting statues")
        if room.get("ladder_door_pairs"):
            traits.append("water between " + join(room["ladder_door_pairs"]))
        if room.get("separated_door_pairs"):
            traits.append(
                "crossing unresolved through " + join(room["separated_door_pairs"])
            )
        lines.append(
            f"Occupants {actors_list(room)}."
            + (f" Features include {join(traits)}." if traits else "")
        )
        lines.append("")
        rows, notes = [], []
        for action, profile in evaluated[location].items():
            rows.append(
                (
                    ACTION_LABELS[action],
                    *(potion_cell(profile["estimates"][dose]) for dose in POTION_ORDER),
                )
            )
            notes.extend(profile["tactics"])
        table(lines, ["Action", *POT_LABELS], rows)
        if notes:
            lines.append("")
            lines.extend(f"- {note}" for note in dict.fromkeys(notes))
    write("ROOM-RISK.md", lines)


def potion_cell(profile):
    minimum, low = profile["practical_minimum"], profile["very_low_risk"]
    return (
        f"**{profile['rating']}** · Min {minimum['hearts']} ({join(minimum['gear'])}). "
        f"Low {low['hearts']} ({join(low['gear'])})."
    )


def validate(data, routes, evaluated):
    universe = set(data["rooms"]) | set(data["screens"])
    assert list(data["screens"]) == [
        f"{chr(65 + ix)}{row}" for row in range(1, 9) for ix in range(16)
    ]
    assert len(data["levels"]) == 9
    assert len(evaluated) == len(universe)
    assert len(data["rooms"]) == 256
    main_counts = Counter(
        room["level"] for room in data["rooms"].values() if not room["cellar"]
    )
    assert [main_counts[level] for level in range(1, 10)] == MAIN_ROOM_COUNTS, (
        main_counts
    )
    keys = Counter(
        data["rooms"][item["location"]]["level"]
        for item in data["acquisitions"]
        if item["item"] == "Small Key" and item["location"] in data["rooms"]
    )
    assert [keys[level] for level in range(1, 10)] == KEY_CHECK_COUNTS, keys
    assert Counter(
        item["amount"] for item in data["acquisitions"] if item["method"] == "secret"
    ) == {10: 4, 30: 7, 100: 3}
    assert sum(item["item"] == "Heart Container" for item in data["acquisitions"]) == 13
    assert sum(item["item"] == "Bomb capacity +4" for item in data["acquisitions"]) == 2
    assert (
        sum(
            item["item"] == "Red Potion" and item["method"] == "purchase"
            for item in data["acquisitions"]
        )
        == 7
    )
    assert (
        sum(item["item"] == "Triforce fragment" for item in data["acquisitions"]) == 8
    )
    items_at = {(item["location"], item["item"]) for item in data["acquisitions"]}
    assert {
        ("L1:7F", "Bow"),
        ("L2:4F", "Magical Boomerang"),
        ("L3:0F", "Raft"),
        ("L4:60", "Stepladder"),
        ("L5:04", "Recorder"),
        ("L6:75", "Magical Rod"),
        ("L7:4A", "Red Candle"),
        ("L8:0F", "Magical Key"),
        ("L8:6F", "Book of Magic"),
        ("L9:00", "Red Ring"),
        ("L9:4F", "Silver Arrow"),
    } <= items_at
    assert sum(item["item"] == "Map" for item in data["acquisitions"]) == 9
    assert sum(item["item"] == "Compass" for item in data["acquisitions"]) == 9
    assert all(item["location"] in universe for item in data["acquisitions"])
    assert all(
        edge["from"] in universe and edge["to"] in universe
        for edge in data["connections"] + data["overworld_connections"]
    )
    pairs = {
        (edge["from"], edge["to"], edge["kind"])
        for edge in data["connections"] + data["overworld_connections"]
    }
    for result in routes["dungeon_targets"] + routes["overworld_targets"]:
        assert result["approaches"], result
        for route in result["approaches"]:
            assert route["outbound"][0] == result["origin"], route
            assert route["outbound"][-1] == result["location"], route
            for event in route["steps"]:
                assert event["at"] in universe, event
                if "to" in event:
                    assert (event["at"], event["to"], event["move"]) in pairs, event
    assert routes["early_key_dips"][0]["options"][-1]["net_keys"] == 2
    assert all(row["options"] for row in routes["early_key_dips"])
    print(
        f"Checked {len(data['screens'])} overworld screens, {len(data['rooms'])} dungeon rooms and cellars, "
        f"{len(data['acquisitions'])} acquisitions and {len(pairs)} directed connections."
    )


def main():
    data, routes, evaluated = [
        json.loads((HERE / name).read_text())
        for name in ("inventory.json", "approaches.json", "risk.json")
    ]
    validate(data, routes, evaluated)
    index(data, routes)
    approaches(data, routes)
    ratings(data, evaluated)


if __name__ == "__main__":
    main()
