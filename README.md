# Silo Everywhere

Silo Everywhere lets you make silage wherever you want in Farming Simulator 25: no bunker silo, nothing to place beforehand.

Tip your chaff or grass on the ground, compact the heap, cover it and let it ferment. The mod detects the heap automatically and shows fill level, compaction and fermentation in the help text, just like at a normal bunker silo.

If you want clean edges, you can put a virtual silo frame around the heap. It keeps the material inside, like the walls of a bunker silo, but vehicles and players can drive straight through it.

## Features

- Silage heaps anywhere on the ground, no bunker silo needed
- Automatic heap detection while tipping
- Compaction by driving over the heap, based on vehicle weight and number of passes
- Loose material tipped on top lowers the compaction until it has been rolled as well
- Covering with a confirmation dialog
- Fermentation over time, then opening the heap to get the finished silage
- The tarp can be taken off before fermentation is finished (fermentation is lost)
- Silo frame: invisible walls that keep the heap in shape, adjustable with the numpad
- Frames can be set up before the first load is tipped
- Optional automatic frame on the first compaction pass
- Support for several silage types (grass, alfalfa, clover, chopped maize, CCM, compost)
- Compatible with Real Silage and Advanced Silage Types
- Multiplayer/server support

## How It Works

### Tipping

Unload chaff, grass or another silage input on the ground. The heap is detected automatically and appears in the help text as soon as you are close to it.

Swaths laid by mowers, tedders and rakes are ignored, so a mowed meadow never turns into a silage heap by accident. Forage harvesters and loader wagons count as normal.

Heaps inside a real bunker silo are left to the base game.

### Compacting

Drive over the heap with a tractor, wheel loader or roller. The heavier the vehicle and the more often you drive over it, the better the compaction. Vehicles with a compacter (e.g. a silage roller) compact faster.

The edges next to the frame walls are compacted along with the rolled area beside them, because wheels can't reach them directly.

Material tipped on a compacted heap later is loose. The compaction of that spot drops by the share of new material (example: 10,000 l at 100 % plus 5,000 l fresh = about 67 %) and has to be rolled again.

### Covering

Stand next to the heap and press the activate key (default **R**) to cover it. You are asked once more before the tarp goes on.

Requirements:

- at least 98 % compaction (with Real Silage: any compaction, but poor compaction spoils silage)
- at least 10 m³ of visible material
- without a frame the heap must be at least 1 m high (swaths and flat leftovers can't be covered)

### Fermentation

A covered heap ferments for one in-game period (24 hours × days per period). The progress is shown in the help text.

While the heap is still fermenting, you can take the tarp off again with the activate key. You are asked first. The fermentation is lost, the heap is raw material again and the compaction stays.

### Opening

When fermentation is finished, press the activate key at the heap to open it. The tarp is removed and the finished silage can be loaded.

## Silage Types

What a heap ferments into depends on its input. A type is only used if it exists in the game (base game, map or other mods):

| Input | Output |
|---|---|
| Chaff | Silage |
| Grass windrow / silo grass | Grass silage (fallback: silage) |
| Alfalfa | Alfalfa silage |
| Clover | Clover silage |
| Chopped maize | Fermented chopped maize |
| CCM raw | CCM |
| Raw compost | Compost |

A heap always gets one silage type: the input with the most material in it wins.

## Silo Frame

Press **Ctrl+R** on foot to start editing a frame:

- near a heap, the frame is fitted around it automatically
- without a heap nearby, a 30 × 10 m frame appears in front of you, so you can set up the silo before the first load arrives
- near an existing frame, that frame is edited

Default keys while editing:

| Key | Action |
|---|---|
| Num 6 / Num 4 | longer / shorter |
| Num 8 / Num 2 | wider / narrower |
| Num 7 / Num 9 | rotate left / right |
| Num + / Num - | move forward / back |
| Num 1 / Num 3 | move left / right |
| Num 5 | fit to heap |
| Num * | confirm |
| Num , | delete |
| Ctrl+R | cancel |

All keys can be changed in the game's control settings.

The frame walls only block heap material. Vehicles and players drive through them. Material that still ends up outside the frame is put back along the inner edge.

A frame is removed automatically once its heap has been used up completely. Empty frames that never had a heap stay until you delete them.

## Real Silage

With Real Silage active:

- covering needs silo sacks on pallets near the heap (1.5 sacks per metre of heap edge)
- if Real Silage requires it, a foil rack with silo foil and underlay foil has to stand next to the heap
- each silo sack can be used 3 times; when the heap is opened (or the tarp is taken off early), the sacks that are still good are put back on pallets
- poor compaction can spoil part of the silage when the heap is opened
- the compaction grid can be shown on the heap

## Advanced Silage Types

The silage mappings of Advanced Silage Types are merged into the mod's own list, so its additional silage types work on ground heaps as well.

## Console Commands

```txt
seShowFrames
seShowFrames true
seShowFrames false
```

Shows or hides the line of confirmed frames. Without a value it toggles. This is a client setting and is kept in the modSettings folder.

```txt
seAutoFrame
seAutoFrame true
seAutoFrame false
```

Turns the automatic frame on or off: a frame is placed around a heap on its first compaction pass. Host/server only, saved with the savegame.

## Notes

The heap state (compaction, fermentation, frames) is saved in `siloEverywhere.xml` in the savegame folder.

In multiplayer the server handles all heaps and frames. Clients see the current state and can cover, open and edit frames as usual.

## Support

Support on: https://discord.gg/C9yRZmQ6M3

More Tools from me: https://download.simutools.de/

## Usage Terms

Copyright (C) 2026 Nico B / SimuTools

This repository is provided for review, testing, issue reporting and contribution purposes only.

You may:
- view the source code
- use it privately for testing
- submit issues and pull requests

You may not, without explicit written permission:
- redistribute this mod
- reupload this mod
- publish modified versions
- repack this mod into other mod packs
- sell or commercially use this mod
- remove or alter author credits

Official distribution is only allowed by Nico B / SimuTools.

All rights reserved.
