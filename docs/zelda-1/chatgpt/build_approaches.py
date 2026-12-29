#!/usr/bin/env python3
"""Compare local target approaches without choosing a progression order."""

from collections import Counter, defaultdict
from heapq import heappop, heappush
from itertools import count
import json
from pathlib import Path

from risk_profiles import (
    boss_actors,
    evaluate_sequence,
    exposure,
    hard_combat_requirements,
    potion_profile,
    tactics,
)


HERE = Path(__file__).resolve().parent
OPPOSITE = {"N": "S", "S": "N", "E": "W", "W": "E"}
POTIONS = {"none": 0, "blue": 1, "red": 2}
POLICIES = {
    "lower_exposure": (1.0, 0.35, 0.32, 0.19),
    "fewest_keys": (0.60, 6.0, 0.37, 0.15),
    "fewest_bombs": (0.60, 0.5, 6.0, 0.15),
    "shortest": (0.12, 0.04, 0.04, 1.0),
    "fewer_requirements": (0.4, 0.25, 0.25, 0.15),
}


def dump(path, value):
    lines = []
    for key, entry in value.items():
        if isinstance(entry, list):
            entries = ",\n".join(
                "    " + json.dumps(row, ensure_ascii=False) for row in entry
            )
            lines.append(f"  {json.dumps(key)}: [\n{entries}\n  ]")
        else:
            lines.append(
                f"  {json.dumps(key)}: {json.dumps(entry, ensure_ascii=False)}"
            )
    path.write_text("{\n" + ",\n".join(lines) + "\n}\n")


def step(location, action, **fields):
    return {"at": location, "action": action, **fields}


def combat_action(room):
    return "boss" if boss_actors(room["actors"]) else "clear"


def event_for_pickup(pickup, rooms):
    location, method, item = [pickup[field] for field in ("location", "method", "item")]
    action = {
        "clear": "clear",
        "enemy_carries": "carrier",
        "boss_clear": "boss",
        "after_Ganon": "boss",
    }.get(method, "interact" if location in rooms else "transit")
    is_outside = ":" not in location
    access = pickup.get("access", {})
    in_cave = (
        is_outside
        and bool(access)
        and access["method"] not in ("maze", "raft", "recorder")
    )
    if is_outside and not in_cave:
        action = "interact"
    # Inside caves, the interaction itself is safe. Outside, the approach to the
    # entrance was already counted as travel. Hidden entrances require time on screen.
    ignore = in_cave and access["method"] == "open" or method == "starting_equipment"
    event = step(location, "safe" if ignore else action, collect=item, method=method)
    event["requires"] = sorted(
        set(pickup.get("requires", []) + access.get("requires", []))
    )
    for field in ("rupee_cost", "food_cost", "min_max_hearts"):
        if field in pickup:
            event[field] = pickup[field]
    if "rupee_loss_up_to" in pickup:
        event["conditional_rupee_debit"] = pickup["rupee_loss_up_to"]
    if access.get("bomb_cost"):
        event["bomb_cost"] = access["bomb_cost"]
    if item == "Small Key" and method != "purchase":
        event["keys_gain"] = 1
    if item == "Bombs":
        event["bombs_gain"] = pickup.get("amount", 4)
    if item in ("Rupee", "Five Rupees", "Rupees") and method != "purchase":
        event["rupees_gain"] = pickup["amount"]
    if item == "Heart Container":
        event["recover_one_heart"] = True
    if item in ("Triforce fragment", "Fairy refill"):
        event["guaranteed_full_heal"] = True
    return event


