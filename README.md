# Pocket

Pocket is a Mac menu bar app that lets Pokémon wander around your desktop. When two get close, they stop to say hello.

**[Download Pocket 1.4 for Mac](https://github.com/Zinedinarnaut/Pocket/releases/download/v1.4/Pocket-1.4-arm64.dmg)** · Apple silicon · macOS 27 or later

![Zekrom and Reshiram stop to greet each other on the desktop](Previews/Greeting.gif)

## Install

Open the DMG, drag **Pocket** into **Applications**, then open it from there. Look for the little ball in the menu bar. All 161 Pokémon are included and the app works offline.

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

The second command opens a hidden copy of Pocket with separate preferences. It checks the desktop windows and renders ten poses per Pokémon through Metal. Tested on an M4 Mac running macOS 27.4.

## Credits

The sprites, catalogue and routines come from CanvasWall. The [artwork credits](Resources/companion-credits.txt) list the artists and link to each Pokémon in [SpriteCollab](https://github.com/PMDCollab/SpriteCollab/tree/9188edfeea6d651a226e4b1f44b66c31c0dbe892).

The demos use Pocket's Metal renderer and staged movements on a sample desktop.

Pocket is an unofficial, non-commercial fan project. Pokémon and the artwork belong to their respective owners.
