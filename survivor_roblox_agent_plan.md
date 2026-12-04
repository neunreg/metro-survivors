# Survivor.io-Style Roblox Game — Agent-Ready Concept & Build Plan

> **Purpose:** Hand this specification directly to AI coding agents (or a multi-agent workflow) to build a playable, monetizable Roblox MVP inspired by *Survivor.io*. Every core mechanic, data schema, performance constraint, and monetization hook is defined below so agents can implement immediately without guesswork.

---

## 1. Concept Overview

- **Working Title:** *Metro Survivors* (or *Block Dead*)
- **Theme & Setting:** **Zombie / City** — stylized low-poly urban streets (asphalt roads, crosswalks, sidewalks, streetlights, barricades, and destructible wooden supply crates) overrun by zombie hordes
- **Genre:** Top-Down Bullet-Heaven / Horde Survival Roguelite
- **Players:** 1–4 Player Co-op (scales enemy HP/density by player count; plays cleanly solo too)
- **Session Length:** 8-minute City Block Runs + persistent Safe-Zone Lobby Hub
- **Delivery Format:** **Rojo** project (`default.project.json` + strictly typed `.luau` files) ready to sync directly into Roblox Studio via `rojo serve` or `rojo build`
- **Core Hook:** Players only control **movement**—weapons fire automatically. Survive escalating zombie hordes across city blocks, collect XP gems, draft upgrades, evolve max-level weapons into overpowered forms, and defeat the final boss to earn lobby gear & currency.

---

## 2. Core *Survivor.io* Gameplay Loop

```mermaid
flowchart LR
    A[Lobby Hub: Equip Gear & Upgrades] --> B[Enter Arena Run]
    B --> C[Move & Dodge Hordes]
    C --> D[Auto-Weapons Kill Mobs]
    D --> E[Collect XP Gems & Crates]
    E --> F[Level Up: Pick 1 of 3 Cards]
    F --> G[Max Weapon + Passive = Evolution]
    G --> H[Defeat Mini-Bosses & Final Boss]
    H --> I[Earn Gold & Gear Crates]
    I --> A
```

### Must-Have *Survivor.io* Mechanics
1. **Top-Down / Angled Isometric Camera:** Locked angled camera tracking the player's `HumanoidRootPart`; standard Roblox WASD / mobile thumbstick movement.
2. **Auto-Attacking Loadout (6 Active + 6 Passive Slots):**
   - Active weapons fire on independent cooldowns (nearest target, orbiting, aura, random strike, projectile burst).
   - Passive skills buff stats (`+Damage`, `+Attack Speed`, `+Move Speed`, `+Pickup Radius`, `+Max HP`, `+XP Gain`) **and** unlock **Weapon Evolutions**.
3. **XP Gems & Magnet System:**
   - Enemies drop color-coded XP gems (Green = 10 XP, Blue = 30 XP, Gold = 100 XP).
   - Gems smoothly lerp into the player when inside `PickupRadius`.
   - Map crates drop **Screen Magnet** (pulls all gems on the map), **Meat** (+30% HP), **Bomb** (clears normal mobs), and **Gold**.
4. **3-Card Level-Up Draft:**
   - On level-up, server rolls 3 weighted choices (new weapon, upgrade existing weapon Lv.1–5, passive, or Evolution).
   - *Solo:* Pauses enemy simulation while choosing.
   - *Co-op:* Grants the leveling player a 5-second invincibility shield and auto-picks if idle > 12s so other players aren't frozen.
5. **Weapon Evolutions (The Dopamine Spike):**
   - When an Active Weapon reaches **Level 5** AND the player owns its **paired Passive**, the next level-up or Boss Chest offers the **Evolved Weapon** (dramatic visual + DPS jump).
6. **Timed Wave Director + Bosses:**
   - 8-minute timeline with escalating mob types, 2 swarm rushes, 2 Mini-Bosses (Minutes 3 & 6) that drop a **Lucky Upgrade Chest** (1–3 instant upgrades with roulette UI), and a **Final Boss** (Minute 8) that spawns an arena boundary ring.
7. **Persistent Lobby Meta-Progression:**
   - Spend Gold from runs on permanent **Talent Tree** upgrades (`+Base ATK`, `+Base HP`, `+Starting Gold`).
   - Open **Equipment Crates** and merge duplicates (`Common -> Rare -> Epic -> Legendary`) for permanent loadout stats.

---

## 3. MVP Content Roster (Exact Config Targets)

