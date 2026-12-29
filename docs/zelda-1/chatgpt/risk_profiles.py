"""Heuristic room-exposure estimates for the First Quest reference."""

from math import ceil


# Conservative pressure tiers before equipment or tactics. These are editorial
# estimates of an encounter, not the damage of an individual game hit.
THREATS = {
    "Blue Lynel": 5,
    "Red Lynel": 4,
    "Blue Wizzrobe": 5,
    "Red Wizzrobe": 4,
    "Blue Darknut": 5,
    "Red Darknut": 3,
    "Gibdo": 3,
    "Like Like": 3,
    "Vire": 3,
    "Blue Goriya": 3,
    "Red Goriya": 2,
    "Blue Moblin": 3,
    "Red Moblin": 2,
    "Blue Leever": 3,
    "Red Leever": 2,
    "Blue Lanmola": 5,
    "Red Lanmola": 4,
    "Wallmaster": 3,
    "Pols Voice": 3,
    "Blade traps": 2,
    "Zora": 2,
    "Ghini": 2,
    "Gravestone Ghini": 2,
    "Falling rocks": 3,
    "Bubble": 1,
    "Standing fire": 1,
    "Red Gohma": 2,
    "Blue Gohma": 3,
    "Manhandla": 4,
    "Aquamentus": 2,
    "Dodongo": 3,
    "Moldorm": 2,
    "Ganon": 5,
    "Guard fire": 2,
}
PASSIVE = {
    "Old Man",
    "Pond Fairy",
    "Zelda",
    "Recorder pond",
    "Rupee stash",
    "Hungry Goriya",
    "Money or Life",
    "Armos",
}
BOSSES = {
    "Ganon",
    "Aquamentus",
    "Manhandla",
    "Dodongo",
    "Moldorm",
    "Red Gohma",
    "Blue Gohma",
}


def boss_actors(actors):
    return [
        name
        for name in actors
        if name in BOSSES or name.startswith(("Gleeok", "Digdogger", "Patra"))
    ]


def pressure(actor):
    if actor.startswith(("Gleeok", "Patra")):
        return 5 if "four" in actor or actor.startswith("Patra") else 4
    if actor.startswith("Digdogger"):
        return 3 if "three" in actor else 2
    if actor.startswith("Blue Octorok"):
        return 2
    return THREATS.get(actor, 1)


def hard_combat_requirements(room):
    actors = room["actors"]
    bosses = boss_actors(actors)
    gear = set()
    bombs = arrows = 0
    for boss in bosses:
        if boss == "Dodongo":
            bombs += 2 * actors[boss]
        elif "Gohma" in boss:
            gear |= {"Bow", "Arrows"}
            arrows += 1 if boss == "Red Gohma" else 3
        elif boss == "Ganon":
            gear |= {"Sword", "Bow", "Silver Arrow"}
            arrows += 1
        elif boss.startswith("Digdogger"):
            gear |= {"Recorder", "Reliable weapon for the small Digdoggers"}
        elif boss.startswith("Gleeok"):
            gear.add("Sword")
        elif boss.startswith("Patra"):
            gear.add("Sword")
    if "Blue Darknut" in actors or "Red Darknut" in actors:
        gear.add("Sword or combat bombs")
    if "Blue Wizzrobe" in actors or "Red Wizzrobe" in actors:
        gear.add("Sword or combat bombs")
    if (
        not gear
        and not bombs
        and not arrows
        and set(actors) - PASSIVE - {"Blade traps", "Bubble"}
    ):
        gear.add("A weapon effective against the required enemies")
    return sorted(gear), bombs, arrows


