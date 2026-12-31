# IDEA-009 — Unique Zombie Unit Abilities

**I'm a Monster · Stage 0 of 7 · Technical audit and reconciliation**

**Decision: READY FOR STAGE 1 WITH NON-BLOCKING RISKS.** The approved design is the target. Current behavior below is based on the checked-out source. All proposed changes, test cases and asset work are future work. Stage 1 requires explicit owner approval.

## 1. Executive summary

Mission 1 already has a shared zombie body, a per-mission build, a single order dispatcher, a personal weapon cycle, a resident-owned infection transaction and a pausable simulation. Extend those owners. A small definition catalog and per-unit execution state are sufficient for Stage 1. Keep the three unique abilities outside the five optional racial actives, the mandatory Infection action and the ten assignable slots.

Three findings determine the sequence of work.

- **Orders and combat.** The current order preparation cancels a Runner jump and releases contact. A grab must survive the same input. Stage 1 needs a deferred command at the existing order boundary, plus explicit ownership of movement and attacks. Buildings and defenders can move or engage actors independently of the zombie's pursuit loop.
- **Defense.** Shield Block, Dodge and enhanced bodyguard blocking are future human abilities. Stage 3 can proceed with the current combat rules. Test the grab cancellation path with simulated defense outcomes and connect the human abilities when they become available.
- **Death.** The zombie stays in the scene after death. Its order is erased and its visual stops processing. Capture the effective order before teardown, retain the body, and restore it in place. The normal conversion path would create a new unit, roll a form and risk crediting a resident twice.

The existing attack-move scenario failed the same assertion twice on the clean baseline. The other 11 scenarios passed, including the guard and building checks. Both startup checks completed. Establish the cause of the attack-move failure before accepting changes to that path. No design decision prevents an isolated framework with disabled-by-default definitions and deterministic test fixtures.

## 2. Repository baseline and evidence