class Connections:
    def __init__(self, rooms, edges):
        self.rooms = rooms
        self.outward = defaultdict(list)
        for edge in edges:
            self.outward[edge["from"]].append(edge)

    def event(self, edge, entry, opened):
        location, kind, direction = [
            edge[field] for field in ("from", "kind", "direction")
        ]
        room = self.rooms[location]
        trigger = edge.get("trigger")
        method = (
            "interact"
            if kind in ("key", "bomb", "false_wall", "warp_stairs")
            else "transit"
        )
        if kind == "shutter":
            if trigger in (None, "none"):
                return None
            if trigger in (
                "clear",
                "clear_for_item",
                "ringleader",
                "push_block_door",
                "Ganon_defeated",
            ):
                method = combat_action(room)
        if kind == "clear_then_push_stairs":
            method = combat_action(room)
        event = step(location, method, move=kind, via=direction, to=edge["to"])
        event["requires"] = list(edge.get("requires", []))
        if kind == "maze":
            event["sequence"] = edge["sequence"]
            event["exposures"] = len(edge["sequence"])
        if trigger and trigger != "none":
            event["trigger"] = trigger
        if trigger == "8_fragments":
            event["requires"].append("8 Triforce fragments")
        if trigger == "food":
            event["requires"].append("Food")
            event["food_cost"] = 1
            event["action"] = "interact"
        if trigger == "Ganon_defeated":
            event["collect_after_fight"] = "Triforce of Power"
        if trigger == "pay_toll":
            event["rupee_cost"] = 50
            event["alternative"] = "Sacrifice one maximum heart when eligible"
        if entry in OPPOSITE and direction in OPPOSITE:
            pair = "".join(sorted([entry, direction]))
            if pair in room.get("separated_door_pairs", []):
                return None
            if pair in room.get("ladder_door_pairs", []):
                event["requires"].append("Stepladder")
        if door := edge.get("door_id"):
            event["door_id"] = door
            if door not in opened:
                event["keys_cost" if kind == "key" else "bomb_cost"] = 1
            else:
                event["action"] = "transit"
        return event

    def cost(self, event, weights):
        harm, keys, bombs, visits = weights
        _, loss, _ = exposure(self.rooms[event["at"]], event["action"])
        multiplier = event.get("exposures", 1)
        gear_cost = sum(gear not in ("Sword",) for gear in event["requires"])
        return (
            (visits + loss * harm) * multiplier
            + keys * event.get("keys_cost", 0)
            + bombs * event.get("bomb_cost", 0)
            + 0.9 * gear_cost
            + 0.025 * event.get("rupee_cost", 0)
        )

    def path(
        self, start, end, weights, entry=None, opened=frozenset(), allow_warp=False
    ):
        serial = count()
        heap = [(0, next(serial), start, entry, opened, [])]
        best = {}
        while heap:
            price, _, location, entry, opened, path = heappop(heap)
            if location == end:
                return path, entry, opened
            key = (location, entry)
            if price >= best.get(key, float("inf")):
                continue
            best[key] = price
            for edge in self.outward[location]:
                if edge["kind"] == "warp_stairs" and not allow_warp:
                    continue
                event = self.event(edge, entry, opened)
                if not event:
                    continue
                next_side = OPPOSITE.get(edge["direction"])
                door = edge.get("door_id")
                new_opened = opened | {door} if door else opened
                heappush(
                    heap,
                    (
                        price + self.cost(event, weights),
                        next(serial),
                        edge["to"],
                        next_side,
                        new_opened,
                        path + [event],
                    ),
                )
        return None


def reduce_recurring_combat(steps):
    last_combat = {}
    for i, event in enumerate(steps):
        before = last_combat.get(event["at"])
        if before is not None and i - before <= 6:
            if event["action"] in ("boss", "clear"):
                event["previous_clear"] = True
            event["action"] = "transit"
        if event["action"] in ("clear", "boss"):
            last_combat[event["at"]] = i


def mark_potion_windows(steps, rooms):
    for index, event in enumerate(steps):
        if index == 0:
            event["safe_to_drink_before"] = True
            continue
        prior = steps[index - 1]
        prior_room = rooms[prior["at"]]
        if event["at"] == prior["at"] and prior["action"] == "safe":
            safe = True
        elif prior["action"] in ("clear", "boss") and not prior_room.get(
            "statue_squares"
        ):
            safe = True
        else:
            safe = exposure(prior_room, prior["action"])[0] <= 0.125
        event["safe_to_drink_before"] = safe


def account(steps, rooms):
    balance = Counter()
    required = Counter()
    gear = set()
    challenge = []
    for info in steps:
        room = rooms[info["at"]]
        turn = info["action"]
        gear.update(info.get("requires", []))
        if turn in ("clear", "boss"):
            formal, minimum_bombs, arrows = hard_combat_requirements(room)
            gear.update(formal)
        elif turn == "carrier":
            gear.add(
                "A weapon effective against the carrier, or ability to reach the carried item"
            )
            minimum_bombs = arrows = 0
        else:
            minimum_bombs = arrows = 0
        for resource, expense in {
            "keys": info.get("keys_cost", 0),
            "bombs": info.get("bomb_cost", 0) + minimum_bombs,
            "rupees": max(info.get("rupee_cost", 0), arrows),
            "food": info.get("food_cost", 0),
        }.items():
            balance[resource] -= expense
            required[resource] = max(required[resource], -balance[resource])
            balance[resource] += info.get(f"{resource}_gain", 0)
        if turn != "safe" and (
            exposure(room, turn)[2] >= 2 or turn in ("clear", "carrier", "boss")
        ):
            challenge.append({"at": info["at"], "action": turn})
    return {
        "minimum_entry": dict(required),
        "net_change": dict(balance),
        "required_gear": sorted(gear),
        "challenging_steps": challenge,
    }