def tactics(room, action):
    actors = room["actors"]
    notes = []
    if any("Wizzrobe" in actor for actor in actors):
        notes.append(
            "Keep out of aligned magic lanes. Kill Red Wizzrobes when they materialize and strike Blue Wizzrobes between volleys. Face shots with the Magical Shield."
        )
    if any("Darknut" in actor for actor in actors):
        notes.append(
            "Use a side or rear angle or hit a group with bombs. Do not trade front-on hits."
        )
    if "Gibdo" in actors:
        notes.append(
            "Separate Gibdos before committing to a stab. A boomerang can give time to reposition."
        )
    if "Like Like" in actors:
        notes.append(
            "Keep a full tile of distance to protect the Magical Shield. Stun before closing."
        )
    if "Bubble" in actors:
        notes.append(
            "Preserve sword access by giving Bubbles room. If touched, disengage until the sword returns."
        )
    if "Pols Voice" in actors:
        notes.append(
            "Use NES arrows down a line through the group, or budget time for repeated sword hits."
        )
    if "Wallmaster" in actors:
        notes.append(
            "Move away from the walls immediately. A grab sends Link to the entrance."
        )
    if "Blade traps" in actors:
        notes.append("Trigger the closest blades, then move on their return.")
    if "Blue Lynel" in actors or "Red Lynel" in actors:
        notes.append(
            "Stay out of straight sword-beam lanes. The Magical Shield blocks aimed beams when facing them."
        )
    if "Zora" in actors:
        notes.append(
            "Keep moving across the shoreline. A basic shield leaves Link exposed to the shot."
        )
    if "Falling rocks" in actors:
        notes.append("Cross the screen without lingering under the rock lanes.")
    if room.get("statue_squares"):
        notes.append(
            "Keep moving between statue volleys. Clearing the ordinary enemies does not stop these statues."
        )
    if room.get("dark"):
        notes.append("Light the room before any prolonged fight.")
    if room.get("water_squares"):
        notes.append(
            "Check the entry and exit sides. Some pairs across the water require the Stepladder."
        )
    for boss in boss_actors(actors):
        if boss == "Aquamentus":
            notes.append(
                "Approach between volleys and target the head. Full-health sword beams give room to retreat."
            )
        elif boss == "Dodongo":
            notes.append(
                "Feed two bombs per Dodongo. A smoke stun followed by a sword hit can use fewer bombs and give a bomb drop, but needs better placement."
            )
        elif boss == "Manhandla":
            notes.append(
                "Place a bomb when the body is about to cross it. Keep space as surviving heads speed up."
            )
        elif boss.startswith("Gleeok"):
            notes.append(
                "Use the sword on the attached heads. Keep a lane away from flying heads and their projectiles."
            )
        elif "Gohma" in boss:
            notes.append(
                "Line up the bow and fire at the open eye. Blue Gohma takes three Wooden Arrow hits or one Silver Arrow hit."
            )
        elif boss.startswith("Digdogger"):
            notes.append(
                "Play the Recorder with a clear retreat and attack the small forms once the large one splits."
            )
        elif boss.startswith("Patra"):
            notes.append(
                "Thin the orbiting eyes from the edge, then use the sword on the body. Yield space as the pattern expands."
            )
        elif boss == "Ganon":
            notes.append(
                "Strike with the sword until Ganon turns red, then finish with a Silver Arrow. Keep a Rupee for that shot."
            )
        elif boss == "Moldorm":
            notes.append(
                "Stab the nearest segment and disengage before the next passes your side."
            )
    if action == "carrier":
        notes.append(
            "Target the item carrier. A full room clear is a separate objective."
        )
    if action == "transit" and actors:
        notes.append("Use the listed exit while the enemies are still active.")
    return notes


def exposure(room, action):
    if action == "safe":
        return 0, 0, 1
    actors = room["actors"]
    active = {name: count for name, count in actors.items() if name not in PASSIVE}
    if action == "interact" and "Armos" in actors:
        active["Armos"] = 1
    maximum = max((pressure(name) for name in active), default=0)
    # Traps in one room act as a single synchronized hazard for this estimate.
    crowd = sum(count if name != "Blade traps" else 1 for name, count in active.items())
    combat = action in ("carrier", "clear", "boss")
    if maximum == 0 and not room.get("statue_squares"):
        return 0, 0, 1
    if not combat and action != "interact":
        typical = 0.125 * maximum + (0.25 if crowd >= 5 else 0)
        ceiling = 0.5 * maximum + (0.5 if crowd >= 5 else 0)
    else:
        typical = 0.35 * maximum + (0.5 if crowd >= 5 else 0)
        ceiling = 1.0 * maximum + (1.5 if crowd >= 5 else 0)
        if action == "carrier":
            typical *= 0.7
            ceiling *= 0.75
    if room.get("dark") and combat:
        typical += 0.25
        ceiling += 0.5
    if room.get("statue_squares"):
        typical += 0.25
        ceiling += 0.75
    if boss_actors(actors) and action == "boss":
        typical += 0.5
        ceiling += 1
    rating = min(5, max(1, ceil(ceiling / 1.5)))
    return round(typical, 2), round(ceiling, 2), rating


def suggested_gear(room, action, low_risk):
    actors = room["actors"]
    names = " ".join(actors)
    combat = action in ("clear", "boss", "carrier")
    typical, ceiling, _ = exposure(room, action)
    equipment = set(hard_combat_requirements(room)[0] if combat else [])
    if combat and typical and "Gohma" not in names and "Dodongo" not in names:
        equipment.add("Wooden Sword or better")
    if "Lynel" in names or "Wizzrobe" in names or low_risk and "Zora" in names:
        equipment.add("Magical Shield")
    if room.get("dark") and typical:
        equipment.add("Candle")
    if (
        any(
            name in names
            for name in (
                "Blue Wizzrobe",
                "Blue Darknut",
                "Gleeok",
                "Ganon",
                "Patra",
                "Lanmola",
            )
        )
        and combat
    ):
        equipment.discard("Wooden Sword or better")
        equipment.add(
            "Magical Sword" if low_risk or "Ganon" in names else "White Sword or better"
        )
        equipment.add("Blue Ring or better")
    elif ceiling >= 2.5 and low_risk:
        equipment.add("Blue Ring or better")
    if low_risk and "Ganon" in names:
        equipment.add("Red Ring")
    if combat and any(name in names for name in ("Gibdo", "Like Like", "Vire")):
        if low_risk:
            equipment.add("Boomerang")
    if combat and "Pols Voice" in names and low_risk:
        equipment |= {"Bow", "Arrows"}
    if combat and "Manhandla" in names:
        equipment.add("Bombs")
    if low_risk and ceiling and not combat and "Armos" in actors:
        equipment.add("Keep the other statues dormant")
    return sorted(equipment)


