# EasyCast for OctoWoW Forever

Bind spells to five mouse buttons and both wheel directions for friendly and hostile units separately.

**0.3.0-alpha · Interface 16001 · VanCleef**
Tested with simulated Lua events. In-game verification is pending.

## Installation

Exit the game. Clone this repository into the Forever client's `Interface/AddOns` folder, or extract the GitHub ZIP and rename the extracted directory to `EasyCastForever`. Check the exact case and layout:

`Interface/AddOns/EasyCastForever/EasyCastForever.toc`

EasyCore is included. No extra downloads or other Easy add-ons are required. Keep Vanilla versions in the Vanilla client.

## First steps

Open `/ec` outside combat and drag a spell from your spellbook onto a binding. Right-click removes it. Combine Shift, Ctrl and Alt as needed. Try a heal on your normal player portrait first. Check the recipient and whether your target stays selected.

- Portraits uses the default player, target, party and pet frames. Previously saved spells apply here, including left and right clicks. Turn Portraits off to release them. Native click-cast spells and macros take precedence.
- A regular drop uses the highest learned rank when identifiable in the spellbook. Hold Shift **while dropping** to lock that rank. Choose modifiers with the buttons above the list. Existing spell IDs stay saved.
- World enables middle and 4/5. For older 4/5-only profiles switch World off and on to include middle. **Left/right + key** and **Wheel** are separate opt-ins. Plain left/right in the world stay native. Assigned combinations are reserved globally, even over empty ground. A modified drag can cast on release. Use unmodified clicks for the camera, movement and vendors; bind Shift + wheel to keep ordinary zoom.
- **Enemy: Direct** casts on the hostile mouseover. **Enemy: Target** requires a hostile mouseover and a living selected enemy; the selected enemy receives the spell, even when hovering a different enemy. Portraits use their own unit.
- The horizontal hint uses green/red edges, a cooldown sweep with remaining time where available, and range/resource warnings. It does not recolor character models. Check the target indicator. `/ec test` shows a 60-second checklist with **real casts** enabled. Finish with `/ec report`.
- **Self-cast** (off by default): choose Shift, Ctrl or Alt. This opens that modifier's bindings. Drag a heal to Friendly → Middle, then hold only that modifier and click middle over the ground. Keep the modifier pressed through release. Self-cast directly targets you, even over enemies. It does not need your model to be mouse-targetable. Hostile bindings on that modifier stay saved; portraits and other modifier combinations retain normal behavior.
- For ordinary world clicks, friendly casts require a party or raid member or their pet. For other friendly units use a portrait. Release over the same side (friendly/hostile) with the same modifiers; the unit at release is used. A missing unit or switching sides cancels the gesture. Each world binding now carries its own modifier, even if the click handler cannot see the key. In the report, `binding` is the matched combination and `held` is the last independent modifier sample. A detected change cancels a held click; changes within one frame may not be observed.
- Start `/ec primary` outside combat. Follow the gold row in the click-through guide on empty ground. Try each gesture with left, then right. OK means recorded, not necessarily recognized. Use `/ec back` to repeat the previous step. `/ec report` ends the test and opens the log. EasyCast spells pause for up to 90 seconds; if the test ends in combat they resume after combat. Normal WoW actions remain live.
- `LOOK` and `TURN` remember a native camera event even if it ended before release. `HIDDEN` flags a hidden cursor separately. `SHORT` means under 150 ms and at most 6 px without those signals. `BOTH` takes priority. `poll` edges are estimates if an event is missing. No names or unit IDs are saved.
- `/ec pad` stops immediately without changing bindings if the client refuses click propagation. Otherwise, outside combat: four guided gestures over empty ground. Start each at the gold cross. The small test button requests click propagation and logs secure callbacks as PAD DOWN/UP without any spell action. Camera movement inside this area is experimental. Ordinary WoW interactions remain possible. Finish with `/ec report`, even if the camera did not move. The test stops on combat entry or after 90 seconds.
- Compare LOOKING/TURNING events on stationary clicks and quick turns. `MOTION` reports sampled cursor deltas (peak and sum are not raw mouse travel), maximum character heading change in degrees, whether the cursor was hidden, and the first loss of a mouseover in ms. A moving unit can also leave the pointer. Neither the events nor a lost mouseover trigger spells. `?` = unavailable, `-` = no loss observed.
- `/ec mouse` opens a click-through live inspector for 60 seconds. Compare Mouseover, World cursor and the visible tooltip without clicking. Names appear locally only. “Own character?” compares the mouseover ID to yours. “?” means unknown. Type `/ec mark` while hovering to save a numbered sample with cursor position. Repeat `/ec mouse` to stop, or use `/ec report`.
- `/ec trace` records normal gameplay for up to 60 seconds. Spells remain active. `/ec debug` also prints live events. `/ec report` stops capture and opens the last log for copying (Ctrl+A, Ctrl+C). The last report survives `/reload` on the same character. No upload, names or GUIDs.
- To test self-cast, assign the same friendly spell on the **chosen modifier** to Middle, Button 4 and Button 5. Try each over open ground and an enemy. Compare `want` with `active`, then the EC DOWN/UP decision with client spell IDs. A UI error or a click alone cannot identify a cast. `self now` and `self <150ms` are observations only. An unbound self-cast combination remains available to WoW.