def compare_steps(steps, rooms):
    reduce_recurring_combat(steps)
    mark_potion_windows(steps, rooms)
    return {
        "steps": steps,
        "budget": account(steps, rooms),
        "health": {
            key: evaluate_sequence(steps, rooms, doses)
            for key, doses in POTIONS.items()
        },
    }


def on_path_resupply(steps, target, rooms, supplies):
    claimed = set()
    result = []
    original = account(steps, rooms)["minimum_entry"]
    for turn in steps:
        if turn["at"] != target["location"]:
            for item in supplies[turn["at"]]:
                if (item["location"], item["item"]) in claimed:
                    continue
                if item["method"] == "pickup" and rooms[item["location"]].get(
                    "water_squares"
                ):
                    continue
                resource = "keys" if item["item"] == "Small Key" else "bombs"
                if original[resource] == 0:
                    continue
                event = event_for_pickup(item, rooms)
                if (
                    event["action"] in ("carrier", "clear")
                    and exposure(rooms[event["at"]], event["action"])[2] > 2
                ):
                    continue
                claimed.add((item["location"], item["item"]))
                result.append(event)
        result.append(turn.copy())
    if claimed:
        candidate = compare_steps(result, rooms)
        if any(
            candidate["budget"]["minimum_entry"][name] < original[name]
            for name in ("keys", "bombs")
        ):
            return candidate
    return None


def target_routes(
    graph, origin, pickup, exit_needed, overworld=False, finish=None, supplies=None
):
    location = pickup["location"]
    by_path = {}
    for style, weights in POLICIES.items():
        if overworld and style in ("fewest_keys", "fewest_bombs"):
            continue
        to_item = graph.path(
            origin,
            location,
            weights,
            entry="S" if not overworld else None,
            allow_warp=overworld and style == "shortest",
        )
        if not to_item:
            continue
        outbound, entered, opened = to_item
        event = event_for_pickup(pickup, graph.rooms)
        back = (
            graph.path(location, origin, weights, entry=entered, opened=opened)
            if exit_needed
            else None
        )
        signature = tuple(
            (part["at"], part.get("via"), part.get("to"))
            for part in outbound + (back[0] if back else [])
        )
        if signature in by_path:
            by_path[signature]["preferences"].append(style)
            continue
        complete_steps = (
            [part.copy() for part in outbound]
            + [event]
            + [part.copy() for part in (back[0] if back else [])]
        )
        comparisons = compare_steps(complete_steps, graph.rooms)
        record = {
            "preferences": [style],
            "outbound": [part["at"] for part in outbound] + [location],
            "return": [part["at"] for part in back[0]] + [origin] if back else None,
            "return_status": "entrance"
            if back
            else ("unresolved" if exit_needed else "arrival or game event"),
            **comparisons,
        }
        outbound_only = complete_steps[: len(outbound) + 1]
        record["outbound_budget"] = account(outbound_only, graph.rooms)
        record["outbound_health"] = {
            key: evaluate_sequence(outbound_only, graph.rooms, doses)
            for key, doses in POTIONS.items()
        }
        if supplies is not None:
            resupplied = on_path_resupply(complete_steps, pickup, graph.rooms, supplies)
            if resupplied:
                record["with_on_path_pickups"] = resupplied
        if finish:
            to_finish = graph.path(
                location, finish["location"], weights, entry=entered, opened=opened
            )
            if to_finish:
                finishing_steps = (
                    [part.copy() for part in outbound]
                    + [event_for_pickup(pickup, graph.rooms)]
                    + [part.copy() for part in to_finish[0]]
                    + [event_for_pickup(finish, graph.rooms)]
                )
                record["finish_instead_of_return"] = compare_steps(
                    finishing_steps, graph.rooms
                )
        by_path[signature] = record
    return list(by_path.values())


