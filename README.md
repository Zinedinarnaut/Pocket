# Pocket

Pocket lets up to six Pokémon wander around your Mac desktop. When two get close, they stop to say hello. On macOS 27, they can [keep roaming on your Lock Screen](#on-the-lock-screen) too.

**[Download Pocket 1.5 for Mac](https://github.com/Zinedinarnaut/Pocket/releases/download/v1.5/Pocket-1.5-arm64.dmg)** · Apple silicon · macOS 27 or later · [Release notes](https://github.com/Zinedinarnaut/Pocket/releases/tag/v1.5)

![Zekrom and Reshiram stop to greet each other on the desktop](Previews/Greeting.gif)

## Install

Open the DMG and drag **Pocket** into **Applications**. If you're updating, quit Pocket first and replace the old copy. Your party and settings carry over.

Open Pocket from Applications and look for the little ball in the menu bar. All 161 Pokémon are included and the app works offline.

This build has an ad hoc signature and hasn't been notarized by Apple. macOS may block it on first launch. Read [Apple's guide to opening downloaded apps](https://support.apple.com/en-us/102445) before deciding whether to open it.

## On the desktop

Click the ball to open the [party controls](Previews/Controls.png). Use **+** to add up to six Pokémon, then choose **Roam all**. Drag one to park it somewhere and the others will keep moving.

![Bulbasaur, Charmander and Squirtle taking separate routes across the desktop](Previews/Roaming.gif)

Double-click a Pokémon to change its size or activity. Here, Eevee follows the pointer, Pikachu gets a pat and Snorlax sleeps through it.

![Eevee follows the pointer as Pikachu reacts to a click and Snorlax naps](Previews/Activities.gif)

- **Notch** puts one Pokémon beside the camera.
- **Auto** follows each Pokémon's own two-day routine.
- **Click through all Pokémon** lets you work in the windows underneath.

If everyone stays still, check **Reduce Motion** in macOS Accessibility settings. It pauses roaming and greetings.

<details>
<summary>See the menu bar controls</summary>

![Pocket's party controls open above Zekrom and Reshiram](Previews/Controls.png)

[Full-size panel](Previews/Party.png)

</details>

## On the Lock Screen

Lock Screen roaming is off by default. Leave Pocket running while you try it on macOS 27.

1. Click the ball in the menu bar. Pick a Pokémon and set **Position** to **Roam**, or choose **Roam all** for the whole party.
2. Click the gear and turn on **Roam on Lock Screen (Experimental)**.
3. Press **Control–Command–Q** to lock your Mac.

Only roaming Pokémon appear. If you use **Auto**, they show up during their walking hours. They stay clear of the clock and sign-in area, ignore clicks and pause when the display sleeps. Unlock your Mac and they pick up where they left off on the desktop.

Pocket remembers the switch and leaves your wallpaper, screen saver and sign-in settings alone. This feature uses private macOS windowing APIs and may stop working after a system update.

## Build from source

You'll need Xcode with Swift 6.4 and the Metal toolchain.

```sh
git clone https://github.com/Zinedinarnaut/Pocket.git
cd Pocket
./script/build_and_run.sh
```

The script builds and opens `dist/Pocket.app`. To package a disk image instead, install `dmgbuild` and run `./script/build_and_run.sh --dmg`.

## Tests

```sh
swift test
./script/build_and_run.sh --self-test
```

The second command opens a hidden copy of Pocket with separate preferences. It checks the desktop windows, simulates locking and unlocking, and renders ten poses per Pokémon through Metal. The check never locks your Mac.

## Credits

The sprites, catalogue and routines come from CanvasWall. The [artwork credits](Resources/companion-credits.txt) list the artists and link to each Pokémon in [SpriteCollab](https://github.com/PMDCollab/SpriteCollab/tree/9188edfeea6d651a226e4b1f44b66c31c0dbe892).

The demos use Pocket's Metal renderer and staged movements on a sample desktop.

The Lock Screen integration adapts [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) by Lakr Aream, used under the [MIT license](Resources/SkyLightWindow-LICENSE.txt).

Pocket is an unofficial, non-commercial fan project. Pokémon and the artwork belong to their respective owners.
