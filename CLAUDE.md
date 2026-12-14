# Werkbank – afspraken voor wijzigingen

Lees eerst `OVERDRACHT.md`: werkwijze, testregels voor echte gegevens, wat nog getest moet worden en open punten.

- De app is alleen voor persoonlijk gebruik. Geen helpteksten, uitleg, footers of voorbeeld-placeholders in de UI;
  alleen labels, gegevens en foutmeldingen.
- Labels van invoervelden: `Color.fieldLabel` (themarol "Veldlabel"; in Standaard #1A8CFF), semibold.
- Kleuren via `ThingsColor` (uit het gekozen thema, `Shared/Design/Theme.swift`), letters via `.font(.werk(size:))` of
  `thingsFont`, nooit `.system(size:)` of vaste hexkleuren voor gewone onderdelen.
- Etiket staat voorop bij elke ontwerpkeuze, ook op de Mac (de eigenaar gebruikt het daar en op de iPhone). Ontwerp en
  bekijk een wijziging eerst in Etiket (`Etiket`, `EtiketParts.swift`: smalle kapitalen voor koppen, limoen alleen als
  vlak met inkt erop, rechthoekig); de andere thema's moeten blijven werken. De Mac-testmodus begint in Standaard:
  zet het thema dus eerst op Etiket.
- Meldingen na een handeling (verzonden, gelogd, ongedaan) via `AppState.announce` (de zwevende pil).
- Een mail (lezen en opstellen) heeft in de lichte weergave altijd een witte achtergrond, in elk thema
  (`ThingsColor.mailPaper`); thema's stylen alleen wat eromheen staat. Eén uitzondering, op verzoek van de eigenaar:
  in Diskette is het papier van een bericht dat je leest stofblauw (`ThingsColor.messagePaper`); een antwoord en het
  opstelvenster blijven ook daar wit. Dat blauw staat verder alleen op de agenda.
- Mail werkt met archiveren: verwerkt, beantwoord of een taak van gemaakt is archiveren. Mappen (Gmail-labels) zijn
  er om te bekijken (de kolom in de mailmodus); bouw geen handelingen om mappen heen.
- Mailmodus (`macOS/MailMode/`): elke handeling heeft een toets (`MailModeAction`, aan te passen in Voorkeuren) en
  eindigt in archiveren en de volgende mail.
- Na elke wijziging: CI moet groen zijn (WerkbankCore-tests, macOS- en iOS-build).
- Draait de sessie op de Mac van de eigenaar en is een wijziging aan de Mac-app gepusht, draai dan zelf
  `./Scripts/update-and-run.sh` (ophalen, bouwen, Werkbank herstarten), zodat de eigenaar dat niet in Terminal hoeft
  te doen. Meld het even: een open Werkbank wordt daarbij afgesloten.

## Algemeen

- Praat Nederlands met de eigenaar, kort en zonder mooier te maken dan het is. UI-teksten, commitberichten,
  OVERDRACHT.md en commentaar in de code ook in het Nederlands.
- De repo is openbaar: geen adressen, klantgegevens, mailadressen, toestel-id's of sleutels in code, commits of
  documenten. Ontwerpen en testgegevens gebruiken verzonnen namen (`voorbeeld.nl`).
- Testregels voor echte gegevens (zie ook OVERDRACHT.md): niets versturen, archiveren, verplaatsen of weggooien in
  echte mailboxen; geen afspraken maken, wijzigen of verplaatsen in echte agenda's; geen kaarten afvinken of
  verwijderen. Test daarom in de simulator met de testmodus (hieronder), nooit met handelingen op de echte telefoon.
- Geen GPL-code; letters alleen met de OFL. Gedownloade bestanden zijn onbetrouwbaar.
- Werk na elke wijziging `OVERDRACHT.md` bij (genummerde punten onderaan de lijst), met "niet op een toestel gezien"
  tot het gezien is.
- Feedbackrondes van de eigenaar (iPhone: eiland twee seconden vasthouden, praten en tikken, nog eens vasthouden)
  staan in iCloud Drive: `~/Library/Mobile Documents/iCloud~*werkbank*/Documents/Verbeteringen/Ronde …/` met
  `ronde.md` (de tekst, [n] = tik n) en `n.jpg` (het scherm bij tik n, met de plek omcirkeld). Kijk daar bij het begin
  van een sessie of er nieuwe rondes zijn.
- Rechtsboven in de iPhone-app staat klein het commit en de bouwtijd (`PhBuildStamp`): daaraan zie je welke build
  er draait.

## Bouwen, draaien en testen (sessie op de Mac)

Het project komt uit `project.yml` (XcodeGen). Na een wijziging in `project.yml`, of na nieuwe of verwijderde
bestanden: `xcodegen generate` (of `./xcodegen/bin/xcodegen generate`). `Werkbank.xcodeproj` staat niet in git.
Bundle-id, team en Google-client-id staan in `Config/Local.xcconfig` (niet in git).

Schemes: `Werkbank-iOS` (de iPhone-app, op het beginscherm "Zwoeg Bank", met de widgets), `Werkbank-macOS`.

**Testmodus.** Start de app altijd met het argument `-memoryStore` als je er zelf mee werkt (`TestMode`,
`Shared/Services/TestMode.swift`):
- de database staat alleen in het geheugen, met verzonnen kaarten, uren en klanten (geen iCloud);
- de agenda is verzonnen en staat in het geheugen (geen EventKit);
- op de iPhone is Gmail verzonnen: vier mailboxen (gh, support, notify, info @voorbeeld.nl) in het geheugen
  (`TestGmail`); niets gaat naar Google, ook archiveren, versturen en verplaatsen niet;
- voorkeuren gaan niet naar iCloud Drive;
- op de Mac heeft de testmodus geen Gmail (geen mailboxen): mail test je op de iPhone-simulator.

**iPhone-simulator.** Bouwen (een vaste simulator, bijvoorbeeld een iPhone Pro; andere simulators met rust laten):

```
xcodebuild -project Werkbank.xcodeproj -scheme Werkbank-iOS \
  -destination 'platform=iOS Simulator,name=<simulator>' -derivedDataPath build-sim build -quiet
```

De app staat dan in `build-sim/Build/Products/Debug-iphonesimulator/Werkbank.app`. Installeren, starten (met
`-memoryStore`), kijken, tikken en vegen gaat met de simulatortool van de Claude-app; anders met
`xcrun simctl install booted <app>` en `xcrun simctl launch booted <bundle-id> -memoryStore`, en een screenshot met
`xcrun simctl io booted screenshot <bestand>.png`. Thema's (Limoen, Blauw, Donker) staan in Voorkeuren › Weergave.

**iPhone van de eigenaar.** Alleen om de eigenaar zelf te laten proberen; daar draait de app met echte gegevens, dus
zelf geen handelingen uitvoeren. Het id van de telefoon: `xcrun devicectl list devices`.

```
xcodebuild -project Werkbank.xcodeproj -scheme Werkbank-iOS -destination id=<toestel-id> \
  -derivedDataPath build-device build -quiet -allowProvisioningUpdates
xcrun devicectl device install app --device <toestel-id> build-device/Build/Products/Debug-iphoneos/Werkbank.app
```

**Mac-app.** `./Scripts/update-and-run.sh` haalt op (`git pull`), genereert, bouwt (Debug) en start Werkbank. Zonder
ophalen: `xcodebuild -project Werkbank.xcodeproj -scheme Werkbank-macOS -configuration Debug -derivedDataPath
DerivedData build`, daarna `open DerivedData/Build/Products/Debug/Zwoegbank.app --args -memoryStore` om te testen.

**Tests.** `swift test` in `WerkbankCore/` (de logica: mail, ICS, facturering, enzovoort). De app-schemes hebben
geen testtarget.

**CI.** Elke push naar `main` bouwt op GitHub Actions de iOS- en macOS-app en draait de WerkbankCore-tests; die moeten
groen zijn. Lokaal bouwen en testen gaat voor: push pas als het lokaal bouwt.

## iPhone (Zwoeg Bank)

- Stijl Etiket: kleuren en onderdelen uit `Ph` (`iOS/Phone/PhoneStyle.swift`), niet `ThingsColor`. Tekst en iconen
  `Ph.ink`/`ink2`/`ink3`; zwart dat zwart blijft (balkjes onder knoppen, inktranden) `Ph.bar`; tekst op het accent
  `Ph.onAccent`; schaduwen `Ph.shade`; papier van een scherm `.phScreen()` (in Donker met korrel).
- Ontwerpen staan op het Claude Design-canvas "Werkbank iOS"; bouw na akkoord van de eigenaar op een ontwerp.
- Klapanimaties: wisselen van onderdeel klapt het scherm weg (`PhFold`, een SwiftUI-laag in `RootView`); iets nieuws
  maken opent met `phFlipCover` en sluit met `phClose` (niet `dismiss`).
- Regels voor Glas op de iPhone (van de eigenaar, 14 dec); loop ze bij elke wijziging na op het hele scherm, niet
  alleen op het onderdeel waar het om ging:
  - Alles is rond. Een rond of afgerond onderdeel is nooit smaller dan hoog (een rondje of breder), en er steekt
    nergens een rechte hoek uit een ronde kaart (lijsten afknippen op de vorm van hun kaart).
  - Een veld van één regel is zo hoog dat zijn einden rond zijn; een blok in een vak loopt tot de rand van dat vak.
  - Wat je aantikt staat zo laag mogelijk, bij de duim: een opstelscherm is zo hoog als zijn inhoud en ligt onderaan,
    met het kruisje en de ronde handeling onderin (`PhSheetTitle`, `PhSheetBody`, `PhSheetBar`, `phSheetFrame`).
  - Minder tekst, meer iconen: een handeling is een ronde knop met een icoon. Blauw is alleen de ene handeling van
    een scherm; oranje is het accent (wat aan staat, gekozen is of loopt).
  - Datum en tijd kies je met de wielen (`PhReelRow`), niet met de kiezer van iOS.
  - Geen veld voor iets dat vanzelf gevonden wordt (zoals het logo van een domein).
  - Een knop heeft geen tekst: alleen een icoon, rond ("Klaar" is een vinkje, annuleren een kruisje). Ook geen
    voorbeeldtekst in een leeg veld en geen uitlegregels. Tekst staat alleen waar het een gegeven of een veldnaam is.
  - Alles staat op één raster: schermrand 16 (`PhSize.pad`), kop, kaarten en balken lijnen op dezelfde lijn; iets ronds
    in een ronde hoek staat even ver van de bovenrand als van de zijrand; schuift een icoon op, dan schuift de tekst
    ernaast mee.
  - Een vinkje is van glas (`PhCheck`), staat altijd achter de naam (rechts), en de hele regel is de knop. Geen
    systeemmenu met vinkjes ervoor.
- In Glas klapt er niets: bewegingen komen uit `PhMotion` (veren en tijden van liquidglass.onemorethink.dev). Wisselen
  laat de lens in de tabbalk glijden, het vorige scherm vervaagt en het nieuwe zakt op zijn plek; iets nieuws maken
  groeit uit de knop waarop getikt is (zelfde `phFlipCover`).