def key_sweeps(graph, entrance, pickups, start_keys, bomb_budget):
    keys_at = {
        item["location"]: (1 << index, item) for index, item in enumerate(pickups)
    }
    serial = count()
    heap = [
        (0, next(serial), entrance, "S", frozenset(), 0, start_keys, bomb_budget, [])
    ]
    best, returns = {}, {}
    while heap:
        price, _, location, entry, opened, taken, keys, bombs, path = heappop(heap)
        identity = (location, entry, opened, taken, keys, bombs)
        if price >= best.get(identity, float("inf")):
            continue
        best[identity] = price
        net = keys - start_keys
        if (
            location == entrance
            and net > 0
            and (net not in returns or price < returns[net][0])
        ):
            returns[net] = (price, path)
        if location in keys_at:
            bit, pickup = keys_at[location]
            if not taken & bit:
                event = event_for_pickup(pickup, graph.rooms)
                event["requires"] = []
                heappush(
                    heap,
                    (
                        price + graph.cost(event, POLICIES["lower_exposure"]),
                        next(serial),
                        location,
                        entry,
                        opened,
                        taken | bit,
                        keys + 1,
                        bombs,
                        path + [event],
                    ),
                )
        for edge in graph.outward[location]:
            event = graph.event(edge, entry, opened)
            if not event:
                continue
            room = graph.rooms[location]
            if event["action"] == "boss" or not set(event["requires"]) <= {
                "Stepladder"
            }:
                continue
            if event["action"] == "clear" and boss_actors(room["actors"]):
                continue
            key_cost, bomb_cost = event.get("keys_cost", 0), event.get("bomb_cost", 0)
            if key_cost > keys or bomb_cost > bombs:
                continue
            door = event.get("door_id")
            next_opened = opened | {door} if door else opened
            heappush(
                heap,
                (
                    price + graph.cost(event, POLICIES["lower_exposure"]),
                    next(serial),
                    edge["to"],
                    OPPOSITE.get(edge["direction"]),
                    next_opened,
                    taken,
                    keys - key_cost,
                    bombs - bomb_cost,
                    path + [event],
                ),
            )
    options = []
    for gain, (score, path) in sorted(returns.items()):
        if any(
            other_gain > gain and other_score <= score
            for other_gain, (other_score, _) in returns.items()
        ):
            continue
        steps = [turn.copy() for turn in path]
        reduce_recurring_combat(steps)
        mark_potion_windows(steps, graph.rooms)
        options.append(
            {
                "net_keys": gain,
                "steps": steps,
                "budget": account(steps, graph.rooms),
                "health": {
                    name: evaluate_sequence(steps, graph.rooms, doses)
                    for name, doses in POTIONS.items()
                },
            }
        )
    return options


def build_room_ratings(data):
    ratings = {}
    records = data["screens"] | data["rooms"]
    targets = defaultdict(set)
    for item in data["acquisitions"]:
        action = event_for_pickup(item, records)["action"]
        if action != "safe":
            targets[item["location"]].add(action)
    for edge in data["connections"]:
        if edge["kind"] == "shutter" or edge["kind"] == "clear_then_push_stairs":
            targets[edge["from"]].add(combat_action(records[edge["from"]]))
    for location, room in records.items():
        actions = targets[location] | {"transit"}
        if boss_actors(room["actors"]):
            actions.add("boss")
        if (
            set(room["actors"]) - {"Armos", "Old Man", "Zora", "Pond Fairy"}
            and ":" not in location
        ):
            actions.add("clear")
        table = {}
        for action in sorted(actions):
            typical, upper, *_ = exposure(room, action)
            table[action] = {
                "raw_hearts_typical": typical,
                "raw_hearts_conservative": upper,
                "estimates": {
                    key: potion_profile(room, action, doses)
                    for key, doses in POTIONS.items()
                },
                "tactics": tactics(room, action),
            }
        ratings[location] = table
    return ratings


