# EasyCast for OctoWoW Forever

Bind spells to five mouse buttons for friendly and hostile units separately.

**0.2.3-alpha · Interface 16001 · VanCleef**
Tested with simulated Lua events. In-game verification is pending.

## Installation

Exit the game. Clone this repository into the Forever client's `Interface/AddOns` folder, or extract the GitHub ZIP and rename the extracted directory to `EasyCastForever`. Check the exact case and layout:

`Interface/AddOns/EasyCastForever/EasyCastForever.toc`

EasyCore is included. No extra downloads or other Easy add-ons are required. Keep Vanilla versions in the Vanilla client.

## First steps

Open `/ec` outside combat and drag a spell from your spellbook onto a binding. Right-click removes it. Combine Shift, Ctrl and Alt as needed. Try a heal on your normal player portrait first. Check the recipient and whether your target stays selected.

- Portraits uses the default player, target, party and pet frames. Previously saved spells apply here, including left and right clicks. Turn Portraits off to release them. Native click-cast spells and macros take precedence.
- Optional world bindings reserve assigned Mouse 4/5 combinations globally, even without a valid mouseover unit. Disable them to release those keys.
- `/ec debug` shows clicks, assigned spell IDs and player cast events in local chat for 30 seconds. Repeat to stop early. A click alone is not proof of a cast.

Drag the title bar to move a window. Use `/ec reset` to reset positions only. `/ec profile` lists profiles for this character. `/ec profile Tank` selects Tank, copying the current settings only if the name is new. Type `/reload` to apply. Use `/ec profile default` and reload to return to the original settings. The alternative command is `/ecf`.

## Deutsch

Belege fünf Maustasten getrennt für freundliche und feindliche Einheiten.

Die Alpha wurde in Lua simuliert. Der Spieltest steht noch aus. Spiel beenden, entpackten GitHub-Ordner in `EasyCastForever` umbenennen und direkt in den Forever-Ordner `Interface/AddOns` legen. Groß- und Kleinschreibung beachten. EasyCore ist enthalten.

Öffne außerhalb des Kampfes `/ec` und ziehe Zauber aus dem Zauberbuch auf die gewünschten Felder. Rechtsklick entfernt eine Belegung. Shift, Strg und Alt lassen sich kombinieren. Teste eine Heilung zuerst auf deinem normalen Spielerporträt. Prüfe Empfänger und Zielauswahl.

- „Porträts“ nutzt die WoW-Standardrahmen für dich, dein Ziel, die Gruppe und Begleiter. Vorhandene Belegungen gelten dort auch für Links- und Rechtsklick. Abschalten gibt sie wieder frei. Zauber und Makros der WoW-Klickbelegung haben Vorrang.
- Optionale Weltklicks reservieren belegte Kombinationen mit Maus 4/5 global, auch ohne passendes Ziel unter der Maus. Abschalten gibt sie frei.
- `/ec debug` zeigt 30 Sekunden lang Klicks, zugeordnete Zauber-IDs und eigene Zauberereignisse im lokalen Chat. Wiederholen zum Beenden. Ein Klick allein bestätigt keinen Zauber.

Fenster an der Titelleiste verschieben. `/ec reset` setzt nur Positionen zurück. `/ec profile` listet die Profile dieses Charakters auf. `/ec profile Tank` wählt Tank und kopiert bei einem neuen Namen die aktuellen Einstellungen. Mit `/reload` anwenden. Mit `/ec profile default` und erneutem Laden kommst du zurück. Alternativer Befehl: `/ecf`.

## License

See [LICENSE](LICENSE). For OctoWoW; use on official Blizzard-operated services is excluded.
