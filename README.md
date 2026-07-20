# mylittlerpg — authoring tool

A Godot 4.7 desktop tool for authoring a game's content: procedural worldgen,
items, skills, quests, recipes, a world-entropy **World Clock**, characters, and
3D model inspection. It edits the game's real data files directly — there is no
mirrored schema and no export/import step. Every form, every slider bound and
every validation warning comes from the game's own code.

![The Worldgen panel — the game's real terrain generator, live](docs/worldgen.png)

> **Note — the game is not in this repository.** This is the *tool*, published on
> its own. It is built to edit a separate Godot project (`mylittlerpg`) that sits
> next to it on disk; that game's source is not included here. You can read this
> repo to see how the tool works, but running it requires the game project (see
> [Requirements](#requirements)). The interesting part — how a tool couples to a
> game tightly enough that its forms *are* the game's schema — is described below
> and stands on its own.

### Items / Skills / Quests / Recipes — one form, built from the resource's own `@export`s

![The Items panel](docs/items.png)

### World Clock — tune entropy and watch which settlement falls, and on which death

![The World Clock panel](docs/worldclock.png)

---

## Requirements

- **Godot 4.7** (GL Compatibility renderer).
- The **`mylittlerpg` game project**, checked out next to this one, plus the
  directory junctions described below. Without it, `res://scripts`,
  `res://resources` and `res://scenes` do not resolve and the tool has nothing
  to edit.

Open `project.godot` in Godot, or run it headless-less from the command line:

```
godot --path . 
```

---

## The one thing to understand: the source is shared, not copied

Three Windows directory junctions point this project at the game's real files:

```
<tool>/scripts    ==>  <game>/scripts
<tool>/resources  ==>  <game>/resources
<tool>/scenes     ==>  <game>/scenes
```

They were made with `mklink /J` (no admin rights needed). To recreate them, with
the game project checked out in a sibling folder named `mylittlerpg`:

```
cmd /c mklink /J scripts   ..\mylittlerpg\scripts
cmd /c mklink /J resources ..\mylittlerpg\resources
cmd /c mklink /J scenes    ..\mylittlerpg\scenes
```

These junctions are **not** committed to this repository — they point outside it,
at a project that is not published here. `.gitignore` excludes them so the game's
source is never republished through the tool.

**Why it has to be this way.** The game's `.tres` files reference their scripts by
absolute `res://` path — `res://scripts/data/item_definition.gd`. In a separate
project, `res://` is a different root, so those paths do not resolve and nothing
loads. The junctions make `res://scripts/...` mean the same file in both
projects. That is the whole trick.

**What it buys.** There is not one line of mirrored schema in this tool. The
`Inspector` builds its forms by reading `get_property_list()` off the real
`ItemDefinition`; the slider bounds are the real `@export_range` hints; the
warnings are the game's own `validate()`; the terrain is the game's real
`TerrainGenerator`, so the fingerprint on screen is the fingerprint the game
will compute. Add an `@export` to the game and the tool grows the field with no
edit here. That is not a nice-to-have — it is the reason a separate tool project
is safe to have at all. The crafting system landed in the game the same
afternoon this was written, and the Recipes tab cost one line.

**What it costs.** `res://scripts` and `res://resources` are the game's real
folders. A careless write here is a write to the game. Everything that writes is
listed under "What writes to the game" below.

`assets/` is deliberately **not** junctioned. Godot writes a `.import` sidecar next
to every imported asset, keyed to the importing project; two projects sharing
one `assets/` folder would fight over those files forever. The model viewer
sidesteps this entirely by loading glTF at runtime instead of importing it.

---

## Autoloads must stay in sync

GDScript resolves autoload names **at compile time**. A script that mentions
`ItemCatalog` fails to compile in a project that has not registered that name —
so the `.tres` pointing at it fails to load, quietly, as one broken row in a
list. `SkillDefinition` reaches `ItemCatalog` through a `PlayerSaveData` type
annotation on a method it never calls, which is enough.

So this project registers the same autoload names as the game, pointed at the
same real scripts. **`GameDirector` is the one exception:** the real one boots a
world synchronously from `_ready()` — forging save files just because the tool
launched — and can call `reload_current_scene()`, which here would tear down the
tool. It is replaced by the inert `tool/stubs/game_director_stub.gd`.

`tool/validate.tscn` checks this automatically: it reads the game's
`project.godot` and fails if the game has an autoload this project does not.
Add a new autoload to the game and mirror it here, or the test tells you.

---

## Verifying the setup

```
godot --headless --path . res://tool/validate.tscn
```

This is the regression test for everything above. It asserts, against the real
game files:

- every autoload resolves, and the tool covers every autoload the game declares
- `GameDirector` is the stub and no world was booted
- representative `.tres` files load, including the ones with `sub_resource`
  nesting and `Array[Resource]` properties
- `TerrainGenerator` is deterministic: same seed → same fingerprint
- `@export_range` hints are readable (the Inspector's slider bounds depend on it)
- **saving an unchanged file produces no diff**, across every tool-editable
  `.tres` in the game — byte for byte
- **no value is lost** through serialize → parse → compare, on every one of them

It writes nothing to the game.

---

## Why `.tres` is written by hand (`tool/core/tres_writer.gd`)

Not by `ResourceSaver`. The game's resources are hand-authored and carry no
`uid=` on their `ext_resource` lines; `ResourceSaver` would stamp uids on,
renumber ids and reflow every file the first time the tool touched anything —
turning "I nudged one item's weight" into an unreviewable diff across the whole
`resources/` tree.

The corpus does not agree with itself: `adrenaline.tres` omits
`filters_damage_kind`, the otherwise identical `overload.tres` writes it;
fourteen of its fifteen dictionaries are inline and `first_coat.tres`'s is not;
`numbered.tres` writes `reward_regard = 8` for a float field. No single rule
reproduces all of it, so the writer does not invent one — it reads the file it is
about to overwrite and keeps that file's own shape: which properties were
written, whether a dictionary was inline, whether a whole float was written
without its decimal point. A value you actually change is always written, in
canonical form. Result: every file round-trips byte-for-byte, and new
hand-authored content keeps whatever style it was written in.

**Dialogue trees are excluded.** Their content survives a round trip, but the
`[sub_resource]` blocks come out in dependency order rather than the author's
grouping — a whole-file diff. No panel edits dialogue, so this is a boundary,
not a bug. Teach the writer to reuse the original block order before building a
dialogue editor.

---

## What writes to the game

Nothing happens without a click. In one place the tool writes GDScript rather
than data, and that one is worth knowing about:

| Panel | Button | Writes |
|---|---|---|
| Items / Skills / Quests / Recipes | Save, New, Duplicate | the `.tres` in `resources/` |
| World Clock | Save entropy_default.tres | `resources/entropy_default.tres` |
| Worldgen | **Apply defaults to game** | **rewrites `scripts/worldgen/terrain_generator.gd`** |
| Models | Copy into game assets/models | copies a file into `assets/models/` |

The worldgen one is unavoidable: `TerrainGenerator`'s parameters are plain `var`s
with hardcoded defaults, not `@export`s on a Resource, so there is no file to
save — tuning can only be persisted by editing the script. It asks first, shows
every value it will change, refuses to write unless every parameter's declaration
line matches exactly, and re-parses the file afterwards to confirm the generator
still compiles and reads back what was asked for. It still changes the shape of
every seed in the game. If worldgen tuning becomes routine, promote those
parameters to a `TerrainConfig` Resource and this button becomes an ordinary
`.tres` save.

The Character panel writes nothing. It deliberately does not assign
`CharacterState.data`: that autoload's `_process()` ticks `play_time` and calls
`save()` on a timer, so handing it a scratch character would spit save files out
of a design tool. Skill gating goes through `SkillDefinition.is_unlockable(player)`,
which takes the player explicitly — the real gate, no global state.

---

## Panels

- **Worldgen** — the game's real `TerrainGenerator`, live. Seed, extent, the six
  noise parameters, hub anchors. Reports the fingerprint, vertex count and
  generation time. Drag to orbit, wheel to zoom, middle-drag to pan.
- **Items / Skills / Quests / Recipes** — one `ContentPanel` class serves all
  four, because the form and the validation both come from the resource itself.
- **World Clock** — tune `EntropyConfig` and watch which settlement folds and on
  which death, per hub, with wells repaired or not. The maths is the game's
  (`spread_for_death`, `siege_for_hub`, `HubState.apply_siege`); only the loop
  around it is restated, mirroring `WorldState._advance_entropy()` without its
  save/restock/close side effects. Keep the two in step.
- **Character** — build a Candidate through the game's real `PlayerSaveData` API
  and read the derived numbers.
- **Models** — load any `.glb`/`.gltf` off disk, play its animations at any
  speed, check its scale against a 1.8 m reference standing on a one-metre grid.
  Runtime-loaded, so nothing is imported. `--model=<path>` opens a file on
  launch. `tool/make_test_model.tscn` writes an animated .glb to test against
  while the game still ships no models; delete it once there are real ones.

There is no hub editor, on purpose. `hub_catalog.gd` says it plainly: *"Six
entries. Six. This is deliberately small enough that hand-placing them in the
Godot scene editor beats writing a custom world-creation tool — custom authoring
tooling only amortises somewhere north of fifty locations."* Hub identity is a
const block in GDScript, and editing it would mean generating code against its
author's explicit judgement. What you would actually have wanted a hub editor
for — seeing how `exposure` and population decide who dies first — is the World
Clock panel.

---

## Screenshots without a human

The screenshots above were produced by the tool itself:

```
godot --path . --shot=out.png --shot-tab=0
```

Renders a tab and writes a PNG. `--shot-tab=<n>` picks which one (0 = Worldgen).
Needs a real window; `--headless` has no renderer.

---

## Layout

```
tool/
  main.gd / main.tscn      shell: header + tab container
  core/                    inspector, tres_writer, orbit_view, line_chart, theme
  panels/                  one file per tab (worldgen, content, entropy, character, model)
  stubs/                   game_director_stub.gd — the one autoload that is faked
  validate.gd / .tscn      the headless regression test
docs/                      screenshots for this README
scripts/  resources/  scenes/   junctions into the game (not committed)
```

---

## License

Released under the [MIT License](LICENSE) © 2026 Murat Demirci.

The tool's own code (`tool/`) is what this license covers. The game project it
edits is separate and is not included in or licensed by this repository.
