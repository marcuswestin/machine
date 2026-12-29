# Zelda NES First Quest enumeration plan

Build a location inventory, verify how each location can be reached and left, and rate the risk of the meaningful alternatives. Use the unmodified North American NES First Quest, with PRG0 as the reference revision. This phase ends with the indexes for a later route search.

## 1. Inventory fixed locations and repeatable sources

Use `A1` at the northwest corner, `P8` at the southeast corner, and `H8` as the start. Give dungeon rooms stable IDs independent of the path used to reach them. Record entrance and stair connections explicitly.

- Index all fixed items, upgrades, keys, bombs, dungeon maps and compasses, Heart Containers and Triforce fragments. Record the precise location, interaction, hard gear or heart prerequisite, cost, and whether completion is required.
- Include all hidden Rupee payouts, shops and prices, potion sellers, Fairies, fees, mutually exclusive choices, and useful repeatable farming loops. Keep fixed income and enemy drops distinct.
- Index dungeon and cave entrances, regular travel, the Lost Woods and Lost Hills sequences, Power Bracelet stairs, and Recorder destinations and conditions.
- Cite the Nintendo manual for names and documented mechanics and verify exact placements, triggers and edge cases against game data or observed gameplay. Record disagreements and unresolved cases.

## 2. Verify approaches and exits

- Describe the prerequisite for each directional exit or reward on its own. An open exit, locked door, bomb wall, shutter, push block, staircase and enemy reward can require different actions in the same room.
- For each target, list the sequence of rooms, costly or dangerous actions, and minimum resources on entry. Keep alternatives when they trade forced fights, keys, bombs, travel or recovery. Include the return to safety on an item dip.
- Give keys a dedicated index, with a distinction between free pickups and kill rewards. Compute net exportable keys for early dips, charging for the doors opened and recording the minimum starting keys and bombs.
- For each dungeon boss reward, evaluate the approach, the boss fight, and the steps to collect the Heart Container and leave or reach the Triforce.

## 3. Rate encounters and inherited risk

- Rate the action required in each meaningful encounter on a five-point scale from routine to severe. Describe the enemies, hazards, tactics and equipment that change it.
- Give practical minimum and very-low-risk heart and gear estimates for no potion, blue potion and red potion, assuming knowledgeable play with ordinary movement and combat.
- Start dungeon approaches at full or near-full health. Carry typical and conservative damage estimates, guaranteed recovery, remaining potion doses and opportunities to drink through the sequence. Use enemy drops as upside. Report the smallest health margin and stretches of consecutive exposure.
- Treat ratings as estimates and expose any uncertain mechanics or directional approaches in the resulting data.

## 4. Deliver and check the reference

Save a readable index and machine-readable location, connection, pickup and approach records. Audit coverage across 128 overworld screens and all nine dungeons. Check shortcuts, key gains and spending, push-block conditions, early exits and high-risk encounters. Preserve alternatives so a subsequent search can choose a safe dungeon order and natural progression pace.
