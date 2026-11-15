# Gameplay Setup Package

This folder contains the self-contained gameplay scene package (`gameplay_setup.tscn`) designed for rapid level design.

## How to Use in Any New Level

1. Open or create your new level scene (e.g. `res://world/level_02.tscn`).
2. Drag and drop `res://gameplay/gameplay_setup.tscn` into the scene tree as a child of your level root.
3. Move `GameplaySetup` in the 3D viewport to where you want the player to spawn.
   - The red arrow (+X) in the 3D viewport represents the player's initial facing direction.
   - Rotate `GameplaySetup` around the Y-axis to change where the player looks upon spawning.
4. (Optional) Customize level settings in the Inspector on the `GameplaySetup` node:
   - **Total Time**: Countdown duration in seconds (default: `20.0`).
   - **Objective Heading**: Heading text shown on the HUD (e.g., `"Objective :"`).
   - **Objective Text**: Mission text (e.g., `"Evacuate to Decontamination Chamber"`).
   - **Play Music**: Enable or disable background music.
   - **Background Music**: Custom audio stream for this specific level.
   - **Music Volume Db**: Audio volume in decibels.

## What's Included Inside `gameplay_setup.tscn`:
- **PlayerStart** (`Marker3D`): Spawns and orients the player along +X.
- **Player** (`CharacterBody3D`): Full FPS player with head bobbing, gasmask lens distortion & breathing overlay.
- **GameUI** (`CanvasLayer`): 20s game loop, countdown logic, win/loss modal screens, and pause menu.
- **UI** (`CanvasLayer`): Industrial HUD showing objective, digital timer, and filter contamination bar.
- **TouchControls** (`CanvasLayer`): Dual-stick touch controls for mobile/touchscreen devices.
- **DebugPanel** (`CanvasLayer`): F3 diagnostic debug overlay.
- **InGameMusicPlayer** (`AudioStreamPlayer`): Background music player.
