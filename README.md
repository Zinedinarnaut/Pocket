# Pocket

Pocket is a Mac menu bar app that lets Pokémon wander around your desktop. When two get close, they stop to say hello.

<p align="center">
  <img src="Previews/Greeting.gif" width="784" alt="Zekrom and Reshiram walk up to each other and exchange hearts at sunset">
</p>

## Build and run

You'll need macOS 27 or later, Xcode with Swift 6.4, and the Metal toolchain. The sprites for all 161 Pokémon are included, so Pocket works offline.

```sh
git clone https://github.com/Zinedinarnaut/Pocket.git
cd Pocket
./script/build_and_run.sh
```

The script builds and opens `dist/Pocket.app`. You can drag it into Applications after the first build.

## On the desktop

Click the ball in the menu bar to open the [party controls](Previews/Party.png). Use **+** to add a Pokémon, then **Roam all** to get everyone moving. You can have up to six at a time.

| Mew and Jirachi roaming | Eevee, Pikachu and a sleeping Snorlax |
|:---:|:---:|
| ![Mew and Jirachi flying over a moonlit lake](Previews/Roaming.gif) | ![Pikachu reacts to a click while Eevee walks and Snorlax naps](Previews/Activities.gif) |

- **Click** a Pokémon to pet it. **Double-click** to change its size or activity.
- **Drag** one to park it somewhere. Pick **Roam** to get it moving again.
- **Follow** keeps it near your pointer. **Notch** puts it beside the camera.
- **Auto** lets each Pokémon follow its own two-day routine.

To see a greeting, drag two awake Pokémon next to each other. They'll take turns hopping, then go back to what they were doing. You can turn greetings off in the gear menu.

If a Pokémon gets in the way, turn on **Click through all Pokémon** in the gear menu. If everyone stays still, check **Reduce Motion** in macOS Accessibility settings. It pauses roaming and greetings.

## Tests

```sh
swift test
./script/build_and_run.sh --self-test
```

The second command opens a hidden copy of Pocket with separate preferences. It checks the desktop windows and renders ten poses per Pokémon through Metal. Tested on an M4 Mac running macOS 27.4.

## Credits

The sprites, catalogue and daily routines come from CanvasWall. The [artwork credits](Resources/companion-credits.txt) list the artists and link to each Pokémon in [SpriteCollab](https://github.com/PMDCollab/SpriteCollab/tree/9188edfeea6d651a226e4b1f44b66c31c0dbe892).

Pocket is an unofficial, non-commercial fan project. Pokémon and the artwork belong to their respective owners.
