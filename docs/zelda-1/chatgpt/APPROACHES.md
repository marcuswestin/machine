# Local approaches, shortcuts, and key dips

Room numbers are hexadecimal and local to the stated level. Paths show movement in order. A room appears in the hazard list when the action needs attention even if its exit is open. The full action list, resource accounting, and health traces are in [approaches.json](approaches.json).

The starting budget assumes the named pickup is the objective. It credits extra keys or bombs only in the explicitly shown on-path resupply variants. Numbers under **Hearts** are the model’s required maximum hearts for a one-heart conservative margin when entering one heart below full with the suggested gear. They are in no-potion / blue / red order. A dash means this envelope found no such margin within 16 hearts. For a boss heart, the fragment variant includes the trip onward to the Triforce and ends at the entrance after the refill.

## Exportable Small Keys, Levels 1–4

These are repeatable plan comparisons against a fresh dungeon state. Each actual key can only be collected once. The starting stock is available, and the gained column deducts the keys spent. Use the route source in JSON to inspect every cost and encounter.

| Level | Keys / bombs available | Net keys gained | Pickups and outward moves | Gear gate | Hearts N / B / R |
| --- | --- | --- | --- | --- | --- |
| 1 | 0 / 0 | 1 | 73 → 72 +K → 72 → 73 | A weapon effective against the required enemies | 4 / 4 / 4 |
| 1 | 0 / 0 | 2 | 73 → 72 +K → 72 → 73 → 74 +K → 74 → 73 | A weapon effective against the carrier, or ability to reach the carried item, A weapon effective against the required enemies | 7 / 5 / 5 |
| 1 | 0 / 2 | 1 | 73 → 72 +K → 72 → 73 | A weapon effective against the required enemies | 4 / 4 / 4 |
| 1 | 0 / 2 | 2 | 73 → 72 +K → 72 → 73 → 74 +K → 74 → 73 | A weapon effective against the carrier, or ability to reach the carried item, A weapon effective against the required enemies | 7 / 5 / 5 |
| 1 | 0 / 2 | 3 | 73 → 72 +K → 72 → 73 → 63 → 53 → 43 → 33 +K → 33 → 43 → 53 +K → 53 → 63 → 73 → 74 +K → 74 → 73 | A weapon effective against the carrier, or ability to reach the carried item, A weapon effective against the required enemies | 9 / 5 / 5 |
| 1 | 0 / 2 | 4 | 73 → 72 +K → 72 → 73 → 74 +K → 74 → 73 → 63 → 53 → 43 → 33 +K → 33 → 43 → 53 +K → 53 → 54 → 44 → 45 +K → 45 → 44 → 54 → 53 → 63 → 73 | A weapon effective against the carrier, or ability to reach the carried item, A weapon effective against the required enemies | 14 / 9 / 9 |
| 2 | 0 / 0 | 1 | 7D → 7E +K → 7E → 7D | A weapon effective against the required enemies | 5 / 4 / 4 |
| 2 | 0 / 0 | 2 | 7D → 6D → 6C +K → 6C → 6D → 7D → 7E +K → 7E → 7D | A weapon effective against the required enemies | 7 / 5 / 4 |
| 2 | 0 / 0 | 3 | 7D → 6D → 6E → 5E → 4E → 3E +K → 3E → 4E +K → 4E → 5E → 6E → 7E +K → 7E → 7D | A weapon effective against the required enemies | 9 / 6 / 5 |
| 2 | 0 / 0 | 4 | 7D → 6D → 6C +K → 6C → 6D → 6E → 5E → 4E → 3E +K → 3E → 4E +K → 4E → 5E → 6E → 7E +K → 7E → 7D | A weapon effective against the required enemies | 12 / 7 / 6 |
| 2 | 0 / 2 | 1 | 7D → 7E +K → 7E → 7D | A weapon effective against the required enemies | 5 / 4 / 4 |
| 2 | 0 / 2 | 2 | 7D → 6D → 6C +K → 6C → 6D → 7D → 7E +K → 7E → 7D | A weapon effective against the required enemies | 7 / 5 / 4 |
| 2 | 0 / 2 | 3 | 7D → 6D → 6E → 5E → 4E → 3E +K → 3E → 4E +K → 4E → 5E → 6E → 7E +K → 7E → 7D | A weapon effective against the required enemies | 9 / 6 / 5 |
| 2 | 0 / 2 | 4 | 7D → 6D → 6C +K → 6C → 6D → 6E → 5E → 4E → 3E +K → 3E → 4E +K → 4E → 5E → 6E → 7E +K → 7E → 7D | A weapon effective against the required enemies | 12 / 7 / 6 |
| 3 | 0 / 0 | 1 | 7C → 7B +K → 7B → 7C | — | 5 / 4 / 4 |
| 3 | 0 / 0 | 2 | 7C → 7B → 6B +K → 6B → 7B +K → 7B → 7C | A weapon effective against the required enemies | 6 / 4 / 4 |
| 3 | 0 / 0 | 3 | 7C → 7B → 6B → 5B → 4B +K → 4B → 5B → 6B +K → 6B → 7B +K → 7B → 7C | A weapon effective against the required enemies | 8 / 6 / 6 |
| 3 | 0 / 0 | 4 | 7C → 7B → 6B → 5B → 4B +K → 4B → 5B → 5A → 4A → 49 +K → 49 → 4A → 5A → 5B → 6B +K → 6B → 7B +K → 7B → 7C | A weapon effective against the required enemies | 12 / 10 / 10 |
| 3 | 0 / 2 | 1 | 7C → 7B +K → 7B → 7C | — | 5 / 4 / 4 |
| 3 | 0 / 2 | 2 | 7C → 7B → 6B +K → 6B → 7B +K → 7B → 7C | A weapon effective against the required enemies | 6 / 4 / 4 |
| 3 | 0 / 2 | 3 | 7C → 7B → 6B → 5B → 4B +K → 4B → 5B → 6B +K → 6B → 7B +K → 7B → 7C | A weapon effective against the required enemies | 8 / 6 / 6 |
| 3 | 0 / 2 | 4 | 7C → 7B → 6B → 5B → 4B +K → 4B → 5B → 5A → 4A → 49 +K → 49 → 4A → 5A → 5B → 6B +K → 6B → 7B +K → 7B → 7C | A weapon effective against the required enemies | 12 / 10 / 10 |
| 4 | 0 / 0 | 1 | 71 → 70 +K → 70 → 71 | A weapon effective against the required enemies | 5 / 4 / 4 |
| 4 | 0 / 0 | 2 | 71 → 70 +K → 70 → 71 → 61 → 51 +K → 51 → 61 → 71 | A weapon effective against the required enemies | 7 / 7 / 7 |
| 4 | 0 / 0 | 3 | 71 → 70 +K → 70 → 71 → 61 → 51 → 50 → 40 +K → 40 → 50 → 51 +K → 51 → 61 → 71 | A weapon effective against the required enemies | 10 / 10 / 10 |
| 4 | 0 / 2 | 1 | 71 → 70 +K → 70 → 71 | A weapon effective against the required enemies | 5 / 4 / 4 |
| 4 | 0 / 2 | 2 | 71 → 70 +K → 70 → 71 → 61 → 51 +K → 51 → 61 → 71 | A weapon effective against the required enemies | 7 / 7 / 7 |
| 4 | 0 / 2 | 3 | 71 → 70 +K → 70 → 71 → 61 → 51 → 50 → 40 +K → 40 → 50 → 51 +K → 51 → 61 → 71 | A weapon effective against the required enemies | 10 / 10 / 10 |

## Level 1 approaches