Drag the title bar to move a window. Use `/ec reset` to reset positions only. `/ec profile` lists profiles for this character. `/ec profile Tank` selects Tank, copying the current settings only if the name is new. Type `/reload` to apply. Use `/ec profile default` and reload to return to the original settings. The alternative command is `/ecf`.

## Deutsch

Belege fünf Maustasten und beide Mausradrichtungen getrennt für freundliche und feindliche Einheiten.

Die Alpha wurde in Lua simuliert. Der Spieltest steht noch aus. Spiel beenden, entpackten GitHub-Ordner in `EasyCastForever` umbenennen und direkt in den Forever-Ordner `Interface/AddOns` legen. Groß- und Kleinschreibung beachten. EasyCore ist enthalten.

Öffne außerhalb des Kampfes `/ec` und ziehe Zauber aus dem Zauberbuch auf die gewünschten Felder. Rechtsklick entfernt eine Belegung. Shift, Strg und Alt lassen sich kombinieren. Teste eine Heilung zuerst auf deinem normalen Spielerporträt. Prüfe Empfänger und Zielauswahl.

- „Porträts“ nutzt die WoW-Standardrahmen für dich, dein Ziel, die Gruppe und Begleiter. Vorhandene Belegungen gelten dort auch für Links- und Rechtsklick. Abschalten gibt sie wieder frei. Zauber und Makros der WoW-Klickbelegung haben Vorrang.
- Normal ablegen: höchster erlernter Rang, sofern im Zauberbuch erkennbar. Shift **beim Ablegen** fixiert den Rang. Zusatztasten über die Knöpfe oberhalb der Liste auswählen. Gespeicherte Zauber-IDs bleiben erhalten.
- Welt aktiviert Mitte und 4/5. Bei alten 4/5-Profilen einmal aus- und einschalten. **Links/Rechts + Taste** und **Mausrad** sind getrennt zuschaltbar. Links/Rechts ohne Zusatz bleiben in der Welt bei WoW. Belegte Kombinationen sind global reserviert, auch über leerem Boden. Ziehen mit Zusatz kann beim Loslassen zaubern. Kamera, Laufen und Händler ohne Zusatz bedienen. Shift + Rad lässt den normalen Zoom frei.
- **Feind: Direkt** trifft den Gegner unter der Maus. **Feind: Auswahl** benötigt ein feindliches Mausziel und einen lebenden ausgewählten Gegner. Der Zauber trifft den ausgewählten Gegner, auch wenn ein anderer unter der Maus steht. Auf Porträts gilt deren Einheit.
- Der horizontale Hinweis hat grüne/rote Ränder, Abklinguhr, Restzeit und Hinweise zu Distanz und Ressourcen, soweit verfügbar. Die Spielfiguren selbst werden nicht eingefärbt. `/ec test` zeigt 60 Sekunden lang die Testschritte mit **aktiven Zaubern**. Mit `/ec report` abschließen.
- **Selbstzauber** (standardmäßig aus): Wähle Shift, Strg oder Alt. Der Editor zeigt dann die passende Belegung. Lege eine Heilung unter Freundlich → Mitte ab. Halte beim Mittelklick auf freien Boden nur diese Zusatztaste bis nach dem Loslassen gedrückt. Die Heilung gilt dir, auch über Gegnern und wenn der Client deine Figur nicht als Mausziel meldet. Feindliche Belegungen bleiben gespeichert. Porträts und andere Tastenkombinationen funktionieren wie bisher.
- Normale freundliche Weltzauber gelten nur für Gruppen- und Schlachtzugsmitglieder samt Begleitern. Für andere freundliche Einheiten das Porträt verwenden. Es zählt die Einheit beim Loslassen. Fehlendes Ziel und Wechsel zwischen Freund und Feind brechen ab. Die Weltbelegung bestimmt die Zusatztasten, auch wenn sie beim Klick nicht mehr lesbar sind. Im Bericht steht `binding` für die erkannte Kombination und `held` für den zuletzt separat erfassten Tastenzustand. Ein erkannter Wechsel bricht den Klick ab. Änderungen innerhalb eines Bildes können unbemerkt bleiben.
- Starte `/ec primary` außerhalb des Kampfes. Folge auf freiem Boden der goldenen Zeile im Testfenster. Es fängt keine Klicks ab. Teste jede Geste erst links, dann rechts. OK bedeutet aufgezeichnet, nicht zwingend richtig erkannt. `/ec back` wiederholt den vorigen Schritt. `/ec report` beendet den Test und öffnet den Bericht. EasyCast-Zauber pausieren bis zu 90 Sekunden, bei Testende im Kampf bis zum Kampfende. Normale WoW-Aktionen bleiben aktiv.
- `LOOK` und `TURN` merken sich den Kamerastart bis zum Loslassen. `HIDDEN` kennzeichnet einen ausgeblendeten Zeiger separat. `SHORT` bedeutet unter 150 ms und höchstens 6 Pixel ohne diese Signale. `BOTH` hat Vorrang. `poll` kennzeichnet geschätzte Zeitpunkte. Namen und Einheiten-IDs werden nicht gespeichert.
- `/ec pad` endet bei fehlender Klickweitergabe sofort ohne Änderung der Belegung. Sonst außerhalb des Kampfes: Vier Gesten über freiem Boden. Beginne jeweils am goldenen Kreuz. Die kleine Testfläche soll Klicks an WoW weitergeben und protokolliert geschützte Klicks als PAD DOWN/UP ohne Zauberaktion. Ob die Kamera dort reagiert, ist Teil des Tests. Normale WoW-Aktionen sind möglich. Mit `/ec report` abschließen, auch wenn die Kamera still blieb. Der Test endet bei Kampfbeginn oder nach 90 Sekunden.
- Vergleiche LOOKING und TURNING bei ruhigem Klick und schneller Drehung. `MOTION` zeigt die Summe der gemeldeten Zeigerbewegungen (kein direkter Mausweg), die maximale Richtungsänderung der Figur in Grad, ob der Zeiger unsichtbar war und wann das Mausziel erstmals verschwand (ms). Auch eine laufende Einheit kann den Zeiger verlassen. Die Diagnose löst keine Zauber aus. `?` = nicht verfügbar, `-` = kein Verlust beobachtet.
- `/ec mouse` zeigt 60 Sekunden lang Mausziel, Weltcursor und sichtbaren Tooltip getrennt an. Das Fenster fängt keine Klicks ab. Namen sind nur lokal sichtbar. „Eigene Figur?“ vergleicht die Kennung des Mausziels mit deiner. „?“ bedeutet unbekannt. Mit `/ec mark` ohne Klick eine nummerierte Momentaufnahme samt Mausposition festhalten. Erneut `/ec mouse` zum Beenden oder `/ec report` für den Bericht.
- `/ec trace` zeichnet bis zu 60 Sekunden normales Spiel auf. Zauber bleiben aktiv. `/ec debug` zeigt zusätzlich Live-Ereignisse. `/ec report` beendet die Aufnahme und öffnet den letzten Bericht zum Kopieren (Strg+A, Strg+C). Der Bericht bleibt beim selben Charakter nach `/reload` erhalten. Kein Upload, keine Namen oder GUIDs.
- Für den Selbstzaubertest denselben freundlichen Zauber **mit der gewählten Zusatztaste** für Mitte, Maus 4 und 5 belegen. Auf freiem Boden und über einem Gegner probieren. `want` mit `active` vergleichen, danach EC DOWN/UP mit den Zauber-IDs vom Client. Ein Klick oder eine Fehlermeldung allein verrät nicht, welcher Zauber ausgelöst wurde. `self now` und `self <150ms` dienen nur der Beobachtung. Unbelegte Selbstzauber-Kombinationen bleiben für WoW frei.

Fenster an der Titelleiste verschieben. `/ec reset` setzt nur Positionen zurück. `/ec profile` listet die Profile dieses Charakters auf. `/ec profile Tank` wählt Tank und kopiert bei einem neuen Namen die aktuellen Einstellungen. Mit `/reload` anwenden. Mit `/ec profile default` und erneutem Laden kommst du zurück. Alternativer Befehl: `/ecf`.

## License

See [LICENSE](LICENSE). For OctoWoW; use on official Blizzard-operated services is excluded.
