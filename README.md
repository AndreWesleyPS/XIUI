<img width="800" height="200" alt="XIUIBANNER" src="https://github.com/user-attachments/assets/5a7fd14c-adb1-4a4c-8fb0-0f28c804120c" />
<a href="https://discord.gg/PxsTH7ZR97"><img width="800" height="133" alt="Discord" src="https://github.com/user-attachments/assets/8b11b946-7b6d-402c-b19d-a3c24021dddc" /></a>

A modern UI replacement addon for Final Fantasy XI (Ashita v4). XIUI replaces the default HUD elements with clean, customizable alternatives — all configurable in-game via `/xiui`.

## This fork

[tirem/XIUI](https://github.com/tirem/XIUI) 1.8.5, changed by AndreWesleyPS (December 2026) for playing with a
controller on XI on Anything. All the rest is XIUI, by tirem and its contributors.

- **Satchel with the controller** (L2 + Create), with the look of the menus of the game.
- **Equipment window** (R2 + Create): your character in the middle and the gear around, with **gear sets**.
- **Bridge for the [Skill Book](https://github.com/AndreWesleyPS/ffxi-skillbook)** add-on, to pin skills on the hotbar.
- Smaller changes: XIUI draws under the [Journal](https://github.com/AndreWesleyPS/ffxi-journal), L2 and R2 of the
  DualSense work on XI on Anything, R1 no longer cycles palettes, and an item already in the treasure pool is not
  announced again.

<img src="docs/screenshots/equipment.jpg" alt="The equipment window: the character in the middle and the gear around" width="800">

<img src="docs/screenshots/satchel.jpg" alt="The satchel with the look of the menus of the game" width="560">

The equipment window and the gear sets follow ideas and requests of [XI:HQ](https://github.com/NaturalGhast/xihq) by
NaturalGhast, and the character picture follows [xi-model-viewer](https://github.com/vekien/xi-model-viewer) by vekien,
both GPL-3.0.

To install, download this repository (**Code > Download ZIP**) and copy the files of the `XIUI` folder over your XIUI
1.8.5 in `Ashita\addons\`. The releases linked below are the ones of the original XIUI, without these changes.

## Features

- **Player Bar** — HP, MP, TP with job and level display
- **Target Bar** — Target info with target-of-target, buffs, and debuffs
- **Party List** — Full party display with buffs and debuffs
- **Enemy List** — Nearby engaged enemies with debuff tracking
- **Cast Bar** — Spell/ability cast progress
- **Cast Cost** — MP/TP cost display for actions
- **Pet Bar** — Pet HP, TP, and target info
- **Hotbar** — Configurable action bar with controller/crossbar support
- **EXP Bar** — Experience and limit point progress
- **Inventory** — Bag capacity across all storage types
- **Gil Tracker** — Current gil display
- **Mob Info** — Mob level, type, and aggro info from LandSandBoat, Phoenix, or Horizon
- **Treasure Pool** — Loot display with lot/pass support
- **Notifications** — On-screen alerts for game events

## Install

1. Download the latest release from the [releases page](https://github.com/tirem/XIUI/releases)
2. Extract the zip and copy the `XIUI` folder into your Ashita `addons` directory
3. In-game: `/addon load xiui`
4. Configure: `/xiui`

To auto-load on startup, add `/addon load xiui` to your Ashita script or profile.

## Update

1. Delete the existing `XIUI` folder from your addons directory
2. Extract the new release in its place

Deleting first is recommended — asset paths may change between versions.

Choose **LandSandBoat**, **Phoenix**, or **Horizon** under **Target Bar → Mob Info →
Display Options → Mob Data Source**. Phoenix uses its `live` data; Horizon applies its
overrides to LandSandBoat. All sources ship with XIUI and work offline. See [mob data documentation](XIUI/data/mobs/README.md)
for sources and refresh commands.

Release downloads include the mob datasets. When running from a Git checkout, generate
them once with `python -m pip install -r tools/requirements-mob-data.txt` followed by
`python tools/update_mob_data.py`. Generated datasets are excluded from Git.