| Item | Observed |
|---|---|
| Root and working directory | `D:\My programs\my_game\i-m-a-monster` |
| Branch and revision | `main`, `f58b794d9b7ac0d9d074aa8d3be32adf87db209f`, “Add interior design and validation for the weaver workshop” |
| Initial state | `git status --short` empty. No branch or gameplay changes. |
| Runtime | Windows, PowerShell 7, Godot 4.7.2 stable official `ed1daf0bf`. [project.godot](../project.godot) declares 4.7, Forward Plus, Windows D3D12, 1280 × 720, canvas_items/expand, RaceCursor and AudioManager autoloads. |
| Mission | [main.gd](../scripts/main.gd#L1133) loads the catalog scene and configures progression before entry. [Mission 1](../scenes/village_simulation_map.tscn#L129) enables mission balance, Infection, manual victory finish, ordinary sprites and directional vision. [test_map.gd](../scripts/test_map.gd) is the shared mission controller. The separate graybox map is outside scope. |
| Validation | [run_validation.ps1](../tools/run_validation.ps1) launches individual SceneTree scripts, honors fixed-FPS headers and captures engine and process logs. Runs used separate temporary Windows application-data and user-profile roots, test-specific paths and existing imported resources. No player profile was used as a fixture. |

**Reviewed** [project index](README.md), [GDD](game_design.md), [TDD](technical_design.md), [combat](combat_implementation.md), [metaprogression](metaprogression.md), [implementation](metaprogression_implementation.md), [Infection development](infection_development.md), [racial abilities](racial_abilities.md), [village](village_simulation.md), [buildings](interactive_buildings.md), [civilian weapons](civilian_armament.md), [guard AI](guard_ai_design.md), [priest AI](priest_ai_design.md), [interface](interface.md), [character visuals](character_visuals.md), [art rules](asset_guidelines.md) and [audio](audio_design.md). References below are relative to this document. The supplied Stage 0 brief governs IDEA-009.

**Reconciliation.** All seven historical script names in the brief exist. The active Infection implementation is the completed 5.5 path, including the category wallet and mutation hints. The three-charge start in [village_simulation.md](village_simulation.md#L16) describes the default. [zombie_infection.gd](../scripts/zombie_infection.gd#L18) and the [racial specification](racial_abilities.md#L61) allow 3–8 and 10–5 seconds through mutations. The GDD's early collision description at [line 79](game_design.md#L79) describes waiting for a busy victim. The later [combat rules](game_design.md#L461) and actual encounter list allow multiple attackers. The [historical 31/31 attack-move result](metaprogression_implementation.md#L58) differs from this run. These distinctions matter for ability eligibility and regression baselines.

## 3. Existing system inventory

Paths in this table are under `scripts/` unless prefixed otherwise. Links identify the relevant entry points.

| System | Existing files and components | Current behavior | Reuse potential | Required changes |
|---|---|---|---|---|
| Race and forms | [mission_catalog.gd](../scripts/mission_catalog.gd#L13), [zombie_progression.gd](../scripts/zombie_progression.gd#L328), [mission_one_unit_balance.gd](../scripts/mission_one_unit_balance.gd#L14) | One playable race. Catalog `zombie` maps to runtime empty string. `brute`, `carrier`, `hound` identify Brute, Carrier, Runner. Four ordinary appearances share stats. Conversion reserves 10%, 6%, 8% respectively, unowned shares fall back to Basic. | Keep form roll, balance and appearance selection. | Normalize the Basic key at the catalog boundary. Test the separate legacy `is_brute` flag. |
| Development host | [main.gd](../scripts/main.gd#L1068), [development_categories.gd](../scripts/development_categories.gd#L27), [zombie_development.gd](../scripts/zombie_development.gd#L48) | First Virus opens development, with developer preview. Ordered definitions and supplied spaces create two tabs. Shared input flag enables all buttons together. | Reuse host, scroll, draft, sidebars and confirmation. | Add a per-category access predicate and third content mapping. Guard selection and writes independently. |
| Canvas and investment | [development_space.gd](../scripts/development_space.gd#L46), [zombie_infection_space.gd](../scripts/zombie_infection_space.gd#L146), [zombie_development_tree.gd](../scripts/zombie_development_tree.gd#L271) | One transform per space, keyboard pan, 55–250% zoom in 15-point steps. Infection has one core, one counter and mutation-specific layout. Main tree uses paid ranks, roots and fog. | Share navigation, hold integration and drawing primitives. | Four cores on one bounded canvas. Separate threshold reveal from ranked perks. |
| Profile and economy | [zombie_progression.gd](../scripts/zombie_progression.gd#L168), [Draft](../scripts/zombie_progression.gd#L489) | ConfigFile v3, v1/v2 readers, actual prices in `paid`, shared `virus`, slots, history, archive and nested Infection investment. Revisioned deep-copy edits and save-before-publish. | Extend existing schema, validation and refund transaction. | Per-form totals, access invariants, aggregate overflow checks and cascade. |
| Mission build | [zombie_mission_build.gd](../scripts/zombie_mission_build.gd#L33), [test_map.gd](../scripts/test_map.gd#L102) | Copies paid and slots, derives Infection effects, builds limited-use actives. `prepare_zombie` applies form then permanent bonuses before entry. Developer placement [uses a separate path](../scripts/test_map.gd#L569). | One mission snapshot, shared form initialization. | Resolve unique abilities once and attach on all spawn paths, including developer placement. |
| World ownership | [zombie.tscn](../scenes/zombie.tscn), [zombie.gd](../scripts/zombie.gd#L144), [test_map.gd](../scripts/test_map.gd#L1194) | CharacterBody2D in `player_units`. Mission ancestry, liveness and deletion checks define the army. Command eligibility further excludes interior and exit-clearance units. | Existing groups, instance IDs, scene signals and HUD. | Separate living, commandable and pending states. Keep identity on revival. |
| Orders | [test_map.gd](../scripts/test_map.gd#L1217), [zombie_horde_commands.gd](../scripts/zombie_horde_commands.gd#L36), [group_placement.gd](../scripts/group_placement.gd#L61) | Area move, attack, attack-move, individual slots, hold fallback, one retry and nearest-N assault. Current global order can outlive individual arrival. | Keep allocation, selection and cancellation rules. | Defer per-unit execution, validate saved intent and invalidate stale retries. |
| AI and movement | [zombie.gd](../scripts/zombie.gd#L769), [attack_move.gd](../scripts/attack_move.gd#L56), [local_melee_route.gd](../scripts/local_melee_route.gd#L59), [combat_movement.gd](../scripts/combat_movement.gd#L31) | Priority targets, local diversions and autonomous aggro feed pursuit. Local approach, navigation avoidance, crowd yield and Runner jump use distinct motion paths. | Reuse target choice, route recovery and physical sweeps. | One active maneuver owns motion, with guards on callbacks and alternative entry points. |
| Buildings | [interactive_building.gd](../scripts/interactive_building.gd#L275), [building_interior.gd](../scripts/building_interior.gd#L151) | Building owns assaults, crossing, indoor target selection, movement and exit. It prunes dead occupants and can stop processing. | Reuse room membership, clearance, contact and battle transitions. | Integrate maneuver and restraint in the building loop, explicitly restore occupancy. |
| Weapon and damage | [attack_cycle.gd](../scripts/attack_cycle.gd#L43), [zombie.gd](../scripts/zombie.gd#L275), [defender_projectile.gd](../scripts/defender_projectile.gd#L79) | Physics timer commits weapon timing before impact. Melee and projectile damage converge on zombie damage reduction. Corpse Fury drains HP directly. | Extend existing damage totals and contact validation. | Separate bite schedule from weapon clock. Add passive percentages once. |
| Human combat and infection | [villager.gd](../scripts/villager.gd#L1470), [zombie_infection.gd](../scripts/zombie_infection.gd#L24), [priest_ai.gd](../scripts/priest_ai.gd#L90) | Multiple attackers, one infection source, conversion before resident replacement. Manual Infection targets peasants and artisans. Priest can suppress a hidden infection. | Reuse combat infection, resident lifecycle and role behavior. | Add contact ownership and one bite resolution per attempt. Preserve all source restrictions. |
| Death and rewards | [zombie.gd](../scripts/zombie.gd#L480), [test_map.gd](../scripts/test_map.gd#L1035), [village_alert.gd](../scripts/village_alert.gd#L267) | Dead zombie loses group and collision. Resident IDs drive statistics. Alert corpse records concern dead residents. | Keep original zombie, normal death and resident accounting. | Add a death snapshot, timed revival and explicit restoration. |
| Presentation | [ordinary_zombie_visual.gd](../scripts/ordinary_zombie_visual.gd#L65), [perk_tooltip.gd](../scripts/perk_tooltip.gd#L56), [audio/audio_manager.gd](../scripts/audio/audio_manager.gd#L191) | Physics-driven sprites, shared tooltip dictionaries, spatial playback and voice limits. | Reuse visual, audio and UI infrastructure. | Add outcome-driven paired clips, eye masking, rise playback and a single-state hint adapter. |

## 4. Requirements traceability

Status describes the current implementation against the approved target. Section numbers refer to the supplied brief. Proposed interpretations are identified in §12.

| Requirement | Status | Evidence and gap |
|---|---|---|
| §4.1 Racial progression, shared eligibility for every instance | Supported with minor extension | [Build](../scripts/zombie_mission_build.gd#L96) already initializes forms. Attach a per-form definition list in both spawn paths. |
| §§4.1–4.2 Single unlock, independent passives, one automatic action, no charges, slots, ranks or cooldowns | Requires new functionality | [Existing actives](../scripts/zombie_mission_build.gd#L49) model manual casts. [Runner](../scripts/zombie.gd#L930) has specific jump state. Neither owns a general unique-ability lifecycle. |
| §§4.3–4.5 Ordered target, autonomous fallback and original mechanics | Supported with minor extension | [Priority attack](../scripts/zombie.gd#L1545) and [attack-move](../scripts/attack_move.gd#L99) already choose targets. Preserve those decisions and innate attacks. |
| §4.3 Accept new orders during a maneuver | Conflicts with existing implementation | [Preparation](../scripts/zombie.gd#L629) cancels pounce, releases contact and clears priorities immediately. |
| §4.4 Tactical pause | Already supported | [Mission pause](../scripts/test_map.gd#L445) pauses world, timers and simulation audio. Camera and HUD remain interactive. New callbacks must inherit the same pause contract. |
| §§5.1–5.3 Third category, visible lock and four independent cores | Requires new functionality | [Category selection](../scripts/development_categories.gd#L73) only checks global input and content. [Host](../scripts/zombie_development.gd#L421) assumes two spaces. |
| §§5.3–5.4 Hold acceleration, shared wallet, Apply, camera | Supported with minor extension | [Hold](../scripts/zombie_infection_space.gd#L183), [investment](../scripts/zombie_progression.gd#L538) and [Apply](../scripts/zombie_progression.gd#L367) supply the primitives. |
| §§5.4–6 Fixed order, cumulative thresholds, hidden details and dead-tree growth | Requires new functionality | [Mutation nodes](../scripts/zombie_infection_space.gd#L99) are ranked and [main nodes](../scripts/zombie_development_tree.gd#L284) have a separate reveal mechanism. |
| §§5.6–5.8 Full refund, main cascade and profile compatibility | Conflicts with existing implementation | [Reset dispatch](../scripts/zombie_progression.gd#L566) only knows main and racial. [Snapshot](../scripts/zombie_mission_build.gd#L33) drops category data after resolving Infection. |
| §§7.2–7.5 One approach roll, physical grab, fixed lunge | Requires new functionality | [Pounce](../scripts/zombie.gd#L967) has a fixed trajectory but permits ordinary reach at landing, excludes interiors and uses a different rearm rule. |
| §§7.3, 7.7, 7.10 Boundary jitter, already-inside acquisition, existing infection source and weapon timing | Requires design clarification | [Encounter](../scripts/villager.gd#L1564) and [weapon cycle](../scripts/attack_cycle.gd#L88) expose the relevant state. See §12. |
| §§7.5–7.8 Exclusive grip, three independent attempts, directional restraint and counterplay | Requires new functionality | [Human action loop](../scripts/villager.gd#L625) permits movement and counterattacks. [Combat infection](../scripts/villager.gd#L1470) already handles eligible hits. |
| §7.9 Shield Block, Dodge and enhanced bodyguard block | Supported with minor extension | Add a contact check for future defense outcomes. [Shield interception](../tests/guard_variant_behavior_validation.gd#L69) covers target choice. [Priest guard](../scripts/priest_guard.gd#L90) has its own AI. The three defensive abilities are outside the current implementation scope. |
| §§7.10–7.11 Interruption and synchronized feedback | Requires new functionality | [Knockback](../scripts/villager.gd#L1466) is immediate movement. [Visual clips](../assets/sprites/characters/ordinary_zombie/frames.gd#L9) lack paired actions. |
| §§8.1–8.4 Distance-only living Basic count, cap and interval | Requires new functionality | [Nearby allies](../scripts/zombie.gd#L1324) filters by interior and truncates broad-phase results. [UnitVision](../scripts/unit_vision.gd#L5) supplies the radius. |
| §§8.5–8.6 Additive damage, resistance and direct cost exclusion | Supported with minor extension | [Effective damage](../scripts/zombie.gd#L275), [damage intake](../scripts/zombie.gd#L432) and [HP cost](../scripts/zombie.gd#L1139) are separate. |
| §8.7 Only red eyes | Requires new functionality | [Ordinary sprite](../scripts/ordinary_zombie_visual.gd#L55) has no identified eye mask or per-instance intensity. |
| §§9.1–9.4 One roll per death, inert body, reliable delay | Supported with minor extension | [Death](../scripts/zombie.gd#L480) retains the node and removes live membership. A pausable schedule and cleanup protection are missing. |
| §§9.5–9.7 Restore same unit, permanent upgrades, clear temporary effects and resume order | Conflicts with existing implementation | [Death teardown](../scripts/zombie.gd#L480) discards orders, disables navigation and leaves some temporary timers intact. [Building cleanup](../scripts/interactive_building.gd#L294) removes room membership. |
| §§9.5, 9.7, 9.10 Obstructed location, hidden target and rise timing | Requires design clarification | [Command targets](../scripts/test_map.gd#L1217) and [death clip](../scripts/ordinary_zombie_visual.gd#L147) give partial policy. See §12. |
| §§9.8–9.9 Rewards, no automatic defeat and normal victory | Already supported | [Resident accounting](../scripts/test_map.gd#L1035) and [mission progress](../scripts/test_map.gd#L1155) have no army-loss defeat branch. Preserve these paths. |
| §10 Localized single-state cards and locked secrecy | Supported with minor extension | [Tooltip](../scripts/perk_tooltip.gd#L79) supports optional ranks. [Zombie hints](../scripts/zombie_perk_hints.gd#L78) need a separate adapter and locked-state guard. |

## 5. Proposed architecture

### 5.1 Ownership and execution

Use data definitions for eligibility and parameters, and focused behavior for each ability. Keep the existing unit scene and its physics loop. A shared definition is immutable throughout a mission. Mutable state belongs to one unit or, for exclusive restraint, to the affected human. The mission only owns shared data and work that must outlive a living actor.

| Responsibility | Decision | Integration and justification |
|---|---|---|
| Ability definitions | Small new component | Proposed `scripts/zombie_unit_abilities.gd` holds stable IDs, form, kind, threshold, parameters and presentation keys. Keep UI textures out of the simulation path. A separate catalog avoids rank, cost and slot assumptions in `NODES`. |
| Form eligibility | Extend | Use `PROGRESSION.FORMS`, the catalog mapping and `zombie_form`. Check Basic with empty form and false `is_brute`. Use the same predicate for initialization and nearby counts. |
| Unlock resolution | Extend | One pure function resolves ordered threshold crossings from a validated draft or saved profile. `ZombieMissionBuild` freezes the result per form. No active-unit purchases or repeated profile queries. |
| Passive handling | Extend | Run periodic and event passives independently of the active action. Subscribe through direct calls in the existing damage, death and physics paths. No per-frame loop over all definitions. |
| Event activation | Extend | Check death once at the guarded transition. Invoke contact and displacement hooks at the actual event. No global signal bus. |
| Conditional activation | Extend | Evaluate the selected target on a valid approach and the ally count on its own simulation schedule. Do not select another opponent for an ability. |
| Probability | Small new seam | Inject a unit or mission random source with a scripted test sequence. Use uniform draws in [0, 1) and strict less-than. Isolate new draws from form, AI, ordinary hit and cosmetic randomness. The existing combat infection resolver must accept a supplied draw without also calling `randf()`. |
| Active execution and exclusivity | Small new component | Proposed `scripts/unit_ability_runtime.gd` stores at most one active action, its phase, target, elapsed time and cleanup. An empty action is idle. No priority list, global lock or cooldown. An action can reserve motion and ordinary attacks without suspending passives. |
| Interruption | Extend | One idempotent finish path for completion, failed contact, death, conversion, control effects and teardown. Validate participant identity and life generation before continuing after synchronous callbacks. |
| Orders | Extend | Retain one pending assignment at the normal unit order boundary. Keep group allocation and input in `zombie_horde_commands.gd` and `test_map.gd`. |
| Combat and movement | Extend | Reuse `AttackCycle.in_reach`, contact membership, physical collision, damage and infection. Add a target-owned grip and a temporary motion override. Keep the Runner jump intact. |
| Presentation | Extend | Publish action phase and resolved outcome to existing visual and audio owners. The simulation owns impact timing. No gameplay decisions from sprite frames or audio callbacks. |
| Pause | Reuse unchanged | Inherited pausable world and physics deltas. Exclude gameplay work from always-processing HUD, camera and audio nodes. |
| Resurrection | Extend | Use a mission-owned pending record per successful death, with existing body, life generation, order snapshot and remaining delay. A small collection is justified by the need to survive ordinary corpse cleanup. It is not a living-unit registry. |

No broad architectural replacement is required. Add form entries and action handlers only when their designs arrive. Keep the current Brute knockback and splash, Carrier infection profile, Runner pounce, racial effects, regeneration and human attack clocks. Stage 1 should expose a single action ownership check that can also recognize an innate maneuver. Leave the existing Runner logic in place and verify its current behavior before extending that integration.

### 5.2 Event flow and ownership boundaries

```text
saved profile → shared draft → validated Apply → mission snapshot by form
                                         ↓
                    spawn / conversion / developer placement
                                         ↓
                     unit eligibility + local runtime state
                                         ↓
           pausable physics → passives → active action OR normal behavior
                              ↓                  ↓
                       damage / death      contact → bite → resident resolution
                              ↓                  ↓
                    pending revival       release → deferred order or normal AI
                              ↓
                  same body → validated order → normal simulation
```

At the start of a physics step, handle living-unit timers, direct health expenditure and death before advancing an action. Passives must run even when a building owns locomotion. A dead unit cannot advance an action. Each movement owner must honor the same reservation, including `velocity_computed`, local approach, crowd push, defender-initiated encounters and building movement. Consume at most one motion step per actor per physics tick. When a callback kills or converts a participant, stop processing that pair immediately.

Tactical pause currently accepts player input. [The racial queue](../scripts/zombie_mission_build.gd#L154) reserves uses and executes on unpause. Manual Infection can start a paused timer. Unique abilities must not roll or advance on command receipt, including the zero-delta priority-attack call. Resume the existing world clock after the racial queue. A deferred order can change during pause without changing a locked target or animation frame.

### 5.3 Player orders and deferred execution

[Mission input](../scripts/test_map.gd#L681) sends confirmed commands to all available horde units. The army roster includes living indoor units. Selection and command eligibility are distinct. A move has a destination and tactical continuation flag. Attack-move adds a diversion with a leash, origin, ignored opponents and elapsed pursuit. An attack has a rotated priority list. An assault selects a subset by distance to the entrance. A failed movement can schedule a pausable retry. Cancel first clears command preparation, then cancels the shared order. Confirmed assaults have separate ownership.

Intercept assignments before `_prepare_for_player_order`, including hold, building order and the attack-move redirect fast path. For a busy unit, store the already assigned payload and current order revision. Copy the ordered target list and preserve its first choice. Use weak references or validated instance IDs for targets and buildings. Keep the unit eligible for ordinary command allocation while busy. Other actors execute immediately. Prevent an old `follows_horde_order` flag from defeating cancellation of a pending assignment. Invalidate old retries on replacement, death and revival. Retain the existing restrictions on interior units and exit clearance.

**Proposed policy.** The newest effective assignment supersedes an older pending one, consistent with ordinary replacement. Cancel clears a pending global order without interrupting the maneuver. Preserve a confirmed assault under global cancellation. Revalidate at release and execute through the original entry point once. If no new command exists, resume the interrupted order, respecting attack-move pursuit limits and the original target list. A plain move never gives an ability permission to start a chase. On death, capture the pending assignment if present, otherwise the currently active player intent. A completed move, incidental aggro, temporary detour and exit-clearance waypoint are not player intent.

The [aggro exit callback](../scripts/zombie.gd#L755) can clear the current target while a lunge is in flight. Keep a separate validated reference to the original opponent for that action. The [building exit callback](../scripts/test_map.gd#L1139) connects once to movement completion and can inherit an order later. Invalidate this callback on death and restore the correct clearance state before accepting new orders. A retry or late completion from the previous life must never redirect a revived zombie.

## 6. Unit Development, persistence and migration

### 6.1 Approved configuration

Use a third category, proposed key `unit_development`, displayed as **Unit Development** with a Russian title such as «Развитие юнитов» pending copy approval. Retain the existing main and racial tabs. Within the development screen the third tab is visible and locked until any of `BRUTE`, `CARRIER` or `HOUND` has a paid level. Reveal history, developer preview, initial Virus and temporary unit presence do not establish ownership. Access follows the current draft. The mission uses the applied build.

| Form | Planned | Visual profile | Stage 2 handling |
|---|---:|---|---|
| Basic Zombie | 3 | Twisted roots and branches of a classic dead tree | Available when the category opens. Complete economy and reveal path. |
| Brute | 4 | Massive trunk, thick roots, heavy branches | Independent core and ownership gate. |
| Carrier | 2 | Infected growths and deformed branches | Independent core and ownership gate. |
| Runner | 4 | Thin tall trunk and elongated sharp branches | Independent core and ownership gate. |

The canvas must accommodate all 13 planned positions. Only the following three definitions are approved for implementation. Other forms have no approved thresholds or total costs. **Proposed interim policy** for an owned future form is to show its core and planned count, mark its cost unavailable and disable spending until its configuration is approved. A zero-cost unlock or a guessed price would change the design.

| Order | ID | English | Russian | Kind | Cumulative Virus |
|---:|---|---|---|---|---:|
| 1 | IDEA-009 / 1.1 | Hungry Grasp | Голодная хватка | Autonomous active | 50 |
| 2 | IDEA-009 / 1.3 | Horde Fury | Ярость орды | Conditional passive | 100 |
| 3 | IDEA-009 / 1.2 | Death Is Not the End | Смерть — не конец | Event-driven passive | 150 |

The Basic cap is 150 Virus. Each additional 50 automatically reveals one fully functional ability. Display investment, cap, planned count and cumulative thresholds. Until a crossing, omit the title, icon, description, type, statistics, conditions and effects from rendered nodes, tooltips, focus labels and other player-facing data. A reset must clear a currently open hint and any reveal animation. Do not use the main tree's persistent `revealed` list for this category.

### 6.2 UI and transaction design

[Category setup](../scripts/development_categories.gd#L27) skips definitions without content. Register the locked space at setup. Combine global input enablement with per-tab access so closing a modal cannot re-enable a locked tab. On loss of access, cancel interaction and select main. Keep each tab's view within the session. Reset views on opening development. Extend the existing two-space refresh and cancellation branches at [zombie_development.gd:283](../scripts/zombie_development.gd#L283) and [line 421](../scripts/zombie_development.gd#L421).

Extract the existing hold calculation for reuse. A left click spends one immediately. Continuous investment integrates 10, 25, 50 and 100 Virus per second from 0.3, 2, 4 and 6 seconds respectively. Use the same elapsed-time integration across frame boundaries. Bind one held core to its selected form. Recheck access, draft revision, visibility, navigation, modal state, drag and reset on every request. Stop on release, cancellation, focus loss, tab change, cap, empty balance or invalidation. One shared `DevelopmentSpace` should frame all four trees through `content_bounds`. Retain the current overlay, zoom and pan logic.

Share the acceptance arithmetic with `Draft.invest_infection`. Accept the minimum of positive integer request, wallet and remaining capacity. Report every crossed threshold in ascending order, including a large frame that crosses several. Keep the existing Infection rank adapter. Unit thresholds give a boolean per ability. The two-second reset hold, discard dialog, Apply and save errors stay in the host.

### 6.3 Profile compatibility and refunds

**Recommendation.** Keep the existing ConfigFile envelope and use v4 on the first successful future write. The reader accepts v1–v4. A v3 extension is technically readable because unknown category dictionaries are accepted, but older clients could ignore the investment and erase it on full reset. A version bump makes that incompatibility visible. An older client can still explicitly replace an unreadable save through full reset. Document downgrade behavior and test it on disposable copies.

Proposed authoritative field `categories.unit_development.invested_by_form` contains integer totals keyed by `zombie`, `brute`, `carrier` and `hound`. Use explicit zero defaults. Derive unlocked IDs from totals and eligibility. Reject malformed, negative, non-integer, unknown-form and inaccessible positive entries without silently zeroing them. Validate investment against the approved configuration. For later balance changes, preserve existing totals and permit full refund pending a separate migration policy.

1. Keep v1's `first_victory` conversion and v1/v2 reveal reconstruction. Preserve v3's backfill of newly available main branches. Validate legacy fields before adding missing unit totals. Preserve the actual paid prices, slots, archive, all reveal flags, Infection investment and unrelated categories. Loading alone must not spend, refund or unlock anything.
2. Validate every refund against signed 64-bit headroom using checked subtraction before addition. Current `_valid` protects wallet plus Infection only. Include all unit totals and refundable paid costs in headroom checks, including developer grants and conversion credit. For a legacy profile too large to refund safely, preserve data and surface an error rather than wrapping or silently clamping.
3. Reset Unit Development once in the draft. Sum and clear all four totals in the same transaction, credit the exact sum, recompute visibility and preserve main and racial data. Repeating the operation yields zero. For main reset, refund all paid prices and the entire unit category once, clear affected slots, preserve the first-Virus gate and Infection, then refresh access. The existing full-profile reset is a separate destructive operation.
4. Individual main refunds also cascade through dependencies. A final form refund can leave inaccessible investments. The recommended policy and approval question are in §12. Apply any approved cascade once after the dependency graph settles. Never run a second refund from a UI refresh or load.
5. Keep revision checks, deep-copy isolation and the existing temporary file plus rename. Publish only after success. On write failure retain the previous profile and editable draft. On stale revision reject the entire edit. On re-entry resolve from the last successful profile. A conversion during a mission credits the live profile and cannot change the active mission's unlocked abilities.

**Example invariant.** A draft with 30 free Virus, 150 Basic investment, 20 Infection investment and 49 paid for Flesh I–II and Brute has 249 total. Unit reset leaves 180 free, 49 paid and 20 in Infection. Main reset from the original draft leaves 229 free and 20 in Infection. Doing both in either order must lead to the same result. The 49 is based on actual prices 8 + 16 + 25.

## 7. Combat and infection processing order

1. [AttackCycle](../scripts/attack_cycle.gd#L88) tracks a target and a physics deadline. Impact commits the personal weapon clock before emitting `impact_due`. Interrupting a swing stops tracking while preserving spent recovery. A retarget needs a full windup. A Runner landing explicitly spends its interval.
2. [Zombie impact](../scripts/zombie.gd#L697) revalidates the live owner and melee geometry. A Basic Zombie presents the attack and passes effective damage and infection chance to the resident. Brute pushes the primary target before delivering a primary hit and separate splash hits. Barricades and doors use structural damage through their own timing.
3. [Resident resolution](../scripts/villager.gd#L1470) checks liveness, positive damage and encounter membership for a non-splash hit. A susceptible, uninfected target rolls infection **before damage**. A success starts `TRANSFORMING`, records the source, interrupts civilian actions, starts the transformation timer and emits the discovery signal. Existing infection sources prevent another transition.
4. [Resident damage](../scripts/villager.gd#L1412) interrupts warning, emits combat noise for a player monster, subtracts HP and handles reactions. A lethal hit during combat transformation completes conversion immediately in Mission 1. A lethal hit on an unsuppressed manual infection also completes conversion through `_die`. A sanctified carrier dies normally. A surviving transforming human remains alive until conversion. Treat `CONVERTED` as terminal even if the replacement animation is still running.
5. [Mission conversion](../scripts/test_map.gd#L994) deduplicates by resident ID, rolls a form, optionally plays a conversion clip, spawns and registers the replacement, adopts it indoors or inherits the current horde order, then disposes of the human. One eligible player-caused conversion credits one Virus. A separate non-converting player kill advances the five-kill Infection charge counter. No death or revival of a zombie enters either branch.
6. [Human melee](../scripts/villager.gd#L1714) revalidates contact, weapon and control state. Armed civilians coordinate ranged and melee readiness. A projectile resolves its actual collision and calls `take_projectile_damage` on a living player unit. Both paths reach `zombie.take_damage`. It sums general and applicable ranged reduction, floors damage at zero, applies HP loss, presents the hit and calls `_die` on lethal damage. Direct Corpse Fury expenditure calls `_die` independently.

This sequence is the integration contract for all three abilities. The proposal keeps one damage calculation and one eligible infection check per successful bite. A new success may synchronously invalidate both the action and its target. A second damage path or a second call to infection logic would change outcomes.

## 8. Ability feasibility and edge cases

### 8.1 IDEA-009 / 1.1 — Hungry Grasp

**Feasible with substantial contact and motion integration.** Reuse the selected opponent, the Runner's fixed-motion precedent, the encounter list, the resident's infection transaction and the current human weapon clocks. New work consists of approach tracking, a swept lunge, exclusive restraint, a three-attempt schedule and paired presentation. Stage 3 acceptance includes a simulated successful block and dodge.

**Approach.** The Basic melee distance is `INFECTION_DISTANCE = 20.8`. The trigger is 41.6 world units, independent of the 200-unit vision circle. `AggroArea` signals report vision entry and exit. They cannot detect this approach. Inspect the selected target in physics after ordinary eligibility and before ordinary engagement. Cover autonomous pursuit, explicit priority, attack-move, defender contact and the building's own combat path. Retain the target chosen by the current order. An unrelated human in the path is an obstacle.

Track an inside/outside latch per relevant target identity. Consume a crossing on the single 15% roll, including failure. Keep the latch across order refresh, loss of a swing, a failed lunge and a switch back to the same continuously nearby target. Remove invalid identities. A later genuine approach can roll again. The initial-inside rule and jitter tolerance require approval. No time-based rearm.

**Lunge.** Capture the target identity and position at activation. The proposed speed is twice the form's `move_speed`, 104.4 world units/s for the current 52.2 Basic profile. `movement_speed()` includes speed bonuses and `combat_movement_speed()` adds a combat factor. Confirm the intended base before implementation. Stop normal navigation, route corrections, avoidance callbacks, crowd pushing and ordinary attacks. Advance along the fixed segment by at most speed × simulation delta and the remaining distance. Never home, slide around a blocker, push another body, damage a door or trigger a barricade attack.

[Zombie scene](../scenes/zombie.tscn) uses layer 2, mask 27 and a 7.8 × 15.6 rectangle. Runtime adds barricade bit 32. Humans use layer 8, walls use 1 and building access uses 16. Use a body sweep with the ally bit excluded, retaining every environment and human blocker. [Building crossing](../scripts/interactive_building.gd#L481) demonstrates scoped ally bypass. Restore the mask on every live exit, including a failed step, and never restore a dead body's layer. Check actual initial contact and swept collision with the intended body. A center-distance check alone can stop with a physical gap. Validate the first hit, room, target and contact again before grabbing. An obstacle before contact stops movement at the safe point. A moving target can escape. Death, conversion, deletion or a changed room invalidates the target immediately. No incidental hit or alternative target.

**Exclusive restraint.** A resident owns one grip reference. Reserve it synchronously for the first valid contact after defense resolution. Recheck ownership after any callback. Other zombies can continue normal attacks. Losing contenders cannot overwrite the grip. Release immediately on interruption. A different zombie may apply a subsequent valid grip without an immunity period or diminishing returns.

Capture the target's facing from `UnitVision.facing_angle()` before any contact-triggered turn. Compare the vector from the human to the zombie with the rear direction. A dot product of at least 0.5 for normalized vectors gives the inclusive ±60° sector. Keep this classification for the entire grip. Handle coincident centers with the contact normal or incoming direction. Prohibit movement and facing changes, including retreat, patrol, shelter crossing, work, indoor steps, aim and sprite turn. Continue simulation of health, timers, AI awareness and applicable weapon clocks. Avoid disabling the entire resident's process. Gate the specific action and movement sites.

Frontal and side contact permits the existing response only when the human is actually eligible. A priest remains unarmed. A rear grip excludes the restrainer from attack selection and impact, including an already scheduled strike. Retain normal rules for other targets. Add a guard to `engage_defender` and the zombie impact callback so a defender cannot restart the zombie's ordinary swing. No free counterattack or invulnerability.

**Three attempts over one simulation second.** Use a fixed schedule with one attempt index and exactly-once resolution, including a frame that crosses multiple deadlines. Proposed contact offsets are 0.20, 0.50 and 0.80 seconds, with release at 1.00. Sample current HP immediately before each attempt. Rear success is certain subject to applicable defense and interruption. Otherwise use `1 − 0.75 × current_HP / maximum_HP`. At 100%, 75%, 50%, 25% and 10% HP the probabilities are 25%, 43.75%, 62.5%, 81.25% and 92.5%. A failed attempt consumes only its index. It does no damage, rolls no infection and leaves the remaining schedule intact.

On each successful attempt, pass `0.20 × effective_attack_damage()` and `min(1, 1.25 × effective_infection_chance())` into the existing resident resolution once. At the unmodified Mission 1 values this is 4.2 damage and 10% infection per eligible bite. Three successes give 12.6 damage at constant stats. With all three eligible checks at 10% the chance of at least one infection is 27.1%. Stop further infection rolls after an accepted source and preserve ordinary conversion. No second application of Muscles, Corpse Fury, Horde Fury or Saliva. Never use `entrance_damage()` or spend racial charges. Check liveness, contact and ownership before and after each attempt. A kill or conversion releases both actors immediately. A nonlethal infection can leave the victim transforming until the normal timer completes.

**Defense and interruption.** [Guard variant behavior](guard_ai_design.md#L456) changes pursuit and interception. [Unit balance](../scripts/mission_one_unit_balance.gd#L21) lists the separate priest guard profile. Shield Block, Dodge and enhanced bodyguard blocking are planned human abilities. The current branch also lacks a generic zombie stun or knockdown system. [Civilian weapons](civilian_armament.md#L115) exclude those effects. At physical contact, allow the existing combat path to proceed when no defense applies. A future successful block or dodge cancels the grab before restraint or bites. The human ability will own its eligibility, probability, direction and cooldown. Test that outcome with a fixture in Stage 3.

Stun or knockdown of the zombie, broken physical contact after forced movement, death or conversion ends the action. Human-only stun and ordinary damage do not release it. Preserve all remaining control durations and previous effects. Check displacement from Brute knockback and building movement at the source, then verify contact every step. Do not equate any displacement with separation. Clear the grip before applying a deferred command. During a control effect retain intent until the existing control rules allow movement.

**Verification and budget.** Test both order arrivals, same-frame competing grabs, rear-sector boundaries, ordinary attacks by a second zombie, moving targets, shield/dodge vetoes, the three HP samples, lethal conversions and pause at every phase. Include corridors, closed doors, an open threshold, furniture, barricades, allied crowds, unrelated humans and simultaneous sweeps. Measure contacts and allocations per active unit. Avoid a full human scan or a navigation path calculation per lunge step. Paired animation and audio gaps are listed in §9.

### 8.2 IDEA-009 / 1.3 — Horde Fury

**Feasible through the existing damage path.** For a living Basic Zombie count other living Basic Zombies within half its current vision radius. Mission 1 supplies 200 through `UnitVision`, giving a radius of 100. Read the radius from the actor. The scene's 250-unit fallback aggro shape is a different quantity. Exclude self, dead or pending bodies, other forms and other missions. Count interior and exterior allies by world distance alone. Ignore walls, barricades, doors, line of sight and vision direction. No additional detection or fog changes.

Use `b = min(count, 20) × 0.005`. The last sample remains in force between one-second simulation updates. At 0, 1, 19, 20 and 21 eligible allies the bonus is 0%, 0.5%, 9.5%, 10% and 10%. Treat the radius boundary as inclusive, using squared distance with the project's floating-point boundary convention. On entry, departure, death or another actor's revival, update at the next due sample. A revived actor recomputes its own bonus from the current world immediately. Proposed initial sampling is on the first living physics step, followed by one-second intervals. Preserve fractional time and pause the interval with the world.

**Damage.** `attack_damage` already contains Muscles. Recover the form base as the existing Fury path does, or retain it explicitly at initialization. Use `base × (1 + muscle_bonus + corpse_fury_bonus + b)` even if Corpse Fury is zero. At 21 base, 10% Muscles, 18% Corpse Fury and 20 allies, damage is 28.98 and a successful bite is 5.796. Structural damage continues to apply Bone Growths once after effective damage. Existing threat estimates in [local_combat_assessment.gd](../scripts/local_combat_assessment.gd#L49) and [guard_ai.gd](../scripts/guard_ai.gd#L378) read stored attack damage. Preserve their current information model unless a separate AI change is approved.

Use `amount × max(0, 1 − general_reduction − applicable_ranged_reduction − b)`. With 23% Fortitude, 10% Tissues and maximum Horde Fury, a 100-point melee hit deals 67 and a projectile deals 57. Keep the existing zero floor. No new resistance cap. Route supported melee, projectile and any future combat damage through the existing reduction point. No separate current area, periodic, magical or holy damage intake was identified. Maledictum suppresses conversion. Corpse Fury's direct cost remains 2% of maximum HP per simulation second, including lethal expenditure. No changes to attack frequency, infection, speed, maximum health, regeneration or control resistance.

**Spatial strategy.** `_nearby_allies` allocates a shape query, excludes other interiors and caps raw results at 128. Filtering those hits after truncation can undercount eligible units. NavigationAgent2D's 16-neighbor avoidance limit is also insufficient. [CombatNoise](../scripts/combat_noise.gd#L36) uses buckets to suppress repeated sound events. Its resident query is not a living zombie index.

Build a temporary world-space grid from the mission's existing living group on due physics steps. Use a cell width of 100 for today's radius and cover all cells intersecting each actor's actual search bounds. Reuse scratch storage, filter eligible actors before bucketing, compare squared distances and stop after 20 matches. At 100 radius this examines at most nine cells per actor. Rebuild once per due batch, discard stale references and avoid a second persistent registry. A snapshot of positions supplies consistent same-tick results. Keep each actor's own one-second phase. Natural spawn offsets distribute work. Do not delay a due sample to spread load. Benchmark against a brute-force oracle, including dense mixed groups, sparse cells and simultaneous updates. The worst case can still approach quadratic work in crowded cells with few qualifying neighbors. Measure before adding complexity.

**Presentation and tests.** A per-instance eye mask follows the current pose. Scale intensity from zero to the 10% maximum. Clear on zero, death and loss of eligibility. Test exact counts, walls, mixed forms, different interiors, pauses, simultaneous recalculation, death and revival, expense, resistance and bite integration. Confirm no shared material leaks across units.

### 8.3 IDEA-009 / 1.2 — Death Is Not the End

**Feasible through in-place restoration.** A guarded `_die` handles both damage and direct expenditure. There is no separate zombie corpse actor, identified zombie object pool or normal corpse deletion in this path. [Ordinary visuals](../scripts/ordinary_zombie_visual.gd#L147) stop at the final pose after 0.8 seconds and emit `death_finished`. [CombatFluids](../scripts/combat_fluids.gd#L127) adds a separate decal and emits outdoor settlement. Evicting a trace cannot remove the unit. Human corpse reports use weak resident references. Building cleanup removes occupants from arrays. None of these is a resurrection scheduler.

**Lifecycle choice.** Reconstructing via `prepare_zombie` would reapply permanent bonuses and require transferring appearance, identity, signals, guard memory and orders. Conversion would also invoke resident accounting. Keep the original node and its instance ID. Use a mission-owned pending record only after the one successful 5% draw. Ordinary death proceeds on both outcomes. Protect the body from future cleanup until its due time. A failed roll creates no schedule. Each later death has a fresh independent 5% chance with no count limit or diminishing returns.

1. At the first valid transition, capture the last effective order **before** `priority_targets.clear()`, plus building context, death position and life generation. Mark death once, release any grip, cancel active motion and invalidate stale callbacks. Record one draw for an eligible Basic Zombie. Death of either participant ends the maneuver without undoing completed bites.
2. Keep normal death presentation, collision and group removal. Clear the encounter from both sides, attack tracking, local route, crowd displacement, avoidance, queued movement and retry ownership. Restore any temporary navigation radius changes. Stop Hunger and racial timers, remove temporary speed entries, general resistance, frequency bonus, Decay and Corpse Fury, reset regeneration rest and clear conditional samples. Preserve Tendons, permanent ranged reduction, maximum HP, learned definitions and appearance. Existing `_clear_area_effects` handles only Decay and Corpse Fury. Explicitly reset any future periodic damage or control effect through its owner. No generic status store was found.
3. Keep the actor inert and unselectable, outside `player_units`, with no vision contribution, attacks, commands, movement, buffs or counted allies. The existing `UnitVision` node can remain attached. Its consumers must check liveness or group membership. Run the independent pending record on the pausable mission clock. Keep it through ordinary decal cleanup and zero living units. Prevent duplicate processing using the life generation and remove the record before revival callbacks.
4. **Proposed timing.** Play the ordinary death, hold the final pose and begin a 0.8-second rise at simulation second 9.2. Complete it at 10.0. Reactivate the visual's physics processing explicitly. Reverse the matching fall row only if visual review confirms a convincing rise. At 10.0 restore gameplay, including collision and targetability, without an extra recovery or invulnerability interval. Use authoritative elapsed simulation time and an exact-once deadline, including large deltas.
5. Preflight legal placement. Restore the original live layer and mask, body shape, selection area, aggro monitoring, navigation layers, avoidance, group and appropriate building membership. Coordinate deferred collision changes with the physics-safe activation boundary. Do not leave a controllable actor with a disabled body for an additional tick. Reset the personal weapon clock and stale target references without reconnecting existing signals. Set health to `0.30 × current max_health`, giving 54 at 180 or 67.5 with maximum Flesh at 225. Restore control, refresh the HUD and recompute passives. A later hit is immediately valid.
6. Revalidate the saved individual intent through the normal order path. Use the same target or remaining explicitly authorized list. Check liveness, deletion, room, visibility and navigation. If invalid, use ordinary autonomy. For move and attack-move, validate the original destination and reallocate a legal slot within the saved area if necessary. Preserve a valid assault through its building owner. Do not use `horde_commands.inherit` blindly. That would substitute a potentially unrelated order issued to living units during the delay.
7. For an indoor death, [building cleanup](../scripts/interactive_building.gd#L294) removes the dead zombie from `monsters` and `departing`. Rejoin the correct room through a dedicated restoration entry using [`_enter_monster`](../scripts/interactive_building.gd#L638) semantics. Re-evaluate the current battle or exit state and wake the building's physics loop. Never restore a stale crossing reservation. Recheck door clearance and furniture. The active room may have changed occupants while the zombie was dead.
8. Clean pending records on mission disposal, restart or scene unload. A manual victory notice leaves gameplay active until the player finishes. [Mission state](../scripts/test_map.gd#L811) and [main disposal](../scripts/main.gd#L1201) govern the lifetime. Do not persist a pending attempt into another mission. No defeat timer, last-unit exception or new victory condition.

**Placement and perception.** Prefer the original position, then a deterministic nearest legal point in the same accessible space with full body clearance. Reuse the [building shape query](../scripts/interactive_building.gd#L1176) with an explicit live mask including door and barricade bits. Its default mask omits both. Reserve positions for simultaneous revivals in stable order. Do not push another actor, break geometry or teleport across a closed threshold. A completely obstructed room has no guaranteed legal placement under these constraints. The owner must decide the fallback before Stage 5. Guard memories may refer to a dead instance by ID. Terminate old combat contacts and require fresh local observation on revival. Do not broadcast resurrection or erase legitimate historical observations. Verify a visible revival can be recognized again.

**Verification and budget.** Exercise failed and successful rolls, duplicate lethal calls, multiple simultaneous deaths, repeated revival, corpse visual cleanup, death during lunge and restraint with a pending order, temporary effects, hidden and removed targets, occupied positions, room exit, zero army, pause and disposal. Compare groups, collision queries, HUD, contacts, vision and callback counts before death and after each revival. Count reward changes only for actual resident events. Profile simultaneous placement and restoration, particularly crowded doors. No persistent timers for failed rolls.

## 9. Asset and presentation inventory

The [ordinary character specification](character_visuals.md#L40) and [frame definitions](../assets/sprites/characters/ordinary_zombie/frames.gd) describe 160 × 128 cells, anchor (80, 116), scale 0.252, four appearances and six frames per clip. The existing Sprite2D controllers advance in physics. Use their directional and mirrored view mapping. Verify rear, side and frontal views across all skins, including occluded eyes. No new asset was generated for this audit.

| Asset | Ability/system | Existing | Reusable | Missing | Recommended action |
|---|---|---|---|---|---|
| Core, roots and growth | Unit Development | `assets/ui/zombie_style/infection_core.png`, `painted_root*.png`, `perk_frame.png`, [infection_visual.gd](../scripts/infection_visual.gd), [tree renderer](../scripts/zombie_development_tree.gd#L428) | Organic style, growth, masks, frames and camera | Basic dead-tree profile, four-core layout and future profile configuration | Author complete Basic growth at investment milestones. Reserve future form space without creating future abilities. |
| Three icons and information windows | All three | [Zombie hints](../scripts/zombie_perk_hints.gd), [tooltip](../scripts/perk_tooltip.gd), `assets/ui/fonts/game_ui_font.tres` | Germanica, header, description, usage, stats and warnings | Three distinct icons, localized text, learned-state display | Use one icon source per definition. Include form and kind, atmospheric description, mechanics, numerical values, conditions, limitations and counterplay. Omit rank, cost per ability, charges and hotbar entries. |
| Lunge and miss | Hungry Grasp | Ordinary `RUSH`, `REACH`, `HURT`, Runner jump controller | Movement, aim, anchor and clip transitions | Dedicated lunge, failed reach, stop and release | Author a short directional physical action. Lock presentation to the captured trajectory. |
| Grip, struggle and bites | Hungry Grasp | [Peasant](../scripts/peasant_visual.gd), [guard](../scripts/guard_visual.gd), [crossbow](../scripts/crossbow_guard_visual.gd), [church](../scripts/church_character_visual.gd), [equipment](../scripts/civilian_equipment_visual.gd) visuals | Role and skin selection, directional poses, ordinary hurt and attack reactions | Paired front/side and rear poses, struggle, three bite attempts, success, failure, interrupted release | Align actors by contact anchors. Preserve equipment, allowed counters and facing. Death and conversion override the pair immediately. |
| Defense feedback | Hungry Grasp | Shield guard art, retreat and ordinary attack poses | Existing appearance and movement | Future block, dodge and enhanced bodyguard reactions | Coordinate these reactions with the future human abilities. Trigger them only on a successful defense. |
| Physical audio | Hungry Grasp | [Registry](../scripts/audio/audio_registry.gd#L98) has six dirt steps, five ordinary attack calls, five idle calls and six flesh contacts | Positional playback, source ownership, interior context, voice limits and pause | Dedicated struggle and bite recordings, suitable lunge and growl cues subject to listening | Audit recordings by ear. Use distinct event keys for confirmed actions. The ordinary attack event has a 50% playback chance and 1.2 s source cooldown. Do not rely on it for three bites. Avoid duplicate generic impact sounds. |
| Eyes | Horde Fury | Ordinary atlases, [Runner material precedent](../scripts/infected_form_visual.gd#L81) | Per-sprite shader parameters and region mapping | Eye-only mask for each visible pose, skin and turn frame | Apply local red intensity to eyes only. Preserve existing lighting and alpha. No light source, aura, particles, extra animation or special sound. |
| Rise | Death Is Not the End | Forward and backward death rows, final poses and settlement event | Same appearance, pose, anchor and frames | Rise playback and activation event, dedicated frames if reverse playback fails review | Complete the rise within the delay. No additional VFX or unique SFX. |

The project uses Russian text in script dictionaries and Controls. No dedicated translation catalog was identified. Keep English and Russian names in the definition data and use the existing Russian UI adapter. A locked item must never reach tooltip construction. The [archive](../scripts/unit_archive_catalog.gd#L124) lists selected permanent upgrades from the build. If the owner elects to show learned unit abilities there, use the same gated adapter and the active snapshot during pause. Archive expansion is optional.

[AudioManager](../scripts/audio/audio_manager.gd#L486) handles paused playback and attached sources. Stop any ongoing struggle on release or death. The [wildlife consumer](../scripts/mission_wildlife.gd#L326) drops a fly colony when its body becomes alive. Keep the existing settlement event once per death. Check that the ordinary idle scheduler does not play an idle cue during a maneuver. The [art rules](asset_guidelines.md#L59) require consistent icons, typography and non-crossing visible branches. Keep the existing main tree and Infection artwork independent.

## 10. Verification and test plan

### 10.1 Executed baseline

All runs used Godot 4.7.2 headless. The table gives test names under `tests/` with the suffix `_validation.gd` omitted. Each test ran in its own process. The initial batch returned exit 1 because of attack-move. Its focused repeat with smoke launches also returned 1 for the same assertion. The guard and group assault batch returned 0. Counts come from the complete logs, including summaries the wrapper did not extract.

| Scenario | Passed | Exit | Relevant coverage |
|---|---:|---:|---|
| attack_cycle | 27/27 | 0 | Weapon readiness, retarget, lost contact, death before counter |
| attack_move | 30/31 twice | 1 twice | March, diversion, support, limits, cancellation and forms |
| combat_resolution | 30/30 | 0 | Contact, replacement, hidden loss, death, shooting and civilians |
| runner_pounce | 30/30 | 0 | Mission 1 developer placement, Runner and Carrier visuals, jump and attack |
| unit_vision | 1189/1189 | 0 | Directional and panoramic range checks |
| zombie_fury | 85/85 | 0 | Direct HP cost, additive modifiers, pause, expiration and 256-unit fixture |
| infection_progression | 242/242 | 0 | Thresholds, cards, shared balance, holds, cancellation, reload and mission effects |
| development_categories | 42/42 | 0 | Two-tab contract, disposable legacy profiles, navigation and reset |
| infection_gameplay | 183/183 | 0 | Sources, charges, exhaustion, form selection, interior and combined build |
| metaprogression | 114/114 | 0 | Draft, persistence, migration, conversion credit and paused commands |
| guard_variant_behavior | 37/37 | 0 | Shield interception, spear support and continued firing |
| building_assault with `--group-assault-only` | 26/26 | 0 | Crowded assaults and weaver workshop |
| Menu and Mission 1 smoke | Both launched | 0 each | Short startup only |

**Baseline failure.** [attack_move_validation.gd:163](../tests/attack_move_validation.gd#L163) expects the uninvolved rear zombie to have advanced past `ARENA.x + 70` and to have no aggro target after 193 frames. Both runs reported “An uninvolved unit advances during the fight”. The combined assertion cannot distinguish insufficient movement from diversion. The test seeds 423. Record position, assigned slot, path progress, support choice, aggro and navigation readiness at this point in a focused diagnostic before modifying this path. Do not relax the expectation or attribute the failure to IDEA-009. The one-edge navigation warning is a possible investigation lead, with no established causal link.

**Diagnostics.** Godot reported failure to read the Windows root certificate store. Mission runs also reported one navigation-region edge synchronization error per affected map load. The development categories, Infection progression, Infection gameplay and metaprogression runs each reported four leaked ObjectDB instances at exit. Keep these diagnostics in the baseline. The existing [mass fixture](../tests/zombie_fury_validation.gd#L285) measured 640 µs for two casts, 176 µs for expenditure and 1185 µs for expiry with deaths across 256 units. It is a single headless sample with building tasks, without full movement or IDEA-009 work. It establishes neither a frame budget nor a gameplay performance guarantee.

**Local logs** under `%TEMP%` for this audit, in run order.

- `monster-validation-1cbc290bd309479281ca8396142bd906` — initial ten scripts.
- `monster-validation-1c285217e1c74bfcae0d0cb78f43566a` — attack-move repeat and startup smoke.
- `monster-validation-4b6eabc1cb2744b09f8ac875db5f96c4` — guard variants and group assault.

No native rendering, listening, full playthrough, sustained performance run or new ability test was performed. [Priest guard](../tests/priest_guard_validation.gd#L3) includes a 7,200-tick patrol and was inspected only. Select the relevant combat cases for the future defense integration. The project reserves long and broad acceptance runs for the owner.

### 10.2 Proposed deterministic tests

| Layer | Fixtures and assertions |
|---|---|
| Framework | Empty and populated definitions, independent passives, one active owner, different units acting simultaneously, idempotent finish, disabled scope, no new cooldown, no slot or charge changes. Test cancellation, replacement and pause before any probability draw. |
| Probability | Inject exact samples below, at and above 0.15, 0.05, each HP-dependent probability and scaled infection values. Verify draw counts for failure, re-entry, three mixed attempts and repeated death. Rear bites are certain. A failed bite must consume zero infection draws. Test 0 and 1 probability and the infection clamp. Use seeded distribution checks only as a supplement. |
| Save compatibility | Disposable v1, v2 and v3 fixtures with actual paid costs, discoveries, slots, reveal history, partial Infection, unknown categories and all forms. Round-trip v4, check old-reader rejection, malformed values, missing totals, read-only and failed writes, stale revision, duplicate reset, near-limit integers and repeated reload. Verify exact wallet conservation. |
| Economy and UI | 0, 49, 50, 99, 100, 149, 150 and excess. Click, hold, large delta, all acceleration boundaries, drag, focus loss, tab change, discard, Apply, modal close, locked programmatic input and reset while a card is open. Check each single-form unlock and every combination. Use synthetic thresholds for multi-form bookkeeping only. |
| Spawn and orders | First conversion from manual Infection, combat conversion, room adoption, developer placement, preplaced fixture and revival. Check all forms and four Basic skins. Test move, hold, priority lists, attack-move, retry, cancellation, subset assault and order replacement in both active phases. Validate paused input and stale callbacks. |
| Hungry Grasp | Use real shapes and an instrumented human defense outcome. Test all human roles, directional boundaries, initial overlap, moving blockers, jitter, target switch, no homing, grip contention, disabled counterattack, human-only stun and zombie interruption. Verify three independent HP samples, damage and infection order and exactly one conversion or death. |
| Horde Fury | Compare grid counts at every due tick to a full distance oracle. Include exactly 100 units of separation, mixed forms, different interiors, more than 128 nearby bodies and different missions. Test simultaneous passive effects, direct expenditure, contact with structures and intensity reset. |
| Resurrection | Force failed and successful draws, repeated kills, ten seconds with fractional steps and pause, simultaneous revival, control effects, loss of a target, occupied rooms, zero army and scene disposal. Verify unchanged instance ID, one signal subscription, no stale attack, group and collision restoration, one HP initialization and no reward. |
| Regression | Retain existing category and Infection assertions, update only the expected category list. Run the baseline set plus `zombie_expansion`, `zombie_regeneration`, `zombie_decay`, `melee_contact`, `group_combat`, `crossbow`, `priest_corruption`, `mission_hud`, `unit_archive`, `audio_foundation` and focused interior fixtures as applicable. Preserve original attack-move failure evidence. |
| Performance | Compare disabled and enabled builds in the same fixed layouts with 32, 64, 128 and 256 actors. Include stacked due ticks, sparse groups, dense mixed groups, concurrent grabs, simultaneous deaths and repeated revival. Record median, p95 and worst physics time, query counts, memory, node counts, active voices and draw calls. Use Godot's profiler and `Time.get_ticks_usec()` in isolated fixtures. A 60 Hz frame has 16.67 ms for all work. Set an ability budget after measuring the scene baseline. |
| Manual acceptance | Inspect all four tree positions, locked secrecy, zoom and text at 960 × 720, 1280 × 720, 1920 × 1080 and fullscreen. Check paired animations, equipment, indoor occlusion, rain, night, eye visibility, rise and sound at normal game scale in Compatibility and Forward Plus. Play through zero-army recovery, victory, restart and balance interactions with the existing racial abilities. |

## 11. Risk register

Severity reflects impact on approved gameplay or saved progress. The stages identify when mitigation should be delivered.

| Severity | Cause and affected systems | Consequence | Mitigation | Stage |
|---|---|---|---|---|
| Critical | Main dependency refund, unit investments and signed integer overflow | Lost currency or duplicate refunds | One checked draft transaction, conservation tests and versioned writes | 2 |
| Critical | Synchronous conversion, death and delayed callbacks | Repeated hits, duplicate credit, stale grip or unit | Guard transitions, validate generation after callbacks, use existing resident accounting | 1, 3, 5 |
| Low | Future human defenses need a contact outcome | A successful defense could leave a grip active | Test cancellation with simulated outcomes in Stage 3 and repeat with the human abilities when available | 3, future integration |
| High | Immediate order teardown, independent movement writers and retries | Lost commands, canceled action or unintended target | Stage commands before mutation, gate every motion owner and expire stale retries | 1, 3 |
| High | Building owns movement and removes dead occupants | Attack through doors, displaced victim or stranded revival | Integrate room loop, crossing constraints and explicit re-entry | 3, 5 |
| High | Retained body with old timers, weapon state or callbacks | Persistent modifiers, duplicate subscriptions or disabled collision | Explicit restoration checklist and repeated-life tests | 5 |
| High | Impossible placement in an obstructed room | Missed deadline, overlap or illegal relocation | Obtain placement rule, reserve simultaneous positions and test sealed rooms | 5 |
| High | Existing attack-move failure and navigation diagnostic | Regression attribution becomes ambiguous | Isolate the failing condition in the baseline before accepting affected behavior | 1, 7 |
| Medium | Raw query caps and synchronized scans | Wrong ally count or frame spikes | Batch spatial grid, early exit, oracle comparison and profiling | 4, 7 |
| Medium | Shared materials, direction changes and competing animation clips | Wrong eyes, facing or bite feedback | Per-actor parameters and outcome-driven clip ownership | 3, 4, 6 |
| Medium | Modal re-enable, static two-tab logic and stale hints | Locked investment or information leakage | Validate access at the draft and UI, clear hidden content on every transition | 2, 6 |
| Medium | Existing exit leaks and repeated deaths | Increasing memory or retained mission records | Compare baseline and post-change object counts through restart and disposal | 5, 7 |
| Low | Audio limits and ordinary voice cooldown | Missing or doubled physical cues | Separate event keys, source cleanup and dense listening checks | 6 |

## 12. Decisions and open questions

### 12.1 Blocking decisions by stage

These decisions block specific acceptance checks. They do not prevent Stage 1.

| Needed by | Question | Recommended handling pending approval |
|---|---|---|
| Stage 2 | What happens when a single main-tree refund or dependency cascade removes a form with investment? | Refund and clear only the removed form's investment. If it was the last special form, refund all unit totals and lock the category. A main reset explicitly clears all four. Keep Infection independent. |
| Stage 2 | What should the three owned but undesigned future cores display? | Display their planned counts and access state. Mark total and thresholds unavailable and disable investment until approved costs exist. No speculative unlocks. |
| Stage 3 | Does acquisition or spawn inside 41.6 count as entry? What distinguishes jitter from a genuine new approach? | Count first valid acquisition inside once, including spawn. Preserve per-target history on target switching. Rearm on a real outward crossing beyond a small spatial tolerance tied to collision precision. Approve the tolerance and test it explicitly. No elapsed-time restriction. |
| Stage 3 | Does “base movement speed” mean the configured form speed before all modifiers? | Use twice the Mission 1 `move_speed` before temporary and permanent speed modifiers. Keep the approved 200% factor. |
| Stage 3 | How should an existing weapon windup or recovery interact with the special action? | A valid approach may begin the maneuver without waiting for a new weapon cycle. Suspend ordinary attacks, retain spent recovery, cancel an unfinished windup and require normal preparation afterward. Do not spend an additional attack interval per bite. |
| Stage 3 | How do independent infection checks interact with an existing infection source? | Each successful bite on a susceptible target performs one check. A hidden, sanctified or already transforming target retains its source. Continue damage until actual conversion or death. Never replace a source or award duplicate credit. |
| Stage 5 | What if there is no legal position in the original room at 10 seconds? | Use the nearest valid same-space position when available. For a completely sealed or occupied space, approve a deterministic fallback location or a specific overlap policy. The guaranteed deadline rules out waiting indefinitely. |
| Stage 5 | How should a saved explicit attack be validated when the target is no longer visible? | Require current legal perception before restoring an attack. Current direct command selection checks life, exterior and area, while autonomous pursuit checks personal vision and line of sight. No separate battlefield fog authority was identified. Confirm whether another ally's sight suffices. |

### 12.2 Non-blocking clarifications

- Confirm the proposed 0.20, 0.50 and 0.80 bite offsets within the fixed one-second restraint. Confirm the rise window from 9.2 to 10 seconds with full activation at 10. The simulation endpoints are already approved.
- Approve the final Russian category title, tree layout and card copy. Confirm whether learned unit abilities should appear in the Archive as well as on the development canvas.
- Confirm the first Horde Fury sample on the first living physics step and the treatment of a deferred ordinary move after the actor's original slot becomes unavailable.
- Clarify whether a previously accepted assault should be restored after the building's battle has ended. The proposed default is to revalidate the building and current legal assault conditions before resuming.

### 12.3 Technical decisions within existing architecture

- Use the existing mission group, form normalization, stable definition IDs, a per-unit execution owner and a pausable mission-owned pending list. No second living registry, combat pipeline or order manager is required.
- Use checked cumulative totals, v4 writes with legacy reads, immutable mission resolution, one testable probability source and life-generation guards. Use the existing hold, confirmation and tooltip components.
- Keep the original zombie object. Clear temporary effects at death and rejoin existing building and navigation owners. Keep guard observation local. Record simultaneous deadlines in stable order.
- Diagnose the attack-move assertion on the unchanged revision. Establish a separate performance baseline before choosing a frame budget. Track the existing exit warnings alongside the new results.

### 12.4 Future scope

Shield Block, Dodge and enhanced bodyguard blocking will be implemented separately. When available, connect their outcomes to the Stage 3 contact check and verify cancellation with their actual probabilities, direction and cooldowns. No owner decision is needed for this compatibility path.

Brute, Carrier and Runner need their own approved ability definitions, costs and artwork. Future races can add catalogs through the same form/eligibility boundary. Generic control effects, new damage types, wider fog rules, additional balance changes and cross-mission pending resurrection are outside this scope.

## 13. Refined implementation roadmap

The following stages are proposals for future authorized work. The module names for new files are provisional. Each stage should leave the existing game playable with a clean profile.

### Stage 1 — Shared unit ability framework

- **Objective and dependencies.** Establish definition lookup, passive hooks, exclusive action ownership, interruption, deferred orders and simulation timing. Requires owner approval of this audit. Use isolated synthetic behavior in tests.
- **Reuse and changes.** Extend `zombie.gd`, `zombie_mission_build.gd`, `zombie_horde_commands.gd`, `test_map.gd` and the relevant building and contact boundaries. Add the small catalog and runtime described in §5. Keep real abilities disabled until their implementation stages.
- **Acceptance and tests.** Verify every initialization path, no new action on an unlearned unit, concurrent passives, one active owner, valid replacement and cancellation, pause and one cleanup per interruption. Run attack cycle, attack-move, Runner, combat resolution, group assault and focused command fixtures. Record and isolate the baseline movement failure.
- **Risks and assets.** Multiple motion writers and unchanged Runner behavior are the main risks. No production art or sound is needed.

### Stage 2 — Unit Development category

- **Objective and dependencies.** Add registration, four independent cores, access, investment, thresholds, migration, Apply and resets. Requires Stage 1 definitions and the refund and future-core decisions.
- **Reuse and changes.** Extend `mission_catalog.gd`, `development_categories.gd`, `development_space.gd`, `zombie_development.gd`, `zombie_progression.gd`, `zombie_mission_build.gd` and the hold logic in `zombie_infection_space.gd`. Add a focused unit development space. Share the existing wallet and confirmation.
- **Acceptance and tests.** Validate all gates, thresholds, hidden states, draft isolation, category and main refunds, profile migration and per-form snapshots. Run development categories, Infection progression, metaprogression and disposable save fixtures. Keep unreleased abilities behind development integration until functional.
- **Risks and assets.** Overflow, inaccessible balances and unintended Infection changes. Use existing UI components for functional testing. Final tree art and icons belong to Stage 6.

### Stage 3 — Hungry Grasp

- **Objective and dependencies.** Deliver the full lunge, grab and bite sequence. Requires Stages 1–2 and the approach, speed, infection and weapon timing decisions. Support future human defenses through the contact check.
- **Reuse and changes.** Extend `zombie.gd`, `villager.gd`, `interactive_building.gd`, `attack_cycle.gd` integration, local movement and role-specific facing controls. Add focused Hungry Grasp behavior under the shared runtime. Use resident combat infection and current damage.
- **Acceptance and tests.** Verify every §8.1 scenario with scripted draws, one restraint owner, legal counters, valid orders, no collateral damage and immediate release. Run attack cycle, attack-move, combat resolution, guard variants, group combat, Runner, Infection gameplay and indoor cases.
- **Risks and assets.** Reentrant death and conversion and competing movement are the main risks. Integrate authoritative timing and paired pose events now. Final direction-specific assets and audio follow in Stage 6.

### Stage 4 — Horde Fury

- **Objective and dependencies.** Add distance-only periodic bonuses and additive combat integration. Requires Stages 1–2 and the Stage 3 bite path for combined acceptance.
- **Reuse and changes.** Use `test_map.gd` living-unit queries, `unit_vision.gd` radius and `zombie.gd` damage functions. Add temporary spatial buckets and per-unit sampled state. Integrate the visual intensity signal.
- **Acceptance and tests.** Match the exact count oracle and all damage examples, including direct expense and paused intervals. Run Fury, regeneration, expansion, projectile and Hungry Grasp fixtures. Compare dense and sparse performance.
- **Risks and assets.** Truncation, duplicate modifiers and clustered work. Eye mask and per-instance material required for visual acceptance in Stage 6.

### Stage 5 — Death Is Not the End

- **Objective and dependencies.** Restore the same logical zombie after a successful death roll. Requires prior combat hooks, placement and visibility decisions, and approved rise timing.
- **Reuse and changes.** Extend `zombie.gd`, `test_map.gd`, `zombie_horde_commands.gd`, `interactive_building.gd` and `ordinary_zombie_visual.gd`. Add mission-scoped pending records and explicit death and restoration boundaries. Reuse HUD, combat fluid, wildlife and guard observation paths.
- **Acceptance and tests.** Validate exact-once death and revival, 10 seconds, 30% current maximum HP, zero army, repeat death, saved orders, cleanup, no duplicate reward and no added protection. Run death, Fury, regeneration, vision, HUD, building and restart fixtures.
- **Risks and assets.** Illegal placement, stale events, lost room ownership and timer leaks. Integrate rise timing with existing fall rows and validate final art in Stage 6.

### Stage 6 — Visuals, animations and UI

- **Objective and dependencies.** Complete the Basic dead tree, three icons and information windows, paired actions, glowing eyes, rise and physical sound. Requires stable gameplay events from Stages 2–5.
- **Reuse and changes.** Extend the unit canvas, `zombie_perk_hints.gd`, `perk_tooltip.gd`, actor visual controllers, `audio/audio_registry.gd` and `audio/mission_one_audio.gd`. Use existing theme, atlas and audio conventions. Follow the project unit-art workflow for production.
- **Acceptance and tests.** Check all assets in §9, locked information, four appearances, directional pairing, equipment, pause, outcome timing, resolution, zoom and dense sound. Run style, HUD, visual, audio and rendered integration fixtures. Verify gameplay remains authoritative.
- **Risks and assets.** Occlusion, shared shader state, clip conflicts and voice limits. All approved art and audio production belongs here. Future-form ability assets remain deferred.

### Stage 7 — Integration, balance and regression

- **Objective and dependencies.** Validate the combined feature against the approved design on Mission 1. Requires Stages 1–6, resolved acceptance decisions and final assets.
- **Reuse and changes.** Exercise the normal menu, draft, mission, conversion, combat, pause, end and restart paths. Use `tools/run_validation.ps1`, the targeted fixtures and the owner's broader acceptance runs. Reconcile system specifications and record actual results.
- **Acceptance and tests.** Complete §10, including save round-trips, deterministic probability checks, performance, native visuals, listening and full playthroughs. Compare with the recorded baseline. Verify the form distribution, Virus economy, charging, no automatic defeat and no hidden information leaks. Record balance observations for owner review before any tuning.
- **Risks and assets.** Existing warnings, long-session retention and interactions between all three abilities. Use final assets and production profiles. No additional content is required.

## 14. Documentation status and handoff

| Item | Status |
|---|---|
| Reviewed | Project index, design and implementation owners in §2, source paths in §3, current tests and diagnostics in §10. |
| Updated | This English Stage 0 report only. The project convention for an independent topic is a dedicated page under `docs/`, as used for [Infection development](infection_development.md). |
| Reason | Establish the approved target, baseline, technical proposals, unresolved decisions and acceptance plan before modifying gameplay. |
| Consistency | Existing gameplay rules remain with their current owners. The proposed architecture, configuration and roadmap are explicitly future work. The report preserves the three IDs, ordering, thresholds and approved balance. |
| Remaining gaps | Decisions in §12, attack-move diagnosis, actual new-ability coverage, production assets, native review, performance and balance acceptance. |

For subsequent stages, use this page for the baseline, roadmap and dated progress references. Place the live design and individual ability specifications in a dedicated Russian `docs/unit_abilities.md` page when implementation begins. Link it from the index, GDD and TDD. Keep economy and migration details in `metaprogression.md` and `metaprogression_implementation.md`, combat and lifecycle contracts in `combat_implementation.md` and `interactive_buildings.md`, and presentation rules in the existing interface, character and audio pages. Keep executable tests under `tests/` and the latest acceptance results beside their owning system. Archive superseded dated reports under `docs/archive/` according to [documentation rules](README.md#как-вести-документацию).

**Final readiness — READY FOR STAGE 1 WITH NON-BLOCKING RISKS.** The current repository supports a small, isolated framework. Future human defenses are a compatibility requirement for Hungry Grasp. The profile and resurrection decisions have later deadlines. The recommended next action is explicit owner approval for Stage 1, beginning with a focused attack-move baseline diagnostic and disabled-by-default framework tests. Stage 0 ends here.