### L1:23 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 73 → 63 → 53 → 43 → 33 → 23 | 23 → 33 → 43 → 53 → 63 → 73 | 2 keys, 1 bombs | A weapon effective against the required enemies | 7 / 6 / 6 | [L1:53](ROOM-RISK.md#l1-53) interact, [L1:23](ROOM-RISK.md#l1-23) clear | With Small Key at 53, Small Key at 33 start with 1 keys, 1 bombs |
| fewest bombs | 73 → 63 → 53 → 52 → 42 → 43 → 33 → 23 | 23 → 33 → 43 → 42 → 52 → 53 → 63 → 73 | 3 keys | A weapon effective against the required enemies | 9 / 6 / 4 | [L1:52](ROOM-RISK.md#l1-52) interact, [L1:23](ROOM-RISK.md#l1-23) clear | With Small Key at 53, Small Key at 33 start with 1 keys |

### L1:33 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 73 → 63 → 53 → 43 → 33 | 33 → 43 → 53 → 63 → 73 | 1 keys, 1 bombs | A weapon effective against the carrier, or ability to reach the carried item | 6 / 5 / 5 | [L1:53](ROOM-RISK.md#l1-53) interact, [L1:33](ROOM-RISK.md#l1-33) take from carrier | — |
| fewest bombs | 73 → 63 → 53 → 52 → 42 → 43 → 33 | 33 → 43 → 42 → 52 → 53 → 63 → 73 | 2 keys | A weapon effective against the carrier, or ability to reach the carried item | 7 / 5 / 4 | [L1:52](ROOM-RISK.md#l1-52) interact, [L1:33](ROOM-RISK.md#l1-33) take from carrier | With Small Key at 53 start with 1 keys |

### L1:35 · Heart Container

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 73 → 63 → 53 → 54 → 44 → 45 → 35 | 35 → 45 → 44 → 54 → 53 → 63 → 73 | 2 keys, 1 bombs | A weapon effective against the required enemies | 9 / 9 / 9 | [L1:54](ROOM-RISK.md#l1-54) interact, [L1:45](ROOM-RISK.md#l1-45) interact, [L1:35](ROOM-RISK.md#l1-35) boss fight | With Small Key at 53, Small Key at 45 start with 1 keys, 1 bombs<br>Take the fragment at 36. Start with 2 keys, 1 bombs. Hearts 9 / 9 / 9 |
| fewest bombs | 73 → 63 → 53 → 52 → 42 → 43 → 44 → 45 → 35 | 35 → 45 → 44 → 43 → 42 → 52 → 53 → 63 → 73 | 4 keys | A weapon effective against the required enemies | 12 / 10 / 10 | [L1:52](ROOM-RISK.md#l1-52) interact, [L1:43](ROOM-RISK.md#l1-43) interact, [L1:45](ROOM-RISK.md#l1-45) interact, [L1:35](ROOM-RISK.md#l1-35) boss fight | With Small Key at 53, Small Key at 45 start with 2 keys<br>Take the fragment at 36. Start with 4 keys. Hearts 10 / 10 / 10 |

### L1:36 · Triforce fragment

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 73 → 63 → 53 → 54 → 44 → 45 → 35 → 36 | — | 2 keys, 1 bombs | A weapon effective against the required enemies | 9 / 9 / 9 | [L1:54](ROOM-RISK.md#l1-54) interact, [L1:45](ROOM-RISK.md#l1-45) interact, [L1:35](ROOM-RISK.md#l1-35) boss fight | With Small Key at 53, Small Key at 45 start with 1 keys, 1 bombs |
| fewest bombs | 73 → 63 → 53 → 52 → 42 → 43 → 44 → 45 → 35 → 36 | — | 4 keys | A weapon effective against the required enemies | 10 / 10 / 10 | [L1:52](ROOM-RISK.md#l1-52) interact, [L1:43](ROOM-RISK.md#l1-43) interact, [L1:45](ROOM-RISK.md#l1-45) interact, [L1:35](ROOM-RISK.md#l1-35) boss fight | With Small Key at 53, Small Key at 45 start with 2 keys |

### L1:43 · Map

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 73 → 63 → 53 → 43 | 43 → 53 → 63 → 73 | 1 keys, 1 bombs | — | 6 / 6 / 6 | [L1:53](ROOM-RISK.md#l1-53) interact, [L1:43](ROOM-RISK.md#l1-43) interact | — |
| fewest bombs | 73 → 63 → 53 → 52 → 42 → 43 | 43 → 42 → 52 → 53 → 63 → 73 | 2 keys | — | 8 / 5 / 4 | [L1:52](ROOM-RISK.md#l1-52) interact, [L1:43](ROOM-RISK.md#l1-43) interact | With Small Key at 53 start with 1 keys |

### L1:44 · Wooden Boomerang

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 73 → 63 → 53 → 54 → 44 | 44 → 54 → 53 → 63 → 73 | 1 keys, 1 bombs | A weapon effective against the required enemies | 6 / 5 / 5 | [L1:54](ROOM-RISK.md#l1-54) interact, [L1:44](ROOM-RISK.md#l1-44) clear | — |
| fewest bombs | 73 → 63 → 53 → 52 → 42 → 43 → 44 | 44 → 43 → 42 → 52 → 53 → 63 → 73 | 3 keys | A weapon effective against the required enemies | 9 / 6 / 4 | [L1:52](ROOM-RISK.md#l1-52) interact, [L1:43](ROOM-RISK.md#l1-43) interact, [L1:44](ROOM-RISK.md#l1-44) clear | With Small Key at 53 start with 2 keys |

### L1:45 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 73 → 63 → 53 → 54 → 44 → 45 | 45 → 44 → 54 → 53 → 63 → 73 | 1 keys, 1 bombs | — | 9 / 9 / 9 | [L1:54](ROOM-RISK.md#l1-54) interact, [L1:45](ROOM-RISK.md#l1-45) interact | — |
| fewest bombs | 73 → 63 → 53 → 52 → 42 → 43 → 44 → 45 | 45 → 44 → 43 → 42 → 52 → 53 → 63 → 73 | 3 keys | — | 11 / 10 / 10 | [L1:52](ROOM-RISK.md#l1-52) interact, [L1:43](ROOM-RISK.md#l1-43) interact, [L1:45](ROOM-RISK.md#l1-45) interact | With Small Key at 53 start with 2 keys |

### L1:53 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 73 → 63 → 53 | 53 → 63 → 73 | 1 keys | A weapon effective against the required enemies | 5 / 4 / 4 | [L1:53](ROOM-RISK.md#l1-53) clear | — |

### L1:54 · Compass

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 73 → 63 → 53 → 54 | 54 → 53 → 63 → 73 | 1 keys | — | 5 / 5 / 5 | [L1:54](ROOM-RISK.md#l1-54) interact | — |

### L1:72 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 73 → 72 | 72 → 73 | — | A weapon effective against the required enemies | 4 / 4 / 4 | [L1:72](ROOM-RISK.md#l1-72) clear | — |

### L1:74 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 73 → 74 | 74 → 73 | — | A weapon effective against the carrier, or ability to reach the carried item | 5 / 5 / 5 | [L1:74](ROOM-RISK.md#l1-74) take from carrier | — |

### L1:7F · Bow

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 73 → 63 → 53 → 43 → 33 → 23 → 22 → 7F | 7F → 22 → 23 → 33 → 43 → 53 → 63 → 73 | 3 keys, 1 bombs | — | 8 / 7 / 7 | [L1:53](ROOM-RISK.md#l1-53) interact, [L1:23](ROOM-RISK.md#l1-23) interact | With Small Key at 53, Small Key at 33, Small Key at 23 start with 1 keys, 1 bombs |
| fewest bombs | 73 → 63 → 53 → 52 → 42 → 43 → 33 → 23 → 22 → 7F | 7F → 22 → 23 → 33 → 43 → 42 → 52 → 53 → 63 → 73 | 4 keys | — | 10 / 7 / 7 | [L1:52](ROOM-RISK.md#l1-52) interact, [L1:23](ROOM-RISK.md#l1-23) interact | With Small Key at 53, Small Key at 33, Small Key at 23 start with 1 keys |

## Level 2 approaches


### L2:0D · Triforce fragment

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7D → 6D → 6E → 5E → 4E → 3E → 2E → 1E → 0E → 0D | — | 2 bombs | A weapon effective against the required enemies | 9 / 5 / 5 | [L2:2E](ROOM-RISK.md#l2-2e) clear, [L2:1E](ROOM-RISK.md#l2-1e) clear, [L2:0E](ROOM-RISK.md#l2-0e) boss fight | — |

### L2:0E · Heart Container

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7D → 6D → 6E → 5E → 4E → 3E → 2E → 1E → 0E | 0E → 1E → 2E → 3E → 4E → 5E → 6E → 7E → 7D | 2 bombs | A weapon effective against the required enemies | 12 / 8 / 7 | [L2:2E](ROOM-RISK.md#l2-2e) clear, [L2:1E](ROOM-RISK.md#l2-1e) clear, [L2:0E](ROOM-RISK.md#l2-0e) boss fight | Take the fragment at 0D. Start with 2 bombs. Hearts 9 / 5 / 5 |

### L2:1E · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7D → 6D → 6E → 5E → 4E → 3E → 2E → 1E | 1E → 2E → 3E → 4E → 5E → 6E → 7E → 7D | — | A weapon effective against the required enemies | 10 / 7 / 6 | [L2:2E](ROOM-RISK.md#l2-2e) clear, [L2:1E](ROOM-RISK.md#l2-1e) clear | — |

### L2:2F · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 7D → 6D → 6E → 5E → 4E → 3E → 2E → 2F | 2F → 2E → 3E → 4E → 5E → 6E → 7E → 7D | 1 keys | A weapon effective against the required enemies | 10 / 7 / 7 | [L2:2E](ROOM-RISK.md#l2-2e) interact, [L2:2F](ROOM-RISK.md#l2-2f) clear | With Small Key at 4E, Small Key at 3E, Small Key at 7E start with — |
| fewest keys | 7D → 6D → 6E → 5E → 4E → 3E → 3F → 2F | 2F → 3F → 3E → 4E → 5E → 6E → 7E → 7D | 1 bombs | A weapon effective against the required enemies | 10 / 7 / 7 | [L2:3F](ROOM-RISK.md#l2-3f) interact, [L2:2F](ROOM-RISK.md#l2-2f) clear | With Bombs at 3F start with — |

### L2:3E · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7D → 6D → 6E → 5E → 4E → 3E | 3E → 4E → 5E → 6E → 7E → 7D | — | A weapon effective against the required enemies | 7 / 5 / 5 | [L2:3E](ROOM-RISK.md#l2-3e) clear | — |

### L2:3F · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7D → 6D → 6E → 5E → 4E → 3E → 3F | 3F → 3E → 4E → 5E → 6E → 7E → 7D | — | — | 9 / 8 / 8 | [L2:3F](ROOM-RISK.md#l2-3f) interact | — |

### L2:4E · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7D → 6D → 6E → 5E → 4E | 4E → 5E → 6E → 7E → 7D | — | A weapon effective against the required enemies | 6 / 5 / 5 | [L2:4E](ROOM-RISK.md#l2-4e) clear | — |

### L2:4F · Magical Boomerang

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7D → 6D → 6E → 5E → 4E → 4F | 4F → 4E → 5E → 6E → 7E → 7D | — | A weapon effective against the required enemies | 9 / 8 / 8 | [L2:4F](ROOM-RISK.md#l2-4f) clear | — |

### L2:5F · Map

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, shortest | 7D → 6D → 6E → 6F → 5F | 5F → 6F → 6E → 7E → 7D | 1 keys, 1 bombs | — | 7 / 7 / 7 | [L2:6F](ROOM-RISK.md#l2-6f) interact, [L2:5F](ROOM-RISK.md#l2-5f) interact | — |
| fewest keys | 7D → 6D → 6E → 5E → 4E → 4F → 5F | 5F → 4F → 4E → 5E → 6E → 7E → 7D | 1 bombs | — | 10 / 9 / 9 | [L2:4F](ROOM-RISK.md#l2-4f) interact, [L2:5F](ROOM-RISK.md#l2-5f) interact | — |
| fewest bombs, fewer requirements | 7D → 6D → 6E → 5E → 5F | 5F → 5E → 6E → 7E → 7D | 1 keys | — | 7 / 7 / 7 | [L2:5E](ROOM-RISK.md#l2-5e) interact, [L2:5F](ROOM-RISK.md#l2-5f) interact | — |

### L2:6C · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7D → 6D → 6C | 6C → 6D → 7D | — | A weapon effective against the required enemies | 6 / 4 / 4 | [L2:6D](ROOM-RISK.md#l2-6d) clear, [L2:6C](ROOM-RISK.md#l2-6c) interact | — |

### L2:6F · Compass

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7D → 6D → 6E → 6F | 6F → 6E → 7E → 7D | 1 keys | — | 5 / 5 / 5 | [L2:6F](ROOM-RISK.md#l2-6f) interact | — |

### L2:7E · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7D → 7E | 7E → 7D | — | A weapon effective against the required enemies | 5 / 4 / 4 | [L2:7E](ROOM-RISK.md#l2-7e) clear | — |

## Level 3 approaches


### L3:0F · Raft

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure | 7C → 7B → 6B → 5B → 4B → 4A → 49 → 59 → 69 → 0F | 0F → 69 → 59 → 49 → 4A → 4B → 5B → 6B → 7B → 7C | 1 keys | Sword or combat bombs | 12 / 9 / 9 | [L3:59](ROOM-RISK.md#l3-59) clear, [L3:69](ROOM-RISK.md#l3-69) cross | With Small Key at 7B, Small Key at 6B, Small Key at 4B, Small Key at 49 start with — |
| fewest keys, fewest bombs | 7C → 7B → 6B → 5B → 5A → 4A → 49 → 59 → 69 → 0F | 0F → 69 → 59 → 49 → 4A → 5A → 5B → 6B → 7B → 7C | — | Sword or combat bombs | 12 / 9 / 9 | [L3:59](ROOM-RISK.md#l3-59) clear, [L3:69](ROOM-RISK.md#l3-69) cross | — |
| shortest, fewer requirements | 7C → 7B → 6B → 5B → 5A → 59 → 69 → 0F | 0F → 69 → 59 → 5A → 5B → 6B → 7B → 7C | 1 keys | Sword or combat bombs | 12 / 9 / 9 | [L3:5A](ROOM-RISK.md#l3-5a) interact, [L3:59](ROOM-RISK.md#l3-59) clear, [L3:69](ROOM-RISK.md#l3-69) cross | With Small Key at 7B, Small Key at 6B start with — |

### L3:2A · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7C → 7B → 6B → 5B → 4B → 3B → 2B → 2A | 2A → 2B → 3B → 4B → 5B → 6B → 7B → 7C | 1 keys | A weapon effective against the required enemies | 9 / 6 / 5 | [L3:3B](ROOM-RISK.md#l3-3b) clear, [L3:2A](ROOM-RISK.md#l3-2a) interact | With Small Key at 7B, Small Key at 6B, Small Key at 4B start with — |

### L3:3D · Triforce fragment

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, shortest, fewer requirements | 7C → 7B → 6B → 5B → 4B → 4C → 4D → 3D | — | 1 keys, 1 bombs | A weapon effective against the required enemies | 9 / 9 / 9 | [L3:4C](ROOM-RISK.md#l3-4c) interact, [L3:4D](ROOM-RISK.md#l3-4d) boss fight | With Small Key at 7B, Small Key at 6B, Bombs at 5B, Small Key at 4B start with — |
| fewest keys | 7C → 7B → 6B → 5B → 5C → 4C → 4D → 3D | — | 2 bombs | A weapon effective against the required enemies | 9 / 9 / 9 | [L3:5B](ROOM-RISK.md#l3-5b) interact, [L3:4C](ROOM-RISK.md#l3-4c) interact, [L3:4D](ROOM-RISK.md#l3-4d) boss fight | With Bombs at 5B start with — |
| fewest bombs | 7C → 7B → 6B → 5B → 4B → 4C → 5C → 5D → 4D → 3D | — | 1 keys | A weapon effective against the required enemies, Sword or combat bombs | 10 / 9 / 9 | [L3:5C](ROOM-RISK.md#l3-5c) clear, [L3:5D](ROOM-RISK.md#l3-5d) clear, [L3:4D](ROOM-RISK.md#l3-4d) boss fight | With Small Key at 7B, Small Key at 6B, Small Key at 4B start with — |

### L3:49 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, shortest | 7C → 7B → 6B → 5B → 4B → 4A → 49 | 49 → 4A → 4B → 5B → 6B → 7B → 7C | 1 keys | — | 8 / 7 / 7 | [L3:49](ROOM-RISK.md#l3-49) interact | With Small Key at 7B, Small Key at 6B, Small Key at 4B start with — |
| fewest keys, fewest bombs, fewer requirements | 7C → 7B → 6B → 5B → 5A → 4A → 49 | 49 → 4A → 5A → 5B → 6B → 7B → 7C | — | — | 8 / 8 / 8 | [L3:49](ROOM-RISK.md#l3-49) interact | — |

### L3:4A · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, shortest | 7C → 7B → 6B → 5B → 4B → 4A | 4A → 4B → 5B → 6B → 7B → 7C | 1 keys | A weapon effective against the required enemies | 7 / 5 / 5 | [L3:4A](ROOM-RISK.md#l3-4a) clear | With Small Key at 7B, Small Key at 6B, Small Key at 4B start with — |
| fewest keys, fewest bombs, fewer requirements | 7C → 7B → 6B → 5B → 5A → 4A | 4A → 5A → 5B → 6B → 7B → 7C | — | A weapon effective against the required enemies | 7 / 5 / 5 | [L3:4A](ROOM-RISK.md#l3-4a) clear | — |

### L3:4B · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7C → 7B → 6B → 5B → 4B | 4B → 5B → 6B → 7B → 7C | — | A weapon effective against the required enemies | 11 / 7 / 7 | [L3:4B](ROOM-RISK.md#l3-4b) clear | — |

### L3:4C · Map

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 7C → 7B → 6B → 5B → 4B → 4C | 4C → 4B → 5B → 6B → 7B → 7C | 1 keys | — | 14 / 10 / 10 | [L3:4C](ROOM-RISK.md#l3-4c) interact | With Small Key at 7B, Small Key at 6B, Small Key at 4B start with — |
| fewest keys | 7C → 7B → 6B → 5B → 5C → 4C | 4C → 5C → 5B → 6B → 7B → 7C | 1 bombs | — | 8 / 8 / 8 | [L3:5B](ROOM-RISK.md#l3-5b) interact, [L3:4C](ROOM-RISK.md#l3-4c) interact | With Bombs at 5B start with — |

### L3:4D · Heart Container

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, shortest, fewer requirements | 7C → 7B → 6B → 5B → 4B → 4C → 4D | 4D → 4C → 4B → 5B → 6B → 7B → 7C | 1 keys, 1 bombs | A weapon effective against the required enemies | 9 / 9 / 9 | [L3:4C](ROOM-RISK.md#l3-4c) interact, [L3:4D](ROOM-RISK.md#l3-4d) boss fight | With Small Key at 7B, Small Key at 6B, Bombs at 5B, Small Key at 4B start with —<br>Take the fragment at 3D. Start with 1 keys, 1 bombs. Hearts 9 / 9 / 9 |
| fewest keys | 7C → 7B → 6B → 5B → 5C → 4C → 4D | 4D → 4C → 5C → 5B → 6B → 7B → 7C | 2 bombs | A weapon effective against the required enemies | 10 / 9 / 9 | [L3:5B](ROOM-RISK.md#l3-5b) interact, [L3:4C](ROOM-RISK.md#l3-4c) interact, [L3:4D](ROOM-RISK.md#l3-4d) boss fight | With Bombs at 5B start with —<br>Take the fragment at 3D. Start with 2 bombs. Hearts 9 / 9 / 9 |
| fewest bombs | 7C → 7B → 6B → 5B → 4B → 4C → 5C → 5D → 4D | 4D → 5D → 5C → 4C → 4B → 5B → 6B → 7B → 7C | 1 keys | A weapon effective against the required enemies, Sword or combat bombs | 12 / 9 / 9 | [L3:5C](ROOM-RISK.md#l3-5c) clear, [L3:5D](ROOM-RISK.md#l3-5d) clear, [L3:4D](ROOM-RISK.md#l3-4d) boss fight | With Small Key at 7B, Small Key at 6B, Small Key at 4B start with —<br>Take the fragment at 3D. Start with 1 keys. Hearts 10 / 9 / 9 |

### L3:5A · Compass

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7C → 7B → 6B → 5B → 5A | 5A → 5B → 6B → 7B → 7C | — | — | 7 / 7 / 7 | [L3:5A](ROOM-RISK.md#l3-5a) interact | — |

### L3:5B · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7C → 7B → 6B → 5B | 5B → 6B → 7B → 7C | — | Sword or combat bombs | 6 / 5 / 5 | [L3:5B](ROOM-RISK.md#l3-5b) clear | — |

### L3:5D · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 7C → 7B → 6B → 5B → 5C → 5D | 5D → 5C → 5B → 6B → 7B → 7C | 1 bombs | A weapon effective against the required enemies, Sword or combat bombs | 9 / 6 / 6 | [L3:5B](ROOM-RISK.md#l3-5b) interact, [L3:5C](ROOM-RISK.md#l3-5c) clear, [L3:5D](ROOM-RISK.md#l3-5d) clear | With Bombs at 5B start with — |
| fewest bombs | 7C → 7B → 6B → 5B → 4B → 4C → 5C → 5D | 5D → 5C → 4C → 4B → 5B → 6B → 7B → 7C | 1 keys | A weapon effective against the required enemies, Sword or combat bombs | 10 / 6 / 6 | [L3:5C](ROOM-RISK.md#l3-5c) clear, [L3:5D](ROOM-RISK.md#l3-5d) clear | With Small Key at 7B, Small Key at 6B, Small Key at 4B start with — |

### L3:69 · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure | 7C → 7B → 6B → 5B → 4B → 4A → 49 → 59 → 69 | 69 → 59 → 49 → 4A → 4B → 5B → 6B → 7B → 7C | 1 keys | Sword or combat bombs | 13 / 9 / 9 | [L3:59](ROOM-RISK.md#l3-59) clear, [L3:69](ROOM-RISK.md#l3-69) clear | With Small Key at 7B, Small Key at 6B, Small Key at 4B, Small Key at 49 start with — |
| fewest keys, fewest bombs | 7C → 7B → 6B → 5B → 5A → 4A → 49 → 59 → 69 | 69 → 59 → 49 → 4A → 5A → 5B → 6B → 7B → 7C | — | Sword or combat bombs | 13 / 9 / 9 | [L3:59](ROOM-RISK.md#l3-59) clear, [L3:69](ROOM-RISK.md#l3-69) clear | — |
| shortest, fewer requirements | 7C → 7B → 6B → 5B → 5A → 59 → 69 | 69 → 59 → 5A → 5B → 6B → 7B → 7C | 1 keys | Sword or combat bombs | 13 / 9 / 9 | [L3:5A](ROOM-RISK.md#l3-5a) interact, [L3:59](ROOM-RISK.md#l3-59) clear, [L3:69](ROOM-RISK.md#l3-69) clear | With Small Key at 7B, Small Key at 6B start with — |

### L3:6B · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7C → 7B → 6B | 6B → 7B → 7C | — | A weapon effective against the required enemies | 5 / 4 / 4 | [L3:6B](ROOM-RISK.md#l3-6b) clear | — |

### L3:7B · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7C → 7B | 7B → 7C | — | — | 5 / 4 / 4 | [L3:7B](ROOM-RISK.md#l3-7b) interact | — |

## Level 4 approaches


### L4:01 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 71 → 61 → 51 → 50 → 40 → 30 → 20 → 21 → 11 → 01 | 01 → 11 → 21 → 20 → 30 → 40 → 50 → 51 → 61 → 71 | 1 keys, 2 bombs | Stepladder | 13 / 9 / 9 | [L4:50](ROOM-RISK.md#l4-50) cross, [L4:30](ROOM-RISK.md#l4-30) interact, [L4:20](ROOM-RISK.md#l4-20) cross, [L4:21](ROOM-RISK.md#l4-21) interact, [L4:01](ROOM-RISK.md#l4-01) interact | With Small Key at 51 start with 2 bombs |
| fewest bombs | 71 → 61 → 51 → 50 → 40 → 30 → 20 → 10 → 00 → 01 | 01 → 00 → 10 → 20 → 30 → 40 → 50 → 51 → 61 → 71 | 2 keys | A weapon effective against the required enemies, Stepladder | 14 / 9 / 9 | [L4:50](ROOM-RISK.md#l4-50) cross, [L4:30](ROOM-RISK.md#l4-30) interact, [L4:20](ROOM-RISK.md#l4-20) cross, [L4:10](ROOM-RISK.md#l4-10) boss fight, [L4:01](ROOM-RISK.md#l4-01) interact | With Small Key at 51 start with 1 keys |

### L4:03 · Triforce fragment

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 71 → 61 → 51 → 50 → 40 → 30 → 20 → 21 → 11 → 12 → 13 → 03 | — | 1 keys, 2 bombs | A weapon effective against the required enemies, Stepladder, Sword | 12 / 12 / 12 | [L4:50](ROOM-RISK.md#l4-50) cross, [L4:30](ROOM-RISK.md#l4-30) interact, [L4:20](ROOM-RISK.md#l4-20) cross, [L4:21](ROOM-RISK.md#l4-21) interact, [L4:12](ROOM-RISK.md#l4-12) clear, [L4:13](ROOM-RISK.md#l4-13) boss fight | With Small Key at 51 start with 2 bombs |
| fewest bombs | 71 → 61 → 51 → 50 → 40 → 30 → 20 → 10 → 00 → 01 → 02 → 12 → 13 → 03 | — | 2 keys | A weapon effective against the required enemies, Stepladder, Sword | 13 / 12 / 12 | [L4:50](ROOM-RISK.md#l4-50) cross, [L4:30](ROOM-RISK.md#l4-30) interact, [L4:20](ROOM-RISK.md#l4-20) cross, [L4:10](ROOM-RISK.md#l4-10) boss fight, [L4:12](ROOM-RISK.md#l4-12) clear, [L4:13](ROOM-RISK.md#l4-13) boss fight | With Small Key at 51 start with 1 keys |

### L4:11 · Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 71 → 61 → 51 → 50 → 40 → 30 → 20 → 21 → 11 | 11 → 21 → 20 → 30 → 40 → 50 → 51 → 61 → 71 | 1 keys, 1 bombs | Stepladder | 11 / 9 / 9 | [L4:50](ROOM-RISK.md#l4-50) cross, [L4:30](ROOM-RISK.md#l4-30) interact, [L4:20](ROOM-RISK.md#l4-20) cross, [L4:21](ROOM-RISK.md#l4-21) interact | With Small Key at 51 start with 1 bombs |

### L4:13 · Heart Container

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 71 → 61 → 51 → 50 → 40 → 30 → 20 → 21 → 11 → 12 → 13 | 13 → 12 → 11 → 21 → 20 → 30 → 40 → 50 → 51 → 61 → 71 | 1 keys, 2 bombs | A weapon effective against the required enemies, Stepladder, Sword | 15 / 12 / 12 | [L4:50](ROOM-RISK.md#l4-50) cross, [L4:30](ROOM-RISK.md#l4-30) interact, [L4:20](ROOM-RISK.md#l4-20) cross, [L4:21](ROOM-RISK.md#l4-21) interact, [L4:12](ROOM-RISK.md#l4-12) clear, [L4:13](ROOM-RISK.md#l4-13) boss fight | With Small Key at 51 start with 2 bombs<br>Take the fragment at 03. Start with 1 keys, 2 bombs. Hearts 12 / 12 / 12 |
| fewest bombs | 71 → 61 → 51 → 50 → 40 → 30 → 20 → 10 → 00 → 01 → 02 → 12 → 13 | 13 → 12 → 02 → 01 → 00 → 10 → 20 → 30 → 40 → 50 → 51 → 61 → 71 | 2 keys | A weapon effective against the required enemies, Stepladder, Sword | — / 12 / 12 | [L4:50](ROOM-RISK.md#l4-50) cross, [L4:30](ROOM-RISK.md#l4-30) interact, [L4:20](ROOM-RISK.md#l4-20) cross, [L4:10](ROOM-RISK.md#l4-10) boss fight, [L4:12](ROOM-RISK.md#l4-12) clear, [L4:13](ROOM-RISK.md#l4-13) boss fight | With Small Key at 51 start with 1 keys<br>Take the fragment at 03. Start with 2 keys. Hearts 13 / 12 / 12 |

### L4:21 · Map

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, fewer requirements | 71 → 61 → 51 → 50 → 40 → 30 → 20 → 21 | 21 → 20 → 30 → 40 → 50 → 51 → 61 → 71 | 1 keys | Stepladder | 11 / 11 / 11 | [L4:50](ROOM-RISK.md#l4-50) cross, [L4:30](ROOM-RISK.md#l4-30) interact, [L4:20](ROOM-RISK.md#l4-20) cross, [L4:21](ROOM-RISK.md#l4-21) interact | With Small Key at 51 start with — |
| shortest | 71 → 61 → 51 → 50 → 40 → 30 → 31 → 21 | 21 → 31 → 30 → 40 → 50 → 51 → 61 → 71 | 2 keys | — | 13 / 13 / 13 | [L4:50](ROOM-RISK.md#l4-50) cross, [L4:30](ROOM-RISK.md#l4-30) interact, [L4:31](ROOM-RISK.md#l4-31) interact, [L4:21](ROOM-RISK.md#l4-21) interact | With Small Key at 51 start with 1 keys |

### L4:40 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 71 → 61 → 51 → 50 → 40 | 40 → 50 → 51 → 61 → 71 | — | — | 7 / 7 / 7 | [L4:50](ROOM-RISK.md#l4-50) cross, [L4:40](ROOM-RISK.md#l4-40) interact | — |

### L4:51 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 71 → 61 → 51 | 51 → 61 → 71 | — | — | 5 / 5 / 5 | [L4:51](ROOM-RISK.md#l4-51) interact | — |

### L4:60 · Stepladder

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 71 → 61 → 51 → 50 → 40 → 30 → 31 → 32 → 60 | 60 → 32 → 31 → 30 → 40 → 50 → 51 → 61 → 71 | 1 keys | A weapon effective against the required enemies | 15 / 9 / 9 | [L4:50](ROOM-RISK.md#l4-50) cross, [L4:30](ROOM-RISK.md#l4-30) interact, [L4:31](ROOM-RISK.md#l4-31) clear, [L4:32](ROOM-RISK.md#l4-32) clear | With Small Key at 51 start with — |

### L4:62 · Compass

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 71 → 61 → 62 | 62 → 61 → 71 | 1 keys | — | 9 / 9 / 9 | [L4:61](ROOM-RISK.md#l4-61) interact, [L4:62](ROOM-RISK.md#l4-62) interact | — |

### L4:70 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 71 → 70 | 70 → 71 | — | A weapon effective against the required enemies | 5 / 4 / 4 | [L4:70](ROOM-RISK.md#l4-70) clear | — |

## Level 5 approaches


### L5:04 · Recorder

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 76 → 66 → 65 → 64 → 07 → 06 → 05 → 04 | 04 → 05 → 06 → 07 → 64 → 65 → 66 → 76 | 1 keys, 2 bombs | Sword or combat bombs | 14 / 12 / 12 | [L5:66](ROOM-RISK.md#l5-66) interact, [L5:65](ROOM-RISK.md#l5-65) interact, [L5:64](ROOM-RISK.md#l5-64) cross, [L5:05](ROOM-RISK.md#l5-05) clear | With Small Key at 66 start with 2 bombs |
| fewest bombs | 76 → 66 → 56 → 55 → 65 → 64 → 07 → 06 → 05 → 04 | 04 → 05 → 06 → 07 → 64 → 65 → 66 → 76 | 1 keys, 8 bombs | A weapon effective against the required enemies, Stepladder, Sword or combat bombs | — / 12 / 12 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:56](ROOM-RISK.md#l5-56) boss fight, [L5:65](ROOM-RISK.md#l5-65) interact, [L5:64](ROOM-RISK.md#l5-64) cross, [L5:05](ROOM-RISK.md#l5-05) clear | With Small Key at 66, Bombs at 56, Small Key at 55 start with 6 bombs |

### L5:14 · Triforce fragment

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 57 → 47 → 37 → 27 → 26 → 25 → 24 → 14 | — | 2 keys | A weapon effective against the required enemies, Recorder, Reliable weapon for the small Digdoggers, Stepladder | 13 / 13 / 13 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:47](ROOM-RISK.md#l5-47) cross, [L5:27](ROOM-RISK.md#l5-27) interact, [L5:26](ROOM-RISK.md#l5-26) cross, [L5:25](ROOM-RISK.md#l5-25) interact, [L5:24](ROOM-RISK.md#l5-24) boss fight | With Small Key at 66 start with 1 keys |

### L5:16 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 76 → 66 → 65 → 64 → 07 → 06 → 16 | 16 → 06 → 07 → 64 → 65 → 66 → 76 | 1 keys, 2 bombs | — | 11 / 9 / 9 | [L5:66](ROOM-RISK.md#l5-66) interact, [L5:65](ROOM-RISK.md#l5-65) interact, [L5:64](ROOM-RISK.md#l5-64) cross, [L5:16](ROOM-RISK.md#l5-16) interact | With Small Key at 66 start with 2 bombs |
| fewest bombs | 76 → 66 → 56 → 55 → 65 → 64 → 07 → 06 → 16 | 16 → 06 → 07 → 64 → 65 → 66 → 76 | 1 keys, 8 bombs | A weapon effective against the required enemies, Stepladder | 15 / 10 / 10 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:56](ROOM-RISK.md#l5-56) boss fight, [L5:65](ROOM-RISK.md#l5-65) interact, [L5:64](ROOM-RISK.md#l5-64) cross, [L5:16](ROOM-RISK.md#l5-16) interact | With Small Key at 66, Bombs at 56, Small Key at 55 start with 6 bombs |

### L5:17 · Bomb capacity +4

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 76 → 66 → 65 → 64 → 07 → 06 → 16 → 17 | 17 → 16 → 06 → 07 → 64 → 65 → 66 → 76 | 1 keys, 3 bombs, 100 rupees | Stepladder | 11 / 9 / 9 | [L5:66](ROOM-RISK.md#l5-66) interact, [L5:65](ROOM-RISK.md#l5-65) interact, [L5:64](ROOM-RISK.md#l5-64) cross, [L5:16](ROOM-RISK.md#l5-16) interact | With Small Key at 66 start with 3 bombs, 100 rupees |
| fewest bombs | 76 → 66 → 56 → 55 → 65 → 64 → 07 → 06 → 16 → 17 | 17 → 16 → 06 → 07 → 64 → 65 → 66 → 76 | 1 keys, 9 bombs, 100 rupees | A weapon effective against the required enemies, Stepladder | 15 / 10 / 10 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:56](ROOM-RISK.md#l5-56) boss fight, [L5:65](ROOM-RISK.md#l5-65) interact, [L5:64](ROOM-RISK.md#l5-64) cross, [L5:16](ROOM-RISK.md#l5-16) interact | With Small Key at 66, Bombs at 56, Small Key at 55 start with 6 bombs, 100 rupees |

### L5:24 · Heart Container

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 57 → 47 → 37 → 27 → 26 → 25 → 24 | 24 → 25 → 26 → 27 → 37 → 47 → 57 → 56 → 66 → 76 | 2 keys | A weapon effective against the required enemies, Recorder, Reliable weapon for the small Digdoggers, Stepladder | — / — / — | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:47](ROOM-RISK.md#l5-47) cross, [L5:27](ROOM-RISK.md#l5-27) interact, [L5:26](ROOM-RISK.md#l5-26) cross, [L5:25](ROOM-RISK.md#l5-25) interact, [L5:24](ROOM-RISK.md#l5-24) boss fight | With Small Key at 66 start with 1 keys<br>Take the fragment at 14. Start with 2 keys. Hearts 13 / 13 / 13 |

### L5:26 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 57 → 47 → 37 → 27 → 26 | 26 → 27 → 37 → 47 → 57 → 56 → 66 → 76 | 1 keys | A weapon effective against the required enemies, Stepladder | 14 / 10 / 10 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:47](ROOM-RISK.md#l5-47) cross, [L5:27](ROOM-RISK.md#l5-27) interact, [L5:26](ROOM-RISK.md#l5-26) clear | With Small Key at 66 start with — |

### L5:27 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 57 → 47 → 37 → 27 | 27 → 37 → 47 → 57 → 56 → 66 → 76 | — | A weapon effective against the required enemies, Stepladder | 11 / 11 / 11 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:47](ROOM-RISK.md#l5-47) cross, [L5:27](ROOM-RISK.md#l5-27) interact | — |

### L5:37 · Compass

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 57 → 47 → 37 | 37 → 47 → 57 → 56 → 66 → 76 | — | A weapon effective against the required enemies, Stepladder, Sword or combat bombs | 9 / 7 / 7 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:47](ROOM-RISK.md#l5-47) cross, [L5:37](ROOM-RISK.md#l5-37) clear | — |

### L5:46 · Map

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 46 | 46 → 56 → 66 → 76 | 1 keys | A weapon effective against the required enemies, Stepladder | 6 / 5 / 5 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:56](ROOM-RISK.md#l5-56) interact | With Small Key at 66 start with — |
| fewest keys | 76 → 66 → 56 → 57 → 47 → 46 | 46 → 47 → 57 → 56 → 66 → 76 | — | A weapon effective against the required enemies, Stepladder | 7 / 5 / 5 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:47](ROOM-RISK.md#l5-47) cross | — |

### L5:47 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 57 → 47 | 47 → 57 → 56 → 66 → 76 | — | A weapon effective against the required enemies, Stepladder | 9 / 9 / 9 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:47](ROOM-RISK.md#l5-47) clear | — |

### L5:55 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 | 55 → 56 → 66 → 76 | 6 bombs | A weapon effective against the required enemies, Stepladder | 9 / 6 / 5 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:56](ROOM-RISK.md#l5-56) boss fight, [L5:55](ROOM-RISK.md#l5-55) clear | — |

### L5:56 · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 | 56 → 66 → 76 | 6 bombs | A weapon effective against the required enemies, Stepladder | 6 / 5 / 5 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:56](ROOM-RISK.md#l5-56) clear | — |

### L5:57 · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 57 | 57 → 56 → 66 → 76 | — | A weapon effective against the required enemies, Stepladder | 7 / 6 / 6 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:57](ROOM-RISK.md#l5-57) clear | — |

### L5:65 · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 76 → 66 → 65 | 65 → 66 → 76 | 1 bombs | A weapon effective against the carrier, or ability to reach the carried item | 7 / 7 / 7 | [L5:66](ROOM-RISK.md#l5-66) interact, [L5:65](ROOM-RISK.md#l5-65) take from carrier | — |
| fewest bombs | 76 → 66 → 56 → 55 → 65 | 65 → 66 → 76 | 6 bombs | A weapon effective against the carrier, or ability to reach the carried item, A weapon effective against the required enemies, Stepladder | 11 / 11 / 11 | [L5:66](ROOM-RISK.md#l5-66) clear, [L5:56](ROOM-RISK.md#l5-56) boss fight, [L5:65](ROOM-RISK.md#l5-65) take from carrier | — |

### L5:66 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 | 66 → 76 | — | A weapon effective against the carrier, or ability to reach the carried item | 5 / 5 / 5 | [L5:66](ROOM-RISK.md#l5-66) take from carrier | — |

### L5:77 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 77 | 77 → 76 | — | A weapon effective against the required enemies | 9 / 9 / 9 | [L5:77](ROOM-RISK.md#l5-77) clear | — |

## Level 6 approaches


### L6:0C · Triforce fragment

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 29 → 39 → 3A → 08 → 1D → 2D → 2C → 1C → 0C | — | 2 keys, 1 bombs, 1 rupees | A weapon effective against the required enemies, Arrows, Bow, Stepladder, Sword or combat bombs | — / 15 / 12 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) interact, [L6:29](ROOM-RISK.md#l6-29) cross, [L6:39](ROOM-RISK.md#l6-39) clear, [L6:3A](ROOM-RISK.md#l6-3a) clear, [L6:1D](ROOM-RISK.md#l6-1d) cross, [L6:2D](ROOM-RISK.md#l6-2d) cross, [L6:2C](ROOM-RISK.md#l6-2c) interact, [L6:1C](ROOM-RISK.md#l6-1c) boss fight | — |
| fewest bombs | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 18 → 19 → 29 → 39 → 3A → 08 → 1D → 2D → 2C → 1C → 0C | — | 3 keys, 1 rupees | A weapon effective against the required enemies, Arrows, Bow, Stepladder, Sword, Sword or combat bombs | — / 15 / 12 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) cross, [L6:18](ROOM-RISK.md#l6-18) boss fight, [L6:19](ROOM-RISK.md#l6-19) interact, [L6:29](ROOM-RISK.md#l6-29) cross, [L6:39](ROOM-RISK.md#l6-39) clear, [L6:3A](ROOM-RISK.md#l6-3a) clear, [L6:1D](ROOM-RISK.md#l6-1d) cross, [L6:2D](ROOM-RISK.md#l6-2d) cross, [L6:2C](ROOM-RISK.md#l6-2c) interact, [L6:1C](ROOM-RISK.md#l6-1c) boss fight | — |

### L6:19 · Map

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 18 → 19 | 19 → 18 → 28 → 38 → 48 → 58 → 68 → 78 → 79 | 1 keys | A weapon effective against the required enemies, Sword, Sword or combat bombs | — / 12 / 12 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) cross, [L6:18](ROOM-RISK.md#l6-18) boss fight, [L6:19](ROOM-RISK.md#l6-19) clear | — |

### L6:1A · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 18 → 19 → 1A | 1A → 19 → 18 → 28 → 38 → 48 → 58 → 68 → 78 → 79 | 1 keys | A weapon effective against the required enemies, Stepladder, Sword, Sword or combat bombs | — / 14 / 12 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) cross, [L6:18](ROOM-RISK.md#l6-18) boss fight, [L6:19](ROOM-RISK.md#l6-19) cross, [L6:1A](ROOM-RISK.md#l6-1a) interact | — |

### L6:1C · Heart Container

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 29 → 39 → 3A → 08 → 1D → 2D → 2C → 1C | 1C → 2C → 2D → 1D → 08 → 3A → 39 → 29 → 28 → 38 → 48 → 58 → 68 → 78 → 79 | 2 keys, 1 bombs, 1 rupees | A weapon effective against the required enemies, Arrows, Bow, Stepladder, Sword or combat bombs | — / — / 15 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) interact, [L6:29](ROOM-RISK.md#l6-29) cross, [L6:39](ROOM-RISK.md#l6-39) clear, [L6:3A](ROOM-RISK.md#l6-3a) clear, [L6:1D](ROOM-RISK.md#l6-1d) cross, [L6:2D](ROOM-RISK.md#l6-2d) cross, [L6:2C](ROOM-RISK.md#l6-2c) interact, [L6:1C](ROOM-RISK.md#l6-1c) boss fight | Take the fragment at 0C. Start with 2 keys, 1 bombs, 1 rupees. Hearts — / 15 / 12 |
| fewest bombs | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 18 → 19 → 29 → 39 → 3A → 08 → 1D → 2D → 2C → 1C | 1C → 2C → 2D → 1D → 08 → 3A → 39 → 29 → 19 → 18 → 28 → 38 → 48 → 58 → 68 → 78 → 79 | 3 keys, 1 rupees | A weapon effective against the required enemies, Arrows, Bow, Stepladder, Sword, Sword or combat bombs | — / — / — | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) cross, [L6:18](ROOM-RISK.md#l6-18) boss fight, [L6:19](ROOM-RISK.md#l6-19) interact, [L6:29](ROOM-RISK.md#l6-29) cross, [L6:39](ROOM-RISK.md#l6-39) clear, [L6:3A](ROOM-RISK.md#l6-3a) clear, [L6:1D](ROOM-RISK.md#l6-1d) cross, [L6:2D](ROOM-RISK.md#l6-2d) cross, [L6:2C](ROOM-RISK.md#l6-2c) interact, [L6:1C](ROOM-RISK.md#l6-1c) boss fight | Take the fragment at 0C. Start with 3 keys, 1 rupees. Hearts — / 15 / 12 |

### L6:28 · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 78 → 68 → 58 → 48 → 38 → 28 | 28 → 38 → 48 → 58 → 68 → 78 → 79 | 1 keys | A weapon effective against the required enemies, Sword or combat bombs | 14 / 12 / 12 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) clear | — |

### L6:29 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 29 | 29 → 28 → 38 → 48 → 58 → 68 → 78 → 79 | 1 keys, 1 bombs | A weapon effective against the required enemies, Sword or combat bombs | — / 14 / 12 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) interact, [L6:29](ROOM-RISK.md#l6-29) interact | — |
| fewest bombs | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 18 → 19 → 29 | 29 → 19 → 18 → 28 → 38 → 48 → 58 → 68 → 78 → 79 | 2 keys | A weapon effective against the required enemies, Sword, Sword or combat bombs | — / 16 / 12 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) cross, [L6:18](ROOM-RISK.md#l6-18) boss fight, [L6:19](ROOM-RISK.md#l6-19) interact, [L6:29](ROOM-RISK.md#l6-29) interact | — |

### L6:2D · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 29 → 39 → 3A → 08 → 1D → 2D | 2D → 1D → 08 → 3A → 39 → 29 → 28 → 38 → 48 → 58 → 68 → 78 → 79 | 1 keys, 1 bombs | A weapon effective against the required enemies, Stepladder, Sword or combat bombs | — / — / 15 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) interact, [L6:29](ROOM-RISK.md#l6-29) cross, [L6:39](ROOM-RISK.md#l6-39) clear, [L6:3A](ROOM-RISK.md#l6-3a) clear, [L6:1D](ROOM-RISK.md#l6-1d) cross, [L6:2D](ROOM-RISK.md#l6-2d) clear | — |
| fewest bombs | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 18 → 19 → 29 → 39 → 3A → 08 → 1D → 2D | 2D → 1D → 08 → 3A → 39 → 29 → 19 → 18 → 28 → 38 → 48 → 58 → 68 → 78 → 79 | 2 keys | A weapon effective against the required enemies, Stepladder, Sword, Sword or combat bombs | — / — / 16 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) cross, [L6:18](ROOM-RISK.md#l6-18) boss fight, [L6:19](ROOM-RISK.md#l6-19) interact, [L6:29](ROOM-RISK.md#l6-29) cross, [L6:39](ROOM-RISK.md#l6-39) clear, [L6:3A](ROOM-RISK.md#l6-3a) clear, [L6:1D](ROOM-RISK.md#l6-1d) cross, [L6:2D](ROOM-RISK.md#l6-2d) clear | — |

### L6:3C · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 29 → 39 → 3A → 08 → 1D → 2D → 2C → 3C | 3C → 2C → 2D → 1D → 08 → 3A → 39 → 29 → 28 → 38 → 48 → 58 → 68 → 78 → 79 | 1 keys, 1 bombs | A weapon effective against the required enemies, Stepladder, Sword or combat bombs | — / — / 15 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) interact, [L6:29](ROOM-RISK.md#l6-29) cross, [L6:39](ROOM-RISK.md#l6-39) clear, [L6:3A](ROOM-RISK.md#l6-3a) clear, [L6:1D](ROOM-RISK.md#l6-1d) cross, [L6:2D](ROOM-RISK.md#l6-2d) cross, [L6:2C](ROOM-RISK.md#l6-2c) cross, [L6:3C](ROOM-RISK.md#l6-3c) clear | — |
| fewest bombs | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 18 → 19 → 29 → 39 → 3A → 08 → 1D → 2D → 2C → 3C | 3C → 2C → 2D → 1D → 08 → 3A → 39 → 29 → 19 → 18 → 28 → 38 → 48 → 58 → 68 → 78 → 79 | 2 keys | A weapon effective against the required enemies, Stepladder, Sword, Sword or combat bombs | — / — / — | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) cross, [L6:18](ROOM-RISK.md#l6-18) boss fight, [L6:19](ROOM-RISK.md#l6-19) interact, [L6:29](ROOM-RISK.md#l6-29) cross, [L6:39](ROOM-RISK.md#l6-39) clear, [L6:3A](ROOM-RISK.md#l6-3a) clear, [L6:1D](ROOM-RISK.md#l6-1d) cross, [L6:2D](ROOM-RISK.md#l6-2d) cross, [L6:2C](ROOM-RISK.md#l6-2c) cross, [L6:3C](ROOM-RISK.md#l6-3c) clear | — |

### L6:58 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 78 → 68 → 58 | 58 → 68 → 78 → 79 | 1 keys | A weapon effective against the required enemies | 7 / 7 / 7 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear | — |

### L6:68 · Compass

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 78 → 68 | 68 → 78 → 79 | 1 keys | A weapon effective against the required enemies | 6 / 5 / 5 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:68](ROOM-RISK.md#l6-68) clear | — |

### L6:75 · Magical Rod

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 18 → 19 → 09 → 75 | 75 → 09 → 19 → 18 → 28 → 38 → 48 → 58 → 68 → 78 → 79 | 2 keys | A weapon effective against the required enemies, Sword, Sword or combat bombs | — / — / 12 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) cross, [L6:18](ROOM-RISK.md#l6-18) boss fight, [L6:19](ROOM-RISK.md#l6-19) interact, [L6:09](ROOM-RISK.md#l6-09) clear | — |
| fewest keys | 79 → 78 → 68 → 58 → 48 → 38 → 28 → 18 → 19 → 1A → 0A → 09 → 75 | 75 → 09 → 0A → 1A → 19 → 18 → 28 → 38 → 48 → 58 → 68 → 78 → 79 | 1 keys, 1 bombs | A weapon effective against the required enemies, Stepladder, Sword, Sword or combat bombs | — / — / 12 | [L6:78](ROOM-RISK.md#l6-78) cross, [L6:58](ROOM-RISK.md#l6-58) clear, [L6:38](ROOM-RISK.md#l6-38) clear, [L6:28](ROOM-RISK.md#l6-28) cross, [L6:18](ROOM-RISK.md#l6-18) boss fight, [L6:19](ROOM-RISK.md#l6-19) cross, [L6:1A](ROOM-RISK.md#l6-1a) cross, [L6:0A](ROOM-RISK.md#l6-0a) interact, [L6:09](ROOM-RISK.md#l6-09) clear | — |

### L6:7A · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 7A | 7A → 79 | — | Sword or combat bombs | 9 / 9 / 9 | [L6:7A](ROOM-RISK.md#l6-7a) clear | — |

## Level 7 approaches


### L7:08 · Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 08 | 08 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 1 keys, 2 bombs, 1 food | A weapon effective against the required enemies, Food, Stepladder | — / 11 / 9 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact | — |

### L7:09 · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 08 → 09 | 09 → 08 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 1 keys, 3 bombs, 1 food | A weapon effective against the required enemies, Food, Stepladder | — / 13 / 11 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:09](ROOM-RISK.md#l7-09) clear | — |
| fewest bombs | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 19 → 09 | 09 → 19 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 2 keys, 1 bombs, 1 food | A weapon effective against the required enemies, Food, Stepladder | — / 16 / 11 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:19](ROOM-RISK.md#l7-19) clear, [L7:09](ROOM-RISK.md#l7-09) clear | — |

### L7:0A · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 08 → 09 → 0A | 0A → 09 → 08 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 1 keys, 3 bombs, 1 food | A weapon effective against the required enemies, Food, Stepladder | — / — / 12 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:09](ROOM-RISK.md#l7-09) clear, [L7:0A](ROOM-RISK.md#l7-0a) interact | — |
| fewest bombs | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 19 → 09 → 0A | 0A → 09 → 19 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 2 keys, 1 bombs, 1 food | A weapon effective against the required enemies, Food, Stepladder | — / — / — | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:19](ROOM-RISK.md#l7-19) clear, [L7:09](ROOM-RISK.md#l7-09) clear, [L7:0A](ROOM-RISK.md#l7-0a) interact | — |

### L7:0B · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 19 → 1A → 1B → 0B | 0B → 1B → 1A → 19 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 3 keys, 3 bombs, 1 food | A weapon effective against the required enemies, Food, Stepladder | — / — / 11 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:19](ROOM-RISK.md#l7-19) interact, [L7:1A](ROOM-RISK.md#l7-1a) interact, [L7:1B](ROOM-RISK.md#l7-1b) interact, [L7:0B](ROOM-RISK.md#l7-0b) clear | — |
| fewest keys | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 08 → 09 → 19 → 1A → 1B → 0B | 0B → 1B → 1A → 19 → 09 → 08 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 2 keys, 5 bombs, 1 food | A weapon effective against the required enemies, Food, Stepladder | — / — / 13 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:09](ROOM-RISK.md#l7-09) clear, [L7:19](ROOM-RISK.md#l7-19) interact, [L7:1A](ROOM-RISK.md#l7-1a) interact, [L7:1B](ROOM-RISK.md#l7-1b) interact, [L7:0B](ROOM-RISK.md#l7-0b) clear | — |

### L7:0C · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 19 → 1A → 1B → 1C → 0C | 0C → 1C → 1B → 1A → 19 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 3 keys, 9 bombs, 1 food | A weapon effective against the required enemies, Food, Recorder, Reliable weapon for the small Digdoggers, Stepladder | — / — / — | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:19](ROOM-RISK.md#l7-19) interact, [L7:1A](ROOM-RISK.md#l7-1a) interact, [L7:1B](ROOM-RISK.md#l7-1b) interact, [L7:1C](ROOM-RISK.md#l7-1c) boss fight, [L7:0C](ROOM-RISK.md#l7-0c) clear | — |
| fewest keys | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 08 → 09 → 19 → 1A → 1B → 1C → 0C | 0C → 1C → 1B → 1A → 19 → 09 → 08 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 2 keys, 11 bombs, 1 food | A weapon effective against the required enemies, Food, Recorder, Reliable weapon for the small Digdoggers, Stepladder | — / — / — | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:09](ROOM-RISK.md#l7-09) clear, [L7:19](ROOM-RISK.md#l7-19) interact, [L7:1A](ROOM-RISK.md#l7-1a) interact, [L7:1B](ROOM-RISK.md#l7-1b) interact, [L7:1C](ROOM-RISK.md#l7-1c) boss fight, [L7:0C](ROOM-RISK.md#l7-0c) clear | — |

### L7:18 · Map

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 | 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 1 keys, 1 bombs, 1 food | A weapon effective against the required enemies, Food, Stepladder | — / 11 / 9 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact | — |

### L7:1B · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 19 → 1A → 1B | 1B → 1A → 19 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 2 keys, 3 bombs, 1 food | A weapon effective against the required enemies, Food, Stepladder | — / — / 11 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:19](ROOM-RISK.md#l7-19) interact, [L7:1A](ROOM-RISK.md#l7-1a) interact, [L7:1B](ROOM-RISK.md#l7-1b) clear | — |
| fewest keys | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 08 → 09 → 19 → 1A → 1B | 1B → 1A → 19 → 09 → 08 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 1 keys, 5 bombs, 1 food | A weapon effective against the required enemies, Food, Stepladder | — / — / 13 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:09](ROOM-RISK.md#l7-09) clear, [L7:19](ROOM-RISK.md#l7-19) interact, [L7:1A](ROOM-RISK.md#l7-1a) interact, [L7:1B](ROOM-RISK.md#l7-1b) clear | — |

### L7:28 · Pass Hungry Goriya

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 69 → 59 → 49 → 39 → 38 → 28 | 28 → 38 → 39 → 49 → 59 → 69 → 79 | 1 keys, 1 bombs, 1 food | A weapon effective against the required enemies, Food, Stepladder | 16 / 9 / 9 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact | — |

### L7:2A · Heart Container

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 19 → 1A → 1B → 1C → 0C → 0D → 7B → 29 → 2A | 2A → 29 → 7B → 0D → 0C → 1C → 1B → 1A → 19 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 3 keys, 5 bombs, 1 food | A weapon effective against the required enemies, Food, Recorder, Reliable weapon for the small Digdoggers, Stepladder | — / — / — | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:19](ROOM-RISK.md#l7-19) interact, [L7:1A](ROOM-RISK.md#l7-1a) interact, [L7:1B](ROOM-RISK.md#l7-1b) interact, [L7:1C](ROOM-RISK.md#l7-1c) boss fight, [L7:0C](ROOM-RISK.md#l7-0c) interact, [L7:0D](ROOM-RISK.md#l7-0d) clear, [L7:29](ROOM-RISK.md#l7-29) interact, [L7:2A](ROOM-RISK.md#l7-2a) boss fight | Take the fragment at 2B. Start with 3 keys, 5 bombs, 1 food. Hearts — / — / 16 |
| fewest keys | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 08 → 09 → 19 → 1A → 1B → 1C → 0C → 0D → 7B → 29 → 2A | 2A → 29 → 7B → 0D → 0C → 1C → 1B → 1A → 19 → 09 → 08 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 2 keys, 7 bombs, 1 food | A weapon effective against the required enemies, Food, Recorder, Reliable weapon for the small Digdoggers, Stepladder | — / — / — | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:09](ROOM-RISK.md#l7-09) clear, [L7:19](ROOM-RISK.md#l7-19) interact, [L7:1A](ROOM-RISK.md#l7-1a) interact, [L7:1B](ROOM-RISK.md#l7-1b) interact, [L7:1C](ROOM-RISK.md#l7-1c) boss fight, [L7:0C](ROOM-RISK.md#l7-0c) interact, [L7:0D](ROOM-RISK.md#l7-0d) clear, [L7:29](ROOM-RISK.md#l7-29) interact, [L7:2A](ROOM-RISK.md#l7-2a) boss fight | Take the fragment at 2B. Start with 2 keys, 7 bombs, 1 food. Hearts — / — / — |

### L7:2B · Triforce fragment

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 19 → 1A → 1B → 1C → 0C → 0D → 7B → 29 → 2A → 2B | — | 3 keys, 5 bombs, 1 food | A weapon effective against the required enemies, Food, Recorder, Reliable weapon for the small Digdoggers, Stepladder | — / — / 16 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:19](ROOM-RISK.md#l7-19) interact, [L7:1A](ROOM-RISK.md#l7-1a) interact, [L7:1B](ROOM-RISK.md#l7-1b) interact, [L7:1C](ROOM-RISK.md#l7-1c) boss fight, [L7:0C](ROOM-RISK.md#l7-0c) interact, [L7:0D](ROOM-RISK.md#l7-0d) clear, [L7:29](ROOM-RISK.md#l7-29) interact, [L7:2A](ROOM-RISK.md#l7-2a) boss fight | — |
| fewest keys | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 08 → 09 → 19 → 1A → 1B → 1C → 0C → 0D → 7B → 29 → 2A → 2B | — | 2 keys, 7 bombs, 1 food | A weapon effective against the required enemies, Food, Recorder, Reliable weapon for the small Digdoggers, Stepladder | — / — / — | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:09](ROOM-RISK.md#l7-09) clear, [L7:19](ROOM-RISK.md#l7-19) interact, [L7:1A](ROOM-RISK.md#l7-1a) interact, [L7:1B](ROOM-RISK.md#l7-1b) interact, [L7:1C](ROOM-RISK.md#l7-1c) boss fight, [L7:0C](ROOM-RISK.md#l7-0c) interact, [L7:0D](ROOM-RISK.md#l7-0d) clear, [L7:29](ROOM-RISK.md#l7-29) interact, [L7:2A](ROOM-RISK.md#l7-2a) boss fight | — |

### L7:38 · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 69 → 59 → 49 → 39 → 38 | 38 → 39 → 49 → 59 → 69 → 79 | 1 bombs | A weapon effective against the required enemies, Stepladder | 14 / 9 / 9 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) clear | — |

### L7:3A · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 69 → 59 → 49 → 39 → 3A | 3A → 39 → 49 → 59 → 69 → 79 | 2 bombs | A weapon effective against the required enemies, Stepladder | 13 / 9 / 9 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) interact, [L7:3A](ROOM-RISK.md#l7-3a) clear | — |

### L7:48 · Bomb capacity +4

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 69 → 68 → 58 → 48 | 48 → 58 → 68 → 69 → 79 | 1 keys, 1 bombs, 100 rupees | — | 9 / 9 / 9 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:58](ROOM-RISK.md#l7-58) interact | — |

### L7:4A · Red Candle

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 19 → 1A → 4A | 4A → 1A → 19 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 2 keys, 2 bombs, 1 food | A weapon effective against the required enemies, Food, Stepladder | — / 15 / 10 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:19](ROOM-RISK.md#l7-19) interact, [L7:1A](ROOM-RISK.md#l7-1a) cross | — |
| fewest keys | 79 → 69 → 59 → 49 → 39 → 38 → 28 → 18 → 08 → 09 → 19 → 1A → 4A | 4A → 1A → 19 → 09 → 08 → 18 → 28 → 38 → 39 → 49 → 59 → 69 → 79 | 1 keys, 4 bombs, 1 food | A weapon effective against the required enemies, Food, Stepladder | — / — / 12 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:59](ROOM-RISK.md#l7-59) cross, [L7:49](ROOM-RISK.md#l7-49) clear, [L7:39](ROOM-RISK.md#l7-39) cross, [L7:38](ROOM-RISK.md#l7-38) interact, [L7:18](ROOM-RISK.md#l7-18) interact, [L7:09](ROOM-RISK.md#l7-09) clear, [L7:19](ROOM-RISK.md#l7-19) interact, [L7:1A](ROOM-RISK.md#l7-1a) cross | — |

### L7:58 · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 69 → 68 → 58 | 58 → 68 → 69 → 79 | 7 bombs | — | 9 / 9 / 9 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:58](ROOM-RISK.md#l7-58) clear | — |

### L7:5A · Compass

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 7A → 6A → 5A | 5A → 6A → 7A → 79 | 1 bombs | A weapon effective against the carrier, or ability to reach the carried item | 6 / 6 / 6 | [L7:6A](ROOM-RISK.md#l7-6a) interact, [L7:5A](ROOM-RISK.md#l7-5a) take from carrier | With Bombs at 7A start with — |

### L7:68 · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 69 → 68 | 68 → 69 → 79 | 1 bombs | A weapon effective against the required enemies | 9 / 9 / 9 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:68](ROOM-RISK.md#l7-68) clear | — |

### L7:69 · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 69 | 69 → 79 | — | A weapon effective against the required enemies | 9 / 9 / 9 | [L7:69](ROOM-RISK.md#l7-69) clear | — |

### L7:6C · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 7A → 6A → 6B → 6C | 6C → 6B → 6A → 7A → 79 | — | Recorder, Reliable weapon for the small Digdoggers | 8 / 8 / 8 | [L7:6B](ROOM-RISK.md#l7-6b) cross, [L7:6C](ROOM-RISK.md#l7-6c) clear | — |

### L7:6D · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 7A → 6A → 6B → 6C → 6D | 6D → 6C → 6B → 6A → 7A → 79 | — | A weapon effective against the carrier, or ability to reach the carried item | — / — / — | [L7:6B](ROOM-RISK.md#l7-6b) cross, [L7:6C](ROOM-RISK.md#l7-6c) cross, [L7:6D](ROOM-RISK.md#l7-6d) take from carrier | — |

### L7:78 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 69 → 68 → 78 | 78 → 68 → 69 → 79 | 1 bombs | — | 9 / 9 / 9 | [L7:69](ROOM-RISK.md#l7-69) interact, [L7:78](ROOM-RISK.md#l7-78) interact | — |

### L7:7A · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 79 → 7A | 7A → 79 | — | A weapon effective against the required enemies | 5 / 4 / 4 | [L7:7A](ROOM-RISK.md#l7-7a) clear | — |

## Level 8 approaches


### L8:0E · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 4E → 3E → 2E → 1E → 0E | 0E → 1E → 2E → 3E → 4E → 5E → 6E → 7E | 2 keys, 2 bombs, 3 rupees | Arrows, Bow, Sword or combat bombs | — / — / — | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:4E](ROOM-RISK.md#l8-4e) interact, [L8:3E](ROOM-RISK.md#l8-3e) interact, [L8:2E](ROOM-RISK.md#l8-2e) interact, [L8:1E](ROOM-RISK.md#l8-1e) boss fight, [L8:0E](ROOM-RISK.md#l8-0e) clear | — |
| fewest keys | 7E → 6E → 5E → 4E → 3E → 2E → 2D → 1D → 1E → 0E | 0E → 1E → 1D → 2D → 2E → 3E → 4E → 5E → 6E → 7E | 1 keys, 4 bombs, 3 rupees | Arrows, Bow, Sword or combat bombs | — / 16 / 16 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:4E](ROOM-RISK.md#l8-4e) interact, [L8:3E](ROOM-RISK.md#l8-3e) interact, [L8:2E](ROOM-RISK.md#l8-2e) interact, [L8:1D](ROOM-RISK.md#l8-1d) interact, [L8:1E](ROOM-RISK.md#l8-1e) boss fight, [L8:0E](ROOM-RISK.md#l8-0e) clear | — |

### L8:0F · Magical Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 4E → 3E → 2E → 1E → 1F → 0F | 0F → 1F → 1E → 2E → 3E → 4E → 5E → 6E → 7E | 2 keys, 2 bombs, 3 rupees | Arrows, Bow, Sword or combat bombs | — / — / — | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:4E](ROOM-RISK.md#l8-4e) interact, [L8:3E](ROOM-RISK.md#l8-3e) interact, [L8:2E](ROOM-RISK.md#l8-2e) interact, [L8:1E](ROOM-RISK.md#l8-1e) boss fight, [L8:1F](ROOM-RISK.md#l8-1f) cross | — |
| fewest keys | 7E → 6E → 5E → 4E → 3E → 2E → 2D → 1D → 1E → 1F → 0F | 0F → 1F → 1E → 1D → 2D → 2E → 3E → 4E → 5E → 6E → 7E | 1 keys, 4 bombs, 3 rupees | Arrows, Bow, Sword or combat bombs | — / 16 / 16 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:4E](ROOM-RISK.md#l8-4e) interact, [L8:3E](ROOM-RISK.md#l8-3e) interact, [L8:2E](ROOM-RISK.md#l8-2e) interact, [L8:1D](ROOM-RISK.md#l8-1d) interact, [L8:1E](ROOM-RISK.md#l8-1e) boss fight, [L8:1F](ROOM-RISK.md#l8-1f) cross | — |

### L8:1D · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 4E → 3E → 2E → 2D → 1D | 1D → 2D → 2E → 3E → 4E → 5E → 6E → 7E | 1 keys, 3 bombs | A weapon effective against the required enemies, Sword or combat bombs | — / 16 / 16 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:4E](ROOM-RISK.md#l8-4e) interact, [L8:3E](ROOM-RISK.md#l8-3e) interact, [L8:2E](ROOM-RISK.md#l8-2e) interact, [L8:1D](ROOM-RISK.md#l8-1d) clear | — |

### L8:2C · Triforce fragment

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 4E → 3E → 3F → 2F → 4C → 3C → 2C | — | 1 keys, 2 bombs | Sword, Sword or combat bombs | — / 15 / 15 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:4E](ROOM-RISK.md#l8-4e) interact, [L8:3E](ROOM-RISK.md#l8-3e) clear, [L8:3F](ROOM-RISK.md#l8-3f) cross, [L8:4C](ROOM-RISK.md#l8-4c) interact, [L8:3C](ROOM-RISK.md#l8-3c) boss fight | — |

### L8:2D · Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 4E → 3E → 2E → 2D | 2D → 2E → 3E → 4E → 5E → 6E → 7E | 1 keys, 3 bombs | Sword or combat bombs | — / 16 / 16 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:4E](ROOM-RISK.md#l8-4e) interact, [L8:3E](ROOM-RISK.md#l8-3e) interact, [L8:2E](ROOM-RISK.md#l8-2e) interact | — |

### L8:2E · Map

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 4E → 3E → 2E | 2E → 3E → 4E → 5E → 6E → 7E | 1 keys, 2 bombs | A weapon effective against the required enemies, Sword or combat bombs | — / 16 / 16 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:4E](ROOM-RISK.md#l8-4e) interact, [L8:3E](ROOM-RISK.md#l8-3e) interact, [L8:2E](ROOM-RISK.md#l8-2e) clear | — |

### L8:3C · Heart Container

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 4E → 3E → 3F → 2F → 4C → 3C | 3C → 4C → 2F → 3F → 3E → 4E → 5E → 6E → 7E | 1 keys, 2 bombs | Sword, Sword or combat bombs | — / 15 / 15 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:4E](ROOM-RISK.md#l8-4e) interact, [L8:3E](ROOM-RISK.md#l8-3e) clear, [L8:3F](ROOM-RISK.md#l8-3f) cross, [L8:4C](ROOM-RISK.md#l8-4c) interact, [L8:3C](ROOM-RISK.md#l8-3c) boss fight | Take the fragment at 2C. Start with 1 keys, 2 bombs. Hearts — / 15 / 15 |

### L8:3F · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 4E → 3E → 3F | 3F → 3E → 4E → 5E → 6E → 7E | 1 keys, 1 bombs | Sword or combat bombs | — / 16 / 16 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:4E](ROOM-RISK.md#l8-4e) interact, [L8:3E](ROOM-RISK.md#l8-3e) clear, [L8:3F](ROOM-RISK.md#l8-3f) clear | — |

### L8:4B · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 4E → 3E → 3F → 2F → 4C → 4B | 4B → 4C → 2F → 3F → 3E → 4E → 5E → 6E → 7E | 1 keys, 1 bombs | A weapon effective against the required enemies, Sword or combat bombs | — / 15 / 15 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:4E](ROOM-RISK.md#l8-4e) interact, [L8:3E](ROOM-RISK.md#l8-3e) clear, [L8:3F](ROOM-RISK.md#l8-3f) cross, [L8:4C](ROOM-RISK.md#l8-4c) clear, [L8:4B](ROOM-RISK.md#l8-4b) interact | — |

### L8:4C · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 4E → 3E → 3F → 2F → 4C | 4C → 2F → 3F → 3E → 4E → 5E → 6E → 7E | 1 keys, 1 bombs | Sword or combat bombs | — / 15 / 15 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:4E](ROOM-RISK.md#l8-4e) interact, [L8:3E](ROOM-RISK.md#l8-3e) clear, [L8:3F](ROOM-RISK.md#l8-3f) cross, [L8:4C](ROOM-RISK.md#l8-4c) interact | — |

### L8:4E · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 4E | 4E → 5E → 6E → 7E | 1 bombs | Sword or combat bombs | 13 / 12 / 12 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:4E](ROOM-RISK.md#l8-4e) clear | — |

### L8:5C · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 5D → 5C | 5C → 5D → 5E → 6E → 7E | 1 bombs | Sword or combat bombs | 13 / 13 / 13 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:5D](ROOM-RISK.md#l8-5d) cross, [L8:5C](ROOM-RISK.md#l8-5c) clear | — |

### L8:5D · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 5D | 5D → 5E → 6E → 7E | 1 bombs | Sword or combat bombs | 12 / 12 / 12 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear, [L8:5D](ROOM-RISK.md#l8-5d) interact | — |

### L8:5E · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E | 5E → 6E → 7E | 1 bombs | Sword or combat bombs | 12 / 12 / 12 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) clear | — |

### L8:5F · Compass

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E → 5E → 5F | 5F → 5E → 6E → 7E | 1 keys, 1 bombs | — | 13 / 13 / 13 | [L8:6E](ROOM-RISK.md#l8-6e) interact, [L8:5E](ROOM-RISK.md#l8-5e) interact, [L8:5F](ROOM-RISK.md#l8-5f) interact | — |

### L8:6E · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 6E | 6E → 7E | — | A weapon effective against the required enemies | 5 / 4 / 4 | [L8:6E](ROOM-RISK.md#l8-6e) clear | — |

### L8:6F · Book of Magic

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 7D → 7C → 6F | 6F → 7C → 7D → 7E | — | A weapon effective against the required enemies | 9 / 9 / 9 | [L8:7D](ROOM-RISK.md#l8-7d) boss fight, [L8:7C](ROOM-RISK.md#l8-7c) cross | — |

### L8:7D · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 7D | 7D → 7E | — | A weapon effective against the required enemies | 9 / 9 / 9 | [L8:7D](ROOM-RISK.md#l8-7d) clear | — |

### L8:7F · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 7E → 7F | 7F → 7E | — | — | 5 / 4 / 4 | [L8:7F](ROOM-RISK.md#l8-7f) interact | — |

## Level 9 approaches


### L9:00 · Red Ring

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 26 → 27 → 17 → 07 → 00 | 00 → 07 → 17 → 27 → 26 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 1 keys, 4 bombs | 8 Triforce fragments, Stepladder | — / — / — | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) cross, [L9:26](ROOM-RISK.md#l9-26) interact, [L9:27](ROOM-RISK.md#l9-27) interact, [L9:17](ROOM-RISK.md#l9-17) interact, [L9:07](ROOM-RISK.md#l9-07) cross | — |

### L9:11 · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 24 → 23 → 22 → 21 → 11 | 11 → 21 → 22 → 23 → 24 → 14 → 60 → 55 → 56 → 66 → 76 | 1 keys, 3 bombs | 8 Triforce fragments, A weapon effective against the required enemies, Stepladder | — / 14 / 14 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) cross, [L9:24](ROOM-RISK.md#l9-24) interact, [L9:23](ROOM-RISK.md#l9-23) interact, [L9:22](ROOM-RISK.md#l9-22) interact, [L9:21](ROOM-RISK.md#l9-21) cross, [L9:11](ROOM-RISK.md#l9-11) clear | — |

### L9:12 · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 24 → 23 → 13 → 12 | 12 → 13 → 23 → 24 → 14 → 60 → 55 → 56 → 66 → 76 | 2 keys, 2 bombs | 8 Triforce fragments, A weapon effective against the required enemies, Stepladder | — / 13 / 13 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) cross, [L9:24](ROOM-RISK.md#l9-24) interact, [L9:23](ROOM-RISK.md#l9-23) interact, [L9:13](ROOM-RISK.md#l9-13) interact, [L9:12](ROOM-RISK.md#l9-12) clear | — |

### L9:15 · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 | 15 → 14 → 60 → 55 → 56 → 66 → 76 | 1 keys, 1 bombs | 8 Triforce fragments, Stepladder, Sword or combat bombs | 13 / 12 / 12 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) clear | — |

### L9:16 · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 | 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 1 keys, 1 bombs | 8 Triforce fragments, Stepladder, Sword | 14 / 12 / 12 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) clear | — |

### L9:23 · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 24 → 23 | 23 → 24 → 14 → 60 → 55 → 56 → 66 → 76 | 2 bombs | 8 Triforce fragments, Stepladder | 12 / 11 / 11 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) cross, [L9:24](ROOM-RISK.md#l9-24) interact, [L9:23](ROOM-RISK.md#l9-23) interact | — |

### L9:25 · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 25 | 25 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 1 keys, 2 bombs | 8 Triforce fragments, A weapon effective against the required enemies, Stepladder | 16 / 12 / 9 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) interact, [L9:25](ROOM-RISK.md#l9-25) clear | — |
| fewest bombs | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 26 → 25 | 25 → 26 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 2 keys, 1 bombs | 8 Triforce fragments, A weapon effective against the required enemies, Stepladder | — / 13 / 9 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) cross, [L9:26](ROOM-RISK.md#l9-26) interact, [L9:25](ROOM-RISK.md#l9-25) clear | — |

### L9:26 · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 26 | 26 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 1 keys, 1 bombs | 8 Triforce fragments, A weapon effective against the required enemies, Stepladder | 15 / 11 / 9 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) cross, [L9:26](ROOM-RISK.md#l9-26) clear | — |

### L9:27 · Map

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 26 → 27 | 27 → 26 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 1 keys, 2 bombs | 8 Triforce fragments, Stepladder, Sword | — / 13 / 13 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) cross, [L9:26](ROOM-RISK.md#l9-26) interact, [L9:27](ROOM-RISK.md#l9-27) clear | — |

### L9:32 · Rescue Zelda

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 06 → 05 → 70 → 63 → 62 → 61 → 51 → 41 → 31 → 30 → 67 → 04 → 03 → 77 → 52 → 42 → 32 | — | 3 keys, 4 bombs, 1 rupees | 8 Triforce fragments, Bow, Ganon defeated, Silver Arrow, Stepladder, Sword, Sword or combat bombs | — / 13 / 13 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) interact, [L9:05](ROOM-RISK.md#l9-05) clear, [L9:63](ROOM-RISK.md#l9-63) interact, [L9:61](ROOM-RISK.md#l9-61) cross, [L9:51](ROOM-RISK.md#l9-51) cross, [L9:41](ROOM-RISK.md#l9-41) cross, [L9:31](ROOM-RISK.md#l9-31) interact, [L9:30](ROOM-RISK.md#l9-30) clear, [L9:04](ROOM-RISK.md#l9-04) interact, [L9:03](ROOM-RISK.md#l9-03) cross, [L9:52](ROOM-RISK.md#l9-52) boss fight, [L9:42](ROOM-RISK.md#l9-42) boss fight | — |
| fewest bombs | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 06 → 05 → 70 → 63 → 62 → 61 → 51 → 50 → 40 → 30 → 67 → 04 → 03 → 77 → 52 → 42 → 32 | — | 5 keys, 3 bombs, 1 rupees | 8 Triforce fragments, A weapon effective against the required enemies, Bow, Ganon defeated, Silver Arrow, Stepladder, Sword, Sword or combat bombs | — / 12 / 12 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) interact, [L9:05](ROOM-RISK.md#l9-05) clear, [L9:63](ROOM-RISK.md#l9-63) interact, [L9:61](ROOM-RISK.md#l9-61) cross, [L9:51](ROOM-RISK.md#l9-51) clear, [L9:50](ROOM-RISK.md#l9-50) interact, [L9:40](ROOM-RISK.md#l9-40) interact, [L9:30](ROOM-RISK.md#l9-30) clear, [L9:04](ROOM-RISK.md#l9-04) interact, [L9:03](ROOM-RISK.md#l9-03) cross, [L9:52](ROOM-RISK.md#l9-52) boss fight, [L9:42](ROOM-RISK.md#l9-42) boss fight | With Small Key at 61 start with 4 keys, 3 bombs, 1 rupees |

### L9:34 · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 24 → 34 | 34 → 24 → 14 → 60 → 55 → 56 → 66 → 76 | 1 bombs | 8 Triforce fragments, A weapon effective against the required enemies, Stepladder | 11 / 9 / 9 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) cross, [L9:24](ROOM-RISK.md#l9-24) cross, [L9:34](ROOM-RISK.md#l9-34) clear | — |

### L9:35 · Compass

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 25 → 35 | 35 → 25 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 1 keys, 3 bombs | 8 Triforce fragments, Stepladder, Sword or combat bombs | — / 15 / 15 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) interact, [L9:25](ROOM-RISK.md#l9-25) interact, [L9:35](ROOM-RISK.md#l9-35) clear | — |
| fewest bombs | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 26 → 25 → 35 | 35 → 25 → 26 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 2 keys, 2 bombs | 8 Triforce fragments, Stepladder, Sword or combat bombs | — / 16 / 16 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) cross, [L9:26](ROOM-RISK.md#l9-26) interact, [L9:25](ROOM-RISK.md#l9-25) interact, [L9:35](ROOM-RISK.md#l9-35) clear | — |

### L9:37 · Bombs

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 26 → 36 → 37 | 37 → 36 → 26 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 2 keys, 2 bombs | 8 Triforce fragments, A weapon effective against the required enemies, Stepladder | — / — / — | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) cross, [L9:26](ROOM-RISK.md#l9-26) interact, [L9:36](ROOM-RISK.md#l9-36) interact, [L9:37](ROOM-RISK.md#l9-37) clear | — |
| fewest keys | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 26 → 27 → 37 | 37 → 27 → 26 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 1 keys, 3 bombs | 8 Triforce fragments, A weapon effective against the required enemies, Stepladder | — / — / — | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) cross, [L9:26](ROOM-RISK.md#l9-26) interact, [L9:27](ROOM-RISK.md#l9-27) interact, [L9:37](ROOM-RISK.md#l9-37) clear | — |

### L9:40 · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 06 → 05 → 70 → 63 → 62 → 61 → 51 → 50 → 40 | 40 → 50 → 51 → 61 → 62 → 63 → 70 → 05 → 06 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 4 keys, 2 bombs | 8 Triforce fragments, A weapon effective against the required enemies, Stepladder, Sword or combat bombs | — / — / 13 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) interact, [L9:05](ROOM-RISK.md#l9-05) clear, [L9:63](ROOM-RISK.md#l9-63) interact, [L9:61](ROOM-RISK.md#l9-61) cross, [L9:51](ROOM-RISK.md#l9-51) clear, [L9:50](ROOM-RISK.md#l9-50) interact, [L9:40](ROOM-RISK.md#l9-40) clear | With Small Key at 61 start with 3 keys, 2 bombs |
| shortest | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 06 → 05 → 70 → 63 → 62 → 61 → 51 → 50 → 40 | 40 → 30 → 31 → 21 → 22 → 23 → 24 → 14 → 60 → 55 → 56 → 66 → 76 | 6 keys, 5 bombs | 8 Triforce fragments, A weapon effective against the required enemies, Stepladder, Sword or combat bombs | — / — / 15 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) interact, [L9:05](ROOM-RISK.md#l9-05) clear, [L9:63](ROOM-RISK.md#l9-63) interact, [L9:61](ROOM-RISK.md#l9-61) cross, [L9:51](ROOM-RISK.md#l9-51) clear, [L9:50](ROOM-RISK.md#l9-50) interact, [L9:40](ROOM-RISK.md#l9-40) clear | With Small Key at 61 start with 5 keys, 5 bombs |

### L9:42 · Triforce of Power

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 06 → 05 → 70 → 63 → 62 → 61 → 51 → 41 → 31 → 30 → 67 → 04 → 03 → 77 → 52 → 42 | 42 → 52 → 77 → 03 → 04 → 67 → 30 → 31 → 21 → 22 → 23 → 24 → 14 → 60 → 55 → 56 → 66 → 76 | 4 keys, 6 bombs, 1 rupees | 8 Triforce fragments, Bow, Silver Arrow, Stepladder, Sword, Sword or combat bombs | — / 13 / 13 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) interact, [L9:05](ROOM-RISK.md#l9-05) clear, [L9:63](ROOM-RISK.md#l9-63) interact, [L9:61](ROOM-RISK.md#l9-61) cross, [L9:51](ROOM-RISK.md#l9-51) cross, [L9:41](ROOM-RISK.md#l9-41) cross, [L9:31](ROOM-RISK.md#l9-31) interact, [L9:30](ROOM-RISK.md#l9-30) clear, [L9:04](ROOM-RISK.md#l9-04) interact, [L9:03](ROOM-RISK.md#l9-03) cross, [L9:52](ROOM-RISK.md#l9-52) boss fight, [L9:42](ROOM-RISK.md#l9-42) boss fight | With Small Key at 61 start with 3 keys, 6 bombs, 1 rupees |
| fewest bombs | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 06 → 05 → 70 → 63 → 62 → 61 → 51 → 50 → 40 → 30 → 67 → 04 → 03 → 77 → 52 → 42 | 42 → 52 → 77 → 03 → 04 → 67 → 30 → 40 → 50 → 51 → 61 → 62 → 63 → 70 → 05 → 06 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 5 keys, 3 bombs, 1 rupees | 8 Triforce fragments, A weapon effective against the required enemies, Bow, Silver Arrow, Stepladder, Sword, Sword or combat bombs | — / 14 / 12 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) interact, [L9:05](ROOM-RISK.md#l9-05) clear, [L9:63](ROOM-RISK.md#l9-63) interact, [L9:61](ROOM-RISK.md#l9-61) cross, [L9:51](ROOM-RISK.md#l9-51) clear, [L9:50](ROOM-RISK.md#l9-50) interact, [L9:40](ROOM-RISK.md#l9-40) interact, [L9:30](ROOM-RISK.md#l9-30) clear, [L9:04](ROOM-RISK.md#l9-04) interact, [L9:03](ROOM-RISK.md#l9-03) cross, [L9:52](ROOM-RISK.md#l9-52) boss fight, [L9:42](ROOM-RISK.md#l9-42) boss fight | With Small Key at 61 start with 4 keys, 3 bombs, 1 rupees |

### L9:42 · Defeat Ganon

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 06 → 05 → 70 → 63 → 62 → 61 → 51 → 41 → 31 → 30 → 67 → 04 → 03 → 77 → 52 → 42 | 42 → 52 → 77 → 03 → 04 → 67 → 30 → 31 → 21 → 22 → 23 → 24 → 14 → 60 → 55 → 56 → 66 → 76 | 4 keys, 6 bombs, 1 rupees | 8 Triforce fragments, Bow, Silver Arrow, Stepladder, Sword, Sword or combat bombs | — / 13 / 13 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) interact, [L9:05](ROOM-RISK.md#l9-05) clear, [L9:63](ROOM-RISK.md#l9-63) interact, [L9:61](ROOM-RISK.md#l9-61) cross, [L9:51](ROOM-RISK.md#l9-51) cross, [L9:41](ROOM-RISK.md#l9-41) cross, [L9:31](ROOM-RISK.md#l9-31) interact, [L9:30](ROOM-RISK.md#l9-30) clear, [L9:04](ROOM-RISK.md#l9-04) interact, [L9:03](ROOM-RISK.md#l9-03) cross, [L9:52](ROOM-RISK.md#l9-52) boss fight, [L9:42](ROOM-RISK.md#l9-42) boss fight | With Small Key at 61 start with 3 keys, 6 bombs, 1 rupees |
| fewest bombs | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 06 → 05 → 70 → 63 → 62 → 61 → 51 → 50 → 40 → 30 → 67 → 04 → 03 → 77 → 52 → 42 | 42 → 52 → 77 → 03 → 04 → 67 → 30 → 40 → 50 → 51 → 61 → 62 → 63 → 70 → 05 → 06 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 5 keys, 3 bombs, 1 rupees | 8 Triforce fragments, A weapon effective against the required enemies, Bow, Silver Arrow, Stepladder, Sword, Sword or combat bombs | — / 14 / 12 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) interact, [L9:05](ROOM-RISK.md#l9-05) clear, [L9:63](ROOM-RISK.md#l9-63) interact, [L9:61](ROOM-RISK.md#l9-61) cross, [L9:51](ROOM-RISK.md#l9-51) clear, [L9:50](ROOM-RISK.md#l9-50) interact, [L9:40](ROOM-RISK.md#l9-40) interact, [L9:30](ROOM-RISK.md#l9-30) clear, [L9:04](ROOM-RISK.md#l9-04) interact, [L9:03](ROOM-RISK.md#l9-03) cross, [L9:52](ROOM-RISK.md#l9-52) boss fight, [L9:42](ROOM-RISK.md#l9-42) boss fight | With Small Key at 61 start with 4 keys, 3 bombs, 1 rupees |

### L9:44 · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure | 76 → 66 → 56 → 46 → 45 → 44 | 44 → 45 → 46 → 56 → 66 → 76 | — | 8 Triforce fragments, Stepladder, Sword or combat bombs | 11 / 9 / 9 | [L9:56](ROOM-RISK.md#l9-56) cross, [L9:46](ROOM-RISK.md#l9-46) cross, [L9:45](ROOM-RISK.md#l9-45) cross, [L9:44](ROOM-RISK.md#l9-44) clear | — |
| fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 65 → 64 → 54 → 44 | 44 → 54 → 64 → 65 → 66 → 76 | — | 8 Triforce fragments, Sword or combat bombs | 12 / 9 / 9 | [L9:65](ROOM-RISK.md#l9-65) cross, [L9:64](ROOM-RISK.md#l9-64) cross, [L9:54](ROOM-RISK.md#l9-54) cross, [L9:44](ROOM-RISK.md#l9-44) clear | — |

### L9:47 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 26 → 36 → 37 → 47 | 47 → 37 → 36 → 26 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 2 keys, 2 bombs | 8 Triforce fragments, Stepladder | — / — / — | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) cross, [L9:26](ROOM-RISK.md#l9-26) interact, [L9:36](ROOM-RISK.md#l9-36) interact, [L9:37](ROOM-RISK.md#l9-37) cross, [L9:47](ROOM-RISK.md#l9-47) interact | — |
| fewest keys | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 26 → 27 → 37 → 47 | 47 → 37 → 27 → 26 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 1 keys, 3 bombs | 8 Triforce fragments, Stepladder | — / — / — | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) cross, [L9:26](ROOM-RISK.md#l9-26) interact, [L9:27](ROOM-RISK.md#l9-27) interact, [L9:37](ROOM-RISK.md#l9-37) cross, [L9:47](ROOM-RISK.md#l9-47) interact | — |

### L9:4F · Silver Arrow

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 06 → 05 → 70 → 63 → 62 → 61 → 75 → 20 → 10 → 4F | 4F → 10 → 20 → 75 → 61 → 62 → 63 → 70 → 05 → 06 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 3 keys, 3 bombs | 8 Triforce fragments, Stepladder, Sword or combat bombs | — / — / 13 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) interact, [L9:05](ROOM-RISK.md#l9-05) clear, [L9:63](ROOM-RISK.md#l9-63) interact, [L9:61](ROOM-RISK.md#l9-61) cross, [L9:20](ROOM-RISK.md#l9-20) interact, [L9:10](ROOM-RISK.md#l9-10) clear | — |

### L9:56 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 | 56 → 66 → 76 | — | 8 Triforce fragments, A weapon effective against the required enemies | 9 / 9 / 9 | [L9:56](ROOM-RISK.md#l9-56) clear | — |

### L9:57 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 26 → 36 → 37 → 47 → 57 | 57 → 47 → 37 → 36 → 26 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 2 keys, 2 bombs | 8 Triforce fragments, Stepladder, Sword or combat bombs | — / 16 / 16 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) cross, [L9:26](ROOM-RISK.md#l9-26) interact, [L9:36](ROOM-RISK.md#l9-36) interact, [L9:37](ROOM-RISK.md#l9-37) cross, [L9:47](ROOM-RISK.md#l9-47) cross, [L9:57](ROOM-RISK.md#l9-57) clear | — |
| fewest keys | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 26 → 27 → 37 → 47 → 57 | 57 → 47 → 37 → 27 → 26 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 1 keys, 3 bombs | 8 Triforce fragments, Stepladder, Sword or combat bombs | — / — / — | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) cross, [L9:26](ROOM-RISK.md#l9-26) interact, [L9:27](ROOM-RISK.md#l9-27) interact, [L9:37](ROOM-RISK.md#l9-37) cross, [L9:47](ROOM-RISK.md#l9-47) cross, [L9:57](ROOM-RISK.md#l9-57) clear | — |

### L9:61 · Small Key

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 06 → 05 → 70 → 63 → 62 → 61 | 61 → 62 → 63 → 70 → 05 → 06 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 3 keys, 2 bombs | 8 Triforce fragments, Stepladder, Sword or combat bombs | — / 15 / 12 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) interact, [L9:05](ROOM-RISK.md#l9-05) clear, [L9:63](ROOM-RISK.md#l9-63) interact, [L9:61](ROOM-RISK.md#l9-61) interact | — |

### L9:62 · Five Rupees

| Preference | Out | Return | Start with | Gear gate on the way in | Hearts | Outward hazards | Other options |
| --- | --- | --- | --- | --- | --- | --- | --- |
| lower exposure, fewest keys, fewest bombs, shortest, fewer requirements | 76 → 66 → 56 → 55 → 60 → 14 → 15 → 16 → 06 → 05 → 70 → 63 → 62 | 62 → 63 → 70 → 05 → 06 → 16 → 15 → 14 → 60 → 55 → 56 → 66 → 76 | 3 keys, 2 bombs | 8 Triforce fragments, A weapon effective against the required enemies, Stepladder, Sword or combat bombs | — / 12 / 12 | [L9:56](ROOM-RISK.md#l9-56) interact, [L9:55](ROOM-RISK.md#l9-55) cross, [L9:14](ROOM-RISK.md#l9-14) interact, [L9:15](ROOM-RISK.md#l9-15) cross, [L9:16](ROOM-RISK.md#l9-16) interact, [L9:05](ROOM-RISK.md#l9-05) clear, [L9:63](ROOM-RISK.md#l9-63) interact, [L9:62](ROOM-RISK.md#l9-62) clear | — |

## Overworld approaches from a full refill

These independent approaches begin at the named Fairy. They give a regional starting point for the dangerous approach to a sword, potion shop, dungeon, or the northeastern cache. The full overworld target list has start-screen approaches and a comparison using available warp stairs.

| Screen and target | Refill | Approach | Requirements | Hearts N / B / R | Hazards |
| --- | --- | --- | --- | --- | --- |
| [B3](ROOM-RISK.md#b3) Magical Sword | D5 | D5 → D6 → C6 → C7 → B7 → A7 → A6 → A5 → A4 → A3 → B3 | — | 11 / 11 / 11 | [D6](ROOM-RISK.md#d6), [C7](ROOM-RISK.md#c7), [B7](ROOM-RISK.md#b7), [A7](ROOM-RISK.md#a7), [A6](ROOM-RISK.md#a6), [B3](ROOM-RISK.md#b3) |
| [B3](ROOM-RISK.md#b3) Magical Sword | J4 | J4 → J5 → J6 → I6 → I5 → I4 → I3 → H3 → G3 → G4 → F4 → F3 → E3 → D3 → D4 → C4 → B4 → B3 | Stepladder | 10 / 7 / 7 | [D3](ROOM-RISK.md#d3), [C4](ROOM-RISK.md#c4), [B3](ROOM-RISK.md#b3) |
| [C3](ROOM-RISK.md#c3) Enter Level 6 | D5 | D5 → D6 → C6 → C7 → B7 → A7 → A6 → A5 → A4 → B4 → C4 → C3 | — | 11 / 11 / 11 | [D6](ROOM-RISK.md#d6), [C7](ROOM-RISK.md#c7), [B7](ROOM-RISK.md#b7), [A7](ROOM-RISK.md#a7), [A6](ROOM-RISK.md#a6), [C4](ROOM-RISK.md#c4) |
| [C3](ROOM-RISK.md#c3) Enter Level 6 | J4 | J4 → J5 → J6 → I6 → I5 → I4 → I3 → H3 → G3 → G4 → F4 → F3 → E3 → D3 → D4 → C4 → C3 | Stepladder | 9 / 7 / 7 | [D3](ROOM-RISK.md#d3), [C4](ROOM-RISK.md#c4) |
| [D4](ROOM-RISK.md#d4) Blue Potion | D5 | D5 → D6 → E6 → F6 → F7 → G7 → H7 → I7 → I6 → I5 → I4 → I3 → H3 → G3 → G4 → F4 → F3 → E3 → D3 → D4 | Bombs, Letter shown to a potion seller, Stepladder | 16 / 10 / 9 | [D6](ROOM-RISK.md#d6), [D3](ROOM-RISK.md#d3) |
| [D4](ROOM-RISK.md#d4) Blue Potion | J4 | J4 → J5 → J6 → I6 → I5 → I4 → I3 → H3 → G3 → G4 → F4 → F3 → E3 → D3 → D4 | Bombs, Letter shown to a potion seller, Stepladder | 14 / 11 / 11 | [D3](ROOM-RISK.md#d3) |
| [E1](ROOM-RISK.md#e1) Blue Potion | D5 | D5 → D6 → E6 → F6 → F7 → G7 → H7 → I7 → I6 → I5 → I4 → I3 → H3 → H2 → H1 → G1 → F1 → E1 | Letter shown to a potion seller, Stepladder | 10 / 10 / 10 | [D6](ROOM-RISK.md#d6), [H1](ROOM-RISK.md#h1), [G1](ROOM-RISK.md#g1), [F1](ROOM-RISK.md#f1) |
| [E1](ROOM-RISK.md#e1) Blue Potion | J4 | J4 → J5 → J6 → I6 → I5 → I4 → I3 → H3 → H2 → H1 → G1 → F1 → E1 | Letter shown to a potion seller, Stepladder | 9 / 9 / 9 | [H1](ROOM-RISK.md#h1), [G1](ROOM-RISK.md#g1), [F1](ROOM-RISK.md#f1) |
| [F1](ROOM-RISK.md#f1) Enter Level 9 | D5 | D5 → D6 → E6 → F6 → F7 → G7 → H7 → I7 → I6 → I5 → I4 → I3 → H3 → H2 → H1 → G1 → F1 | 8 Triforce fragments, Bombs, Stepladder | 12 / 12 / 12 | [D6](ROOM-RISK.md#d6), [H1](ROOM-RISK.md#h1), [G1](ROOM-RISK.md#g1), [F1](ROOM-RISK.md#f1) |
| [F1](ROOM-RISK.md#f1) Enter Level 9 | J4 | J4 → J5 → J6 → I6 → I5 → I4 → I3 → H3 → H2 → H1 → G1 → F1 | 8 Triforce fragments, Bombs, Stepladder | 11 / 11 / 11 | [H1](ROOM-RISK.md#h1), [G1](ROOM-RISK.md#g1), [F1](ROOM-RISK.md#f1) |
| [H3](ROOM-RISK.md#h3) Blue Potion | D5 | D5 → D6 → E6 → F6 → F7 → G7 → H7 → I7 → I6 → I5 → I4 → I3 → H3 | Bombs, Letter shown to a potion seller | 8 / 5 / 5 | [D6](ROOM-RISK.md#d6), [H3](ROOM-RISK.md#h3) |
| [H3](ROOM-RISK.md#h3) Blue Potion | J4 | J4 → J5 → J6 → I6 → I5 → I4 → I3 → H3 | Bombs, Letter shown to a potion seller | 7 / 7 / 7 | [H3](ROOM-RISK.md#h3) |
| [K1](ROOM-RISK.md#k1) White Sword | D5 | D5 → D6 → E6 → F6 → F7 → G7 → H7 → I7 → I6 → J6 → J5 → K5 → L5 → L4 → L3 → M3 → M2 → L2 → K2 → K1 | — | 15 / 9 / 9 | [D6](ROOM-RISK.md#d6), [L3](ROOM-RISK.md#l3) |
| [K1](ROOM-RISK.md#k1) White Sword | J4 | J4 → J5 → K5 → L5 → L4 → L3 → M3 → M2 → L2 → K2 → K1 | — | 9 / 8 / 8 | [L3](ROOM-RISK.md#l3) |
| [L1](ROOM-RISK.md#l1) Enter Level 5 | D5 | D5 → D6 → E6 → F6 → F7 → G7 → H7 → I7 → I6 → J6 → J5 → K5 → L5 → L4 → L3 → M3 → M2 → L2 → L1 | — | 16 / 10 / 9 | [D6](ROOM-RISK.md#d6), [L3](ROOM-RISK.md#l3), [L1](ROOM-RISK.md#l1) |
| [L1](ROOM-RISK.md#l1) Enter Level 5 | J4 | J4 → J5 → K5 → L5 → L4 → L3 → M3 → M2 → L2 → L1 | — | 12 / 10 / 10 | [L3](ROOM-RISK.md#l3), [L1](ROOM-RISK.md#l1) |
| [L5](ROOM-RISK.md#l5) Blue Potion | D5 | D5 → D6 → E6 → F6 → F7 → G7 → H7 → I7 → I6 → J6 → J5 → K5 → L5 | Candle, Letter shown to a potion seller | 8 / 5 / 5 | [D6](ROOM-RISK.md#d6), [L5](ROOM-RISK.md#l5) |
| [L5](ROOM-RISK.md#l5) Blue Potion | J4 | J4 → J5 → K5 → L5 | Candle, Letter shown to a potion seller | 5 / 5 / 5 | [L5](ROOM-RISK.md#l5) |
| [N1](ROOM-RISK.md#n1) Blue Potion | D5 | D5 → D6 → E6 → F6 → F7 → G7 → H7 → I7 → I6 → J6 → J5 → K5 → L5 → L4 → L3 → M3 → M2 → M1 → N1 | Bombs, Letter shown to a potion seller | 10 / 6 / 5 | [D6](ROOM-RISK.md#d6), [L3](ROOM-RISK.md#l3), [N1](ROOM-RISK.md#n1) |
| [N1](ROOM-RISK.md#n1) Blue Potion | J4 | J4 → J5 → K5 → L5 → L4 → L3 → M3 → M2 → M1 → N1 | Bombs, Letter shown to a potion seller | 7 / 5 / 5 | [L3](ROOM-RISK.md#l3), [N1](ROOM-RISK.md#n1) |
| [O1](ROOM-RISK.md#o1) Letter | D5 | D5 → D6 → E6 → F6 → F7 → G7 → H7 → I7 → I6 → J6 → J5 → K5 → L5 → L4 → L3 → M3 → N3 → N2 → O2 → O1 | — | 16 / 10 / 9 | [D6](ROOM-RISK.md#d6), [L3](ROOM-RISK.md#l3) |
| [O1](ROOM-RISK.md#o1) Letter | J4 | J4 → J5 → K5 → L5 → L4 → L3 → M3 → N3 → N2 → O2 → O1 | — | 10 / 8 / 8 | [L3](ROOM-RISK.md#l3) |
| [P1](ROOM-RISK.md#p1) Rupees | D5 | D5 → D6 → E6 → F6 → F7 → G7 → H7 → I7 → I6 → J6 → J5 → K5 → L5 → L4 → L3 → M3 → N3 → N2 → O2 → P2 → P1 | — | — / 14 / 9 | [D6](ROOM-RISK.md#d6), [L3](ROOM-RISK.md#l3) |
| [P1](ROOM-RISK.md#p1) Rupees | J4 | J4 → J5 → K5 → L5 → L4 → L3 → M3 → N3 → N2 → O2 → P2 → P1 | — | 11 / 8 / 8 | [L3](ROOM-RISK.md#l3) |