def farming_options(data, graph):
    groups = data["enemy_drop_groups"]
    drop_group = {
        actor: index for index, group in enumerate(groups) for actor in group["types"]
    }
    excluded = {
        "Gel",
        "Keese",
        "Like Like",
        "Armos",
        "Zora",
        "Falling rocks",
        "Pond Fairy",
        "Recorder pond",
    }
    options = []
    for location, room in data["screens"].items():
        weighted_rupees = 0
        bomb_sources = 0
        actors = {}
        for actor, count_here in room["actors"].items():
            if actor in excluded:
                continue
            group = groups[drop_group.get(actor, 3)]
            cycle = group["cycle"]
            value = cycle.count("Rupee") + 5 * cycle.count("Five Rupees")
            weighted_rupees += (
                count_here * value / len(cycle) * group["roll_under_256"] / 256
            )
            if "Bombs" in cycle:
                bomb_sources += count_here
            actors[actor] = count_here
        if actors:
            options.append(
                {
                    "at": location,
                    "enemies_to_clear": actors,
                    "bomb_eligible_enemies": bomb_sources,
                    "rough_rupees_per_clear": round(weighted_rupees, 2),
                    "clear_rating": potion_profile(room, "clear", 0)["rating"],
                }
            )

    examples = []
    for location in ("H7", "G6", "K5", "K7", "P7", "O6", "G3", "N3"):
        if not any(row["at"] == location for row in options):
            continue
        stack = [(location,)]
        loops = []
        while stack:
            outbound = stack.pop()
            if len(outbound) == 7:
                loops.append(outbound + outbound[-2::-1])
                continue
            current = outbound[-1]
            for edge in graph.outward[current]:
                target = edge["to"]
                if edge["kind"] != "walk" or target in outbound:
                    continue
                if any(
                    reverse["to"] == current and reverse["kind"] == "walk"
                    for reverse in graph.outward[target]
                ):
                    stack.append(outbound + (target,))
        if loops:
            best = min(
                loops,
                key=lambda loop: sum(
                    exposure(data["screens"][point], "transit")[1]
                    for point in loop[1:-1]
                ),
            )
            examples.append({"at": location, "conservative_respawn_loop": best})
    return {"screen_options": options, "example_loops": examples}


def action_routes(data):
    underworld = Connections(data["rooms"], data["connections"])
    overworld = Connections(data["screens"], data["overworld_connections"])
    levels = {meta["level"]: meta for meta in data["levels"]}
    supplies = defaultdict(list)
    fragments = {}
    for item in data["acquisitions"]:
        if item["location"] in data["rooms"] and item["item"] in ("Small Key", "Bombs"):
            supplies[item["location"]].append(item)
        if item["item"] == "Triforce fragment":
            fragments[data["rooms"][item["location"]]["level"]] = item
    undertargets, above_targets = [], []
    for item in data["acquisitions"]:
        location = item["location"]
        if location in data["rooms"]:
            level = data["rooms"][location]["level"]
            origin = levels[level]["entrance"]
            exit_needed = item["item"] not in ("Triforce fragment", "Rescue Zelda")
            finish = fragments.get(level) if item["item"] == "Heart Container" else None
            routes = target_routes(
                underworld, origin, item, exit_needed, finish=finish, supplies=supplies
            )
            undertargets.append(
                {
                    "location": location,
                    "target": item["item"],
                    "method": item["method"],
                    "origin": origin,
                    "approaches": routes,
                }
            )
        else:
            routes = target_routes(overworld, "H8", item, False, overworld=True)
            above_targets.append(
                {
                    "location": location,
                    "target": item["item"],
                    "method": item["method"],
                    "origin": "H8",
                    "approaches": routes,
                }
            )
    sweeps = []
    for level in range(1, 5):
        targets = [
            item
            for item in data["acquisitions"]
            if item["location"].startswith(f"L{level}:") and item["item"] == "Small Key"
        ]
        for keys, bombs in [(0, 0), (0, 2), (1, 2), (2, 2)]:
            options = key_sweeps(
                underworld, levels[level]["entrance"], targets, keys, bombs
            )
            sweeps.append(
                {
                    "level": level,
                    "starting_keys_available": keys,
                    "starting_bombs_available": bombs,
                    "options": options,
                }
            )
    fairies = ["D5", "J4"]
    frontier = {}
    for location in [
        "B3",
        "C3",
        "D4",
        "E1",
        "F1",
        "H3",
        "K1",
        "L1",
        "L5",
        "N1",
        "O1",
        "P1",
    ]:
        frontier[location] = []
        candidate = next(
            item for item in data["acquisitions"] if item["location"] == location
        )
        for spring in fairies:
            routes = target_routes(overworld, spring, candidate, False, overworld=True)
            if routes:
                frontier[location].append(
                    {
                        "refill": spring,
                        "target": candidate["item"],
                        "approach": routes[0],
                    }
                )
    return {
        "dungeon_targets": undertargets,
        "overworld_targets": above_targets,
        "early_key_dips": sweeps,
        "from_fairy_refill": frontier,
        "farming": farming_options(data, overworld),
    }


def main():
    data = json.loads((HERE / "inventory.json").read_text())
    ratings = build_room_ratings(data)
    routes = action_routes(data)
    dump(HERE / "risk.json", ratings)
    dump(HERE / "approaches.json", routes)


if __name__ == "__main__":
    main()