def potion_profile(room, action, doses):
    typical, upper, rating = exposure(room, action)
    minimum = suggested_gear(room, action, False)
    preferred = suggested_gear(room, action, True)
    severe = upper >= 4.5
    divide = 2 if "Blue Ring or better" in preferred else 1
    if "Red Ring" in preferred:
        divide = 4
    # Allow an emergency heal to help only where the pre-heal window is survivable.
    # Extra doses mainly improve a sequence of rooms, not the first burst of damage.
    potion_credit = min(doses, 1) if upper >= 2 and not severe else 0
    minimum_hearts = max(3, ceil(typical + (3 if severe else 2) - potion_credit))
    target_hearts = max(3, ceil(upper / divide + (5 if severe else 3) - potion_credit))
    if severe:
        minimum_hearts = max(minimum_hearts, 7)
        target_hearts = max(target_hearts, 12 if "Magical Sword" in preferred else 9)
    return {
        "rating": max(1, rating - potion_credit),
        "practical_minimum": {"hearts": minimum_hearts, "gear": minimum},
        "very_low_risk": {"hearts": target_hearts, "gear": preferred},
        "potion_limit": "One heal assumed only with room to disengage"
        if potion_credit
        else "Entry must survive the first burst with hearts and gear",
    }


def evaluate_sequence(steps, rooms, doses, start_hearts=None, armor=None):
    encounters = [
        (rooms[step["at"]], step["action"], step.get("exposures", 1)) for step in steps
    ]
    recommendations = [
        potion_profile(room, action, doses)["very_low_risk"]
        for room, action, _ in encounters
    ]
    allowed = max((entry["hearts"] for entry in recommendations), default=3)
    equipment = set(gear for entry in recommendations for gear in entry["gear"])
    ring = armor or (
        "red"
        if "Red Ring" in equipment
        else "blue"
        if "Blue Ring or better" in equipment
        else "green"
    )
    divider = {"red": 4, "blue": 2, "green": 1}[ring]

    def run(capacity, scenario, missing=0, record=False):
        remaining = lowest = float(capacity - missing)
        supply = doses
        drink_at = []
        trace = []
        widest = continuous = 0
        for step, (room, action, count) in zip(steps, encounters):
            typical, upper, rating = exposure(room, action)
            damage = (typical if scenario == "typical" else upper) * count / divider
            # The typical and conservative estimates assume the recommended
            # tactic is attempted. Projectiles and transit lanes improve with gear.
            if (
                room.get("dark")
                and "Candle" in equipment
                and action not in ("safe", "transit")
            ):
                damage *= 0.85
            if action == "transit" and ("Magical Shield" in equipment or divider > 1):
                damage *= 0.65
            if action in ("clear", "boss", "carrier") and (
                "Magical Sword" in equipment or "White Sword or better" in equipment
            ):
                damage *= 0.8
            if (
                supply
                and remaining < capacity
                and remaining - damage <= max(1.5, capacity / 3)
            ):
                if scenario == "conservative" and not step.get(
                    "safe_to_drink_before", True
                ):
                    if record:
                        trace.append(
                            {"at": step["at"], "note": "Refill opportunity constrained"}
                        )
                elif remaining > 0 and capacity > damage:
                    drink_at.append(step["at"])
                    remaining = capacity
                    supply -= 1
            before = remaining
            remaining -= damage
            lowest = min(lowest, remaining)
            continuous = continuous + count if rating >= 3 else 0
            widest = max(widest, continuous)
            if step.get("guaranteed_full_heal") and remaining > 0:
                remaining = float(capacity)
                continuous = 0
            if step.get("recover_one_heart") and remaining > 0:
                remaining = min(capacity, remaining + 1)
            if record and (
                damage
                or step.get("guaranteed_full_heal")
                or step.get("recover_one_heart")
            ):
                trace.append(
                    {
                        "at": step["at"],
                        "before": round(before, 2),
                        "after": round(remaining, 2),
                    }
                )
        return {
            "end_hearts": round(remaining, 2),
            "lowest_hearts": round(lowest, 2),
            "doses_left": supply,
            "drink_before": drink_at,
            "longest_hazard_stretch": widest,
            **({"trace": trace} if record else {}),
        }

    minimum = next(
        (
            capacity
            for capacity in range(allowed, 17)
            if run(capacity, "conservative", missing=1)["lowest_hearts"] >= 1
        ),
        None,
    )
    capacity = start_hearts if start_hearts is not None else minimum or allowed
    return {
        "starts_at": capacity,
        "armor": ring,
        "assumed_gear": sorted(equipment),
        "capacity_for_one_heart_margin_from_near_full": minimum,
        "typical": run(capacity, "typical"),
        "conservative": run(capacity, "conservative", record=True),
    }
