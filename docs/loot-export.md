# Loot-Export-Format `AML1`

Gemeinsamer Vertrag zwischen dem Addon „Angry Murlocs“ (schreibt) und www.murlocs.eu (liest). Eine identische Kopie liegt im Addon-Repo unter `docs/loot-export.md`, die Beispieldateien liegen in beiden Repos. Ändert sich etwas, dann in beiden Repos gleichzeitig. Ein inkompatibler Wechsel bekommt `AML2`.

## Hülle

```
!AML1!<base64>!<adler32>
```

- `<base64>`: Standard-Alphabet (`A–Z a–z 0–9 + /`) mit `=`-Padding, ohne Zeilenumbrüche. Es enthält die Nutzdaten als UTF-8.
- `<adler32>`: Adler-32 über die **dekodierten** Nutzdaten-Bytes, 8 Hex-Zeichen klein geschrieben. Der Wert dient nur zum Erkennen von Kopierfehlern.
- Leerzeichen und Zeilenumbrüche vor, nach und innerhalb des Strings ignoriert der Leser, denn manche Chatfenster brechen um.

## Nutzdaten

- Zeilen sind durch `\n` getrennt, am Ende steht kein Zeilenumbruch.
- Felder sind durch `|` getrennt. Felder enthalten nie `|` und keine Steuerzeichen: Der Schreiber entfernt sie.
- Leere optionale Felder sind leer (`||`).
- Zahlen sind ganze Dezimalzahlen. Zeiten sind Unix-Sekunden (UTC).
- Unbekannte Zeilentypen überspringt der Leser. Zusätzliche Felder am Zeilenende ignoriert er.

| Typ | Felder                                                                                 | Bedeutung                                                  |
| --- | -------------------------------------------------------------------------------------- | ---------------------------------------------------------- |
| `H` | `1`, exportId, plündermeister, exportiertUm, addonVersion                              | Kopf, genau einmal, erste Zeile. Feld 1 ist die Formatversion. |
| `R` | start, ende, instanz                                                                   | Raidabend; ende ist leer, solange er läuft.                |
| `B` | encounterId, boss, um                                                                  | Boss besiegt.                                              |
| `I` | entryId, itemId, itemName, quality (0–5), gedropptUm, encounterId (optional)           | Ein Item, das verteilt wird.                               |
| `L` | entryId, spieler, wurf (1–100), um, getragenesItemId (optional)                        | Ein Wurf. Nach einem Gleichstand würfelt man nach, dann gibt es mehrere `L` pro Spieler. |
| `W` | entryId, gewinner, um, art, wurf (optional), vorherItemId (optional), vorherName (optional) | Zuweisung. art: `roll`, `manual`, `trade`, `disenchant`, `bank`. |
| `D` | entryId, empfänger, um, weg                                                            | Übergeben. weg: `master` (Plündermeister-Loot) oder `trade`. |

- `entryId` = `<plündermeister>-<unix>-<zähler>`, eindeutig über alle Abende und Plündermeister.
- Ein Wurf ist eindeutig durch entryId, spieler und um.
- Gibt es mehrere `W` oder `D` zu einer entryId, gilt die mit der spätesten Zeit.
- Namen sind Charakternamen ohne Realm-Suffix, zum Beispiel `Grubb Steinfaust`.
- Die Webseite führt Strings zusammen. Derselbe String zweimal, ein späterer String desselben Abends oder der String eines zweiten Plündermeisters zählen nie doppelt.

## Beispiel

- `loot-export-fixture.payload.txt`: die Nutzdaten lesbar.
- `loot-export-fixture.txt`: genau der String, den das Addon dafür erzeugt.

Beide Testsuiten prüfen dieses Paar.