### Active Weapons, Passives & Evolutions
| Active Weapon | Behavior (Lv.1–5) | Paired Passive | Evolved Form (Lv.6) |
| :--- | :--- | :--- | :--- |
| **Kunai** | Auto-aims fast projectile at nearest enemy | **XP Scroll** (+XP Gain) | **Spirit Shuriken** (continuous rapid-fire stream) |
| **Guardian** | Spinning blades orbiting the player | **Exo-Bracer** (+Effect Duration) | **Defender** (permanent high-speed knockback ring) |
| **Forcefield** | Constant AoE damage pulse around player | **Energy Drink** (+HP Regen) | **Pressure Field** (large pulsing aura + enemy slow) |
| **Lightning Emitter** | Strikes random nearby enemies with AoE bolts | **Energy Cube** (-Weapon Cooldown) | **Supercell** (chain lightning + high crit burst) |
| **Soccer Ball** | Fast bouncing projectile ricocheting off enemies | **Sneakers** (+Move Speed) | **Quantum Ball** (splits into mini-balls on hit) |

### Enemy Archetypes (Zombie / City Roster)
| Enemy | Visual Style (Low-Poly) | Role | Behavior |
| :--- | :--- | :--- | :--- |
| **City Walker** | Green skin, tattered office/street clothes | Basic fodder | Slow direct chase, low HP |
| **Street Runner** | Lean crimson/pale hoodie zombie | Swarm rusher | Fast movement, spawns in dense packs at 1:30 & 4:30 |
| **Riot Brute** | Oversized SWAT/riot-gear zombie | Tank | High HP, knockback-resistant, drops Blue XP gems |
| **Toxic Spitter** | Glowing neon-green hazmat zombie | Ranged pressure | Stops at 35 studs, fires slow dodgeable acid orb |
| **Butcher Boss (3:00 & 6:00)** | Huge apron zombie with cleaver | Mini-Boss | Dash telegraph + radial cleave shot; drops **Lucky Supply Chest** |
| **Apex Mutant (8:00)** | Armored skyscraper-tier boss zombie | Final Boss | Locks 120-stud barricade ring, alternates charge & toxic bullet spiral |

### City Arena Layout (MVP Map)
- **Procedural / Tiled City Block (240×240 studs):** Asphalt road grid, raised cosmetic curb/sidewalk trims, streetlights, abandoned cars/barricades around the perimeter (keep center lanes wide and unobstructed for smooth kiting).
- **Destructible Supply Crates:** Spawn periodically along sidewalks; breaking them drops **Magnet**, **Burger/Meat** (+30% HP), **Airstrike Bomb** (clears normal zombies), or **Gold Coins**.

---

## 4. Monetization Blueprint (High-ROI Roblox Economy)

Design philosophy: **Pay to Accelerate & Recover, Never Hard Paywall.** Keep core consumables cheap (49–149 Robux) to maximize impulse conversions.

### Developer Products (Repeatable Consumables — Primary Revenue)
| Product | Price (Robux) | Trigger / Hook |
| :--- | :---: | :--- |
| **Revive + Screen Nuke** | 49 | Prompted on death with a 10s countdown; respawns player at 100% HP and wipes nearby mobs. *(Expected #1 earner)* |
| **Reroll Upgrade Cards** | 25 | Button on Level-Up modal to roll 3 fresh cards (helps hit Evolutions). |
| **Instant Full Heal + Magnet** | 39 | Emergency HUD button during boss fights. |
| **Server 2x Luck / 2x Gold (15m)** | 99 | Lobby broadcast event; drives social spending & Engagement Payouts. |
| **Gem Packs (Small / Med / Mega)** | 99 / 299 / 799 | Premium currency for Lobby Equipment Crates & cosmetics. |

### Gamepasses (One-Time Permanent Passes)
| Gamepass | Price (Robux) | Benefit |
| :--- | :---: | :--- |
| **2x Game Speed** | 199 | Toggleable 2x arena speed for faster farming (solo runs). |
| **+1 Upgrade Choice (VIP)** | 249 | Draft from **4 cards** instead of 3 on every level-up + VIP chat tag. |
| **Auto-Magnet** | 149 | +100% permanent XP pickup radius + periodic map-wide gem pull. |
| **2x Gold & XP** | 299 | Doubles post-run Gold and account XP rewards. |
| **Starter S-Grade Weapon** | 399 | Unlocks a flashy starter weapon skin/stat tier immediately. |

### Lobby Retention & Compliance Hooks
- **AFK Patrol Earnings:** Accrues Gold offline (up to 12 hours), giving players a reason to log in daily.
- **Equipment Crates (Gacha):** Spend earned Gold or purchased Gems to roll gear tiers. **Compliance:** Always display exact drop-rate percentages on the crate UI to comply with Roblox regional policies.
- **Co-op & Engagement Payouts:** Party bonus (`+15% Gold per teammate`) encourages friend invites and longer sessions.

---

## 5. Technical Architecture for Agents (Roblox Luau / Rojo)

### Non-Negotiable Performance Rules
> [!IMPORTANT]
> **DO NOT use `Humanoid` instances for enemies.** Standard Roblox Humanoids lag servers past ~50 NPCs.

1. **Data-Only Server Enemies:** Store active enemies in a flat Luau array (`{ id, typeId, x, z, hp, maxHp, speed, radius }`). Update positions on `RunService.Heartbeat` using 2D `(x, z)` vector math + lightweight spatial grid separation.
2. **Client-Side Visual Pooling + `BulkMoveTo`:** Pre-allocate 300–500 anchored, `CanCollide = false`, `CanQuery = false` enemy models in `ReplicatedStorage` / client pool. Replicate compact enemy snapshots (or deltas) at 15–20 Hz via `UnreliableRemoteEvent` and render smoothly every `RenderStepped` with client interpolation + `workspace:BulkMoveTo()`.
3. **No `.Touched` Projectiles:** Compute all weapon hits server-side using fast distance/radius/segment checks against the spatial grid. Send lightweight VFX triggers (`weaponId, origin, targetPos, damage`) to clients to draw projectiles, slashes, and floating damage numbers.
4. **Client-Predicted XP Gems:** Server tracks gem drop positions and awards XP when player distance <= `PickupRadius`; client handles the smooth magnet-lerp animation.
5. **Data Persistence:** Use a robust `DataStoreService` wrapper (e.g., session-locked profile pattern / `ProfileStore`) with `pcall` retries and auto-save on `PlayerRemoving` + `BindToClose`.

### Project File Structure (Rojo)
Include a root `default.project.json` mapping each service cleanly so `rojo serve` and `rojo build -o metro-survivors.rbxlx` work out of the box:

```text
metro-survivors/
├── default.project.json            -- Rojo project tree mapping src/ -> Roblox Services
├── README.md                       -- Rojo sync/build instructions & Studio setup
└── src/
    ├── ReplicatedStorage/
    │   ├── Config/
    │   │   ├── WeaponsConfig.luau      -- Stats Lv.1-5, Evo recipes, cooldowns
    │   │   ├── PassivesConfig.luau     -- Stat modifiers & paired weapon IDs
    │   │   ├── EnemiesConfig.luau      -- Zombie HP, speed, damage, XP drop, color/scale
    │   │   ├── WavesConfig.luau        -- 8-minute timeline, swarms, bosses
    │   │   └── ShopConfig.luau         -- DevProduct IDs, Gamepass IDs, crate odds
    │   ├── Shared/
    │   │   ├── SpatialGrid.luau        -- Fast 2D cell partitioning for hit/separation
    │   │   └── Types.luau              -- Luau type definitions
    │   └── Remotes/                    -- Created/referenced RemoteEvents & Functions
    ├── ServerScriptService/
    │   ├── Main.server.luau            -- Bootstrapper (builds city arena + starts managers)
    │   ├── MapBuilder.luau             -- Programmatically builds City Block & Safe-Zone Lobby
    │   ├── DataManager.luau            -- DataStore save/load (Gold, Talents, Gear)
    │   ├── RunManager.luau             -- Match state, Wave Director, Boss spawns
    │   ├── EnemyManager.luau           -- Data-only zombie AI, spawning, pooling IDs
    │   ├── CombatManager.luau          -- Auto-weapon timers, hit math, Evolutions
    │   ├── GemManager.luau             -- XP drops, supply crates, level-up card rolling
    │   └── MonetizationManager.luau    -- MarketplaceService.ProcessReceipt & Passes
    ├── StarterPlayer/
    │   └── StarterPlayerScripts/
    │       ├── CameraController.client.luau -- Angled top-down tracking camera
    │       ├── EnemyRenderer.client.luau    -- Zombie model pool + BulkMoveTo + interpolation
    │       ├── VFXController.client.luau    -- Projectiles, auras, damage popups, sounds
    │       └── GemRenderer.client.luau      -- Pooled XP gems + magnet lerp visuals
    └── StarterGui/
        ├── HUDController.client.luau    -- XP bar, timer, HP bar, equipped icons
        ├── LevelUpUI.client.luau        -- 3-card (or 4-card VIP) modal + Reroll
        ├── ReviveModal.client.luau      -- 10s death countdown + Revive prompt
        └── LobbyShopUI.client.luau      -- Talents, Gear Crates, Gamepass store
```

#### Required `default.project.json` Structure
```json
{
  "name": "metro-survivors",
  "tree": {
    "$className": "DataModel",
    "ReplicatedStorage": {
      "$path": "src/ReplicatedStorage"
    },
    "ServerScriptService": {
      "$path": "src/ServerScriptService"
    },
    "StarterPlayer": {
      "StarterPlayerScripts": {
        "$path": "src/StarterPlayer/StarterPlayerScripts"
      }
    },
    "StarterGui": {
      "$path": "src/StarterGui"
    }
  }
}
```

### Core Remote Contract
- `EnemySnapshot` (`UnreliableRemoteEvent`, Server -> Client): Packed buffer/table of `{id, typeId, x, z, hpRatio}`.
- `CombatVFX` (`UnreliableRemoteEvent`, Server -> Client): `{kind, origin, target, radius, damage, isCrit}`.
- `GemEvents` (`RemoteEvent`, Server -> Client): Spawn/collect batches `{gemId, x, z, tier}`.
- `LevelUpOffer` (`RemoteEvent`, Server -> Client): `{choices = {card1, card2, card3}, canReroll}`.
- `PickUpgrade` (`RemoteEvent`, Client -> Server): `{choiceIndex}`.
- `RunStateChanged` (`RemoteEvent`, Server -> Client): `{state = "Lobby"|"Playing"|"Boss"|"Victory"|"Defeat", timer, stats}`.
- `RequestAction` (`RemoteFunction`, Client -> Server): Lobby actions (`"StartRun"`, `"BuyTalent"`, `"OpenCrate"`, `"EquipGear"`).

---

## 6. Phased Agent Build Roadmap & Acceptance Criteria

### Phase 1 — Core Engine & Lag-Free Horde
- **Tasks:** Build `CameraController`, `SpatialGrid`, `EnemyManager` (data-only), `EnemyRenderer` (pool + `BulkMoveTo`), and basic `RunManager` wave timer.
- **Done When:** 250+ enemies chase the player smoothly at 60 FPS with zero `Humanoid` instances and zero server lag spikes.

### Phase 2 — Combat, XP Gems & Evolutions
- **Tasks:** Implement `WeaponsConfig`, `PassivesConfig`, `CombatManager` (all 5 MVP weapons + 5 evolutions), `GemManager`, `VFXController`, and `LevelUpUI`.
- **Done When:** Auto-weapons kill mobs, XP gems drop and magnetize, leveling up shows 3 valid cards, and maxing a weapon + paired passive evolves it cleanly.

### Phase 3 — Full 8-Minute Run, Bosses & Lobby Persistence
- **Tasks:** Implement `WavesConfig` (swarms, Mini-Boss Lucky Chest, Final Boss ring), `DataManager`, and Lobby Talent + Gear Crate loop.
- **Done When:** A player can start from the Lobby, complete or fail an 8-minute run, keep earned Gold across rejoins, and upgrade permanent stats.

### Phase 4 — Monetization & Polish
- **Tasks:** Wire `MonetizationManager` (`ProcessReceipt` for Revive + Nuke, Reroll, Heal/Magnet, Gem Packs; `UserOwnsGamePassAsync` for 2x Speed, VIP +1 Card, Auto-Magnet, 2x Gold), add floating damage numbers, hit flashes, and basic SFX.
- **Done When:** Every store button triggers the proper `MarketplaceService` prompt (with placeholder IDs centralized in `ShopConfig.luau`) and grants rewards idempotently without double-granting.

---

## 7. Copy-Paste Agent Handoff Prompt

Use this prompt to kick off implementation immediately with any coding agent or team of agents:

```text
Build a complete Rojo Luau project (`default.project.json` + `src/`) implementing the Zombie/City Survivor.io-style horde survival game specified in `survivor_roblox_agent_plan.md`.

Rules:
1. Follow the exact Rojo folder structure, `default.project.json`, and Remote contract in Section 5.
2. NEVER use Roblox Humanoids for zombies—use data-only server tables with `SpatialGrid` and client-side pooled low-poly zombie `Model`/`MeshPart` visuals updated via `workspace:BulkMoveTo()`.
3. Generate the City Block arena, Safe-Zone Lobby, destructible supply crates, and stylized low-poly zombie models programmatically (`MapBuilder.luau` / `EnemyRenderer.client.luau`) so the game is 100% playable immediately upon `rojo serve` or `rojo build` with zero missing external assets.
4. Put all tunable numbers, weapon/evolution recipes, zombie waves, and placeholder MarketplaceService product/gamepass IDs inside `ReplicatedStorage/Config/`.
5. Build in order from Phase 1 to Phase 4, keeping every module strictly typed (`--!strict`) and self-contained.
```
