# Overdracht

Stand van 24 oktober 2026. Voor een Claude-sessie die op de Mac van de eigenaar draait en de app
zelf kan bouwen, starten en bedienen. Tot nu toe is alles gebouwd vanuit een Linux-container zonder Xcode: alleen CI
controleerde of het compileerde, en de eigenaar testte het gedrag.

## Werken met de eigenaar

- Nederlands, to the point, geen complimenten en geen onterecht gelijk. Zeg hoe het zit, ook als iets niet werkt of
  niet getest is.
- Korte genummerde stappen. Vraag om context als een verzoek onduidelijk is, in plaats van te gokken.
- De app is alleen voor eigen gebruik: zie `CLAUDE.md` (geen helpteksten, labels in `Color.fieldLabel`, meldingen
  via `AppState.announce`).
- Geef aan wat je echt gezien of getest hebt en wat niet.

## Bouwen en testen op de Mac

- Bijwerken, bouwen en starten: `./Scripts/update-and-run.sh` (git pull, XcodeGen, Debug-build in `DerivedData/`,
  oude Werkbank afsluiten, nieuwe openen).
- Alleen bouwen, zonder pull:
  `xcodegen generate --quiet && xcodebuild -project Werkbank.xcodeproj -scheme Werkbank-macOS -configuration Debug -derivedDataPath DerivedData -quiet build`
- Logica-tests: `cd WerkbankCore && swift test` (120 tests).
- Schermafbeelding: `screencapture -x /tmp/werkbank.png`.
- Nieuwe bestanden staan pas in het project na `xcodegen generate` (het script doet dat).
- `Config/Local.xcconfig` (bundle-id, team, Google-client) staat niet in git. Zonder dat bestand werkt Gmail niet.
- CI (GitHub Actions, `.github/workflows/werkbank.yml`) bouwt macOS en iOS en draait de tests bij elke push naar
  `main`. Na een push moet die groen zijn. CI gebruikt dezelfde Xcode als de Mac (`XCODE_VERSION` in de workflow,
  runner `xcode-27`); werk die bij als Xcode op de Mac wordt bijgewerkt.
- Er werkt soms ook een cloudsessie aan dezelfde repo. Commit en push je eigen werk voordat je stopt, en begin met
  `git pull`. Anders faalt het `--ff-only` in het script.

## Testregels (echte gegevens)

De app draait met de echte Gmail-mailboxen, agenda's, kaarten en tijdregels van de eigenaar.

- Niets versturen, archiveren, verplaatsen naar een andere mailbox of naar de prullenbak in echte mailboxen.
- Geen kaarten afvinken, verwijderen of verplaatsen op het echte board. Een testkaart maken mag; ruim die weer op.
- Geen afspraken maken, wijzigen of verplaatsen in echte agenda's.
- Geen tijdregels toevoegen of wijzigen, behalve testregels die je daarna weer verwijdert (⌘Z werkt).
- Claude-aanroepen in de app kosten geld: alleen waar de test het nodig heeft.
- Wijst de eigenaar een testmailbox of testagenda aan, dan mag daar wel alles.
- Twijfel je: eerst vragen.

## Wat getest moet worden

Gemaakt, gecompileerd en door CI gekomen, maar nog niet in de app gezien:

1. **Wacht op klant** (`macOS/WaitingWatcher.swift`). Kaarten uit een Gmail-mail onthouden `mailThreadID` en
   `mailAccount`. Antwoord (⌘R of beantwoorden) in dat gesprek: kaart naar de kolom met sleutel `waiting`, de pil
   zegt "Mail verzonden · kaart naar …". Mailt iemand anders daarna in het gesprek, dan binnen 3 minuten naar `todo`
   met blauwe stip en melding "Antwoord: …". Alleen te testen met een testmailbox of met toestemming.
2. **Dag afsluiten** (`macOS/DayClose.swift`, ⇧⌘E of het Claude-icoon in de kop van Tijd schrijven). Claude krijgt
   afspraken, verzonden mails, afgeronde taken en bestaande tijdregels en stelt regels voor. Controleer: komt het
   venster open, laden de voorstellen, kloppen de bronnen, is alles aanpasbaar, voegt Toevoegen alleen het
   aangevinkte toe, haalt ⌘Z alles weer weg.
3. **Inactiviteit** (`macOS/IdleWatcher.swift`). Timer loopt, 10 minuten of langer geen invoer, of slaapstand: bij
   terugkomst toont de pil "x min weg" met Eraf en Laten. Om te testen kun je `IdleWatcher.threshold` tijdelijk
   verlagen (niet committen).
4. **Verplaatskaart** bij het slepen van een mail naar de tabs (`macOS/MailMoveZone.swift`): oplichten werkt volgens
   de eigenaar. Nog na te gaan: knippert de kaart bij de overgang van de tabs naar een vlak, en werkt hij ook bij
   slepen vanaf de greep van een geopend gesprek.
5. **Versturen** gaat direct (Verstuur, ⌘↩, ⇧⌘D), zonder vraag.
6. **Mailtimer** (`macOS/MailTimer.swift`): knop in de kop van een gesprek en onder een antwoord. Eén regel per
   gesprek (`TimeEntry.mailThreadID`); opnieuw starten telt op, ook na stoppen, tot de regel als geschreven is
   afgevinkt. Klant uit de afzender of van de gekoppelde kaart.
7. **Opstelvenster loshalen** (knop met venstericoon onder het opstelblok): eigen venster met velden, tekst en
   bijlagen; sluit na versturen.
8. **iCloud Drive-map Werkbank** (`Shared/Services/WerkbankFolder.swift`, `macOS/PreferencesSync.swift`). Nieuw
   iCloud Documents-recht: de eerste build moet het profiel bijwerken (`-allowProvisioningUpdates` in het script).
   Controleer: verschijnt iCloud Drive/Werkbank in Finder, komt `Voorkeuren.plist` erin, neemt een tweede Mac de
   voorkeuren over (melding in de pil), kloppen agendakleuren en verborgen agenda's daar (vertaald via
   "account|agenda"). Voorkeuren › Overig › iCloud Drive toont de map en de laatste synchronisatie.
9. **Claude-geheugen** (`macOS/ClaudeMemory.swift`): `Claude-geheugen.md` in de map, veld Geheugen onder elke
   analyse, lijst in Voorkeuren › Claude. Gaat via `ClaudeSettings.context` mee in elke vraag aan Claude.
10. **F16 en klanten uit CSV**: tweede sneltoets (Voorkeuren › Overig), klantveld (`Shared/Views/ClientField.swift`)
    zoekt in alle .csv in de map. Na te gaan: werken pijltjes en Tab in het veld (`onKeyPress` op een TextField),
    lezen de CSV's van Excel goed in (UTF-8 of Windows-codering).
11. **Drie timers tegelijk** (`TimerService.maxRunning`): een vierde pauzeert de langst niet herstarte. Na te gaan:
    stapelt de zwevende pil netjes (paneel groeit naar beneden), toont Tijd schrijven alle lopende.
12. **Logo's per klant** (`ClientDirectory.logoDomains`, `ClientLogo`): naast het klantveld, in de suggesties en in
    Tijd schrijven; bron is de klantenlijst (kolom Domeinnaam), dan de koppeltabel, dan kaarten.
13. **Klantenlijst**: klanten met FAILLIET, GEEN KLANT MEER of NIET GEBRUIKEN worden overal weggelaten.
    Sinds de klantenlijst in de app: de lijst staat in de database (`Client`, via iCloud ook op de iPhone) en wordt
    beheerd in Voorkeuren › Overig › Klanten (`ClientsEditor`): zoeken, toevoegen, naam en domein aanpassen,
    verwijderen, een .csv importeren. Bij het inlezen (`ClientList.parseCSV`) blijft van e-mailadressen alleen het
    eigen domein over (kolom "E mail" e.d., anders de kolom met de meeste @), freemail en providers vallen weg,
    dubbele namen worden één klant, en failliet/falliet staat ook midden of achteraan de naam. Bestaande .csv's in
    iCloud Drive/Werkbank en het vroeger aangewezen bestand worden één keer overgenomen. De Mac haalt van alle
    klanten vooraf het logo op (`LogoService.prefetch`, website of favicon, niet de zoekdienst met dagquotum).
    `*.csv` staat in `.gitignore`. Voor TestFlight moet het CloudKit-schema (nieuw type `Client`) naar Production.
14. **Duo-vouw** (`macOS/DuoFold.swift`, `macOS/DuoWindowFold.swift`). Eén vlak kantelt om de onderrand naar
    achteren weg, achter matglas: hoe verder naar achteren, hoe waziger (geen donkerte). Openen gaat van plat naar
    rechtop. Geldt voor het hoofdvenster en losse opstelvensters (openen, ⌘W, sluitknop, ⌘Q), mail- en opstelpanelen
    (openen, sluiten, versturen). Vensters en sluitende panelen vouwen als afbeelding in Core Animation (loopt door
    als de app bezig is) met twee vooraf berekende waaslagen; een paneel dat opengaat kantelt zelf, met een matte
    sluier in plaats van waas. Het gesprek komt pas in beeld als de vouw klaar is. Duur per onderdeel in Voorkeuren ›
    Weergave › Animaties. Na te gaan: vloeiend (eerst haperde het); verschijnt het hoofdvenster na het openen altijd
    (het staat ±0,3 s achter de bureaubladachtergrond); geen flits, gat of sprong bij de overgang naar de afbeelding;
    klopt de plek van de afbeelding van een paneel (ook met het Gmail-paneel open en met twee panelen). Lukt de
    afbeelding (`CGWindowListCreateImage`) niet, dan sluit een paneel met zijn eigen kanteling en een venster zonder
    vouw. Een met ⌘W gesloten hoofdvenster hergebruikt macOS bij een klik in het Dock; dat wordt gevolgd
    (`watchForReappearance`) en vouwt dan ook open. Na te gaan: geen flits van het venster vóór de vouw.
15. **Archiveren na versturen** (`macOS/SendFollowUp.swift`). Na een antwoord of doorgestuurde mail telt de pil 4 s af
    (balk naar een archiefdoosje); Enter in die tijd archiveert het gesprek en sluit het mailpaneel. Alleen met een
    testmailbox te testen. Na te gaan: vangt Enter ook als de cursor nog ergens in een tekstveld staat, en doet Enter
    na de 4 s weer gewoon wat het moet doen.
16. **Inspreken** (`macOS/Dictation.swift`, `WerkbankCore/…/DictationParser.swift`). Voorkeuren › Overig › Inspreken
    aanzetten (uit: F17 meldt dat in de pil); de eerste keer downloadt WhisperKit het model (± 630 MB, naar Application
    Support/Whisper) en stemt Core ML het af (± 25 s, opnieuw na elke macOS-update). F17 ingedrukt houden en spreken:
    "klant …, case …, uitgevoerd …, kwartier". Loslaten: omzetten (Nederlands), verdelen op trefwoorden of anders door
    Claude, klant koppelen aan de klantenlijst, snelle invoer ingevuld openen. Ongewijzigd opgeslagen velden krijgen in
    Tijd schrijven een oranje microfoon (`TimeEntry.dictatedRaw`), die verdwijnt als je het veld zelf aanpast. Na te
    gaan: toestemmingsvraag microfoon, downloadvoortgang in Voorkeuren, snelheid na loslaten, kwaliteit van Nederlands
    en klantnamen, werkt het offline na de eerste keer, geheugengebruik met het model geladen.
17. **Opmaak in mails** (`macOS/RichText.swift`, `macOS/ReplyTextView.swift`). Werkbalk onder het onderwerp: vet,
    cursief, onderstreept, doorgehaald (⌘B, ⌘I, ⌘U), lettertype, grootte, tekstkleur, markeren, opsomming, nummering,
    inspringen, link (⌘K), opmaak wissen. Standaard Helvetica 13, net als de verstuurde mail. Bij versturen wordt het
    eenvoudige HTML (`RichHTML`, `ComposedMail.bodyHTML`); de tekstversie blijft. Het lege tekstvak is twee regels hoog,
    de handtekening staat er direct onder. Na te gaan: hoe het eruitziet bij de ontvanger (Gmail, Outlook, Apple Mail),
    lijsten met Return en Backspace, ⌘Z na lijst en inspringen, plakken van opgemaakte tekst uit een website, opmaak na
    loshalen van het opstelvenster.
    Afbeeldingen in de tekst (`macOS/InlineImages.swift`): een afbeelding slepen of plakken (⌘V, ook een
    schermafbeelding op het klembord) zet hem op die plek in de tekst; andere bestanden worden bijlagen. Klik erop voor
    vier hoekjes, sleep aan een hoekje om te schalen (`InlineImageCell`, verhouding blijft, niet breder dan het
    tekstvak). Bij versturen: `<img src="cid:…" width height>` en een inline-deel in multipart/related
    (`ComposedMail.inlineImages`); PNG/JPEG/GIF blijven, de rest wordt PNG; tot 10 MB per afbeelding. Loshalen gaat via
    RTFD (de afbeelding gaat mee, de geschaalde maat niet). Een antwoord dat in de mailmodus bewaard wordt bij wisselen
    van mail, bewaart alleen de tekst.
18. **Afspraken verslepen** (`macOS/EventDrag.swift`, `WerkbankCore/…/EventDragMath.swift`, `DayColumn`). In de week-
    en dagagenda: het blok optillen en naar een andere tijd of dag slepen (per kwartier, de duur blijft gelijk), de
    boven- of onderrand voor begin of eind, of naar de kop (agendafilters en de rij met de dagen); daar klapt
    "Verplaatsen naar" open met de schrijfbare agenda's die in Voorkeuren aan staan. Loslaten buiten de tijdlijn laat alles staan. Herhalende
    afspraken vragen "alleen deze / ook volgende"; losse afspraken kunnen terug met ⌘Z. Niet in de maandagenda en
    niet voor afspraken van een hele dag. Alleen testen in een testagenda. Na te gaan: optillen en schaduw, scrollen
    bij de rand, grepen bij korte afspraken, uitnodigingen van anderen (EventKit kan weigeren), Exchange/Google-sync.
19. **Thema's** (`Shared/Design/Theme.swift`, `Shared/Views/ThemePreferences.swift`). Voorkeuren › Thema: Standaard
    (de oude kleuren), Wandklok, Tischsuper, Principes, Sneeuwwitje, Rekenmachine, Drukproef, Spark, Karmijn, Telemetrie,
    Viertakt en Puls. Elk onderdeel
    heeft een rol (venster, mail, kop van mail, bord, kolom, kaart, agenda, tijdlijst, tekst, accent, …) met een kleur
    voor licht en donker; per thema kun je elke rol zelf kiezen en terugzetten. Lettertype, cijferletter en
    basisgrootte (11–17) gelden overal waar `Font.werk`/`thingsFont` staat. Tischsuper tekent het mailpaneel altijd
    donker, Spark de kop van het mailpaneel; Karmijn tekent de agenda altijd donker (`darkAgenda`: zwart in licht,
    warm donkerbruin in donker; de achtergrond volgt de rol Agenda, tekst en lijnen de donkere weergave). De schetsen staan in de Claude-canvas "Werkbank thema's". De vorm per
    thema (`ThemeLook`, `ThemeParts.swift`, `AgendaTheme.swift`, `MailTheme.swift`, `CardSurface`, `ColumnSurface`,
    `TimeTotalFooter`, `PillTheme`): kolomkoppen en -vlakken, kaarten en "loopt", agendakop, filters, dagkoppen,
    uurliniaal, afspraken, lijn van nu, mailkop/tabs/rijen, totaal in Tijd schrijven, timerpil, losse vlakken bij
    Drukproef. Michroma, Anton, Playfair Display en DSEG7 (SIL OFL, `Shared/Fonts`) worden bij het starten geregistreerd;
    Karmijn gebruikt Anton voor koppen en cijfers (`Font.werkDisplay`, `displayTight`) en Playfair voor accenten
    (`Font.werkSerif`). Standaard ziet er uit als
    voorheen. Afspraken houden de kleuren van je agenda's. Na te gaan: of het donkere mailpaneel in de lichte weergave
    goed leesbaar is, lettertypes met gewichten (Avenir Next), contrast van accentknoppen met witte tekst in donker,
    smalle kolommen met de grotere titels (Drukproef, Karmijn), meldingen en inspreken in de pil (nog donker in elk
    thema), of de meegeleverde letters op beide platformen echt laden (anders valt het terug op de systeemletter).
    Verfijning per thema (canvas, borden 1–7 met hun lijst "Verfijningen"; onderdelen in `ThemeParts.swift` en
    `AgendaTheme.swift`): Wandklok `ClockFace`, `DateWindow`, `DashLabel`, minutenring en gouden seconden; Tischsuper
    `PianoKey`, `SuperscriptTitle`, `labelValue`, `counter`, `AgendaNeedle` en teak links en rechts; Principes
    `RuledHeading`, `PosterGrille`, `MiniToggle`, regels van 2 pt; Sneeuwwitje `DialKnob`, `TuningScaleCell`, `TuningBar`,
    `LidSheen`, houten uiteinden; Rekenmachine `LCDDigits` (DSEG7, met zwakke 8-en eronder) en `CalcKey`; Drukproef
    `Waveform`, koppen in drie kleuren (`DutchNumber`) en grote telcijfers; Spark Week/Dag-tabjes, persoon/bel
    (`MailLook.isNotification`), kopregel boven de lijst en de lege envelop.
    Telemetrie en Viertakt (naar twee screenshots van de eigenaar, geen schets in de canvas): Telemetrie is een
    besturingsscherm met losse panelen met een afgesneden hoek (`ChamferedRect`, `themePanel`), zoekerhoekjes
    (`CornerBrackets`), blokjesbalken (`SegmentBar`), het ruitje (`HUDDiamond`) en smalle kapitalen (`HUDLabel`, Barlow
    Semi Condensed voor tekst en Barlow Condensed voor koppen en cijfers, SIL OFL); Viertakt is een technische
    tekening met een rood streepje boven de koppen, grote vette rode cijfers, de toerenteller (`RevGauge`), zwarte en
    rode knopjes (`EngineChip`), rondjes van de ontstekingsvolgorde voor de dagnummers (`FiringDot`), legendastreepjes
    bij agenda's en afspraken (`EngineLabel`), in Helvetica Neue. Na te gaan: of Barlow met de gewichten echt laadt,
    leesbaarheid van de smalle letter in de maillijst, de afgesneden hoeken bij smalle panelen.
    **Puls** (1 nov, naar screenshots van een fitnessapp; concept in de Claude-canvas "Werkbank thema Puls"): zwart met
    grijze tegels (#1C1C1E, kaarten #2C2C2E; licht #F2F2F7 met witte tegels en #F2F2F7-kaarten), losse vlakken met 10 pt
    tussenruimte en hoek 18. Felle kleuren met één betekenis (`Puls` in `Shared/Design/PulsParts.swift`): groen werk en
    hoofdknop, geel loopt nu, rood nu, vandaag en klanten (de klantenkolom was paars/fuchsia; op verzoek rood),
    blauw mail, cyaan agenda, paars alleen nog in de kolomkleuren van het bord (licht fuchsia), oranje te laat. Per kleur een vlak, tekstinkt (4,5:1), inkt voor grote cijfers (3:1) en een label (licht
    een vol vlak, donker een tint). Cijfers rond (`.system(design: .rounded)` via `werkNumbers`) met de eenheid erachter
    in hoofdletters (`PulsValue`: "5 KAARTEN", "6:15 /8 U", "7 ONGELEZEN"). Gloed: het licht valt op de achtergrond
    (`PulsGlow`); in de agenda staat het op de lijn van nu in de kolom van vandaag (`PulsAgendaGlow`), onder Tijd
    schrijven groen. Onderdelen: `PulsRing` (ring met pijltje), `PulsDayBars` (staven op een stippellijn), kolomkop met
    het aantal in de kleur van de kolom (`Puls.columnHue`), lopende kaart met gele ring en gloed, afspraak die nu bezig is
    vol met zwarte letters en een gloed (voorbij op halve kracht), dagnummer van vandaag op een rode cirkel, mailboxen als
    gesegmenteerde keuze, mailmodus in tegels (`pulsTile`), knoppen als glazen capsules, hoofdknop felgroen met zwarte
    letters (`ThingsColor.onAccent`). Na te gaan: de ronde cijfers, de gloed in de agenda (valt hij over de dagen links
    heen?), leesbaarheid van felgroen en geel in licht, en of tekst op het accent overal zwart is.
20. **Logo's in de maillijst** (`MailSenderIcon` in `MailTheme.swift`, Voorkeuren › Weergave › Mail › "Logo's bij
    afzenders", standaard aan, in elk thema). Het logo komt via `SenderLogoService` van de website achter het domein
    van de afzender; freemail en sites zonder bruikbaar icoon tonen de initialen in de vorm van het thema.
21. **iOS eenvoudiger** (`iOS/RootView.swift`, `iOS/TimeEntrySheet.swift`, `iOS/PhoneDictation.swift`,
    `iOS/WerkbankApp.swift`). Geen agenda en geen inplannen meer op iOS (ook niet in Voorkeuren); twee tabs. Kaarten
    zijn op iOS één regel (`CardView.compactCard`). De Magic Plus opent `TimeEntrySheet` met eerst de keuze
    Inspreken/Typen; de snelle acties op het beginscherm "Tijd inspreken" en "Tijd typen" (`UIApplicationShortcutItems`,
    `QuickAction`, `AppState.timeEntry`) kiezen al. Inspreken zet zo nodig inspreken aan en wacht op de download; de
    microfoon neemt één keer op en knipt per veld (`SpeechRecorder.takeSegment`); elk stuk gaat los door Whisper
    (`DictationParser.field`, klant gekoppeld aan de klantenlijst) terwijl je het volgende inspreekt; daarna
    `SupportEntryView` ingevuld. Model: hetzelfde als op de Mac als het toestel het aankan (A16+), anders small/base
    (`PhoneDictation.variant`). Het model laadt bij gebruik en gaat bij de achtergrond uit het geheugen. Gedeeld met de
    Mac: `Shared/Services/Speech.swift` (`WhisperModel`, `SpeechRecorder`). Nieuwe kaart: plus in de kolomkop.
    Later: kolommen onder elkaar in één `List` (secties, inklappen per apparaat in `board.collapsedColumns`); ruime
    velden (`entryField()`); tijdens inspreken staat in het actieve veld een golfvorm (`VoiceWave`) met een gloeiende
    Siri-rand (`VoiceGlow`, `Shared/Design/VoiceVisuals.swift`). Opnieuw gedaan met de skills in `.claude/skills`
    (find-animation-opportunities, animate): het stemniveau loopt via een veer (`VoiceMotion`, `ThingsMotion.alive`),
    stroming en gloed volgen je stem, tekst verschijnt uit een lichte waas (`ThingsMotion.materialize`), knoppen geven
    mee (`PressScaleButtonStyle`); alle waarden staan in `ThingsMotion`, met verminderde beweging.
22. **Bewegende GIF's één keer** (`WerkbankCore/…/GIFLoop.swift`, `macOS/MailImageLoader.swift`). In de weergave
    van mails (ook de eigen handtekening) verdwijnt de herhaalinstructie (NETSCAPE2.0) uit elke GIF; WebKit speelt hem
    dan één keer en blijft op het laatste beeld staan. Ingesloten GIF's (data-URL's) worden in `MailWebView.document`
    aangepast; afbeeldingen van het web lopen via het schema `werkbank-img:` en `URLSession`. Niet aangepast: GIF's in
    `srcset` of als CSS-achtergrond.
23. **Afzender naar Contacten** (`macOS/ContactCapture.swift`, `WerkbankCore/…/ContactCard.swift`; sinds punt 136
    zonder paneel, zie daar). Naast de
    Claude-cirkel onder de maillijst staat tijdens het slepen een tweede (`ContactDropTarget`). Loslaten opende het
    paneel `.contact`: naam en adres uit het van-veld, de rest haalt Claude (gekozen model, lage inspanning, vast
    JSON-formaat) uit de eigen tekst van de mail zonder citaat; velden met een vonkje komen uit de handtekening.
    Bewaren maakt een contact, of vult een bestaand contact met hetzelfde e-mailadres aan (alleen lege velden en nieuwe
    nummers, website en adres). Recht `personal-information.addressbook` en `NSContactsUsageDescription`.

24. **Themakeuze in de werkbalk, witte mail, klikbare links.** Rechtsboven staat een palet-menu met alle thema's
    (`MainView`). Een mail (`ThreadMailCard`) en het opstelvenster (`ComposeView`) zijn in de lichte weergave altijd wit
    (`ThingsColor.mailPaper`). Losse webadressen in de tekst van een mail worden links (`MailLinks` in WerkbankCore,
    zowel in platte tekst als in HTML, niet in tags, bestaande links, stijlen of scripts), zoals Spark.
25. **Alles in Tijd schrijven aanpassen met dubbelklik** (3 nov, `TimeEntryRow`, `BookingDetails`, `OpenGestures` in
    `TimeListView.swift`). Dubbelklik op de klant, de datum, de case of de uren in een regel klapt hem open en zet dat
    veld in bewerkmodus; een klik klapt open of dicht, ook op de uren. Opengeklapt: Klant, Case, Uitgevoerd, Uren en
    Datum, elk met dubbelklik (Return bewaart, Esc annuleert, ⌘Z draait terug). De datum leest `EntryDateText` in
    WerkbankCore ("di 3-11-2026 16:27", "4-11", "4 nov 10:00", "9:30", "gisteren 14:00"); een andere datum schuift
    start en einde even ver mee (`TimerService.move`), zodat de week, de dagafsluiting en de export hem op de nieuwe dag
    tellen. Ook gepauzeerde en niet gestarte regels klappen nu open (zonder Uren). Niet aan te passen: een lopende
    timer (`RunningTimerRow`), het totaal en de staafjes (uitgerekend). Na te gaan: dubbelklik op een veld wint van de
    klik op de hele regel, en een ongeldige datum of uren geven de melding "niet herkend".
26. **Afspraak verwijderen** (4 nov, `macOS/EventDeletion.swift`). Rechtermuisknop op een afspraak (week-, dag- en
    maandagenda, ook hele-dagafspraken) › Verwijderen; in de details een knop Verwijderen (ook zonder eerst Bewerken)
    en Delete (⌫ of ⌦) zolang de details open staan en je niet in een tekstveld typt (`EventDetailView.handleDeleteKey`,
    alleen in het venster van die details). Een losse afspraak gaat meteen weg (⌘Z zet hem terug); herhalend: "Alleen
    deze" of "Deze en alle volgende"; met deelnemers eerst een bevestiging (deelnemers komen met ⌘Z niet terug). Alleen
    in agenda's die je mag wijzigen. Testen alleen in een testagenda (testregels).
27. **Bijlagen zoals in de Finder** (9 nov, `AttachmentMouseView` in `macOS/MailAttachmentsView.swift`). Klik kiest een
    bijlage (achtergrond in de selectiekleur, zolang hij eerste responder is), spatie of een halve seconde vasthouden
    zonder te bewegen opent Snelle weergave (`QLPreviewPanel`; blijft na loslaten open, spatie of Esc sluit hem), staat
    Snelle weergave al open dan toont een klik op een andere bijlage die. Dubbelklik opent in het standaardprogramma,
    slepen zet het bestand in de Finder (AppKit-sleep in plaats van `onDrag`), rechtsklik: Openen, Snelle weergave,
    Bewaar als…. Na te gaan: spatie in de mailmodus (de mailmodustoetsen laten de spatie door), vasthouden naast slepen.
28. **Origineel onder een antwoord** (9 nov, `ComposeView.quotedOriginal`). In een los opstelvenster en het opstelpaneel
    staat het oorspronkelijke bericht niet meer in een vast grijs blok, maar onder de tekst en de handtekening in
    dezelfde scroll: de aanhef en het citaat met opmaak en afbeeldingen (`displayHTML` in een `AutoHeightMailWebView`,
    citaatkleuren uit Voorkeuren), bij beantwoorden met de bijlagen eronder (om te bekijken; ze gaan niet mee).
    Beantwoorden stuurt het origineel nu ook als HTML mee (`forwardHTML`, net als doorsturen), binnen de 18 MB.
29. **Dock-icoon** (9 nov, `AppDelegate.applicationShouldHandleReopen`). Een klik haalt altijd het hoofdvenster naar
    voren, ook als er alleen een los venster (opstelvenster, timer) open staat: gesloten wordt het weer geopend
    (`WindowRouter.showMain`), in het Dock teruggehaald, achter een ander venster naar voren gehaald.
30. **Plakken in de opmaak van de mail** (9 nov, `RichTextController.normalizePasted`, `RichNSTextView.paste`,
    `WerkbankCore/…/ListMarker.swift`). ⌘V in een mail die je opstelt: het geplakte wordt altijd Helvetica 13 in de
    tekstkleur (zwart in de mail), zonder markering, doorhalen, regelafstand, uitlijning of inspringing van de bron.
    Vet, cursief, onderstreept, links en afbeeldingen blijven. Lijsten uit de bron (`NSTextList` uit een webpagina,
    Pages of Word, of een regel die met een lijstteken en een tab begint) worden lijsten zoals de werkbalk ze maakt,
    ingesprongen per niveau. Ruimte tussen alinea's in de bron (vanaf 4 pt) wordt een lege regel. Geplakt midden in
    een regel: die regel houdt haar vorm. Plakken en aanpassen zijn samen één ⌘Z. ⇧⌥⌘V plakt platte tekst. Na te gaan
    met Safari, Chrome, Word, Outlook en Pages: herkent hij de lijsten, valt er geen teken of tab te veel achter.
31. **Nieuwe mail ophalen** (10 nov). Melding: geen ververs-knop in de mailmodus en nieuwe mail kwam niet regelmatig
    binnen, alleen na opnieuw starten. De oorzaak is niet met zekerheid gevonden (geen Mac om het na te spelen); wat er
    nu is: een knop Verversen in de werkbalk van de mailmodus (`MailModeStore.refreshNow`: lijst, mappen en
    Mail-paneel), verversen zodra Werkbank weer actief wordt of de Mac uit de slaapstand komt (`refreshIfStale`,
    `GmailSession.reloadIfStale`, als het langer dan 20 s geleden is), en een laadbeurt die na 90 s nog loopt houdt het
    verversen niet meer tegen (`loadIsStuck`, `GmailSession.loading`; een late uitkomst van de oude wordt genegeerd).
    De knoppen blijven klikbaar tijdens het laden (het wiel staat in de knop). Gmail-aanvragen gaan via een eigen
    `URLSession` zonder cache en met 30 s time-out (`GmailSession.http`). Na te gaan: komt nieuwe mail nu binnen 2
    minuten en meteen na terugkomen in de app; zo niet, dan kijken of `isLoading` blijft staan of Gmail een fout geeft.
32. **Afzendernaam per mailbox** (11 nov). Melding: ontvangers zagen "gh" als afzender. Er was geen naam ingevuld (het
    veld stond onder "Handtekening voor", met een grijze voorbeeldnaam die ingevuld leek), dus ging alleen het adres
    mee. Nu: Voorkeuren › Mail › Mailboxen heeft per mailbox "Naam op de tab" en "Naam afzender"
    (`SignaturePreferences.senderBinding`, bewaard in `mail.senderName` per adres; gaat mee naar je andere Macs). Leeg:
    de naam voor alle mailboxen (staat er dan grijs; in te vullen bij "Handtekening voor: Alle mailboxen"), en is die er
    ook niet, dan alleen het adres (`MailSignatures.senderName(for:)`). In de kop gaat de naam tussen aanhalingstekens
    zodra er iets anders in staat dan letters, cijfers, spaties en ' _ - (`MailComposer.encodePhrase`, bijvoorbeeld
    "Gerben | ITG Solutions"). De organisator in een uitnodiging (.ics) krijgt dezelfde naam (stond op een sleutel
    die nooit iets teruggaf). Het Claude-concept leest de naam nog op die oude manier (`MailConcept.swift`, altijd
    leeg): bewust niet aangepast, een naam als "Gerben | ITG Solutions" hoort niet in de opdracht aan Claude. Na te
    gaan met een mail aan jezelf: staat de naam goed in Gmail, Outlook en Apple Mail.
33. **Wisselen tussen werkbank en mail** (12 nov). De knop links in de werkbalk van het venster ("Mail ›" /
    "‹ Werkbank") heeft een eigen stijl (`ToolbarSwitchStyle` in `MailModeView.swift`): een capsule van neutraal grijs
    glas zonder rand, 32 hoog, in elk thema hetzelfde (zo stond hij al in Puls). De werkbalk is van macOS en heeft geen
    themakleuren; het themavlak met rand (`MailModeButtonStyle`) stak er in de andere thema's los in. Opgevat als: het
    zag er alleen in Puls goed uit (de melding zei letterlijk het omgekeerde, de screenshot was een ander thema).
    ⌘1 is de werkbank, ⌘2 de mailmodus (menu Weergave, `WindowRouter.show(mail:)`; werkt ook vanuit een los venster,
    dan komt het hoofdvenster naar voren). Daarvoor zijn de mailboxen in het Mail-paneel verhuisd van ⌘1…⌘9 en ⌘0
    naar ⌥⌘1…⌥⌘9 en ⌥⌘0, en ⌘1/⌘2 zijn niet meer te kiezen als toets in de mailmodus (`MailModeKeys.reserved`).
34. **Adres van iedereen in de kop van een mail** (12 en 13 nov, `MailPersonView` in `MailWindow.swift`). In een
    gesprek: een klik op de naam van de afzender (of het rondje ervoor) of van een ontvanger (Aan, Cc, Bcc) zet het
    e-mailadres erachter, te selecteren, met een knopje om het te kopiëren (melding "Adres gekopieerd"); nog een klik
    haalt het weg. De rest van de kop klapt de mail open of dicht. Ontvangers staan per persoon in een `WrapStack`
    (`recipientEntries`); meer dan 12: "+N" toont de rest. Bcc komt mee uit de koppen van het gesprek
    (`GmailThreadMessage.bcc`; staat alleen in eigen verstuurde mail).
35. **Gelezen en ongelezen** (13 nov). Tot nu toe zette Werkbank nooit iets op gelezen: dat kwam alleen uit Gmail zelf.
    Nu: rechtermuisknop op een mail in een lijst › "Markeer als gelezen/ongelezen" (`GmailRow`, Mail-paneel en
    mailmodus), in de mailmodus de knop "Markeer gelezen/ongelezen" tussen de handelingen en de toets ⇧⌘U
    (`MailModeAction.unread`, aan te passen en uit te zetten in Voorkeuren › Mail; met meer mails gekozen: allemaal;
    eerst was de standaard een losse U, zie punt 43).
    `GmailSession.setUnread` zet het label UNREAD op het hele gesprek (`threads/modify`) en werkt het Mail-paneel en
    de lijst van de mailmodus meteen bij (`MailModeStore.noteUnread`). De handeling archiveert bewust niet en de mail
    blijft gekozen. Een mail openen zet het gesprek op gelezen (`ThreadModel.load`, zodra het gesprek is opgehaald en
    in beeld staat: een paneel op de werkbank, of de gekozen mail in de mailmodus, dus ook de mail die vanzelf gekozen
    wordt bij het openen van de mailmodus of na archiveren). Alleen bij het openen: zet je hem daarna met U weer op
    ongelezen, dan blijft dat zo tot je hem opnieuw opent. Een mail alleen aanklikken in het Mail-paneel (zonder
    openen) of snel voorbijbladeren voordat hij geladen is, markeert niets.
36. **⌘N: nieuwe mail** (13 nov). Menu Archief › Nieuwe mail (`DefaultMailApp.composeNew`): overal in de app, ook
    vanuit een los venster of Voorkeuren (het hoofdvenster komt dan naar voren). ⇧⌘N in het Mail-paneel werkt nog.
    ⌘N is niet te kiezen als toets in de mailmodus.
37. **Meldingen van nieuwe mail** (13 nov, `macOS/MailNotifier.swift`, `WerkbankCore/…/MailNotices.swift`). Per mailbox
    aan te zetten in Voorkeuren › Mail › Mailboxen ("Meldingen"; zolang je niets kiest: gh@, support@ en info@,
    `MailClientSettings.preferred`; gaat mee naar je andere Macs). `MailNotifier` kijkt elke minuut (ook met het
    hoofdvenster dicht; na de slaapstand binnen een paar seconden) wat er ongelezen in de inbox van die mailboxen
    staat (`GmailSession.unreadInbox`, alleen nieuwe koppen worden opgehaald) en laat nieuwsbrieven en meldingen weg
    (`MailModeStore.isNewsletter`, hetzelfde als de bundel in de mailmodus; wat je daar uitsloot telt dus wel mee).
    - Melding van macOS (`UNUserNotificationCenter`; de eerste keer vraagt macOS toestemming): afzender (met de
      mailbox erachter als er meer mailboxen meldingen geven), onderwerp en begin van de tekst, met geluid, ook als
      Werkbank op de voorgrond staat. Staat de mailmodus dan in beeld (`MailNotifier.isWatchingMail`), dan alleen het
      geluid en geen banner: de mail verschijnt in de lijst. Alleen voor mail die na de vorige controle binnenkwam
      (`MailNotices.fresh`): bij het starten komt er dus niets voor wat er al stond, en een oude mail die je weer op
      ongelezen zet is geen nieuwe mail. Meer dan 4 tegelijk (na de slaapstand): één melding met het aantal. Een klik
      opent de mailmodus met die mail gekozen (`MailModeStore.show`; zo nodig de inbox van die mailbox). Gelezen of
      gearchiveerd (hier of elders): de melding verdwijnt uit Berichtencentrum.
    - Dock-icoon: het aantal ongelezen gesprekken in die inboxen, zonder nieuwsbrieven (hooguit 50 per mailbox
      geteld, "99+" erboven). Lezen, archiveren of weghalen in de app telt meteen af (`noteHandled`).
    - Staat het uit in Systeeminstellingen, dan staat dat in Voorkeuren › Mail met een knop erheen.
    Niet op een Mac gezien: of de toestemmingsvraag komt, of de melding en het getal op het Dock kloppen, en of een
    klik de goede mail opent.
38. **Ontvangers als naamblokjes** (18 nov, `macOS/MailMode/AddressField.swift`, `WerkbankCore/…/RecipientTokens.swift`;
    ontwerp vooraf laten zien en goedgekeurd). Aan, Cc en Bcc: elke ontvanger is een blokje met alleen de naam (het
    adres als er geen naam is), daarachter typ je de volgende. Sluiten: komma, puntkomma, Return of Tab; een spatie
    alleen na een compleet adres (een naam typ je met spaties); het veld verlaten sluit een compleet adres. Is er nog
    geen compleet adres en staat er een suggestie gemarkeerd, dan wordt die het blokje. Plakken met komma's of
    regeleinden geeft losse blokjes. Klik op een blokje: het adres erbij en een kruisje (accentkleur); dubbelklik zet
    hem terug naar tekst; Backspace in een leeg tekstvak wijst het laatste blokje aan en haalt het de tweede keer weg;
    Esc sluit het aangewezen blokje. Geen geldig adres: rood blokje. Een ontvanger die er al staat komt er niet nog
    eens bij. Naar buiten blijft het veld één tekst (`RecipientTokens.text`, namen met een komma tussen
    aanhalingstekens), dus versturen, concepten en loshalen zijn ongewijzigd; zet iets anders de tekst (ontvangers van
    een antwoord, een concept), dan wordt alles opnieuw in blokjes gezet (`adopt`). De indeling is een eigen `Layout`
    (`RecipientFlow`: het tekstvak krijgt de rest van de regel of een eigen regel). Na te gaan in de app: komen
    Backspace, Tab en Esc aan in het tekstvak (`onKeyPress`), blijft de cursor na Return in het veld, staat "Aan:" op
    de regel van de blokjes, en loopt een veld met veel ontvangers netjes door naar een volgende regel.
39. **Menu's in het lettertype van het thema** (18 nov). Een `Menu` met `.menuStyle(.borderlessButton)` tekent macOS
    zelf: systeemletter en eigen kleur, `.font` en `.foregroundStyle` op het label doen niets. Daardoor stond "Van" in
    het opstelvenster in de systeemletter (en zwart in plaats van de accentkleur). Menu's met tekst gebruiken nu
    `themedMenu()` (`macOS/MainView.swift`: `.menuStyle(.button)`, `.buttonStyle(.plain)`, geen systeempijltje; het
    label zet zo nodig zelf een `chevron.down`): Van en Opvolgen in `ComposeView`, lettertype, grootte, tekstkleur en
    markeren in de opmaakbalk (`RichTextToolbar.menuLabel`), en het accountmenu in `GmailPanel`. De menu's met alleen
    een `ellipsis` (`MailWindow`, `MailModeSheets`, `BoardView`) zijn randloos gebleven: daar staat geen tekst. Nieuwe
    menu's met tekst: `themedMenu()`. Na te gaan in de app: staat "Van" nog op de grondlijn van zijn label, en zijn de
    vier menu's in de opmaakbalk even hoog als de knoppen ernaast.
40. **Knoppen op de melding van nieuwe mail** (18 nov, `macOS/MailNotifier.swift`). De melding van één mail heeft de
    categorie `mail` met twee knoppen; de melding van veel mails tegelijk heeft ze niet. macOS bepaalt hoe ze eruitzien:
    je houdt de muis op de melding en bij twee knoppen staat er rechtsonder "Opties" met beide erin (één knop zou
    los staan). **Archiveer** (`mail.archive`, zonder `.foreground`): Werkbank komt niet naar voren;
    `GmailSession.archiveThread` haalt INBOX weg (de mail blijft ongelezen, zoals Archiveren in de lijst), ⌘Z zet hem
    terug, en `MailModeStore.archivedOutside` haalt hem uit de lijst zonder een andere mail te openen (dat zou die op
    gelezen zetten), tenzij hij zelf openstond. Staat er nog een antwoord op dat gesprek open, is Gmail niet aangemeld
    of mislukt het, dan komt de melding terug als "Archiveren mislukt" met de reden (`failed` in `userInfo`: die komt
    ook in beeld als je naar de mail kijkt). **Beantwoord** (`mail.reply`, `.foreground`): als een klik op de melding,
    en `MailReplyTrigger.replyWhenShown` laat het gesprek het antwoord (allen, zoals toets R) openen zodra die mail
    erin staat (`MailWindowView.openPendingReply`); de vraag vervalt na een halve minuut. Typen in de melding zelf is
    bewust niet gebouwd: dan gaat er mail weg zonder dat je handtekening, ontvangers en citaat ziet. Na te gaan in
    de app: verschijnen de knoppen (meldingen van voor deze versie hebben ze niet), archiveert Archiveer zonder dat
    Werkbank naar voren komt, en opent Beantwoord het antwoord ook als de mailmodus dicht was.
41. **Mail sneller: stap 1 van de cache** (19 nov; onversleuteld op schijf is afgesproken met de eigenaar). De
    aanleiding: een mailbox of map openen wachtte op Gmail. Er was al een dunne cache (de laatste lijsten op schijf,
    de laatste veertig mails in het geheugen); dit maakt hem bruikbaar. Het plan daarna staat onderaan.
    - **Bewaarde lijsten** (`MailListCache`): gewone lijsten (mailbox of map) en zoeklijsten (zoektekst, filter, klant,
      eigen keuze van mailboxen; `MailModeStore.listIsSearch`) tellen apart: veertig en zes. Eerder deelden ze twaalf
      plekken en duwde zoeken de mailboxen eruit.
    - **Koppen onthouden** (`GmailHeaderCache`, `GmailHistory` in WerkbankCore met tests): `GmailSession.mailItems`
      haalt alleen de koppen op van mails die nog niet bekend zijn. De labels van bekende mails (gelezen, inbox, map)
      worden bijgewerkt met `users.history.list` sinds het vorige punt (`startHistoryId`); het eerste punt komt uit
      `users.getProfile`, vóór de koppen worden opgehaald. Verversen kost zo twee aanvragen per mailbox plus de nieuwe
      mails, in plaats van 51. Geeft Gmail 404 (punt verlopen, ongeveer een week), is er te veel veranderd (meer dan
      vier pagina's) of mislukt het drie keer achter elkaar, dan vervalt alles van die mailbox en wordt opnieuw
      begonnen. Wat de app zelf verandert (gelezen, archiveren, terugzetten, verplaatsen) wordt meteen bijgewerkt
      (`patch`). Alleen in het geheugen: na opnieuw starten haalt elke lijst zijn koppen één keer volledig op. Welke
      mails in een lijst staan komt nog steeds elke keer van Gmail; alleen de labels van bekende mails hangen hiervan
      af. Het Mail-paneel op de werkbank had al een eigen, eenvoudiger hergebruik en is niet aangeraakt.
    - **Geopende mails op schijf** (`MailDiskCache`, in `~/Library/Caches/Werkbank/Mail/<mailbox>/`): de ruwe mail
      (`.eml`, tot 4 MB; groter blijft alleen in het geheugen) en per gesprek de lijst van zijn mails (`.json`, zonder
      "ongelezen"). `rawMessage` kijkt eerst op schijf. `MailThreadModel.load` toont eerst het gesprek van schijf en
      vraagt Gmail daarna wat er nu staat; alleen als de mails anders zijn wordt het opnieuw neergezet, en zonder
      internet blijft staan wat er stond. Dertig dagen sinds het laatste openen en hooguit 400 MB (`prune`, 45 s na
      het starten). Een mailbox loskoppelen of een gesprek weggooien haalt ook daar weg wat erbij hoort. Niet
      versleuteld, zoals Mail van Apple; buiten Time Machine.
    - Na te gaan in de app: klopt gelezen/ongelezen in de lijst nadat je een mail op je telefoon las of archiveerde
      (binnen twee minuten), staat een eerder geopende mail er na opnieuw starten meteen, en blijft een map staan
      nadat je een paar keer hebt gezocht.
    - **Vervolg (nog niet gebouwd, eerst overleggen):** stap 2 is een opslag van alle mail van de laatste dertig dagen
      per mailbox (koppen en inhoud zonder bijlagen via `format=full`, bijlagen pas bij klikken via
      `messages.attachments.get`), bijgehouden met dezelfde `history`-aanpak, achter een schakelaar in Voorkeuren en
      de eerste weken vergeleken met wat Gmail voor de zichtbare lijst geeft. Stap 3 is lokaal zoeken in die maand.
42. **Thema Diskette** (19 nov, `WerkbankTheme.diskette`, `Shared/Design/DisketteParts.swift`; naar vijf beelden van de
    eigenaar, geen schets vooraf). Een bureaucomputer uit de jaren tachtig, gezien door een hedendaagse drukproef. Het
    gaat om de vormgeving eromheen: geen merk, logo, product of afbeelding uit de beelden is overgenomen.
    - **Kleur:** platina-beige als vensterkleur met de panelen los erop (`panelGap` 8, `panelRadius` 12): crème
      panelen, platina kolommen en vlakken, papierwitte kaarten. **Stofblauw (`Diskette.blauw`, #BBD0DB) staat op
      precies twee plekken: het vlak achter de dagkolommen van de agenda (`TimelineWell`, `Diskette.blauwVlak`; niet de
      kop, de dagkoppen of de kolom met de uren) en het papier van een bericht dat je leest** (`ThingsColor.messagePaper`, ook in
      de CSS van de mail via `paper:` in `MailWebView.document`). Nergens anders: het Mail-paneel, de mailmodus, het
      vlak om een bericht, een antwoord en het opstelvenster niet. Zo is het afgesproken met de eigenaar, naar het
      ontwerp in Claude Design ("Werkbank thema Diskette", drie schermen); een eerdere versie had het blauw op veel
      meer plekken en dat was niet de bedoeling. Het is de enige uitzondering op "een mail is in de lichte weergave
      wit"; een mail die zelf een witte achtergrond meegeeft (veel nieuwsbrieven) houdt die, en een verstuurde mail
      krijgt geen achtergrond mee. Wat gekozen is, is platina-beige (`selection`). Een afspraak in de agenda is papier
      met een streep en rand in de kleur van zijn agenda (een tint vertroebelt op het blauw). Eén oranjerood: fel op
      `today` en `running` (grote letters en vlakken, minstens 3:1), donkerder op `accent` en `fieldLabel`. Alle
      tekstkleuren zijn nagerekend op het blauw (4,5:1 voor kleine tekst); de haarlijn is inkt met 15% dekking, zodat
      hij op crème, blauw en papier even sterk is. Donker: warm zwart met crème letters, de agenda donkerblauw, het
      blok van een bericht donker met de inhoud op lichtblauw; `ThingsColor.onAccent` is daar inkt in plaats van wit.
    - **Letter:** Charter (staat op macOS en iOS) voor alle tekst; Instrument Serif (SIL OFL, meegeleverd met
      licentiebestand, `Font.werkTitle`) voor koppen en grote cijfers, met het aantal of het bereik cursief in oranje
      erachter. Niet onder een punt of zestien gebruiken: de lijnen zijn dun. De cijfers zijn niet even breed, dus een
      lopende tijd gaat via `DisketteTime` (elk cijfer in een vast vak).
    - **Details:** de streepjes van een titelbalk in de kolomkop en boven het totaal (`Pinstripes`), een vierkant
      knopje met een dunne rand voor de plus en de agendapijlen (`DisketteKey`), een gekozen mailbox in omgekeerde
      kleuren (`DisketteChip`), kaarten en de timerpil als papier met een inktrand en een harde schaduw
      (`DisketteWindow`), kleine kapitalen voor bijschriften (`DisketteLabel`).
    - Waar het thema geen eigen geval heeft, volgt het Standaard (rijen in de mail, de tijdlijst, de mailmodus).
    - Na te gaan in de app: laadt Instrument Serif (anders vallen de koppen terug op de systeemletter), is Charter als
      leesletter prettig op 13 punt (anders in Voorkeuren een andere letter kiezen), passen de koppen van 22 en 26
      punt in de kolomkop, de kop van het Mail-paneel (58 hoog) en de dagkoppen van de agenda, en is de harde schaduw
      onder de kaarten niet te zwaar bij veel kaarten.
43. **Gelezen/ongelezen met ⇧⌘U, ook op de werkbank; geen titel in de vensterbalk** (19 nov).
    - De standaardtoets van `MailModeAction.unread` is ⇧⌘U (zoals in Mail van Apple) in plaats van een losse U; hij
      blijft instelbaar in Voorkeuren › Mail. Wie de toets nooit had aangepast, krijgt de nieuwe standaard.
    - Dezelfde toets werkt nu ook op de werkbank (`MailCommands.start`, een toetsmonitor naast die van de mailmodus):
      voor het open gesprek (het laatst geopende mailpaneel), anders de gekozen mail in het Mail-paneel
      (`MailCommands.toggleUnreadFocused`). Alleen een toets met ⌘, ⌃ of ⌥ geldt daar; in de mailmodus regelt
      `MailModeView.handle` hem zoals voorheen.
    - De naam "Werkbank" staat niet meer in de vensterbalk (`window.titleVisibility = .hidden` in
      `DuoWindowFold.attach`): de schakelaar werkbank/mail zegt genoeg. In het menu Venster en in Mission Control
      heet het venster nog wel Werkbank.
      Zonder titel schoven de knoppen van rechts naar links, tegen de schakelaar aan: de titel was de ruimte die
      ze rechts hield. In `MainView` staat daarom een rekbare ruimte voor die knoppen (`ToolbarSpacer(.flexible)`
      vanaf macOS 26, daaronder een `ToolbarItem` met een `Spacer`). Maandagenda is daar nu een knop met alleen een
      icoon; de naam staat in de tooltip.
    - Na te gaan in de app: blijft de titel weg na volledig scherm en na het opnieuw openen van het venster, en
      werkt ⇧⌘U op de werkbank terwijl de cursor in een tekstveld staat.
44. **Thema Etiket en een schakelaar voor licht/donker** (22 nov; naar een Dribbble-shot van een etikettenwebsite, eerst
    als ontwerp in Claude Design, "Werkbank thema Etiket", 13 schermen, goedgekeurd). Alleen de vormgeving: geen merk,
    logo of beeld uit de shot.
    - **Kleur** (`WerkbankTheme.etiket`): donker bijna zwart (#0A0A0A) met panelen van #111111, kolommen #161616 en
      kaarten #1B1B1B, elk met een dunne rand; één limoen (#D4FF1E, `Etiket.limeHex`). Licht: gebroken wit met
      dezelfde vorm. Limoen staat alleen als vlak met inkt erop (gekozen mailbox, vandaag, hoofdknoppen, stopknop,
      hoekblokjes) of als tekst en lijn op zwart; in licht is dezelfde rol olijfgroen (#4F5E00, `accent`, `running`,
      `today`), want limoen op wit is onleesbaar. Alles recht (`cardRadius` 0, `MailModeMetrics.radius` 0), panelen
      los op de vensterkleur met een dunne rand (`themePanel`).
    - **Letter:** de systeemletter voor tekst, Bebas Neue (SIL OFL, meegeleverd met licentiebestand, `Font.werkPoster`,
      ook de cijferletter) voor koppen en grote getallen, altijd in hoofdletters; aantallen met een voorloopnul.
    - **Onderdelen** (`Shared/Design/EtiketParts.swift`): `EtiketEyebrow` (streepje en kleine kapitalen),
      `EtiketLabel`, `EtiketKey` (vierkant knopje met rand), `EtiketCorners` (limoen blokjes op twee hoeken van wat
      loopt). Eigen vorm voor kolomkop en kolom, kaart en lopende kaart, de kop van het Mail-paneel en de
      mailboxtabs, gekozen rij (streep links), agendakop, dagkoppen, navigatie, legenda, afspraken (streep links in
      de agendakleur), lijn van nu, het totaal in Tijd schrijven, de timerpil en de knoppen en filters van de
      mailmodus (kleine kapitalen). De mail zelf blijft wit.
    - **Licht of donker:** menu Weergave › "Licht of donker" (⌃⌘L, staat in `MailModeKeys.reserved`) en › Weergave
      (Automatisch, Licht, Donker), en een knop met zon of maan in de werkbalk. Dezelfde instelling als in Voorkeuren
      (`AppearanceSetting`, `SettingsKey.appearance`, `AppearanceSetting.set`/`toggle`): zet `NSApp.appearance` en
      geldt dus voor alle vensters en elk thema. (De eerste versie had een eigen tweede instelling in `ThemeStore`;
      die is weer weg, de twee zouden elkaar overschrijven.)
    - Niet gebouwd uit het ontwerp: de velden in het stopvenster en bij snel toevoegen zoals getekend (de app heeft haar
      eigen velden; daar volgt alleen de stijl).
    - **Tellers in de maandagenda** (op verzoek, in elk thema; in Etiket in Bebas Neue): rechts in de kop het aantal
      afspraken, de uren gepland en het aantal vrije werkdagen over de vier weken (`MonthAgendaStats` in WerkbankCore,
      met tests). Alleen werkdagen en werkuren uit Voorkeuren › Agenda en alleen de agenda's die aan staan; overlap
      telt één keer; een vrije dag is een werkdag zonder afspraak met een tijd binnen de werkuren (een afspraak voor
      de hele dag, zoals vakantie, maakt een dag niet bezet).
    - Na te gaan in de app: laadt Bebas Neue (anders systeemletter in de koppen), passen de koppen van 26–34 punt in
      de kolomkop en de kop van het Mail-paneel (74 hoog), zijn de hoekblokjes van een lopende kaart niet afgeknipt,
      en schakelt ⌃⌘L ook in een los mailvenster.
45. **Bestand op het Dock-icoon, blokjes slepen, Backspace** (23 nov; PDF "Verbeteringen 2026-11-23 20.58" plus een
    los verzoek).
    - **Dock:** een bestand op het Dock-icoon (of "Open met" › Werkbank) opent een nieuwe mail met dat bestand als
      bijlage (`AppDelegate.application(_:open:)`, `DefaultMailApp.compose(attaching:)`, `ComposeRef.files`). Dat kan
      doordat Info.plist `CFBundleDocumentTypes` met `public.data` en `LSHandlerRank` None heeft: Werkbank wordt zo nooit
      het standaardprogramma voor een bestand. Mappen gaan niet. De grens van 25 MB voor bijlagen geldt ook hier.
    - **D1, slepen:** een naamblokje is op te pakken en in Aan, Cc of Bcc te laten vallen; in het oude veld gaat hij weg
      (`RecipientDrag`, een minuut geldig; op het eigen veld terugzetten doet niets). Het veld waar je boven hangt
      licht op. Losse adressen als tekst van elders erop laten vallen werkt ook. Cc of Bcc moet open staan om erheen te
      slepen.
    - **D2, Backspace:** zat er al in (eerste keer wijst het laatste blokje aan, tweede keer weg), maar kwam
      waarschijnlijk nooit aan: het tekstveld van macOS slikt Backspace, dus `onKeyPress(.delete)` kreeg hem niet. Nu
      via een toetsmonitor zolang het veld de cursor heeft (`AddressField.handleKey`).
    - Na te gaan in de app: neemt het Dock-icoon een bestand aan (het moet oplichten), werkt slepen tussen de velden
      naast de klik en dubbelklik op een blokje, en werkt Backspace nu.
46. **Opstelveld: regels zo breed als het venster** (23 nov). `ReplyTextView.sizeThatFits` zette de tekstcontainer van
    het vak zelf op elke breedte die SwiftUI voorstelde; SwiftUI vraagt er meerdere na elkaar, dus de container bleef
    op de laatst gevraagde staan. Gevolg: de regels braken af vóór de rand van het venster en de hoogte hoorde bij een
    andere breedte, zodat de onderste regel half wegviel. Nu gemeten in een losse kopie van de tekst, en
    `RichNSTextView.setFrameSize` zet de container op de eigen breedte. Na te gaan: los antwoordvenster breed slepen.
47. **Handtekening-editor** (23 nov; ontwerp goedgekeurd op het canvas "Handtekening-editor"). Venster "Handtekening"
    (`SignatureEditorWindow`, scene id `signature`, waarde = mailbox of "" voor alle), te openen met "Bewerk
    handtekening…" in Voorkeuren › Mail (het HTML-veld en de logokeuze zijn daar weg; het voorbeeld blijft).
    - Model in WerkbankCore: `SignatureDocument` (lettertype, grootte, kleur, linkkleur, regelafstand, breedte, ruimte
      onder) met `SignatureBlock`s (tekst met `SignatureRun`s, logo, of losse HTML), elk met ruimte erboven en
      uitlijning. `html()` maakt een tabel met inline-stijlen en lege rijen met een vaste hoogte als ruimte, zodat
      Gmail en Outlook de maten aanhouden; het logo als `cid:logo` (bij versturen het echte Content-ID, ongewijzigd).
      `SignatureImport` leest bestaande HTML in als blokken (vergevingsgezind; een plaatje van internet of een lijn
      blijft een HTML-blok). Tests in `SignatureDocumentTests`.
    - Opslag: `mail.signatureDocument` (per sleutel JSON, gaat mee met de synchronisatie) naast `mail.signatureHTML`.
      Bewaren schrijft beide; versturen leest nog steeds alleen de HTML. Bij openen: past het bewaarde ontwerp niet
      meer bij de HTML (de eerste keer, of elders gewijzigd), dan wordt de HTML opnieuw ingelezen.
    - Venster: links de blokken (slepen om te ordenen, + voor tekst of logo, Delete haalt weg) en de instellingen van
      de hele handtekening; midden het voorbeeld op ware grootte op wit, tekst direct te bewerken (`SignatureTextView`)
      met een balkje voor vet/cursief/onderstreept/kleur/link op de selectie (zonder selectie: het hele blok), de
      ruimtes roze met de maat bij het gekozen blok, het logo met hoekjes (rechtsonder slepen = breedte); rechts het
      gekozen blok (lettertype, grootte, kleur, stijl, regelafstand als keuze of exact in px, uitlijning, ruimte boven
      en onder, bij het logo breedte/hoogte/vaste verhouding/link/alt-tekst/vervangen) en alle links. HTML-weergave:
      typen bouwt de blokken opnieuw op, met Kopieer HTML en Importeer…. Ongedaan maken/opnieuw in de werkbalk
      (stappen die snel na elkaar komen tellen als één).
    - Bewaren gaat vanzelf (0,4 s na een wijziging; getypte HTML na 0,6 s stilte). ⌘S verwerkt getypte HTML meteen,
      bewaart en toont "Bewaard" met een vinkje midden in het venster (`SignatureSavedHUD`, 1,3 s).
    - Niet gebouwd uit het ontwerp: het voorbeeld licht/donker in de HTML-weergave (een nagemaakte donkere weergave
      klopt toch niet met hoe Gmail of Outlook kleuren omzet).
    - Ruimte "onder" een blok is dezelfde als "boven" het volgende; bij het laatste blok de ruimte onder het geheel.
    - Na te gaan in de app: of de bestaande handtekening goed wordt ingelezen, of de maten in een verstuurde mail
      (Gmail, Outlook, Apple Mail) kloppen met het voorbeeld, typen en opmaken in het voorbeeld, het linkvenster.
48. **Esc sluit een geopende mail in de werkbank** (23 nov). Esc in het hoofdvenster: eerst de weggezwiepte mail
    terug, dan een lopend concept op de agenda weg, anders de laatst geopende mail dicht (`PanelStore.closeMailAsUnread`).
    Alleen de nieuwste mail van het gesprek gaat op ongelezen (`GmailSession.markUnread(messageID:)`), altijd, ook als
    hij al gelezen was (zo gevraagd); de rest van het gesprek blijft gelezen. `OpenedUnread` onthoudt het gelezen
    zetten bij openen en wacht daarop voordat hij weer ongelezen wordt gezet. Niet als je in de mail bezig bent
    (antwoord typen). Na te gaan: of Esc niet al door een veld in de mail wordt opgevangen.
49. **Later versturen** (23 nov). Klokje naast Verstuur: vanochtend/morgenochtend 07:56, vanmiddag/morgenmiddag 13:07,
    maandagochtend 07:56 (als die er niet al bij staat), of zelf een tijdstip kiezen (`SendLater` in WerkbankCore,
    getest). De Gmail-API kent geen ingeplande verzending; gekozen (23 nov) is dat deze Mac verstuurt: `ScheduledSend`
    bewaart de hele mail in Application Support/Werkbank/Gepland.json (niet gesynchroniseerd, anders verstuurt een
    andere Mac hem ook) en verstuurt hem op het tijdstip met de Date-kop van dat moment
    (`MailComposer.replacingDate`). Zolang er iets gepland staat houdt Werkbank de Mac wakker
    (`ProcessInfo.beginActivity(.idleSystemSleepDisabled)`; het scherm gaat wel uit; zo gevraagd 24 nov). Een
    dichtgeklapte laptop slaapt toch; slaapt de Mac of draait Werkbank niet, dan gaat hij zodra dat weer zo is (bij
    wakker worden en bij starten). Mislukt het (geen internet), dan elke halve minuut opnieuw, met de fout in de lijst.
    Het concept in Gmail verdwijnt bij het plannen. Opvolgen en "kaart naar wacht op klant" gebeuren bij het echte
    versturen; archiveren na een antwoord niet. Werkbalk: "Gepland (n)" zolang er iets staat, met Nu versturen en
    Terug naar concepten (zet hem als concept in Gmail). Na te gaan: plannen, de Mac laten slapen, wakker maken.
50. **⇧⌘O: opstelblok loshalen** (24 nov). Sneltoets voor de knop "Loshalen in een eigen venster" in het opstelblok
    (staat in `MailModeKeys.reserved`, zodat hij niet als toets voor de mailmodus te kiezen is). Zijn er twee
    opstelblokken open, dan bepaalt SwiftUI welke hem krijgt; na te gaan in de app.
51. **Mailmelding: alleen Archiveer** (24 nov). De knop Beantwoord is weg van de melding (`MailNotifier.registerActions`):
    met één knop toont macOS hem direct, met twee onder "Opties" (een extra klik). Beantwoorden: op de melding klikken
    opent de mail. Bestaande meldingen in het meldingencentrum houden hun knoppen tot ze weg zijn.
52. **Mail-paneel: meer mails kiezen, lijntje om de gekozen mail** (25 nov). `MailSelection` houdt nu een set bij:
    klik = één, ⌘-klik = erbij/eruit, ⇧-klik = alles tussen de vorige klik en deze. Bij meer dan één staat boven de
    lijst "n gekozen" met Gelezen/Ongelezen, Archiveer en ✕; ⇧⌘A en de toets voor gelezen/ongelezen werken op alle
    gekozen mails (`MailCommands.archive`/`setUnread`). Een kader en daarna gekleurde scheidingslijnen om de gekozen
    mail zijn geprobeerd en weer weggehaald (25 nov, zag er niet netjes uit). In Etiket is de gekozen rij nu een tik
    donkerder (licht) of lichter (donker) dan de selectiekleur (`Color.primary` 6% eroverheen). Slepen naar het board
    gaat nog per mail.
53. **Nieuwe mail: cursor in Aan; zoeken weg na een minuut** (25 nov).
    - `ComposeView.takeFocus`: maakt het venster vrij (`makeFirstResponder(nil)`, een ander veld zoals zoeken of een
      kaart had de cursor soms nog) en zet de cursor in Aan; na 150 en 400 ms nog eens als hij er dan nog niet staat
      (het opstelblok vouwt nog binnen). Niet als je intussen zelf een ander adresveld koos.
    - `IdleSearchReset` (in MailSelection.swift): een minuut geen toets, klik of scroll in Werkbank (of een andere app
      voor) wist de zoekopdracht van de mailmodus (`MailModeStore.clearSearch`: tekst, eigen keuze van mailboxen, het
      zoekformulier) en het klantzoekveld. Filters (Ongelezen e.d.) en een gekozen klant blijven staan.
54. **Etiket: leesbaarheid op limoen, geen groen bij gekozen mail** (25 nov). Tekst op een accentvlak gebruikt
    `ThingsColor.onAccent` in plaats van wit (Etiket donker: inkt op limoen): de adressuggesties in Aan/Cc/Bcc, de
    tegels bij het slepen naar een andere mailbox, vandaag in de maandagenda, het gekozen tijdstip bij inplannen. De
    gekozen mail in de lijst heeft in Etiket geen groene streep links meer; alleen de donkerdere (licht) of lichtere
    (donker) achtergrond.
55. **Mail in kolommen** (26 nov; ontwerp goedgekeurd op het canvas "Mail in kolommen").
    - Het kolommenknopje staat alleen in de kop van de mailmodus (zie hieronder). In de kop van het Mail-paneel op de
      werkbank stonden eerst ook twee knopjes; op verzoek weer weg (26 nov).
    - `MailColumnsStore`/`MailColumnsView` (MailColumns.swift): over het hele venster (in `MainView` naast de
      mailmodus; de werkbank erachter is niet bereikbaar) de inbox van elke gekozen mailbox als kolom (50 per
      mailbox, nieuwste boven). Bovenin alle mailboxen: klik = alleen die, ⌘-klik = erbij/eraf (bewaard in
      `mailColumns.accounts`; leeg = de eerste drie). Klik kiest een mail, dubbelklik opent hem als paneel (midden,
      de kolommen vervagen), slepen naar een andere kolom verhuist het gesprek (`GmailSession.moveThread`); de
      rechtermuisknop › Verplaats naar werkt ook. Archiveren en gelezen/ongelezen elders in de app werken de
      kolommen bij (`removeThread`, `noteUnread`). Dicht met het limoen knopje links, Esc (als er geen mail open
      staat), ⌘1 of de mailmodus.
    - Niet gebouwd: zelf verversen op de achtergrond (de knop verversen en bij openen), meer mails tegelijk kiezen
      in de kolommen.
    - ⌘F in de kolommen: het uitgebreide zoeken van de mailmodus (`MailSearchSheet`) over de kolommen. Een resultaat
      aanklikken opent die mail als paneel over de kolommen; alle resultaten tonen (Enter) gaat naar de mailmodus met
      die zoekopdracht. Esc sluit eerst het zoeken, daarna de kolommen.
    - Ook in de kop van de mailmodus: het kolommenknopje direct rechts van het mappenknopje, voor MAIL (zo bedoeld,
      26 nov). Etiket: die kop staat op de grondlijn van MAIL en MAIL is Bebas 43 (hoofdletters ≈ 30 pt, zo hoog als
      de knopjes); de knopjes staan met hun onderrand op die grondlijn (`alignmentGuide(.lastTextBaseline)`, zonder
      dat telde de onderkant van het icoon en stonden ze lager). Zolang de kolommen open staan toont de wisselknop in de werkbalk "‹ Werkbank" (sluit de kolommen).
    - Etiket: de wisselknop Mail/Werkbank in de werkbalk zonder glas (rechthoek met dunne rand, kleine kapitalen;
      `ToolbarSwitchStyle`), en op macOS 26 zonder het gedeelde glas om de knoppen links in de werkbalk
      (`sharedBackgroundVisibility(.hidden)` op `MainView.navigationItems`).
56. **Zoeken: voorbeeld in de kaart, mail in een eigen venster** (26 nov; ontwerp goedgekeurd op het canvas "Zoeken
    met voorbeeld"). Geldt overal waar het uitgebreide zoeken opent (mailmodus, kolommen).
    - Klik op een resultaat: het voorbeeld klapt open in de kaart (`MailSearchPreview`): van, aan, cc, datum, het begin
      van de tekst (zonder citaat, hooguit 900 tekens) met de woorden uit "Met de woorden" gemarkeerd (Etiket: limoen),
      bijlagen en Openen. Nog een klik klapt dicht; één voorbeeld tegelijk. Het kader van de resultaten is dan 440
      hoog in plaats van 250. Een klik zet de zoekopdracht dus niet meer in de lijst; dat doet "Toon in de lijst".
    - Dubbelklik of Openen: de mail vouwt vanuit onder open als paneel, zoals een nieuwe mail
      (`PanelStore.openBesideSearch`). Zolang het zoeken open staat (`isBesideSearch`): het zoeken op de linkerhelft,
      de mail op de rechterhelft, elk de helft min 16 pt langs de randen en ertussen, geen vervaging (het zoeken blijft
      te gebruiken). Een volgende dubbelklik vervangt de mail: de vorige vouwt als afbeelding weg
      (`DuoWindowFold`), de nieuwe vouwt meteen open op dezelfde plek. `besideSearch` wordt gezet vóór de panelen
      veranderen (eerst erna, en toen bleef de rest vervaagd). Esc sluit eerst de mail (zonder hem ongelezen te zetten),
      dan het zoeken. (Eerst gebouwd als los macOS-venster; op verzoek een paneel geworden, 26 nov.)
    - De vinkjes in het zoeken in de stijl van het thema (`ThemedCheckboxStyle`: Etiket recht; aan limoen met een
      zwart vinkje zonder rand, uit leeg met een zwarte rand; elders afgerond in de accentkleur).
57. **Kolommen: ster bovenin, meer mails kiezen over de kolommen** (26/27 nov; ontwerp goedgekeurd op het canvas
    "Kolommen: ster en selectie").
    - Mails met een ster die in de inbox staan, staan bovenin hun kolom in een band
      (`MailColumn.starredBand`, Etiket: 2 pt inktlijn eronder; meer dan vijf: scrollen binnen de band). Gearchiveerd
      met ster komt er niet in ("gearchiveerd is klaar"). Per mail (`StarredMailRow`): ster, datum als dag/maand
      (`StarredMail.dayMonth`), voornaam (`StarredMail.firstName`: wat na een | staat en de achternaam gaan eraf),
      onderwerp; eronder de inhoud op één regel (`oneLine`), kleiner en lichter. Datum na meer dan 4 dagen knaloranje
      (#FF6A00), na meer dan 6 rood/fuchsia (#FF0055) (`StarredMail.age`, `ThingsColor.starLate/starOverdue`).
    - De ster (`StarButton`): limoen met een schaduw aan de binnenkant (verzonken), bij aanwijzen 1,5 pt omhoog met een
      schaduw eronder (0,2 s). Geen lijn erom (op verzoek weg). Klik haalt de ster eraf. Een ster zetten: het
      sterknopje bij aanwijzen op een gewone mail (`GmailRow.onStar`, alleen in de kolommen).
    - De ster is alleen van Werkbank, Gmail krijgt geen ster (op verzoek; eerst gebouwd met het label STARRED).
      `MailColumnsStore.starredThreads` per gesprek, bewaard onder `mailColumns.starred` en via `PreferencesSync` naar
      de andere Macs. Een gesprek dat uit de kolommen gaat (archiveren, prullenbak) verliest zijn ster; na verplaatsen
      naar een andere mailbox ook (nieuw gesprek daar).
    - Kiezen: klik één mail, ⌘-klik erbij of eraf (ook in een andere kolom), ⇧-klik een reeks binnen één kolom
      (`MailColumnsStore.chosenIDs`/`click`). Bij twee of meer staat op de plek van de mailboxknoppen de balk
      `ColumnsChoiceBar`: aantal, Archiveer, Gelezen/Ongelezen, Ster/Ster eraf, Verwijder (naar de prullenbak in
      Gmail, `trashBulk`, ⌘Z zet terug), ✕. Esc haalt eerst de keuze weg.

58. **iPhone: helemaal nieuw, in de stijl Etiket** (27 nov; ontwerp: canvas "Werkbank iOS", 56 schermen, alleen licht;
    nog niet goedgekeurd: op verzoek alvast gebouwd om morgen verder te kijken). Wat er op iOS was is vervangen; de
    snelle acties (tijd inspreken/typen), Verbetering en StopSheet werken nog. In de app niets getest.
    - Schil: `iOS/RootView.swift` (eigen tabbalk `PhTabBar`: Mail, Agenda, Tijd, Board; oranje stip als er tijd loopt),
      onderdelen in `iOS/Phone/PhoneStyle.swift` (`Ph`-kleuren, `PhHeader`, `PhSegmented` (spoor met verzonken
      schaduw, gekozen limoen erbovenop), knoppen, `.phCard()`, `.phRaisedCard()`, `.phWell()`, `PhStar` met schaduw
      aan de binnenkant). Altijd licht (`preferredColorScheme(.light)`).
    - Voorkeuren via iCloud (`PhonePreferencesSync`): hetzelfde bestand `Voorkeuren.plist` in iCloud Drive als de Mac;
      de iPhone neemt alles over behalve agenda-id's, en schrijft wat hij zelf wijzigt terug samen met wat er stond.
      iOS heeft daarvoor CloudDocuments en de ubiquity-container gekregen (project.yml), plus GoogleClientID.
    - Mail (`iOS/Phone/Mail/`): `PhoneGmail` (eigen Gmail-koppeling: mailboxen met OAuth/PKCE, refresh-token per adres
      in de sleutelhanger, inbox, zoeken in meer mailboxen, gesprekken, archiveren, prullenbak, gelezen, verplaatsen via
      `messages.import`, versturen), `PhoneStars` (zelfde sterren als de kolommen op de Mac, `mailColumns.starred`).
      `MailHome`: mailboxen bovenaan (`PhSegmented`, Alle + elk), band met sterren (aantal regels instelbaar; meer
      scrolt, de inktbalk toont "+3 · 2 URGENT"), lijst met vegen (archiveer/taak/ster, gelezen/tijd), kiezen met balk.
      `PhoneThreadView`: oudere mails ingeklapt, nieuwste als kaart die naar voren komt, knoppen Claude/Taak/Plan/Tijd/
      Contact in de mail, onderaan Antwoord/Allen/Door/Archief. `PhoneCompose`: van, aan, cc, onderwerp (icoon),
      handtekening en afzendernaam van de Mac. `PhoneSearchView`: criteria (mailboxen, van, aan, onderwerp, niet,
      periode, ongelezen/bijlage/ster), resultaat klapt open; Openen schuift de mail als blad omhoog.
      `PhoneMailActions`: taak (kolom, mail archiveren), tijd (start of achteraf), inplannen (agenda), verplaatsen,
      afzender en contact (iOS-contactscherm). `PhoneClaude`: analyse met concept en doorvragen (sleutel in de
      sleutelhanger van de iPhone, model van de Mac).
    - Agenda, Tijd, Board (`iOS/Phone/Agenda|Tijd|Board/`): dag met werkdagstrook, werkweek in vijf kolommen met kleine
      tekst, maand; afspraken die met "GH" beginnen compact bovenin; tijd met lopende timer en vandaag/week per klant;
      board per kolom met snelle invoer en vegen.
    - Later versturen kan op de iPhone nog niet: de Gmail-API kent geen ingepland versturen en de wachtrij van de Mac
      (`Gepland.json`) staat lokaal, niet in iCloud.
    - Daarna (27 nov) de ontbrekende schermen: mappen en labels (`PhoneFolders`), concepten openen en versturen (het
      concept wordt daarna verwijderd), compacte weergave en filters (ongelezen, bijlage, vandaag), welkom
      (`PhoneWelcome`), klant (`PhoneClient`: alle mail van het domein, open taken, uren deze maand), versturen met
      6 s ongedaan maken (`PhoneOutbox`, balk boven de tabbalk), Face ID (`PhoneLock`, `NSFaceIDUsageDescription`),
      herinnering om 17:00 onder N uur, timer bij openen van een klantmail, vegen instelbaar, na archiveren
      volgende/lijst, afbeeldingen laden (altijd/bekend/nooit via de CSP), per mailbox naam/afzendernaam/in Alle.
      Agenda als lijst (14 dagen), afspraak bewerken/dupliceren/verwijderen/navigeren, herinnering en hele dag; timer op
      het hele scherm (`TijdFocusView`), tijd typen of inspreken (`TijdAddSheet`); board in kolommen (`BoardKanban`),
      gedaan vandaag met ongedaan maken (`BoardDoneView`), nieuwe taak inspreken (`BoardNewTaskSheet`).
    - Na de eerste keer op de telefoon (27 nov): keuzeknoppen (`PhChip`) zijn limoen als ze aan staan en een grijs
      putje als ze uit staan (was zwart/wit, onduidelijk); mailboxen bij Zoeken lopen door met vaste tussenruimte
      (`PhFlow`); "Onderwerp" past in de veldnaam. De tabbalk staat nu onder de inhoud in plaats van als inset
      eroverheen: de pen voor een nieuwe mail viel erachter. Mail: lang drukken op een mailbox voegt hem toe aan of
      haalt hem uit de combinatie (meer tegelijk limoen); tikken kiest er weer één. Opgeslagen in `phone.mail.box` met
      komma's.
59. **App-icoon ZWOEG BANK** (27 nov; canvas "Werkbank iOS", borden Icoon en IcoonKleur, keuze B4). Papier met drie
    kolommen (limoen in het midden naar voren), ZWOEG BANK in Bebas Neue en een oranje blokje. `AppIcon` (iOS 1024 en
    alle Mac-maten) is B4 Papier; de donkere iOS-variant is weg. Op de iPhone kies je in Voorkeuren › Icoon ook
    Limoen (B1, `AppIconLimoen`) of Oranje (B3, `AppIconOranje`) via `setAlternateIconName`; de namen staan in
    `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`. Die keuze gaat niet via iCloud (iOS toont zelf een melding bij
    de wissel). Op het beginscherm van de iPhone heet de app "Zwoeg Bank" (`CFBundleDisplayName`); de productnaam, bundle-id en de Mac-app blijven Werkbank. Gemaakt met Playwright uit een HTML-sjabloon; niet in de
    app gezien.
60. **iPhone: mailto en uitnodigingen** (27 nov). `mailto:` staat in `CFBundleURLTypes` van de iPhone; `RootView.open`
    opent Nieuwe mail met aan, cc, onderwerp en tekst (`MailtoLink`); bcc kan het opstelscherm niet en wordt gemeld,
    niet stilletjes in cc gezet. `.ics` staat in `CFBundleDocumentTypes` (rang Alternate, alleen "Open met"):
    `ICSParser` (WerkbankCore, met tests: vouwen, escapes, TZID ook in Windows-namen, UTC, hele dag, DURATION) leest
    de eerste VEVENT en opent `AgendaEventEditor` in modus `.invite`, met organisator en beschrijving in de notities.
    Een afzegging (METHOD:CANCEL) toont alleen een melding. Met Face ID aan wacht de link tot na ontgrendelen.
    Standaard-mailapp: pas met `com.apple.developer.mail-client`, aan te vragen bij Apple; daarna die sleutel in de
    iOS-entitlements in `project.yml`. Een standaard-agenda bestaat op iOS niet. Niet in de app gezien.
61. **iPhone: onderbalk van een mail en de kopletter** (27 nov, na proberen op de telefoon). Onderaan een mail staat
    links Archiveer (archiefdoos, een vijfde van de breedte) en rechts ANTWOORD; lang drukken op Antwoord geeft Allen
    beantwoorden en Doorsturen. Daarvoor stonden er vier knoppen, maar door `layoutPriority` op Antwoord werden de
    andere drie nul breed. Bebas Neue wordt nu bij het opstarten aangemeld (`Ph.registerFonts` in `WerkbankApp.init`):
    alleen `ThemeStore` deed dat, en die wordt op de iPhone niet altijd geladen, waardoor de onderwerpregel van een
    mail in de systeemletter stond.
62. **iPhone: snelle acties op het icoon** (27 nov). Lang drukken op het icoon: Mail (naar de inbox: geen open mail,
    kiezen uit), Agenda, Tijd inspreken, Tijd typen. Het open onderdeel staat in `PhoneNavigation` (RootView), zodat
    `QuickAction` het van buitenaf kan zetten.
63. **Widgets** (27 nov; ontwerp: canvas "Werkbank iOS", pagina Widgets; gekozen B, C, D, F, G, dagdoel 8 uur).
    Nieuw target `Werkbank-Widgets` (app-extensie, iOS 18, `Widgets/`), ingebed in de iPhone-app. B Vandaag (middel),
    C Tijd (klein), D Tijd en volgende (middel), F op het vergrendelscherm (inspreken, uren als ring, volgende
    afspraak rechthoekig en op één regel), G knoppen Tijd inspreken en Tijd typen (bedieningspaneel, vergrendelscherm,
    Actieknop). Gedeeld via App Group `group.<APP_BUNDLE_ID>` (`AppGroup` in beide Info.plists): de app schrijft
    `Widgets.json` (`WidgetBridge`: uren vandaag, wat loopt, verborgen agenda's, afspraken vandaag en morgen) bij naar
    de achtergrond, terug en timer aan/uit. De widget leest de agenda zelf als hij mag, anders uit dat bestand.
    Knoppen zijn AppIntents met `openAppWhenRun` (`Widgets/Shared`, in app én extensie): ze zetten een verzoek in de
    App Group dat `RootView.takeWidgetRequest` oppakt. Tikken op een widget gaat via `zwoegbank://`. Timer stoppen
    vanuit het bedieningspaneel: knop "Timer stoppen" (`StopTimerControl`) toont de klant van wat loopt (uit
    `Widgets.json`, `RunningTimerProvider`) en opent via `StopTimerIntent` de app; `RootView.stopFromWidget` bevriest
    de laatst gestarte timer op het moment van de tik en opent de stopsheet. Dezelfde stopknop (oranje, vooraan)
    staat in widget C en D zolang er een timer loopt; dan zijn de knoppen alleen iconen. Na proberen (ontwerp D3, bord
    "Widget D"): spreken en typen zijn gelijke witte knoppen met een limoen rand en het zwarte balkje eronder, in D
    met SPREKEN/TYPEN (INSPREKEN brak af); STOP heeft een oranje rand; de tijd bij Volgende staat op een limoen etiket,
    met daaronder klein de twee afspraken daarna. Widget C (klein) heeft onder de uren de volgende afspraak op één
    regel (tijd op limoen etiket, titel). Alle widgets tonen alleen eigen afspraken: "GH"/"gh" in de eerste
    vijf tekens van de titel (`Event.isMine`, bv. "GH PT", "DH GH"); de rest is van collega's. De widgets kijken twee
    weken vooruit (ook `WidgetBridge`), zodat Volgende ook een afspraak van morgen of na het weekend toont; dan staat
    de dag erbij ("VOLGENDE · MORGEN", "wo 08:30", `W.day`). Widget B toont als vandaag geen eigen afspraken heeft de
    eerstvolgende dag met afspraken (`DayEntry.shownDay`), met "Morgen" of de weekdag en "vandaag niets"; ook als alles
    met een tijd van vandaag voorbij is ("vandaag klaar"). Hele dagen houden vandaag niet open. Niet op een toestel
    gezien.
64. **Dock-icoon kiezen op de Mac** (27 nov). Voorkeuren › Weergave › Dock: Papier (het app-icoon), Limoen of
    Oranje (`DockIcon`, beelden in `macOS/DockIcons.xcassets`, Mac-vorm met schaduw). macOS wisselt alleen het
    Dock-icoon terwijl de app draait (`NSApp.applicationIconImage`, bij opstarten en bij wisselen); Finder en Launchpad
    houden Papier. De teller met ongelezen mail blijft. Ook Papier wordt als beeld gezet (`DockIconPapier`): het Dock
    toonde na de nieuwe build nog het oude icoon uit de cache van macOS.
65. **Afzenderlogo's op de iPhone** (27 nov). `SenderLogoService` staat nu in `Shared/Services` (was in
    `macOS/SenderAvatar.swift`); `PhAvatar` krijgt `address` en toont het logo in een wit rondje, anders de
    initialen. In de inbox (ruim) en in het gesprek. Aan/uit met dezelfde sleutel als de Mac
    (`SettingsKey.mailLogos`, Voorkeuren › Inbox › Logo's bij afzenders, gaat via iCloud).
66. **iPhone Agenda: vegen door de dagen** (27 nov). Dag: vegen over de band en het grid gaat een werkdag verder of
    terug, vegen over de strook met dagen een hele week; de nieuwe dag schuift van de goede kant in (`slideEdge`,
    `.push`). Week en maand vegen per week of maand, zoals de pijltjes. Een veeg telt als hij vooral horizontaal is en
    50 pt ver gaat of snel is (`swipeStep`).
67. **iPhone Agenda: Dag, 3 dagen, Week** (27 nov). Maand is weg (`AgendaMonthView` verwijderd). 3 dagen = drie
    werkdagen vanaf de gekozen dag (`AgendaDates.workdays(from:count:)`), in kolommen met gewone tekst (`AgendaWeekGrid`
    met `small` alleen bij meer dan drie kolommen); pijltjes en vegen gaan drie werkdagen verder. Bij 3 dagen en Week
    staan GH-afspraken gewoon in het grid; alleen hele dagen staan bovenaan. Bij Dag blijft de GH-lijst bovenaan.
68. **Mac: ⌘3 = Mail in kolommen** (27 nov). Menu Weergave › Mail in kolommen (⌘3) opent altijd de kolommen met GH,
    Support, Info en Notify in die volgorde (`MailColumnsStore.showDefaultColumns`, op korte naam of het deel voor de
    @; een naam die niet bestaat valt weg). `shown` volgt nu de volgorde van `chosen`; klikken in de balk zet ze weer
    in de volgorde van de mailboxen.
69. **Verplaatsen tussen mailboxen maakt nooit een kopie** (27 nov, Mac en iPhone; melding: slepen tussen kolommen
    gaf een kopie). Verplaatsen = mails in de doelmailbox zetten en het gesprek in de bron weggooien. Nu: (1) staat
    dezelfde mail (Message-ID, zoekopdracht `rfc822msgid:`) al in de doelmailbox, bv. omdat hij aan info én support
    ging, dan wordt hij niet nog een keer neergezet maar alleen in de inbox gezet; (2) mislukt het neerzetten of het
    weggooien in de bron, dan gaat wat al in de doelmailbox stond weer naar de prullenbak (Mac `transfer`/`discard`,
    iPhone `PhoneGmail.move`); op de iPhone werd een mislukte prullenbak eerder genegeerd. (3) De kolommen nemen een
    sleep aan als verplaatsen (`ColumnMoveDrop`, cursor zonder plusje). Welke van deze de kopie gaf, is niet vastgesteld.
    "Geen kopie meer" (27 nov) was getest op c03d08d, dus zonder deze wijziging: nog opnieuw proberen.
70. **iPhone, na gebruik** (28 nov).
    - Agenda: GH-afspraken worden nergens meer apart gezet (`isPersonal` en de GH-regels in de lijst zijn weg); ze
      staan in het grid zoals de rest. De band bovenaan toont alleen afspraken van een hele dag.
    - Agenda: afspraken openen met een tik (`onTapGesture`), niet meer als knop; een veeg die op een afspraak begint
      gaat alleen een dag verder en opent de kaart niet.
    - Mail: de mailboxbalk begint met GH, dan de rest; Alle (gecombineerd) staat rechts als icoon (`tray.2`,
      `PhSegmented.Item.icon`). Bij het starten van de app opent Mail in GH (`startInGH`). Daarna: `PhSegmented` verdeelt
      de breedte met `PhSegmentLayout` (elk vak zo breed als zijn tekst plus een gelijk deel van de rest; het icoon blijft
      smal), zodat SUPPORT en NOTIFY niet meer tegen elkaar aan staan.
    - Mail: de knoppen achter een geveegde mail zijn beelden in Etiket-stijl (`PhSwipeIcon`: wit of limoen voor de
      eerste, inktrand, zwart balkje, icoon en woord in inkt) op papier, in plaats van wit op een gekleurd vlak.
      Werkt alleen als iOS `.alwaysOriginal` in vegen-knoppen respecteert; niet op een toestel gezien. Daarna vervangen:
      iOS 26 tekent veegknoppen als rondjes (het beeld werd afgesneden), dus Mail veegt nu zelf (`PhSwipeRow` in
      `iOS/Phone/PhoneSwipe.swift`): vierkante knoppen met alleen een icoon, eerste limoen, helemaal doorvegen doet de
      eerste, één rij tegelijk open. Board veegt ook zo: naar rechts volgende kolom (limoen) en timer, naar links
      afronden (limoen) en verwijderen; doorvegen naar links doet niets (`fullTrailing: false`), zodat verwijderen
      altijd een tik is.
71. **iPhone Agenda: hele dag in het grid** (28 nov). Het grid liep van 07:00 tot 19:00; een afspraak van 06:00–07:00
    werd tegen de bovenrand geplakt en lag over die van 07:00–08:00 heen (leek één afspraak). Nu 00:00–24:00; bij
    openen scrolt het naar een uur voor nu (niet voor 07:00), maar nooit voorbij de eerste afspraak van de dag
    (`AgendaDates.scrollHour`). Echte overlap stond al naast elkaar (`AgendaPlacedEvent`, lanes).
72. **iPhone: archiveren ongedaan maken** (28 nov; vormgeving vervangen door punt 403). Na archiveren (vegen, kiezen, in het gesprek) staat zes seconden
    de balk "Gearchiveerd" met het onderwerp en ONGEDAAN MAKEN boven de tabbalk (`PhoneUndo`, `PhoneUndoBar`, zelfde
    stijl als Verstuurd). Ongedaan maken zet het gesprek terug in de inbox, ook een ster die er was
    (`PhoneGmail.unarchive`). Archiveren via "Taak maken" heeft nog geen balk. Board: na afronden (vinkje of vegen)
    dezelfde balk "Afgerond" met de titel; ongedaan maken zet de kaart terug op dezelfde plek (`CardPlace`).
73. **iPhone: navigeren met Waze** (28 nov). NAVIGEER bij een afspraak opent standaard Waze; in Voorkeuren › Agenda
    kies je Waze, Kaarten of Google (`PhoneNavigationApp`, sleutel `phone.agenda.navigationApp`, via iCloud). De
    links zijn universele links (waze.com/ul, maps.apple.com, google.com/maps/dir): de app als hij er is, anders de
    website; daarom geen `LSApplicationQueriesSchemes`.
74. **iPhone: thema Blauw** (28 nov; canvas pagina Widgets, bord "Thema Etiket blauw", keuze B2). Voorkeuren ›
    Weergave › Kleur: Limoen of Blauw (`#2EC5FF`, bijschrift `#004E73`, gekozen rij `#E4F5FC`). `Ph.lime`, `Ph.olive`
    en `Ph.chosen` lezen `PhThemeStore` (Observation: alles tekent vanzelf opnieuw). Gaat via iCloud (sleutel
    `phone.theme`) en naar de widgets via de App Group (`W.lime`/`W.olive`). Het app-icoon blijft apart te kiezen.
75. **Blauw ook op de Mac en als icoon** (28 nov). Mac: thema "Etiket blauw" (`WerkbankTheme.etiketBlauw`, zelfde vorm
    als Etiket via `look`; kleuren uit `etiketColors(light:dark:)` met donkerblauw `#004E73` en blauw `#2EC5FF`);
    `Etiket.lime`/`Etiket.olive` volgen het gekozen thema. Icoon Blauw (blauw vlak, papieren kolommen, oranje
    blokje): iPhone `AppIconBlauw` (Voorkeuren › Weergave › App-icoon), Mac Dock `DockIconBlauw`.
76. **iPhone: taak openen in Etiket-stijl** (28 nov). `PhoneTaskDetailView` (`iOS/Phone/Board/PhoneTaskDetail.swift`)
    vervangt op de iPhone het gedeelde `TaskDetailView`: titel, klant en logo-domein in kaarten, notities in een putje,
    subtaken met vierkante vinkjes, mailtekst inklapbaar. Onderaan icoonknoppen zonder tekst: afvinken (limoen,
    naar Gedaan) en, bij een taak uit een mail, archiveren (afvinken én de mail uit de inbox), plus KLAAR (klaar met
    bewerken). Na afvinken de balk om het ongedaan te maken (ook de mail terug). Nieuwe taak (`BoardNewTaskSheet`)
    was al in Etiket.
77. **iPhone: klapanimaties** (29 nov; video "klapanimatie" goedgekeurd). Wisselen tussen Mail/Agenda/Tijd/Board:
    `PhFold.foldAway` neemt een foto van het scherm boven de tabbalk en klapt die in 0,3 s naar achter (scharnier
    onderaan, wordt donkerder); het nieuwe onderdeel staat er al. Nieuwe mail/afspraak/tijd/taak (en antwoorden):
    `phFlipCover` toont het opstelscherm als kaart die van achter naar voren klapt (veer 0,34 s, scherm erachter
    gedimd) in plaats van als blad; sluiten (knop, `dismiss`, greepje omlaag trekken of item op nil) klapt het weer
    naar achter via dezelfde foto. Detents en papier-achtergrond zijn uit de opstelschermen gehaald (de kaart tekent
    het papier). Niet op een toestel gezien.
    - 29 nov: de eigenaar ziet op de telefoon geen klap (na update-and-run.sh en ⌘R op de iPhone). Daarom: de foto
      is nu een gewone afbeelding (`drawHierarchy` in een `UIImageView`, eerst `snapshotView`) en het venster wordt
      ook gevonden als geen enkel venster "key" is. Oorzaak nog niet vastgesteld.
    - 29 nov, opnieuw naast het filmpje gelegd (`scratchpad/anim/index.html`: FOLD 0,3 s x³, rotateX 88° +
      translateZ −40, schaduw 0,55, perspectief 1100 vanaf het scharnier; openen 0,34 s "back", dim 0,35; sluiten
      kaart terug in 0,3 s x³). Wat afweek: (1) de draai liep via `UIView.animate` op `layer.transform`; animeert UIKit
      die niet, dan staat de foto meteen op 88° (onzichtbaar). Nu expliciet `CABasicAnimation` met x³
      (`PhFold.easeInCubic`). (2) Sluiten ging via `dismiss`: iOS schoof het scherm omlaag en daarna klapte nog het hele
      scherm weg. Nu roepen de opstelschermen `phClose` aan (omgeving, gezet door `phFlipCover`; buiten een klapkaart
      nil en dan gewoon `dismiss`): alleen de kaart klapt terug, het dimmen trekt weg, daarna gaat het scherm zonder
      animatie dicht. (3) Openen faadde mee en het perspectief was zwakker; nu alleen draaien, perspectief 1100 en
      de curve van het filmpje (`timingCurve(0.34, 1.4, 0.64, 1)`), met de inktlijn bovenaan de kaart.
    - 29 nov, schermopname van de eigenaar (120 bps) met 37c6c75* en daarna 915f7fb*: bij wisselen verschijnt geen
      enkel beeld van de foto (ook geen donker vlak); Mail springt in één beeld naar Agenda. Dus niet de animatie
      maar de plek: een `UIView` los op het venster kwam niet in beeld. Nu staat de foto in SwiftUI zelf:
      `PhFold.foldAway` maakt de afbeelding (van het venster dat `PhWindowReader` vastlegt) en zet `PhFoldState.fold`;
      `PhFoldOverlay` in de `ZStack` van `RootView` tekent hem en draait hem met `rotation3DEffect` (0 → 88°,
      perspectief 1100, x³ in 0,3 s, donkerder tot 0,55).
    - 29 nov: op de telefoon gezien met ad5a84a: het wegklappen bij wisselen werkt.
78. **iPhone: bouwversie rechtsboven** (29 nov). `PhBuildStamp` (`iOS/Phone/PhoneBuildStamp.swift`) toont heel klein
    rechtsboven het commit en de tijd van het uitvoerbare bestand ("5436d0d · 29-11 17:02"; `*` = gebouwd met lokale
    wijzigingen). Het commit komt uit de bouwstap "Bouwversie" (`postBuildScripts` in project.yml), die
    `WerkbankCommit` in de Info.plist van de build zet; daarvoor staat `ENABLE_USER_SCRIPT_SANDBOXING` uit voor
    Werkbank-iOS. Niet op een toestel gezien.
79. **iPhone: thema Donker** (29 nov; ontwerp: pagina "Donker" op het canvas, accent #FF6A01 op verzoek). Derde keuze
    in Voorkeuren › Weergave naast Limoen en Blauw (`PhAccent.donker`). De kleuren van `Ph` zijn nu berekend uit het
    thema: papier #1B1914 met korrel (`PhPaper`/`PhGrain`: tegel met willekeurige grijze pixels, sterkte als in het
    voorbeeld), kaart #25221C, putje #131110, tekst #EDE8DC/#A9A296/#7A7468, accent en bijschrift #FF6A01. Nieuwe
    namen: `Ph.bar` (zwart dat zwart blijft: balkjes onder knoppen, inktranden van wat naar voren komt, zwarte balken),
    `Ph.onBar` (tekst daarop), `Ph.onAccent` (tekst op het accent, altijd inkt), `Ph.shade` (schaduwen), `Ph.edge`
    (rand van een witte knop; in Donker een lijn). In Donker is "laat" crème en urgent #FF4F6D, want oranje is het
    accent. `preferredColorScheme` volgt het thema (toetsenbord, menu's). Een HTML-mail blijft in Donker op licht
    papier (mails hebben hun eigen kleuren). Widgets volgen het thema (`W.isDark`, `WPaper` met korrel). Nog niet:
    app-icoon en de Mac. Niet op een toestel gezien.
80. **iPhone: Agenda met de grote plus rechtsonder** (29 nov), zoals de pen in Mail (`PhFabStyle`); de plus in de kop
    is weg. Verder kiest `PhFold.foldAway` het hele scherm als de gemeten tabbalk onzinnig is (nog 0 of hoger dan de
    helft van het scherm: dan zou er niets wegklappen).
81. **Donker ook als icoon en op de Mac** (29 nov). iPhone: icoon "Donker" (`AppIconDonker`: bruin met korrel, oranje
    kolom, crème tekst; gemaakt met Playwright uit het SVG van het canvasbord "Icoon") in Voorkeuren › Icoon. Mac:
    thema "Etiket donker" (`WerkbankTheme.etiketDonker`, vorm van Etiket, `Etiket.lime`/`olive` worden #FF6A01) met
    `forcesDark`: `AppearanceSetting.applyToApp` zet de app dan op donker, ook als macOS licht staat; een ander thema
    kiezen zet de eigen instelling terug. Lichte korrel over het hele venster (`EtiketGrain` als overlay in
    `MainView`). Dock-icoon "Donker" (`DockIconDonker`). Niet op de Mac gezien.
82. **iPhone: agenda met meer ruimte, ook liggend; filterknopje in Mail** (29 nov; schetsen op het canvas, pagina
    "Agenda en filter", voorstel A goedgekeurd). Agenda (`AgendaHome`):
    - De werkweek is de hoofdweergave. Bovenin één regel: de dag(en) ("23 – 27 NOV", tik = vandaag), "WK 48" en
      rechts een knopje met een menu (Werkweek, Dag, 3 dagen, Lijst, Vandaag). De oude rij met keuzes, pijlen en de
      lijstknop is weg.
    - De strook (`AgendaDayStrip`) toont maandag t/m zondag (weekend zachter) met pijltjes per week; de dagen die het
      raster toont hebben een lijn eronder. Tik op een werkdag: in de werkweek naar die dag, anders die dag. Tik op
      zaterdag of zondag: 3 dagen za, zo, ma (`AgendaDates.threeDays`; vanaf een werkdag blijft het drie werkdagen).
      Dag-vegen gaat nu ook door het weekend.
    - Het raster loopt van rand tot rand op de kaartkleur, met een urenkolom van 24 pt met alleen "08".
    - Liggend (`verticalSizeClass == .compact`): de tabbalk wordt een strook links (`PhTabRail`, in `RootView` via één
      `AnyLayout`, zodat de onderdelen bij draaien hun stand houden), de werkweek toont de hele week met zaterdag en
      zondag smal (gewicht 0,42; te smal voor tekst = alleen een blokje), vorige/volgende staan in de kopregel en
      een uur is 31 pt (`hourHeight` door `AgendaDayGrid`/`AgendaWeekGrid` en `AgendaDates.offset`).
    Mail: Ongelezen, Met bijlage en Vandaag zitten in een menu achter een trechterknopje naast de mailboxen; staat er
    een filter aan, dan is het knopje accentkleur en staat er per filter een knopje "ONGELEZEN ×" boven de lijst.
    Niet op een toestel gezien.
83. **iPhone Mail: traag na een handeling** (29 nov, melding: na een mail openen en terug, een ster, enzovoort soms
    seconden niet kunnen scrollen). Oorzaak nog niet vastgesteld. Wel verbeterd in `MailHome`: (1) de lijsten (alle,
    ster, zonder ster, gefilterd, aantal ongelezen) worden één keer per tekening uitgerekend (`MailLists`); eerder
    voegde elke tekening de inbox van alle mailboxen tientallen keren samen en sorteerde hem; (2) de schaduw staat op
    een vlak achter de lijst in plaats van op de `List` zelf (een schaduw op een lijst wordt bij elk beeld buiten beeld
    getekend); (3) `PhoneMail ==` vergelijkt ook de labels, zodat een rij ververst als een mail gelezen wordt.
    Volgende stap als het niet weg is: in Xcode tijdens het vastlopen pauzeren en de stapel van Thread 1 bekijken.
84. **iPhone: terugvegen vanaf de linkerrand** (29 nov). De app verbergt de navigatiebalk van iOS
    (`.toolbar(.hidden, for: .navigationBar)`), en dan zet iOS het terugvegen uit. `PhSwipeBack`
    (`iOS/Phone/PhoneSwipeBack.swift`) staat als achtergrond van die schermen (Mail, gesprek, mappen, klant,
    voorkeuren) en zet `interactivePopGestureRecognizer` weer aan, met een delegate (`PhPopDelegate`) die vegen
    alleen toestaat als er een scherm is om naar terug te gaan. Niet op een toestel gezien.
85. **iPhone: zwiepen over een mail** (29 nov). `PhSwipeRow`: één snelle zwiep vanuit een dichte rij (snelheid meer dan
    650 pt/s en minstens 24 pt) doet meteen de eerste handeling: naar rechts gelezen/ongelezen, naar links archiveren
    (of wat in Voorkeuren › Vegen vooraan staat), met een tik van de trilmotor. Rustiger vegen toont de knoppen.
    Helemaal doorvegen doet nog steeds de eerste, nu pas vanaf driekwart van de breedte (was 60%), zodat rustig vegen
    niet per ongeluk archiveert. Niet op een toestel gezien.
86. **Werken vanuit een sessie op de Mac, met de simulator** (30 nov; naar het voorbeeld van Gist, waar Claude in de
    Claude-app op de Mac zelf bouwt, in de simulator start, kijkt en tikt). `CLAUDE.md` beschrijft nu bouwen voor de
    simulator, de telefoon en de Mac, `swift test` en de vaste regels. Nieuw: de testmodus, startargument
    `-memoryStore` (`TestMode`, `Shared/Services/TestMode.swift`): database alleen in het geheugen met verzonnen
    kaarten, uren en klanten (`TestData`), een verzonnen agenda in het geheugen in plaats van EventKit
    (`CalendarService`, ook maken, wijzigen, verplaatsen en verwijderen), op de iPhone een verzonnen Gmail met vier
    mailboxen in het geheugen (`TestGmail`; `PhoneGmail.api` gaat daarheen in plaats van naar Google, inloggen doet
    niets) en twee mails met ster, en geen uitwisseling van voorkeuren met iCloud Drive. Op de Mac heeft de testmodus
    geen Gmail-mailboxen. Bouwmappen `build-sim/`, `build-device/`, `build/` staan in `.gitignore`. 30 nov in de
    simulator gezien: Mail, Agenda, Tijd en Board laden met de verzonnen gegevens.
87. **iPhone Agenda: grotere dagenrij** (30 nov, op verzoek). `AgendaDayStrip`: dagnaam boven het cijfer in plaats van
    ernaast, dagnaam 10 pt (was 9), cijfer 26 (was 19), rij 50 pt hoog (was 32). In de simulator gezien (werkweek en
    dag); niet op een toestel gezien, ook niet liggend.
88. **Mac: ⌘O zet een geopende mail in een eigen venster** (30 nov, melding: ⌘O deed niets). Oorzaak: ⌘O was voor
    een gelezen mail nooit gekoppeld (alleen ⇧⌘O voor het opstelblok), en het losse mailvenster bestond niet meer
    sinds mail op 21 okt panelen werd. Nu: `WindowGroup("Mail", id: "mail", for: MailRef.self)` terug, en ⌘O als
    menu-item "Mail in eigen venster" in Archief (`MailFileCommands`, samen met ⌘N "Nieuwe mail"). Eerst geprobeerd:
    een verborgen knop met ⌘O in `MailWindowView` (zoals ⌘R daar); die kreeg de toets niet. Een tweede menugroep
    `after: .newItem` verscheen niet in het menu, omdat `.newItem` al vervangen wordt; daarom één groep. ⌘O pakt in
    de mailmodus de gekozen mail (die blijft daar ook staan), anders het laatst geopende mailpaneel (dat gaat dicht);
    alleen als het hoofdvenster voor is. Gearchiveerd in het losse venster: het venster sluit. ⌘O is gereserveerd in
    `MailModeKeys.reserved`. Op de Mac gezien (30 nov, door Claude): vanuit een paneel in Mail in kolommen en vanuit
    de mailmodus opent het losse venster met de goede mail; archiveren in dat venster niet geprobeerd.
89. **iPhone: donker systeem is thema en icoon Donker** (30 nov, op verzoek). Staat iOS op donker, dan is de kleur
    Donker en het app-icoon Donker; terug naar licht zet de eigen keuze uit Voorkeuren terug (`PhThemeStore`: `chosen`
    is de keuze, `accent` wat getekend wordt; het icoon voor licht onthoudt `phone.icon`). Gekeken wordt naar het
    scherm (`windowScene.screen.traitCollection`), want de scène en het venster staan via `preferredColorScheme` vast
    op het thema en melden geen wissel; dat gebeurt bij het starten en elke keer dat de app vooraan komt (ook na het
    Bedieningspaneel). Wisselt iOS terwijl de app open en vooraan blijft (zonsondergang), dan volgt het pas bij de
    volgende keer vooraan. Een icoonwissel geeft altijd de melding van iOS ("Je hebt het symbool … gewijzigd"); dat is
    niet te voorkomen. In Voorkeuren › Weergave kies je de kleur en het icoon voor licht; een icoon kiezen terwijl het
    donker is, wordt onthouden en pas bij licht gezet. De widgets houden de eigen keuze en volgen donker niet.
    In de simulator gezien: starten in donker (Donker, icoon Donker), terug naar licht na activeren (Limoen, icoon
    Papier). Niet op een toestel gezien.
90. **Mac: geluid bij meldingen en een eigen geluid voor mail met ster** (30 nov, op verzoek). Voorkeuren › Mail ›
    Meldingen: "Geluid" (standaard: het geluid van macOS) en "Geluid bij ster" (standaard Glass), te kiezen uit de
    geluiden van macOS, Standaard of Geen; kiezen laat het geluid horen. Gaat mee naar je andere Macs. Een melding
    speelt alleen een geluid uit Library/Sounds van de app, dus het gekozen geluid wordt de eerste keer gekopieerd
    van `/System/Library/Sounds` naar Library/Sounds in de container (`Werkbank-<naam>.aiff`; niet in git).
    Een gesprek met ster (de ster van Werkbank) meldt altijd met het stergeluid, ook in een mailbox met meldingen uit
    en ook als het in de bundel valt (`MailNotices.notifies`, met test); zijn er gesprekken met ster, dan bekijkt
    `MailNotifier` elke minuut alle mailboxen in plaats van alleen die met meldingen. Per mailbox aan of uit en geen
    melding voor de bundel (Gmails Reclame, Updates, Sociaal en Forums, nieuwsbrieven, automatische afzenders) bestond
    al (punt 37). iPhone: nog geen meldingen van mail; dat vraagt een server (Gmail-push naar Apple) of
    achtergrond-ophalen dat iOS zelf plant, besluit van de eigenaar: later. Op de Mac gezien: de keuzes in Voorkeuren.
    Niet gezien: of een echte melding het gekozen geluid speelt en of het stergeluid klinkt.
91. **Mac: eigen geluiden en Voorkeuren › Meldingen** (30 nov, op verzoek; vervangt de geluidskeuze van punt 90).
    Zelf gesynthetiseerde geluiden in `macOS/Sounds` (geen licentie nodig): Echo, Lampje, Tik, Octaaf, Kwart, Bubbel
    en Hout om te kiezen, Druppel na verplaatsen naar een andere mailbox (`moveThread`/`moveThreads`, aan of uit) en
    Rimpel na versturen (`GmailSession.send`, ook uitgesteld versturen; altijd). Nieuw tabblad Meldingen
    (`macOS/MailSounds.swift`): per mailbox meldingen aan of uit met een eigen geluid (standaard Kwart), het geluid bij
    een gesprek met ster (standaard Lampje) en de schakelaar voor Druppel; overal een afspeelknopje, en kiezen laat
    het geluid horen (een menu van macOS kan geen knopje per keuze hebben). De meldingen zijn weg uit het tabblad Mail.
    Voorkeuren is breder (680) zodat de negen tabs passen. Een melding vindt het geluid in de app
    (`UNNotificationSound(named:)` met `.wav`); de kopie naar Library/Sounds van punt 90 is weg. Op de Mac gezien: het
    tabblad en de tabs. Niet gezien of gehoord: een echte melding met het gekozen geluid, Druppel na verplaatsen en
    Rimpel na versturen (verplaatsen en versturen zijn niet getest: echte mail).
92. **Mac: build in Over Werkbank, ⌘O in Mail in kolommen, loshaalknop en Verwijderen** (1 dec, op verzoek).
    - Over Werkbank toont als versie het commit en de bouwtijd (`BuildStamp`, gedeeld met `PhBuildStamp` op de
      iPhone; de Mac heeft nu ook de bouwstap "Bouwversie" in `project.yml`). Een `*`: gebouwd met lokale wijzigingen.
    - ⌘O deed niets na een dubbelklik in Mail in kolommen als je daar vanuit de mailmodus kwam (⌘2 en dan ⌘3): de
      mailmodus staat dan nog open onder de kolommen, en ⌘O pakte de gekozen mail van de mailmodus in plaats van het
      paneel. Nu gaat een open mailpaneel voor (`MailFileCommands.loosen`). ⌘O werkt ook als Werkbank niet vooraan
      staat (via het menu); alleen als een ander venster van Werkbank vooraan staat niet.
    - Rechts in de knoppenrij van een mailpaneel een knopje "In eigen venster" (`macwindow.badge.plus`, zoals bij
      het opstelblok); in het losse venster staat het niet.
    - Knop Verwijderen naast Archiveren (paneel en los venster): het gesprek naar de prullenbak
      (`GmailSession.trashBulk`, met ⌘Z terug), melding "Mail in de prullenbak". Niet in de mailmodus (die heeft
      eigen knoppen met toetsen).
    Op de Mac gezien (door Claude, met echte mail): Over Werkbank, ⌘O via het menu en het knopje vanuit een paneel in
    Mail in kolommen met de mailmodus eronder. Verwijderen niet geprobeerd (echte mail). Op 2 dec meldde de eigenaar
    dat ⌘O in Mail in kolommen nog niets deed; in een verse build (550b9f8) werkte het wel, als toets en via het menu,
    ook met Voorkeuren open. De draaiende app was waarschijnlijk een tussenbuild van vóór cc38665 (niet zeker). Door
    de eigenaar gezien (2 dec): ⌘O werkt.
93. **Mac: nieuwe mail standaard vanuit support@, Cc altijd open** (1 dec, op verzoek). Een nieuwe mail gaat, waar
    je ook zit, vanuit de mailbox in Voorkeuren › Mail › Nieuwe mail › Vanuit (`MailSettings.newFromKey`, gaat mee
    naar je andere Macs); zolang je niets kiest de mailbox met support@ ervoor (`MailSettings.newMailAccount`). In de
    mail zelf blijft Van te wijzigen. Antwoorden en doorsturen gaan vanuit de mailbox van het gesprek, een concept
    vanuit zijn eigen mailbox (ongewijzigd). Cc staat altijd open (`showCc`), Bcc komt erbij met het knopje; een
    concept onthoudt alleen nog Bcc. De iPhone had al een eigen keuze (Voorkeuren, `phone.mail.newFrom`).
    Op de Mac gezien (door Claude): een nieuwe mail opent met Van Support, het veld Cc en het knopje Bcc; niets
    getypt of verstuurd.
94. **Widgets: GH-afspraken in Vrije dagen niet als volgende afspraak; Mac-afspraak met toetsen** (3 dec, op verzoek).
    Widgets: een afspraak in de agenda "Vrije dagen" waarvan de titel met GH begint (zoals kinderen naar school
    brengen) telt niet meer als volgende afspraak (`WidgetSnapshot.Event.isDayOffNote`; `calendar` gaat nu mee in
    het snapshot). Op de dag zelf blijft hij staan. Mac, details van een afspraak (`EventDetailView`): dubbelklik op
    de tekst opent bewerken, Esc sluit (bij lezen), ⌘↩ bewaart en sluit (bij bewerken, ook in Notities). Begin en
    Einde: datum en tijd apart; in de tijd zijn de pijltjes eerst de uren, Tab gaat naar de minuten en de pijltjes
    of de stepper gaan daar per kwartier (nu `StepDatePicker`, zie 96; `QuarterStep`); getypte minuten blijven zoals
    getypt. Bewerken van een bestaande afspraak zet de cursor in de uren van Begin. Gebouwd (iOS, macOS) en
    QuarterStep getest; niet op een toestel gezien. Testen met de achtergrondtool lukte niet: een klik in het
    paneel komt daar linksboven binnen, waardoor het paneel sluit (klik buiten); met een echte muis niet.
95. **Mac: ruimere regelafstand in het opstelveld, "Aan:" op één lijn in de kop van een mail** (4 dec, op verzoek).
    Opstelveld: regelafstand standaard 1,5 keer de gewone (`RichTextController.lineHeight`, via
    `lineHeightMultiple` in `paragraphStyle(level:list:)` en `defaultAttributes`). In de opmaakbalk een keuzemenu
    Regelafstand (1, 1,25, 1,5, 1,75, 2) dat de hele mail aanpast en de standaard voor de volgende mail wordt
    (`mail.lineHeight`). Alinea's met een vaste regelhoogte (geplakt) blijven zoals ze zijn. In de HTML krijgt elke
    alinea `line-height` (1,15 keer de keuze; Helvetica staat gewoon op ongeveer 1,15). Kop van een gelezen mail: de
    namen achter Aan/Cc stonden in de standaardletter van 13 punt (`.font(nil)` in `MailPersonView`), "Aan:" in de
    metadata-letter van 11,5; nu volgen de namen de letter van de regel en staat de hele regel op 13 punt. In het
    opstelvenster stonden label en waarde al op één lijn. Gebouwd; niet in de app gezien (de Mac-testmodus heeft
    geen Gmail). Afspraakeditor nieuw: eerst ontwerp, canvas "Afspraak maken" (drie borden), nog niet gebouwd.
96. **Mac: nieuwe afspraakeditor** (4 dec, ontwerp "Afspraak maken" goedgekeurd). Labels boven de velden en keuzes
    als knopjes, zoals het zoekvenster. Een nieuwe afspraak begint met titel "GH: " en de cursor erachter; vanaf drie
    letters zoekt het laatste woord klanten ("GH: naar kin"), pijltjes kiezen, Enter neemt de naam over, Esc sluit de
    lijst. Locatie: even na typen kaart en reistijd (`EventLocationView`). Datum, begin en einde apart
    (`StepDatePicker` in `macOS/EventEditorParts.swift`): Tab loopt dag › maand › jaar › uur › minuten, pijltjes op de
    minuten gaan per kwartier, een ander begin neemt het einde mee. Naar een andere dag: die dag klapt naast de editor
    open met de nieuwe afspraak gestippeld en de overlap geteld (`DayPreviewPanel`, `EventDetailStore.preview`); verder
    tabben klapt hem weg. Tab gaat ook langs alle knopjes (Hele dag, Herhalen, Herinnering, Agenda, Toon als), Enter
    of spatie kiest het knopje met focus (`KeyChip`); de editor scrolt mee. Knoppen Annuleren (Esc) en Bewaren (⌘↩).
    Het URL-veld is weg uit de editor (een bestaande URL blijft bewaard). NSDatePicker tabt in SwiftUI niet uit zijn
    laatste deel weg; `FocusPicker` houdt het deel bij en geeft de Tab door. Getest in een losse testkopie met
    `-memoryStore` (nieuwe afspraak: klant kiezen, kaart, dag ernaast, Tab en kwartieren, 1 uur en Vrij met Enter,
    ⌘↩ bewaart). Niet gezien: een bestaande afspraak bewerken (de klik van de testtool sluit het paneel), en klikken
    met de muis in datum en tijd. Daarna in Etiket bekeken (het thema van de eigenaar): de kop van het dagvoorbeeld in
    smalle kapitalen ("DONDERDAG 3 DECEMBER"), de afspraken daarin als in de agenda (`EventBlock`), de nieuwe als
    limoen vlak met inkt; het dagvoorbeeld stond deels over de editor (de lege stapel in de overlay centreerde hem,
    nu een `ZStack` linksboven). Na het wisselen van dag tabde het datumveld niet meer weg: SwiftUI hield Locatie nog
    voor de focus; het veld zet die nu leeg. Niet op een toestel gezien.
97. **Mac: afspraakeditor breder en zoals het ontwerp; één klik opent bewerken** (4 dec, op verzoek). Het venster
    beslaat drie dagkolommen naast de aangeklikte dag (liefst links ervan, anders rechts; `AgendaView.detailFrame`),
    over de hele hoogte van het rooster; het dagvoorbeeld komt in de kolom van de aangeklikte dag ernaast. In Etiket
    rechthoekig. Opbouw als het canvas: grotere kop, kaart met de reistijd vanaf kantoor én thuis ernaast
    (`EventLocationView(sideBySide:)`), datum met weekdag, einde met de duur, Herhalen/Herinnering en Agenda/Toon als
    naast elkaar, knoppen Annuleren en Bewaren ⌘↩ (Etiket: kapitalen, Bewaren limoen; `EditorButtonStyle`). Eén klik
    op een afspraak opent meteen bewerken (alleen-lezen afspraken houden de lezer); Annuleren of Esc sluit. Verwijderen
    en Toevoegen aan Tijd schrijven staan als icoontjes links onderin. De datum blijft cijfers (do 3/12/2026), niet "do
    3 dec" zoals in het ontwerp: dat kan het datumveld van macOS niet. Getest in de testkopie in Etiket; niet op een
    toestel gezien.
98. **iPhone: adressen aanvullen bij opstellen** (7 dec, op verzoek). Typ je in Aan of Cc, dan komen er tot vier
    voorstellen onder het veld uit Contacten en uit de afzenders en ontvangers van geladen mail (eigen mailboxen niet;
    `PhoneAddressBook`, `PhoneAddressSuggestions`, met `AddressSuggestions` uit WerkbankCore zoals op de Mac). Tik vult
    het laatste adres aan en zet er ", " achter. De eerste keer vraagt de app om toegang tot Contacten; de uitleg bij die
    vraag noemt nu ook het aanvullen. Getest in de simulator met de testmodus en de voorbeeldcontacten; niet op een
    toestel gezien.
99. **iPhone: donker icoon zonder melding; ongedaan-balk lichter** (9 dec, op verzoek). Het wisselen naar het
    Donker-icoon bij een donker systeem (punt 89) gaf elke ochtend en avond de melding van iOS dat het icoon veranderd
    is. Nu heeft elke iconenset (Papier, Limoen, Oranje, Blauw) het Donker-icoon als donkere variant in de assetcatalogus
    en wisselt iOS zelf, zonder melding; de app zet alleen nog het gekozen icoon. Eenmalig na deze build: stond het icoon
    op Donker door de oude wissel, dan zet de app het gekozen icoon terug (één melding). iOS toont de donkere variant
    alleen als het beginscherm (Wijzig › Weergave) op Automatisch of Donker staat. De balken Gearchiveerd en Verstuurd
    tekenden zes seconden lang elk beeld opnieuw (`TimelineView(.animation)`); nu één keer per seconde, en de krimpende
    lijn loopt via Core Animation (`PhCountdownLine`). Dat moet de lijst na een handeling lichter maken; het vastlopen
    zelf kwam in de simulator niet voor (hoofdthread vrij), dus of dit het verhelpt moet op de telefoon blijken. Niet op
    een toestel gezien.
100. **iPhone: scrollen in de mail-lijst haperde** (9 dec, op verzoek). Na archiveren, verversen en eigenlijk altijd
    moest je drie, vier keer vegen voor de lijst weer meeging. Oorzaak: elke rij had een SwiftUI-`DragGesture` voor
    zijwaarts vegen, en die pakte ook verticale vegen af van de lijst (in de simulator: een snelle veeg omhoog deed
    niets, een langzame wel). Nu is het een UIKit-pan (`PhHorizontalPan` in `PhoneSwipe.swift`) die alleen begint als
    de veeg meer opzij dan omhoog gaat; geldt voor Mail en Board (`PhSwipeRow`). Daarvoor staat de iPhone-app nu op
    minimaal iOS 18 (`UIGestureRecognizerRepresentable`). In de simulator met 160 extra testmails: snel scrollen,
    archiveren en meteen doorscrollen, en de knoppen tonen werken. Niet op een toestel gezien.
101. **iPhone: agenda opent in Dag** (10 dec, op verzoek). De agenda begint in de dagweergave in plaats van Werkweek
    (`AgendaHome.mode`); kiezen blijft via het menu rechtsboven. In de simulator gezien; niet op een toestel gezien.
102. **Mac: agenda groeit open bij een afspraak** (10 dec, op verzoek). Bij een nieuwe of aangeklikte afspraak neemt de
    agenda het hele venster in (over het board en Tijd schrijven): linksonder blijft staan, rechtsboven schuift met een
    veer (`spring` 0,42 s, demping 0,68) naar de hoek; bij sluiten terug. De agenda ligt daarvoor als laag boven zijn
    plek in `MainView.workbench` (de plek zelf is leeg). In de Etiket-testkopie gezien: open en dicht kloppen; het
    naveren zelf niet beoordeeld. Niet door de eigenaar gezien.
103. **Mac: vier weken over het hele venster, weken omflippen** (10 dec, op verzoek). De vierwekenweergave ligt nu over de
    hele werkbank, ook over het Gmail-paneel (overlay op `workbench` in `MainView`). Een week opschuiven (pijlen,
    Vandaag) draait alle vier pagina's tegelijk om hun verticale middenas weg, wisselt de weken en draait ze in dezelfde
    richting terug (`MonthAgendaView.shift`, met het bestaande `FoldEffect`). In de Etiket-testkopie gezien: de weken
    liggen over het Gmail-paneel en opschuiven werkt; het draaien zelf niet beeld voor beeld beoordeeld. Niet door de
    eigenaar gezien.
104. **Mac: knop Vergroten in de agenda, slagschaduw achter de afspraakeditor** (10 dec, op verzoek). Rechts in de kop
    van de agenda een knop (Etiket: `EtiketKey`) die de vergrote agenda aan- en uitzet (`EventDetailStore.enlarged`;
    vergroot is `isExpanded`: de knop of een open afspraak). Vergroot ligt de agenda over het board en Tijd schrijven;
    het Gmail-paneel blijft staan (alleen de vier weken gaan daar overheen). Achter de editor een slagschaduw
    (`EditorDropShadow`): in Etiket een harde inktschaduw 7 pt verschoven, anders zacht. In de Etiket-testkopie gezien:
    vergroten met het Gmail-paneel zichtbaar. De schaduw niet gezien (afspraak openen lukte niet op de achtergrond).
    Niet door de eigenaar gezien.
105. **Mac: afspraak loshalen, lichte schaduw, sneller vergroten** (10 dec, op verzoek). Bovenaan de afspraakeditor een
    greep (drie streepjes, zoals bij de mail): pak vast en sleep, dan gaat de afspraak mee als zwevend venster
    (`FloatingEvent` in `EventEditorParts.swift`, een `NSPanel` boven de app) met wat je al had ingevuld
    (`EventCarry`); de agenda gaat terug naar normaal, zodat je elders kunt zoeken. Het zwevende venster sluit niet bij
    een klik ernaast; Bewaren, Annuleren en Esc sluiten het. De slagschaduw is in elk thema licht en zacht, links en
    rechts gelijk (geen harde inkt meer in Etiket). Vergroten gaat sneller met een klein stuitertje (`spring` 0,24 s,
    demping 0,8). De knop Vergroten staat een knophoogte hoger, met pijlen linksonder–rechtsboven. In de
    Etiket-testkopie gezien: greep, schaduw, loshalen met slepen, venster onder het sleeppunt. Niet gezien: bewaren
    vanuit het zwevende venster. Niet door de eigenaar gezien.
106. **Mac: vier weken doorschuiven met vaste kaders** (10 dec, op verzoek; ontwerp "Vier weken: doorschuiven",
    optie C "Kaders"). Vervangt het omflippen uit punt 103. De vier kaders blijven staan (kader, achtergrond en
    schaduw tekent nu `MonthAgendaView.page`, niet `WeekPage`); in elk kader schuift de oude week weg en de nieuwe
    binnen, 24 pt ertussen, afgeknipt door het kader. Vooruit naar links, terug naar rechts; getrapt in leesvolgorde
    (45 ms, terug omgekeerd), veer 0,46 s met een klein stuitertje. Vandaag is één stap naar de huidige weken; op de
    huidige weken doet het niets. In de Etiket-testkopie gezien met een tijdelijk vertraagde animatie (richting,
    tussenruimte, afknippen, trapjes kloppen); op echte snelheid niet beeld voor beeld. Niet door de eigenaar gezien.
107. **Mac: tijd schrijven na een TeamViewer-sessie** (11 dec, op verzoek). `TeamViewerWatcher` kijkt elke 3 s naar de
    vensters van TeamViewer: een sessie opent een groot venster met de naam van de computer op afstand als titel (de
    vaste vensters heten "TeamViewer…" of hebben geen naam). Gaat dat venster dicht, dan opent de snelle invoer (⌥⌘T)
    op Tijd schrijven met de duur in minuten (afgerond, minstens 1) en bij Uitgevoerd "TeamViewer <naam>". Het
    herkennen is vastgesteld met een logger tijdens één uitgaande sessie van de eigenaar; vensternamen van andere apps
    zijn alleen leesbaar met toestemming voor schermopname (Systeeminstellingen › Privacy › Schermopname, dezelfde als
    voor de feedback-screenshots). Inkomende sessies niet bekeken. Door de eigenaar gezien: na een sessie kwam de popup
    met de duur (17 min) en de computernaam ingevuld.
108. **Snelkeuzes bij Duur: 15m 30m 45m 1h 1.25h 1.5h 1.75h 2h 2.5h** (11 dec, op verzoek; was 10/15/30/60 min).
    `SupportEntryView`, dus Mac (⌥⌘T) en iPhone (oude tijdinvoer); te smal voor één regel, dan over twee regels.
    Op de Mac door de eigenaar gezien; op de iPhone niet.
109. **Mac: opstelvenster zoals het losse mailvenster** (11 dec, op verzoek; ontwerp "Opstelvenster: kop en kader",
    optie C). Eigen venster en opstelpaneel (`ComposeView.framedLayout`): bovenaan op de inhoudskleur de titel en de
    knoppen (die stonden onderaan), daaronder op de vensterkleur twee kaarten met rand: het antwoord (velden,
    opmaakbalk, tekst, handtekening, controle) en het oorspronkelijke bericht met afzender en datum (was een citaat
    onder de handtekening). Een antwoord in een gesprek (`embedded`) is ongewijzigd. Bouwt; niet bekeken (de
    Mac-testmodus heeft geen mailboxen). Niet op een toestel gezien.
110. **Mac: aantekeningen bij mail** (11 dec, op verzoek; ontwerp "Mail: aantekeningen"). Nieuw SwiftData-model
    `MailNote` (per Gmail-thread: tekst, initialen, tijd; via iCloud, niet in Gmail), bijgehouden in `MailNotes`
    (`macOS/MailNotes.swift`). In de maillijst (`GmailRow`): knop met notitie-icoon in de zweefpil opent een regel met
    de stempel ervoor ("GH 11 dec 09:47"); Enter bewaart, Esc stopt. Onder de voorbeeldtekst een haarlijntje en de
    laatste aantekening op één regel, met "+2" om alles open te klappen. In het losse mailvenster een knop
    Aantekening en alle aantekeningen voluit onder de knoppen. Rechtermuisknop op een aantekening: verwijderen.
    Initialen uit de volledige gebruikersnaam van de Mac. Nog niet op de iPhone. Door de eigenaar gezien: werkt.
111. **Mac: kop van het opstelpaneel tot de rand** (11 dec). In het opstelpaneel liep de lichte kop (punt 109) niet tot
    de rand: links en rechts een grijze strook, waar de achtergrond van de scrollweergave wel doorliep. Kopkleur en
    lijn eronder negeren nu de veilige marge (`ignoresSafeArea`). Oorzaak van die marge niet vastgesteld. Niet
    bekeken.
112. **Mac: geen balkje meer bij het openen van een mail** (11 dec). Tijdens het laden was de gespreksweergave in het
    mailvenster zo smal als zijn (lege) inhoud: een grijs balkje in het midden. Inhoud en scrollweergave vullen nu de
    breedte. Door de eigenaar gezien: weg.
113. **Mac: mail openen en opstellen in een eigen venster** (11 dec, op verzoek). Voorkeuren › Mail › Openen: "Mail
    openen" en "Opstellen", elk In de app (paneel, zoals altijd) of In een eigen venster. `PanelStore.open` vraagt
    eerst `WindowRouter.openInWindow`; de vensters gaan open zoals het hoofdvenster (punt 412).
    Gaat mee naar je andere Macs. Volgens de eigenaar werkt het.
114. **Mac: afgeronde hoeken van de mailmodus** (11 dec, op verzoek). Het paneel van de mailmodus loopt tot de randen
    van het venster; de rechte hoeken (Etiket) staken onder de werkbalk en in de vensterhoeken uit. Nu
    `mailModePanel()` in `MainView`: afgerond (minstens 12 pt) met een dunne rand, ook in Etiket (uitzondering op
    rechthoekig, op verzoek van de eigenaar); Telemetrie houdt zijn schuine hoeken. Niet bekeken.
115. **Mac: ook de mailkolommen afgerond** (11 dec). Bedoeld waren de hoeken van het vlak binnen de vensterrand (de
    tussenruimte van Etiket), niet het venster zelf. De kolomweergave gebruikt nu ook `mailModePanel()`.
116. **Snelle invoer: Start timer met ingetikte minuten** (11 dec, op verzoek). Tik je in de snelle invoer (⌥⌘T) zelf
    minuten in en druk je op Start timer, dan begint de timer op dat aantal en telt verder
    (`TimerService.startSupport(alreadyMinutes:)`, begintijd zoveel minuten terug). Een snelkeuze (standaard 15m) telt
    bij een timer niet mee. Niet bekeken.
117. **Mac: geen recht hoekje meer achter de afgeronde mailvlakken** (11 dec). Door de ronde hoek van de mailmodus
    schemerde het rechte hoekje van het werkbankvlak erachter. Mailmodus en mailkolommen hebben nu de vensterkleur
    achter zich (in de mailmodus niet tijdens het wegzwiepen). Niet bekeken.
118. **Mac: ook de hoofdvlakken van de werkbank afgerond in Etiket** (11 dec, op verzoek; eerder gekozen recht te
    houden, nu toch doorgetrokken). Mail-paneel, board, agenda en Tijd schrijven (`themePanel()`): 12 pt met een
    dunne rand. Kaarten, kolommen en vakjes erin blijven recht. Andere thema's ongewijzigd. Op een schermafbeelding
    van de werkbank gezien (Etiket, licht).
119. **Mac: snippets in de mail** (11 dec, ontwerp "Mail: snippets" op Claude Design, door de eigenaar goedgekeurd).
    Een snippet is tekst met opmaak en eventueel afbeeldingen (`MailSnippet`, SwiftData/iCloud, RTFD; opslag
    `MailSnippets`, zoeken `SnippetSearch` in WerkbankCore met tests).
    - Invoegen: in het opstelveld `/` (begin van een regel of na een spatie): het zoekvak opent meteen (Tab na een `/` kan ook). De `/` en de zoektekst blijven
      gewone tekst met een tijdelijk limoen vlak (#D3FF1E, `addTemporaryAttributes`, dus nooit in de mail); eronder een
      venstertje met resultaten op titel en inhoud, treffer gemarkeerd, plaatje bij een afbeelding. Pijltjes, Enter of
      Tab voegt in (opmaak zoals plakken, één ⌘Z), Esc laat de tekst staan. Zonder snippets doet Tab wat hij deed.
      `SnippetPicker`, gekoppeld in `ReplyTextView`.
    - Bewaren: rechtermuisknop op een selectie in een mail ("Bewaar als snippet…", alleen met Kopieer in het menu) of
      in het opstelveld; venster Nieuwe snippet (titel, inhoud), melding na bewaren. Afbeeldingen uit de mail gaan mee
      als ze in de mail zelf zitten; van internet geladen afbeeldingen niet.
    - Bewerken in het venster Snippets (Voorkeuren › Mail › Snippets › Bewerk snippets…; Voorkeuren was te smal voor
      de werkbalk): lijst met + en −, titel en inhoud met de werkbalk van het opstellen; bewaart vanzelf, met Bewaar
      (⌘S) en bij wisselen of sluiten. Eerste versie bewaarde niets (de controller van de editor werd vervangen terwijl
      het tekstvak aan de oude vast bleef); nu per snippet een eigen editor (`SnippetEditorPane`).
120. **Mac: knop vergroten/verkleinen van de agenda goed om** (12 dec). De pijltjes stonden verwisseld: klein wijzen
    ze nu naar buiten (vergroten), groot naar binnen (verkleinen). Niet bekeken.
121. **iPhone: licht en donker volgen het systeem** (12 dec). Overdag (licht) de gekozen kleur, Limoen of Blauw; staat
    iOS op donker (ook automatisch bij zonsondergang) dan Donker. Donker is geen keuze meer in Voorkeuren (een oude
    keuze wordt Limoen), het icoon Donker ook niet (wordt Papier): elk icoon heeft het donkere icoon als donkere
    variant, dus iOS wisselt het icoon zelf. Wisselt iOS terwijl de app open staat, dan volgt hij binnen een halve
    minuut (`PhThemeStore.followSystem`, een timer: `UIScreen` meldt de wissel niet). In de simulator gezien (licht naar
    donker terwijl de app open stond); het icoon niet, niet op een toestel gezien.
122. **iPhone: afspraak maken door op de dag te tikken** (12 dec). In de dagweergave: tikken op een lege tijd toont een
    halfdoorzichtig blokje van een uur (op het kwartier) en opent het bewerkscherm met die tijd; vasthouden (0,2 s)
    en slepen schuift het blokje per kwartier, loslaten opent het bewerkscherm (`AgendaDayGrid`,
    `AgendaPressGesture`). Een snelle veeg scrolt gewoon. Alleen in de dagweergave, niet in drie dagen of week. In de
    simulator gezien (tikken, slepen, scrollen); niet op een toestel gezien.
123. **Agenda: breder naast lange afspraken, Vrije dagen, agendakeuze, eigen namen** (12 dec).
    - Indeling (`EventLayout.Slot.span`, Mac en iPhone): een afspraak wordt naar rechts breder zolang er in die
      tijd niets staat; een lange afspraak verderop (GH Vrij 8–17) maakt de korte afspraken ernaast niet meer smal.
    - Agenda "Vrije dagen" (op naam): afspraken die vóór 7 uur beginnen staan niet in de agenda (`isEarlyDayOff`, Mac
      en iPhone); de rest van de dag wel. Er was nog geen regel; staat de agenda uit (Voorkeuren of de knop boven de
      agenda), dan blijft hij weg.
    - Mac, agendakeuze boven de agenda: zo breed als de knoppen samen (was maximaal 460 pt); past het niet, dan
      scrollen met rechts een verloop naar doorzichtiger zolang er rechts meer staat (`MoreToTheRight`, macOS 15+).
    - Mac, Voorkeuren › Agenda: per agenda een eigen naam (leeg: de eigen naam van de agenda), `CalendarNames`,
      sleutel `calendar.names`, mee tussen Macs, niet naar de iPhone (agenda-id's verschillen per toestel). Te zien
      op de knoppen, in menu's en in de details; de regel voor Vrije dagen kijkt naar de echte naam.
    Niet bekeken.
    - Niet op de iPhone. Niet bekeken (de Mac-testmodus heeft geen mail).
124. **Mac, opstelveld: geen lege ruimte meer boven een afbeelding** (12 dec). De regelafstand (1,25) vermenigvuldigde
     de hele regel, dus boven een afbeelding stond een kwart van zijn hoogte aan lege ruimte (mail en snippets). Een
     regel met een afbeelding krijgt die extra ruimte niet meer (`RichNSTextView` als `NSLayoutManagerDelegate`). Los
     nagemeten (afbeelding van 400 pt: regel 500 → 400 pt); door de eigenaar gezien: werkt.
125. **Mac, snippets en concepten: afbeelding houdt zijn grootte** (12 dec). Na opnieuw openen was een afbeelding
     piepklein: het tekstvak was bij het laden nog 0 breed (`InlineImageCell.maximumWidth` gaf dan 24 pt; nu 600 als
     het vak nog niet in beeld is), en AppKit leest de bewaarde grootte (`\width`/`\height` in de RTFD) niet terug.
     `RichTextController.attributed(from:)` leest die nu zelf (`savedImageSizes`) en `InlineImages.adopt` zet de
     afbeelding weer op die grootte. Een snippet die al klein bewaard is, blijft klein tot je hem groter sleept.
     Los nagemeten; niet in de app bekeken.
126. **iPhone: Alle mail van de persoon of van het domein; klantscherm en stopblad hersteld** (12 dec).
     - Afzenderblad: ALLE MAIL VAN <VOORNAAM> (alleen mail van en naar dat adres, `PhoneClientView(person: true)`,
       kop "Contact") en ALLE MAIL @<DOMEIN> (het klantscherm zoals eerst; niet bij gmail.com en dergelijke).
     - Klantscherm: TIJD en de cijfers (open taken, mails) waren smalle streepjes door `layoutPriority` naast vakken met
       `maxWidth: .infinity`; nu drie gelijke vakken en TIJD 104 pt breed.
     - Stopblad (tijdschrijven stoppen) scrolt op de iPhone; vegen haalt het toetsenbord weg. Was te hoog met het
       toetsenbord erbij: bovenkant weg, Bewaar onder het toetsenbord.
     In de simulator bekeken (testmodus; de verzonnen Gmail negeert de zoekopdracht, dus de persoonsweergave toont daar
     alle mail). Niet op een toestel gezien.
127. **iPhone: stopblad in Etiket, Onderwerp, crash bij sluiten, balk Verstuurd** (12 dec).
     - Stopblad (Werkzaamheden omschrijven) heeft op de iPhone een eigen opmaak met `Ph` (`StopSheet.phoneForm`);
       de rekenlogica en bewaren blijven gedeeld met de Mac. Annuleer en Bewaar staan vast onderaan, boven het
       toetsenbord; klantnamen als knopjes onder het klantveld.
     - Nieuwe mail: het icoon "Aa" bij het onderwerp is nu de regel ONDERWERP, zoals Van en Aan.
     - Crash bij sluiten van een opstelscherm met een glazen knop (Tijd schrijven › Sluit): de kaart klapte naar
       precies 90° en het glas kreeg een ongeldige maat (CALayer setBounds). Nu 89° (`PhFlipIn`).
     - Balk Verstuurd: vinkje (melding dicht, de mail gaat meteen weg), ONGEDAAN MAKEN en rechts GESPREK
       ARCHIVEREN, even breed (`PhBarButtonLabel`). Archiveren: versturen, gesprek archiveren, een open gesprek
       sluit (`PhoneOutbox.archivedThreadID`), daarna Gearchiveerd met ongedaan maken. Bij een nieuwe mail (geen
       gesprek) geen archiveerknop. De tekst stond dubbel: de schaduw van de balk viel ook op de tekst; nu alleen op
       het vlak (ook in de balk Gearchiveerd).
     In de simulator bekeken (testmodus). Niet op een toestel gezien. Tijd schrijven (Inspreken/Typen) is nog niet in
     Etiket-stijl.
     - Bouwversie rechtsboven bleef "?" in Release-builds: de stap draaide voordat de Info.plist klaar was. Nu met de
       Info.plist als invoer (`project.yml`, Mac en iPhone).
128. **iPhone: Tijd schrijven in Etiket** (12 dec). Het blad van START, Inspreken en de snelle acties
     (`TimeEntrySheet`): kop met Sluit, de keuze Inspreken/Typen, de inspreekvelden en het typformulier
     (`SupportEntryView.phoneForm`, de Mac houdt zijn eigen opmaak) met `Ph`. Duur als knopjes met een eigen
     minutenveld; foutmeldingen in rood onder het veld. Het klantveld met suggesties is nu één onderdeel
     (`PhClientField`), ook in het stopblad. In de simulator bekeken (testmodus); inspreken zelf niet geprobeerd.
     Niet op een toestel gezien.
129. **iPhone: Nieuwe afspraak begint met "GH: " en vult klantnamen aan** (12 dec), zoals op de Mac. Vanaf drie
     letters van het laatste woord staan klanten als knopjes onder de titel; tikken zet de naam erin. De zoeklogica
     is gedeeld (`ClientDirectory.lastWord`/`titleSuggestions`, ook gebruikt door de Mac). Geen voorbeeldtekst
     meer in Titel en Waar. In de simulator bekeken (testmodus). Niet op een toestel gezien.
130. **iPhone: snippets met `/` in Nieuwe mail en Antwoord** (12 dec). Een `/` aan het begin of na een spatie en
     een zoekwoord toont tot vier snippets boven het toetsenbord (titel en een regel inhoud, de treffer in het
     accent); tikken vervangt `/zoekwoord` door de tekst van de snippet. Alleen tekst: opmaak en afbeeldingen van een
     snippet gaan op de iPhone niet mee (het opstelveld is platte tekst). Snippets komen via iCloud van de Mac; de
     testmodus heeft er drie. `SnippetSearch.trigger` (WerkbankCore, getest). Daarbij duwt het toetsenbord nu de
     inhoud van een opklapscherm (`phFlipCover`) omhoog in plaats van eroverheen te vallen: ook in Nieuwe afspraak
     staan Annuleer en Bewaar daardoor boven het toetsenbord. In de simulator bekeken. Niet op een toestel gezien.
131. **iPhone: plus en min in Voorkeuren tikbaar, geen zwart lijntje boven opklapschermen** (13 dec). Bij een knop
     met `.plain` telde alleen het tekentje zelf als tikvlak; nu het hele vakje (44×38, `contentShape`). Het zwarte
     lijntje van 2 pt boven `phFlipCover` (Nieuwe mail en de andere opklapschermen) is weg. In de simulator bekeken.
     Niet op een toestel gezien.
132. **iPhone: afbeeldingen uit snippets gaan mee** (13 dec). Bij invoegen komt op de plek van elke afbeelding een
     merkteken in de tekst (`[afbeelding 1]`, doorgeteld per mail) en staat de afbeelding klein onder de tekst. Bij
     versturen komt ze op die plek in de HTML (`MailComposer.paragraphs(_:images:)`, als `cid:`-bijlage, zo breed als
     in de snippet via `RTFImageSizes`, dat de Mac ook gebruikt); haal je het merkteken weg, dan gaat ze niet mee. Ook
     na ongedaan maken van het versturen blijven ze erbij. Opmaak (vet, links) gaat nog steeds niet mee. De testmodus
     heeft de snippet "Wifi instellen" met een afbeelding. Invoegen in de simulator bekeken; versturen alleen in de
     tests (TestGmail bewaart geen MIME). Niet op een toestel gezien.
133. **Mac: Mail-paneel bij het starten dicht, knopje links van Mail, werkbank heet Zwoegbank** (13 dec). Het
     Mail-paneel op de werkbank wordt niet meer onthouden (`gmailVisible` is `@State`, begint dicht); het knopje
     (`sidebar.left`, ⇧⌘L) staat nu links van de knop Mail in de werkbalk, in `ToolbarSwitchStyle`. De terugknop,
     de venstertitel en het menu-item ⌘1 heten Zwoegbank. De app zelf heet nog Werkbank (bundelnaam, Over Werkbank,
     standaard-mailprogramma). In de testmodus bekeken in Etiket. Nog niet door de eigenaar gezien.
134. **Mac: de app heet Zwoegbank** (13 dec). `PRODUCT_NAME: Zwoegbank` (Zwoegbank.app, menubalk, Dock), de module
     blijft `Werkbank` (`PRODUCT_MODULE_NAME`), net als bundel-id, schemes, het Xcode-project en de mappen in
     Application Support en iCloud Drive. Over Zwoegbank, het standaard-mailprogramma en de toestemmingsteksten
     heten zo. `Scripts/update-and-run.sh` sluit Zwoegbank en de oude Werkbank af en start Zwoegbank.app; CI zoekt
     beide namen. Een Werkbank in het Dock wijst naar de oude app: opnieuw vastzetten. Nog niet door de eigenaar gezien.
135. **Mac: knopje Kolommen in de werkbalk van de mail** (13 dec). In de mailmodus staat links van ‹ Zwoegbank
     een knopje (`rectangle.split.3x1`) dat naar Mail in kolommen gaat, en in de kolommen terug naar de mailmodus
     (zelfde plek als het knopje van het Mail-paneel op de zwoegbank). Het knopje Kolommen naast MAIL in de kop van
     de mailmodus is daarom weg. In de testmodus geprobeerd. Het Dock-icoon wijst nu naar Zwoegbank.app. De
     schuifanimatie (zwoegbank ⇄ mail per onderdeel met een kleine vertraging) staat als ontwerp op het Design-canvas
     "Wisselen tussen Zwoegbank en Mail"; nog niet gebouwd, wacht op akkoord.
136. **Mac: afzender naar Contacten met één klik, slimmer zoeken** (13 dec). Bij een mail in de lijst staat tussen
     Claude en archiveren een knopje (`person.crop.circle.badge.plus`); het doet hetzelfde als slepen naar het
     contactdoel: `ContactCapture.run` (`macOS/ContactCapture.swift`). Het paneel om na te kijken is weg. Gegevens:
     naam en adres uit het van-veld, dan Claude (als er een sleutel is), dan `ContactCard.from` in WerkbankCore
     (`ContactSignature.swift`): de handtekening na "Met vriendelijke groet" en dergelijke (anders de laatste regels),
     ook onderdelen met | of • op één regel: telefoon en mobiel (label, of 06/+316), website, adres (Nederlandse
     postcode, straat op dezelfde of de regel erboven, land), bedrijf (B.V., GmbH enz. of zoals het maildomein),
     functie (vaste woorden), naam; zonder naam in het van-veld de naam uit de handtekening of uit jan.de.vries@.
     Bestaat het adres al in Contacten, dan vult `ContactCard.additions` alleen lege velden (een nummer dat er al
     staat telt niet, adres alleen als er geen is); niets nieuws is overslaan. Melding via de pil: "In Contacten",
     "Aangevuld in Contacten" of "Al compleet in Contacten" (sinds punt 137 met een kaartje ertussen). Tests in `ContactCardTests.swift`. Gebouwd; de testmodus
     op de Mac heeft geen Gmail, dus het knopje en het opslaan zijn niet gezien. Niet op een toestel gezien.
137. **Mac: contactkaartje met wegklap-animatie** (13 dec). Na het zoeken (punt 136) verschijnt midden in het venster
     een kaartje (`ContactCardOverlay` in `macOS/ContactCapture.swift`, in `MainView`): nieuw contact met alles wat
     gevonden is en de knop Toevoegen; bestaand contact met alleen wat nieuw is, in limoen met inkt (`Etiket.lime`), en
     de knop Bijwerken (⌘↩). Niets nieuws: geen kaartje, alleen de melding "Al compleet". Na Toevoegen of Bijwerken
     klapt het kaartje om de onderrand naar achteren en vliegt vanaf de helft van die klap schuin naar rechtsboven weg,
     kleiner en vervagend: één animatie (`FlyAway`, 0,6 s, versnellend; bij verminderde beweging alleen vervagen).
     Daarna de melding "In Contacten" of "Bijgewerkt in Contacten". Kaartje en animatie in de testmodus bekeken in
     Etiket met een tijdelijk voorbeeldkaartje (niet gecommit); met echte mail niet gezien. Niet op een toestel gezien.
138. **Mac: schuifanimatie tussen zwoegbank en mail** (13 dec, ontwerp "Wisselen tussen Zwoegbank en Mail" op het
     Design-canvas). Elk onderdeel schuift apart met 45 ms vertraging na het vorige (0,42 s per onderdeel): naar de
     mail schuiven Mail-paneel, board, agenda en Tijd schrijven naar links weg (links eerst) en komen kop, mappen,
     lijst, mail en klanten van rechts; terug andersom. `macOS/ScreenSwap.swift` (`swapSlide`, `swapBackdrop`);
     `MailModeStore.isSlidIn` zet de mail in beeld, `close()` laat `isActive` pas na de beweging los
     (`close(animated: false)` naar de kolommen). Met "Verminder beweging" alleen vervagen. In de testmodus beide
     kanten op gezien; met het wegzwiepen bij slepen van een mail niet getest. Niet op het toestel van de eigenaar gezien.
139. **Mac: contactkaartje bewerkbaar, limoen alleen bij aanvullen, meer body** (13 dec, op verzoek van de eigenaar).
     Alle velden op het kaartje zijn tekstvelden (`ContactCapture.draft`); bewaard wordt wat er dan staat. Nieuw contact:
     alle velden, gewoon wit. Bestaand contact: alleen de velden die daar nog leeg zijn (adres alleen als er nog geen
     adres is); wat je invult of wat gevonden is staat in limoen met inkt. Toevoegen kan met een naam, bedrijf of
     mailadres; Bijwerken als er iets is ingevuld. In Etiket een inktrand van 1,5 pt en een harde inktschaduw (6 pt naar
     rechtsonder) plus een zachte schaduw. Het voorbeeld van de eigenaar ("Contact bijwerken", alleen Functie, Telefoon
     en adres in limoen) was terecht: Bijwerken verschijnt alleen als Contacten een contact met precies dat mailadres
     geeft, en de naamvelden waren niet nieuw, dus dat contact bestond al met alleen naam en adres. In de testmodus
     bekeken in Etiket met een tijdelijk voorbeeldkaartje; typen en bewaren niet getest. Niet op een toestel gezien.
140. **iPhone: Contact leest de handtekening, website uit het mailadres** (13 dec). Het knopje Contact (en de
     afzender) gaf Nieuw contact alleen naam en mailadres. Nu `ContactCard.from(header:signature:)` met de inhoud
     van de mail: telefoon, functie, bedrijf en adres uit de handtekening. Staat er geen website, dan
     www.<domein> van een zakelijk mailadres (`ContactCard.website(fromAddress:)`, hoofddomein, niet bij gratis
     mail); dat geldt ook op de Mac. Getest in de simulator (naam, bedrijf, website); telefoon uit de handtekening
     alleen in de WerkbankCore-tests. Niet op een toestel gezien.
141. **Mac: schuifanimatie soepeler, geen grijze laag** (13 dec, vervolg op 138). De grijze laag over de zwoegbank bij
     het openen van de mail is weg (`mailShade`). Het schuiven verplaatst alleen het getekende beeld (`SlideX`,
     animeerbaar met `transformEffect`); met `offset` rekende SwiftUI elk beeld de layout van het hele venster opnieuw uit
     (gemeten met Instruments: de hoofdthread zat tijdens het schuiven vol). Geen doorzichtigheid meer op de onderdelen,
     de zwoegbank niet meer `disabled` (dat dimde alles), de lijst en de mail zelf (webweergave) pas ná het inschuiven.
     `isActive` gaat bij sluiten meteen uit; `isPresented` houdt de mail in beeld tot hij weggeschoven is (snel heen en
     weer wisselen bleef eerst hangen). In de testmodus beide kanten op gezien, ook snel wisselen; de vloeiendheid zelf
     niet op het scherm gemeten na de laatste wijziging. Door de eigenaar op de Mac gezien: "een stuk soepeler".
142. **iPhone: mail bewaard, meteen te zien** (13 dec). De inbox, gesprekken en de mails zelf staan op schijf
     (`PhoneMailCache`, in Caches; in de testmodus een eigen map). Bij het openen van de app staat de inbox van de
     vorige keer er meteen en wordt hij bijgewerkt (zoals al bij terugkomen in de app). Een gesprek toont eerst wat
     bewaard is en haalt daarna het actuele. Na elk ophalen haalt de app van de nieuwste 15 gesprekken per mailbox alvast
     het gesprek en de mails die bij openen opengaan, behalve mails met bijlagen (kunnen groot zijn). Na een maand
     zonder bijwerken gaat het weg. In de simulator gezien (testmodus); niet op het toestel van de eigenaar gezien.
143. **Mac: mail alvast op schijf** (13 dec, als 142 voor de iPhone). De Mac bewaarde al de inbox, de lijsten van de
     mailmodus en geopende gesprekken en mails (`MailDiskCache`). Nieuw: `GmailSession.prefetchToDisk` zet ook mails die
     je nog niet opende alvast op schijf: de nieuwste 15 van de lijst in de mailmodus, van de inbox (Mail-paneel) en de
     ongelezen van de meldingen (`MailNotifier`, loopt ook als de mailmodus dicht is). Eén voor één, elke mail hooguit
     één keer per keer dat Werkbank draait; eerst de grootte, groter dan `maxRaw` (4 MB) niet. Op de Mac van de eigenaar
     gezien dat er na het starten mails bij kwamen op schijf; het openen zelf niet bekeken.
144. **Mac: Etiket wordt in donker Etiket donker** (13 dec, zoals Donker op de iPhone). Kies je Etiket (of Etiket blauw),
     dan zie je in licht Etiket en in donker vanzelf Etiket donker (bruin met korrel, oranje): bij Automatisch volgt het
     macOS, ook met de knop of het menu Licht of donker. `ThemeStore.chosen` is het gekozen thema, `theme` wat je ziet;
     `AppearanceSetting.follow()` houdt bij of de app donker is. Etiket donker apart kiezen blijft: dan altijd donker.
     De zwarte versie van Etiket (met limoen) is daarmee niet meer te zien. In de testmodus beide kanten op gezien;
     niet op het toestel van de eigenaar gezien.
145. **Mac: mailvenster, Analyse scrolt mee, knop Contact** (13 dec). Analyse onder een mail scrolt nu naar het
     analyseblok (eerst scrolde hij voordat het blok er stond, dus bleef de analyse buiten beeld); na 0,6 s nog een keer,
     als de mails erboven intussen hoger zijn geworden. In de knoppen bovenaan staat Contact (de afzender in Contacten,
     vanuit zijn nieuwste mail in het gesprek); Verplaats naar is daar weg (in het Mail-paneel kan het nog). Gebouwd,
     niet gezien: de testmodus op de Mac heeft geen Gmail. Niet op het toestel van de eigenaar gezien.
146. **Mac: een afspraak opent in de gewone agenda** (13 dec, naar het canvas "Afspraak openen in de agenda"). De
     agenda springt niet meer naar de grote weergave als je een afspraak opent; alleen de knop Vergroten doet dat nog
     (`EventDetailStore.isExpanded`). Het venster beslaat drie dagkolommen naast de aangeklikte dag
     (`AgendaView.detailStart`; midden in een week van vijf eroverheen) en de hoogte van het rooster. De koppen van de
     bedekte dagen worden grijs, de dag van de afspraak krijgt een streep onder de kop en de afspraak een inktrand.
     Vanaf 600 pt breed staan de velden in twee kolommen (kaart, agenda, notities rechts), ook in de lezer; in Etiket
     een vierkant sluitknopje, koppen in smalle kapitalen en een inktrand om het venster. Bekend: een klik op een
     andere afspraak opent die ook als er niet-bewaarde wijzigingen zijn (was al zo). Gebouwd, niet gezien (niet in de
     testmodus en niet op het toestel van de eigenaar).
147. **Mac: Glasconcept** (13 dec, Venster › Glasconcept). Een los conceptvenster met de componenten van Liquid Glass UI
     (github.com/bilalgursen/liquid-glass, MIT, © 2026 Bilal Abdullah Gürşen; vermelding in de koppen van
     `Shared/Design/Glass/`). Het glas is de WebGL-shader van die bibliotheek, overgezet naar een Metal-`layerEffect`
     (`LiquidGlass.metal`); knoppen, tabs, schakelaar, vinkje en badge (`GlassButton`, `GlassTabs`, `GlassControls`)
     volgen de veren, maten en optiek van de bron. Pagina's Werkbank (tijd, taken, agenda), Afspraak, Taak en
     Componenten met verzonnen gegevens; eigen palet van de site, los van de thema's. Letters Geist en Cal Sans (OFL),
     iconen Hugeicons (MIT). Niet overgezet: samensmelten van glazen, spiegeling rond de rand, bewegende vlekken,
     vasthouden-en-slepen bij tabs, de Select met opzwellen en de datumrol; schuif-om-af-te-ronden is een eenvoudige
     eigen versie. Licht en donker in de testmodus bekeken (stilstaand, plus de lens van de tabs onderweg); hover,
     indrukken en trekken niet op een toestel gezien. Testen: `-glasPage Taak` begint op die pagina. Bekend: een vulling onder glas verdwijnt soms in de laag zolang er een
     lijn overheen getekend wordt; daarom `drawingGroup()` op de laag onder vinkje en schakelaar.
148. **Mac: thema Glas** (13 dec, Voorkeuren › Weergave). De indeling blijft; het glas uit punt 147 als thema: kleuren
     letterlijk uit de tokens van de site (`styles.css`: background #FBFBFC, stage #ECECEE voor panelen en kolommen,
     surface #FFFFFF voor kaarten met rand 8 %, foreground #0B0B0C, muted-foreground #66666E, faint #6E6E75; donker
     #08090A, #121315, #0D0E10, #F4F4F5, #8E8F98, #7C7D85), Geist, blauw (#0A6CFF) als accent, oranje (#FF6900) voor
     wat loopt, vandaag en de lijn van nu. Ruimer: 20 pt tussen en rond de panelen (ook de sleeplijnen), de kolommen
     zijn zelf panelen (hoeken 28), kaarten met meer binnenruimte en 12 pt ertussen; agenda en Tijd schrijven krijgen
     10 pt extra rand (`themePanel(inset:)`). Het vervagende raster van 40 pt (`GlassGrid`) staat achter de kolommen en
     onder Tijd schrijven, niet achter de agenda (die heeft eigen lijnen). Glas op het vinkje en de
     playknop van een kaart, de vinkjes van `TodoCheckbox` (Tijd schrijven) en ‹ Vandaag › in de agenda; afspraken een
     zachte tint met donkere letters. Glas op een gewoon vlak via `glassSurface(_:)` (de kleur eronder, zonder raster);
     `ThemeStore.rgb(_:)` geeft die kleur. De werkbalk is de systeemwerkbalk en blijft zo. Nog niet in glas: mail,
     mailmodus, het afspraakvenster, de minitimer en Voorkeuren (die volgen de kleuren en letters wel). Licht en donker
     stilstaand bekeken in de testmodus; bewegen en indrukken niet op een toestel gezien.
149. **Mac: demo Werkbank en Opstellen in het Glasconcept** (13 dec, `macOS/GlassDemo.swift`, tabbladen Demo en
     Opstellen; `-glasPage Demo` of `-glasPage Opstellen`). Alleen weergave, naar het canvas "Glas en diepte: knoppen":
     vier kolommen met kaarten (glazen play van 18 pt, vinkje), de weekagenda met wieltjes onder Week 50, afspraken
     die bij hover doorlopen, de tijdlijn van 60 dagen met de datum bij hover, Tijd schrijven zonder raster, en het
     opstelvenster (Controleer als rond knopje, Loshalen weg; de mail wit, ook in donker). Hover en klik doen alleen
     iets zichtbaars (kaart of afspraak kiezen, vinkjes, opmaakknoppen); geen functies, verzonnen gegevens, SF Pro.
     De Werkbank past altijd in het venster en schaalt mee (kolommen 38 %, de uurhoogte uit de ruimte die er is);
     play en vinkje rechtsboven op een kaart, een te lange titel rolt bij hover; wieltjes met zeven streepjes, oranje bij
     hover; de tijdlijn vergroot onder de muis als het Dock. Hover op een afspraak toont een popover (zoals de Popover van
     de site: titel, agenda, datum, tijd, plaats, herinnering; de titel rolt daar niet meer); klikken opent het
     bewerkvenster (alleen weergave). Kaartvinkje rond en kleiner (`GlassCheckbox(subtle:)`, zachter glas in rust).
     Testen: `-glasHover "<titel>"` en `-glasEdit "<titel>"`.
     Licht en donker stilstaand bekeken; hover en klikken niet op een toestel gezien.
150. **Mac: Glas naar het canvas, verlopen, kaartje bij afspraken, Voorkeuren als Systeeminstellingen** (13 dec).
     - Kaarten in Glas: titel op één regel die bij hover doorrolt als hij te lang is (`Marquee`, nu in `GlassKit.swift`),
       subtaak (+, bij hover), mail, play en vinkje rechtsboven in de titelregel; vinkje rond, 12 pt en zacht
       (`GlassCheckbox(circle:subtle:)`), ook in Tijd schrijven (`TodoCheckbox`).
     - Achtergrond (Voorkeuren › Weergave, alleen in Glas): Geen, Ochtend, Gloed, Abrikoos, Nevel
       (`WindowGradient`, `SettingsKey.windowGradient`). Het verloop staat achter het venster; de panelen laten het voor
       40 % door (`WindowGradient.pane/inner`). Een ander verloop bouwt de werkbank opnieuw op (`.id`).
     - Afspraak: een halve seconde stil op een afspraak toont een kaartje met titel, agenda, datum, tijd, plaats en
       deelnemers, rechts of links van de afspraak, binnen de agenda (`EventHoverOverlay`; een SwiftUI-popover kwam
       niet op). In Glas en in alle Etiket-thema's (ook Limoen, ze delen de vorm); in Etiket recht. Testmodus:
       `-agendaHover "<titel>"` toont het meteen.
     - Agenda in Glas: twee wieltjes onder de kop (zeven ribbels, oranje bij hover): slepen gaat door de weken
       (dagmodus: dagen) of zoomt in de tijd (uurhoogte tot 3×, de agenda scrolt dan). Onderaan een tijdlijn van 60
       dagen vanaf vandaag (drukte als hoogte, weekend grijs, vandaag een ring, de getoonde dagen oranje) die onder de
       muis groeit als het Dock, met de datum erboven; klikken springt naar die week.
     - Voorkeuren (Mac): zijbalk zoals Systeeminstellingen met Accounts, Weergave, Agenda, Integraties (Claude),
       Animaties, Meldingen, Sneltoetsen, Overig. Thema, Kolommen, Claude en Verbeteringen openen als subpagina.
       Sneltoetsen verzamelt Snelle invoer, Inspreken en de mailmodus-toetsen (weg uit Mail en Inspreken).
     - Demo: het kaartje komt ook daar pas na 0,5 s.
     Stilstaand bekeken in de testmodus (Glas licht en donker, Etiket voor het kaartje, Voorkeuren). Hover, slepen aan
     de wieltjes, klikken op de tijdlijn en de zijbalk niet op een toestel gezien.
151. **Mac: knoppen van een kaart rechtsboven in elk thema, eigen achtergrond, gewone symbolen in Voorkeuren** (13 dec).
     - In alle thema's staan mail, timer en afvinken rechtsboven in de titelregel (op de hoogte van de eerste regel;
       de titel loopt eronder door). "+ Subtaak" is een plusje dat bij hover in die regel verschijnt; de onderste
       regel met knoppen is weg (alleen nog tijdens bewerken).
     - Achtergrond › Eigen (Glas): kies een afbeelding (eerst klikken als er nog geen is, of nog eens klikken op de
       gekozen staal, of rechtsklik › Andere afbeelding…). De kopie staat in Application Support/Werkbank/achtergrond
       (in de sandbox-container) en gaat niet mee naar andere Macs; `SettingsKey.wallpaperVersion` bouwt het venster
       opnieuw op na een nieuwe keuze.
     - Zijbalk van Voorkeuren: alleen SF Symbols, zonder gekleurde vierkantjes.
     Weergave van de knoppen (Etiket, Standaard) en een eigen afbeelding stilstaand bekeken in de testmodus; het
     kiezen via het venster en hover niet op een toestel gezien.
     - Fix: een lange kaarttitel in Glas maakte de kolom zo breed als de titel (`Marquee` had de volle tekstbreedte als
       minimum), waardoor de hele werkbank buiten het venster liep. Nu `minWidth: 0`; de testgegevens hebben daarvoor
       een lange titel.
     - Raster in Glas loopt over het hele bord (`GlassSpanGrid`: elke kolom tekent zijn stuk van één raster, vervagend
       vanuit het midden van het bord) in plaats van per kolom.
     - Met een verloop of eigen afbeelding zijn de panelen mat glas (`WindowGradient.paneBackground`: `.regularMaterial`
       met de paneelkleur voor 55 %), zodat tekst op een drukke afbeelding leesbaar blijft; het bordvlak achter de
       kolommen is dan doorzichtig (was een wit vlak achter alle kolommen).
     - Testen terwijl de echte app zijn hoofdvenster dicht had: de testinstantie opent dan ook geen hoofdvenster; een
       reopen-Apple-event naar het pid opent het wel.
     - Eigen afbeelding: schuif "Transparantie" (0–90 %) onder de stalen, alleen bij Eigen
       (`SettingsKey.wallpaperOpacity`, de dekking van de afbeelding boven de vensterkleur).
152. **Mac: twaalf punten van de eigenaar voor Glas** (13 dec). Niet op een toestel gezien, tenzij erbij staat.
     - Wieltjes onder de agendakop: het scrollwiel (horizontaal en verticaal) draait ze zolang de muis erop staat
       (lokale `scrollWheel`-monitor in `AgendaWheel`; de agenda scrolt dan niet mee). Slepen werkt nog steeds.
     - Tijdlijn: werkdagen oranje (in beeld voller), het grijze bolletje alleen voor het weekend.
     - Afspraken in Glas en Etiket: geen systeemtooltip meer (het kaartje bij hover vervangt hem).
     - Afspraken in Glas: de zes kleuren die op liquidglass.onemorethink.dev achter de glaskaart drijven (blauw
       #0A84FF, oranje #FF6B3D, groen #30D158, roze #FF375F, geel #FFD60A, paars #BF5AF2); elke agenda krijgt de
       dichtstbijzijnde tint (`GlasEventPalette`). Vol (eigen dekking `SettingsKey.glasEventOpacity`, standaard 100 %,
       de schuif Dekking in Voorkeuren › Agenda stelt in Glas die in), witte letters met een korte slagschaduw.
     - Week (of dag) verder of terug, Vandaag, het wieltje en de tijdlijn: dezelfde beweging als wisselen tussen
       zwoegbank en mail (`WeekSlide` in `ScreenSwap.swift`): dagkoppen en afspraken schuiven los weg, elk met een
       eigen vertraging en snelheid, en de nieuwe week schuift van de andere kant in. Stappen tijdens het schuiven
       gaan meteen. In alle thema's; met "Verminder beweging" vervagen.
     - Bord in Glas: één paneel met één raster (`GlasBoardPanel`), geen kolomvlakken meer; een kolom waar iets boven
       hangt licht op. Onderaan een zachte schaduw; een kaart die de onderrand raakt zakt weg (kleiner, donkerder,
       vager: `GlasSinkEffect`, met `visualEffect` op de plek in de scrollview).
     - Raster instelbaar (Voorkeuren › Weergave, alleen Glas): afstand (20–80 pt), lijndikte (0,5–3 pt) en lijnkleur
       (eigen kleur op 35 %, knop Standaard). Geldt voor het bord en Tijd schrijven (`GlassSpanGrid`).
     - Afspraakvenster (`EventDetailView`, `EventEditorParts`): Esc sluit zonder bewaren als er niets is ingevuld of
       gewijzigd (een titel met alleen "GH:" telt als leeg), anders doet Esc hetzelfde als Bewaren. Esc staat niet
       meer op Annuleren. In Glas glasknoppen voor Agenda, Toon als, Herhalen, Herinnering, Annuleren/Bewaren en het
       kruisje, "Hele dag" een `GlassCheckbox`. Datum, Begin en Einde zijn rollen naar de Date Reel van
       liquidglass.onemorethink.dev (zelf gebouwd): dagen, uren en minuten per 5; scrollen, klikken en pijltjes. In
       elk thema (Etiket: limoen balk). Een tijd intikken kan niet meer; de rollen draaien niet rond. Testmodus:
       `-eventEditorNew YES` opent bij het starten een nieuwe afspraak. Glas stilstaand bekeken (licht, donker,
       Etiket, Standaard); scrollen, klikken en Esc niet.
     - Mail in Glas (`MailGlassButton` in `MailTheme.swift`): de knoppen per mailbox, de knoppenrij boven een geopende
       mail en de knoppen eronder zijn glasknoppen; het contactkaartje heeft glasvelden en een glasknop (⌘↩ via een
       onzichtbare knop). Hoverknoppen in de maillijst zo'n 20 % groter (alle thema's), in Glas ronde glasknopjes.
       "In eigen venster" en loshalen van het opstelvenster: `arrow.up.forward.square`. Niets hiervan gezien: de
       Mac-testmodus heeft geen Gmail. Let op: de knoppenrij boven een mail is in Glas breder en krimpt niet.
153. **Mac: kaartvenster en kolomkoppen in Glas** (13 dec).
     - Kaartvenster (`TaskDetailView`): labels in `Color.fieldLabel`, in Glas witte velden met een rand van 8 %, ronde
       glasvinkjes voor subtaken en "Klaar" als getinte glasknop (↩ via een onzichtbare knop). De voorbeeldteksten in
       de velden zijn weg (ook buiten Glas). Testmodus: `-openCardSheet YES` opent het venster van de eerste kaart.
     - Kolomkoppen in Glas zoals de koppen van de site: Geist 45, semibold, regelhoogte 72, spatiëring -1,8, #171717
       (donker #F5F5F5), het aantal klein erachter; lange namen krimpen tot de helft.
     Stilstaand bekeken in de testmodus (licht); typen en afvinken niet.
## Mailmodus (gebouwd 31 okt, nog niet in de app gezien)

Dubbelklik op de titel van het Mail-paneel (of rechtermuisknop op een mail › Openen in mailmodus) maakt van het hele
venster een mailclient; Esc, de knop Werkbank of dubbelklik op de titel gaat terug. Dubbelklik op een mail in het
paneel opent nog steeds het gesprek in het paneel (zoals eerder). Uitgangspunt van de eigenaar: een verwerkte,
beantwoorde of tot taak gemaakte mail wordt gearchiveerd; mappen doen er niet toe. Klikbaar concept: Claude-canvas
"Werkbank mailmodus".

- **Schil** (`macOS/MailMode/MailModeView.swift`, `MailModeStore.swift`): lijst links met zoeken in de Gmail-zoektaal
  en filters (met bijlage, ongelezen, zonder taak, wacht op antwoord), de bundel nieuwsbrieven en meldingen, de mail in
  het midden (`MailWindowView` met `embedded`), klanten rechts op volgorde van mail in dertig dagen
  (`MailActivityStore`, `ClientActivity` in WerkbankCore). Tab wisselt mailbox › combinatie › alle mail. ⌘-klik op
  een mailbox zet hem erbij of haalt hem eruit (`MailModeStore.toggleInScope`), net als in het Mail-paneel; de
  mailboxen van de combinatie staan dan aan, zonder aparte knop.
- **Toetsen** (`MailModeKeys.swift`): E archiveren, T taak, S tijd schrijven, P inplannen, R beantwoorden, F opvolgen,
  C concept, Tab bereik, / zoeken, J/K volgende/vorige. Aan te passen in Voorkeuren › Mail, ook als combinatie
  (⌃⌥⇧⌘ voor de toets, bijvoorbeeld "⇧⌘R"; ⇧ alleen naast een andere); combinaties die van macOS of de app zijn
  (`MailModeKeys.reserved`) kunnen niet. Een losse toets werkt niet in een tekstveld, een combinatie met ⌘/⌃/⌥ wel.
  De toetsen staan niet meer naast de knoppen (alleen in de tooltip). Per knop in de mail een vinkje in dezelfde lijst
  (`MailModeKeys.hiddenButtonsKey`); uit = geen knop, de sneltoets werkt wel. Gaat mee naar je andere Macs. Versturen
  vanuit de mailmodus archiveert meteen en opent de volgende mail.
- **Concepten** (`MailFolder.drafts`, label DRAFT): een map in de mailmodus. Een concept openen (ook als het het
  nieuwste in Alle mail is) zet het in het antwoordblok: bij een gesprek als antwoord op de nieuwste mail (ontvangers,
  onderwerp en tekst uit het concept, het citaat komt bij versturen weer uit die mail), anders als nieuwe mail vanaf
  de mailbox van het concept (`MailWindowView.openDraft`, `ComposeRef.fromAccount`). Bijlagen gaan mee, afbeeldingen
  in de tekst en opmaak van het concept niet (de tekst komt uit `QuoteSplitter.mainText`).
  Elk opstelblok bewaart zichzelf als Gmail-concept, vier seconden na de laatste wijziging (`ComposeView.saveDraft`,
  `GmailSession.saveDraft`: drafts.create of drafts.update; ook in het Mail-paneel en in losse vensters). Het concept
  hoort bij het id van de `ComposeRef` (`GmailDrafts`), zodat het hetzelfde blijft na wisselen van mail en loshalen.
  Versturen of de prullenbak haalt het concept weg (`deleteDraft`); een ander afzenderadres verhuist het. Een paneel
  sluiten zonder versturen laat het concept staan, zoals in Gmail.
- **Open antwoord**: met tekst of een bijlage in het antwoord archiveren Archiveren, Tijd schrijven, Inplannen,
  Opvolgen en Taak maken het gesprek niet (melding "niet gearchiveerd: je antwoord staat nog open"); versturen
  archiveert daarna wel. Ga je naar een andere mail of sluit je de mailmodus, dan wordt het antwoord per gesprek
  bewaard (`MailModeStore.keptReplies`, alleen in het geheugen, tekst zonder opmaak) en staat het er weer als je
  terugkomt.
- **Klantenkolom wegklikken** (4 nov): het kruisje rechtsboven bij Klanten verbergt de kolom; een blauw rondje links
  van Nieuwe mail haalt hem terug (`MailModeClients.visibleKey`, per Mac, zoals de mappen).
- **Meer mails tegelijk** (2 nov): ⌘-klik zet een mail erbij of haalt hem eraf, ⇧-klik kiest alles vanaf de vorige
  klik (`MailModeStore.click`, `markedIDs`; ⌃-klik is op de Mac het contextmenu en doet hier niets). Boven de lijst
  staat dan "N geselecteerd" met Verwijderen (prullenbak, niet in de map Prullenbak), Archiveren, Naar map (de labels
  van de mailboxen van de gekozen mails, op naam; Postvak IN en de open map eraf) en Naar postvak (`moveThreads`, één
  gesprek tegelijk zoals `moveThread`). Alles met één keer ⌘Z terug (`trashBulk`, `relabelBulk`, `moveThreads` in
  `GmailSession`). E archiveert de gekozen mails, Esc heft de selectie op, j/k gaat terug naar één mail; bladen en R
  werken niet zolang er meer gekozen zijn. Het leesvlak toont dan alleen het aantal.
- **Onderste regel van een antwoord vast** (2 nov): in een gesprek (paneel en mailmodus) staat de regel met Bijlage,
  Controleer, Opvolgen en Verstuur vast onder in het venster in plaats van onder de tekst (`ComposeView.pinsFooter`,
  `ComposeFooterKey`, neergezet met `overlayPreferenceValue` in `MailWindowView.conversation`; daaronder blijft zoveel
  ruimte vrij als de regel hoog is). Losse opstelvensters hadden hem al vast.
- **Bladen** (`MailModeSheets.swift`): taak, tijd schrijven, inplannen (datums uit de mail via `DateProposals`, vrije
  momenten via `FreeSlots`, de week met overlap; uitnodiging als .ics-bijlage in een antwoord dat je zelf verstuurt),
  opvolgen (`FollowUps.swift`: terug als er geen antwoord kwam, eventueel met een kaart in Wacht op klant, of later
  terug; controle elke vijf minuten), Claude-concept (`MailConcept.swift`), nieuwsbrieven en meldingen in één keer
  archiveren (uitsluiten per afzender, domein of soort; `MailBulk` in WerkbankCore; uitgesloten mail staat in de lijst).
- **Opstellen** (`AddressField.swift`, `AddressBook.swift`, `AddressSuggestions` in WerkbankCore): adressen aanvullen
  uit wie je mailde, Contacten en de klantenlijst; menu Opvolgen naast Verstuur.
- **Mappen** (`MailModeFolders` in `MailModeView.swift`, `MailFolders.swift` in WerkbankCore): kolom links (aan/uit in
  de werkbalk) met Postvak IN, Met ster, Verstuurd, Alle mail, Spam, Prullenbak en per mailbox de eigen labels.
  Zoeken in Postvak IN zoekt in alle mail, in een andere map in die map. Archiveren buiten de inbox laat de mail in de
  lijst staan en gaat naar de volgende. Concepten staan er bewust niet in (de gespreksweergave toont geen concepten).
- **Standaard mailprogramma** (`macOS/DefaultMailApp.swift`, `MailtoLink` in WerkbankCore): het mailto-schema staat in
  `project.yml`; een link opent het hoofdvenster met een ingevulde nieuwe mail (Apple Event `kAEGetURL` in
  `AppDelegate`). Voorkeuren › Mail toont welk programma mailto opent, met een knop om Werkbank te kiezen.
- Niet gebouwd (bewust): automatische tijdregistratie tijdens mailen, contextpaneel naast de mail, teller en dag
  afsluiten.

Te testen (alleen met een testmailbox en testagenda, of met toestemming; vrijwel elke handeling archiveert):
openen en sluiten; elk thema (de mail zelf wit); Tab door de bereiken; zoeken en filters; klik op een klant; elke toets
en het aanpassen ervan; taak met en zonder archiveren; tijd schrijven; inplannen met en zonder uitnodiging (komt de
.ics bij de ontvanger als uitnodiging binnen, verschijnt de afspraak in je agenda); vrije momenten in een antwoord;
opvolgen (komt het gesprek terug, verdwijnt het bij een antwoord); concept (stijl, gebruikte context, korter en
uitgebreider); bulk met uitvinken, uitsluiten en ⌘Z; aanvullen in Aan/Cc/Bcc (vraagt macOS om Contacten); opvolgen
bij versturen; elke map en een label met submappen; meer mails kiezen met ⌘ en ⇧ en elke knop in de balk (met ⌘Z,
ook over twee mailboxen); de onderste regel van een antwoord bij scrollen in een lang gesprek; Werkbank als standaard instellen en een mailto-link klikken, ook
als Werkbank nog niet draait.

Bekende beperkingen: de afspraak in je eigen agenda en de uitnodiging zijn niet gekoppeld (EventKit kan geen
genodigden toevoegen), dus een acceptatie van de ontvanger werkt je afspraak niet bij. "Met bijlage" in de lijst is een
schatting op `multipart/mixed`. Klantenranglijst en aanvullen kijken de eerste keer een maand terug (hooguit 400 mails
per mailbox) en groeien daarna aan.

## Verbeteringen inspreken (gebouwd 31 okt, nog niet in de app gezien)

Verbeteringen voor een volgende build verzamelen en als één prompt aan Claude geven.
- **Mac**: F18 ingedrukt houden (aan te passen in Voorkeuren › Verbeteringen of › Overig), inspreken, loslaten. Het
  lokale Whisper-model van Inspreken (WhisperKit) zet het om; de pil toont een lampje. Meerdere verbeteringen in één
  keer worden gesplitst (`FeatureRequestSplitter` in WerkbankCore: zinnen met "daarnaast", "ook", "ten tweede",
  "punt twee", "1." … beginnen een nieuwe). Meteen bewaard, ⌘Z haalt ze weg (`macOS/Dictation.swift`, `Purpose`).
- **iPhone**: knop Verbetering linksonder (`iOS/FeedbackDictation.swift`): neemt meteen op, toont de herkende
  verbeteringen om na te lopen (tekst, desktop/mobiel, weg) en bewaart ze.
- **Opslag**: SwiftData-model `FeatureRequest` (`Shared/Models/FeatureRequest.swift`), via iCloud gesynchroniseerd.
  Desktop of mobiel: wat de tekst zegt (iPhone, iOS, Mac …), anders het apparaat waarop je het insprak.
- **Voorkeuren › Verbeteringen** (`Shared/Views/FeatureRequestsView.swift`, Mac en iPhone): verzameld (aanpassen,
  toevoegen, weg), de prompt (desktop en mobiel apart, `FeaturePrompt`) kopiëren, markeren als doorgegeven, en
  terugzetten uit Doorgegeven.
- **Screenshot bij elke invoer** (`macOS/FeedbackScreenshot.swift`, `iOS/FeedbackScreenshot.swift`): Mac het
  hoofdvenster via ScreenCaptureKit op het moment van F18 of typen (toestemming voor schermopname; zonder: wat het
  venster zelf tekent, mails blijven dan leeg); iPhone het scherm op het moment van de knop. Opgeslagen in
  `FeatureRequest.screenshot` (externalStorage, via iCloud) met `capturedAt`.
- **Knop Verbetering** in de werkbalk (lampje, `Dictation.toggleFeedbackMode`): zet de aanwijsmodus aan zoals F18 kort
  tikken. Staat inspreken uit, dan gaat het aan en downloadt het spraakmodel; opnemen begint meteen, omzetten wacht tot
  het model klaar is (`modelPhase` naast `phase`). Microfoon en schermopname worden zo nodig gevraagd; de laag toont
  de stand van het model en een knop Schermopname toestaan. Op de iPhone zet de knop Verbetering inspreken zelf aan.
- **Aanwijsmodus** (`macOS/FeedbackOverlay.swift`): tijdens het inspreken ligt over het hoofdvenster een laag met de
  Siri-rand (`VoiceGlow`, nu in `Shared/Design/VoiceVisuals.swift`). Klik = genummerde stip, slepen = kader; de app
  eronder reageert niet. F18 kort tikken: aan tot de volgende tik, Klaar of ⏎; vasthouden: loslaten rondt af. Esc of
  Annuleren gooit weg, ⌘Z haalt de laatste markering weg. Whisper geeft woordtijden (`transcribeWords`); [n] komt achter
  het woord dat je zei toen je klikte (`FeedbackTranscript` in WerkbankCore). Markeringen in `marksData`.
- **PDF voor Claude** (`Shared/Services/FeatureExport.swift`): eerst de prompt (D1, M1 … met datum, tijd, apparaat
  en aangewezen plekken), dan per verbetering een pagina met de screenshot, de markeringen en uitsneden rond elke klik
  of elk kader. Mac: iCloud Drive › Werkbank/Verbeteringen; iPhone: delen.
- Nieuw model en nieuwe velden: het CloudKit-schema moet naar Production voordat een TestFlight-build het
  synchroniseert.

## Panelen in de breedte (D1, 31 okt)

- De panelen die midden over het board openen (mail, opstellen, Claude; `PanelOverlay` in `macOS/PanelHost.swift`)
  zijn in de breedte te verslepen: één paneel aan zijn randen (breder of smaller aan beide kanten,
  `panels.singleWidth`, standaard 60%), twee panelen aan de lijn ertussen (`panels.split`). Dubbelklik zet terug.
- `SplitDivider` (`macOS/MainView.swift`) heeft een greepje in het midden, ook in thema's met losse vlakken waar de lijn
  zelf onzichtbaar is. Het Mail-paneel links mag tot 720 pt breed (was 480).

## Klanten en zoeken in de mailmodus (D2 en ⌘F, 1 nov)

- **Klanten rechts** (`MailModeStore.refreshRanking`, `MailActivityStore`, `ClientActivity` in WerkbankCore): drie
  maanden, 13 weekstaafjes. Alleen mail uit de gekozen mailboxen (`MailClientSettings`, Voorkeuren › Mail; zolang er
  niets gekozen is: de mailboxen met de naam GH, Support en Info, anders alle). Adressen op een eigen domein (de
  domeinen van je mailboxen, behalve gmail.com en dergelijke) tellen niet: het eigen bedrijf is geen klant.
  Rechtermuisknop "Geen klant" zet een klant weg (terug in Voorkeuren › Mail). De mailactiviteit staat per mailbox in
  Application Support/Werkbank/MailActivity.json, gaat 92 dagen terug en wordt hooguit één keer per dag bijgewerkt
  (`syncIfStale`); een oud bestand zonder mailbox per mail wordt één keer opnieuw opgehaald.
- **Uitgebreid zoeken** (⌘F of het schuifjes-icoon naast het zoekveld; `MailSearchSheet`, `MailSearchForm` in
  WerkbankCore): woorden, zonder woorden, van, aan/cc (namen of adressen, komma's), onderwerp, bijlage en
  bestandsnaam, ongelezen, ster, ook spam en prullenbak, periode en mailboxen (kleine vinkjes, standaard gh@,
  support@ en info@: `MailClientSettings.preferred`). De resultaten staan onderaan in het venster
  (`searchPreview`, verandert de lijst niet): vinkjes, periode en mailboxen zoeken meteen opnieuw, tekstvelden een
  seconde na de laatste toets (`.task(id: typed)`) of meteen met Enter; dezelfde zoekopdracht wordt niet twee keer
  gevraagd (`Request`). De resultaten zijn kaartjes in een kader (11 nov): nieuwe zakken na elkaar van boven naar hun
  plek (28 pt, `ThingsMotion.enter`, 40 ms per kaart tot de achtste; `entryRank`), wat na een aanpassing niet meer
  voldoet zwiept naar rechts het kader uit, de rest schuift op; met "Verminder beweging" alleen vervagen
  (`cardTransition`, `place`). De beweging is niet in de app gezien: afstand en tempo zijn op gevoel bij te stellen.
  Een klik op een resultaat zet de zoekopdracht in de lijst en opent die mail; "Toon in de lijst" doet hetzelfde
  zonder mail te kiezen. Een eigen keuze van mailboxen staat als knopje onder het zoekveld.
- **Zoekopdracht wissen** (11 nov, `MailModeStore.clearSearch`): het kruisje in het zoekveld (staat er zodra er tekst
  in staat) en het kruisje op het knopje van de mailboxen wissen de hele zoekopdracht: tekst, eigen keuze van
  mailboxen en wat er in het zoekvenster stond (`searchForm`); ⌘F opent daarna leeg. Het zoekveld zelf leegmaken doet
  hetzelfde (`setQuery`).
- **Kolommen van de mailmodus** (mappen, lijst, klanten) zijn in de breedte te verslepen aan de lijn ertussen
  (`ColumnResizer` in `MailModeView.swift`, bewaard in `mailMode.foldersWidth`/`listWidth`/`clientsWidth`); dubbelklik
  zet terug. De mail in het midden neemt de rest (minstens 320 pt).
- `MailboxTab(fitsContent:)`: in de werkbalk van de mailmodus zo breed als de naam met ruimte ernaast (Calculator,
  Wandklok, Sneeuwwitje en Tischsuper deelden anders de breedte en kwamen tegen de tekst aan).
- **Slepen uit de mailmodus**: de richting waarin je begint beslist (`MailDragState.begin`, na 12 pt beweging):
  naar boven zwiept de mailmodus naar beneden weg en staat de werkbank erachter (board, agenda, Tijd schrijven;
  `MailModeStore.recede`); naar beneden of opzij blijft de mailmodus staan (`staysInMail`) en laat je de mail los op
  een map in de kolom Mappen (eigen mappen; Postvak IN; Alle mail = archiveren; Prullenbak), op de naam van een
  mailbox boven zijn mappen, of op een mailbox in de werkbalk (naar de inbox daar). Een map van een andere mailbox:
  de mail verhuist naar die mailbox, in die map (`moveThreads(label:)`). Hoort de gesleepte mail bij meer gekozen
  mails, dan gaan ze allemaal mee (`MailModeStore.drop`, `MailModeDropTarget` in `MailModeView.swift`). Alles met ⌘Z
  terug. Na te gaan: komt de richting goed door (`NSEvent.mouseLocation` tijdens het slepen), en lichten de doelen op.
  - Animatie (`MainView.swoop`): klein optillen, dan versnellend omlaag (0,32 s); terug een veer (0,42 s). Een
    schaduw boven de bovenrand van de mail en de werkbank die oplicht (`mailShade`). Alleen verschuiven: schalen,
    kantelen en vervagen werken niet op de webweergave van de mail.
  - De werkbank blijft daarom ook in de mailmodus bestaan, achter de mail (`disabled`, verborgen voor VoiceOver);
    eerst werd hij pas bij het slepen opgebouwd, en dat at de hele animatie op.
  - Esc: een eigen toetsmonitor van `MailModeStore` zolang de mail weg is (elk venster; een blad en de aanwijsmodus
    gaan voor), plus de verborgen Esc-knop in `MainView`. Een half ingepland concept op de agenda vervalt dan.
  - Afgebroken slepen: Esc tijdens het slepen komt niet bij de app aan (macOS breekt het slepen af), dus
    `MailDragState` leest de toets zelf (`CGEventSource.keyState`) en haalt de mail meteen terug. Loslaten zonder dat
    een doel de mail aannam (buiten het venster, op het Gmail-paneel) doet hetzelfde; doelen melden een drop met
    `MailDragState.noteDropped()` (`GmailDrop.handle`, agenda, Claude/contact, andere mailbox). Opgelichte kolom en
    plek op de agenda gaan weg. Neergezet: de werkbank blijft tot Esc.
  - Een gesleepte mail draagt alleen het eigen type (`UTType.gmailMessage`), dus de webweergave vangt niets op.
- **Tischsuper op het board**: de balk achter de kolomkoppen is notenhoutfineer met een oranje rand eronder (was
  oranje), de kolomnamen licht.
- **Tischsuper in de mailmodus**: kop van notenhoutfineer (`Veneer` in `ThemeParts.swift`) met lichte tekst, houten
  zijkanten links en rechts, mailboxen als leesbare knopjes (gekozen oranje) direct naast de titel. De kop van de
  mailmodus volgt nu ook `darkMail` (bij Tischsuper stond donkere tekst op de donkere kop).
- Bladen in de stijl van het concept: titel met grijze toelichting, gegroepeerde lijsten (`SheetList`), Annuleren als
  tekst en de handeling als donkere knop (`SheetButtonStyle`).
- **Klanten in de mailmodus** (alle thema's): de weekstaafjes en de balk naar aantal zijn vervangen door één balkje van
  de afgelopen dertig dagen, oud links en vandaag rechts: gevuld op een dag met mail, leeg bij stilte
  (`ClientActivity.Rank.recentDays`, `PulsMonthStrip`). Het aantal mails over drie maanden staat ernaast.
- **Knoppen Mail en Werkbank**: in de werkbalk van het venster, direct naast de vensterknopjes (eerste item van
  `.navigation` in `MainView`): op de werkbank "Mail ›", in de mailmodus "‹ Werkbank" (`MailModeButtonStyle`). De
  knop Werkbank staat niet meer in de eigen werkbalk van de mailmodus; het knopje voor het Mail-paneel is weg zolang de
  mailmodus open staat (het paneel hoort bij de werkbank).

## Snelheid (nacht van 1 op 2 nov)

- **Mailmodus openen**: een lijst toont meteen wat er de vorige keer stond (`MailListCache`, laatste twaalf lijsten in
  `MailModeLists.json`); zonder bewaarde lijst komt wat binnen is per mailbox erbij. Mailboxen worden tegelijk
  opgehaald (`MailModeStore.fetchAll`), de kopjes per mailbox met steeds acht tegelijk onderweg (glijdend venster in
  `GmailSession.mailItems(ids:)`, binnen wat Gmail per seconde toestaat). Mappen laden tegelijk met de lijst; de
  klanten pas daarna (die halen soms veel op bij dezelfde mailboxen). Elke twee minuten ververst de lijst vanzelf.
- **Bladeren**: na het kiezen van een mail worden de volgende twee alvast opgehaald en klaargezet (`MailPrefetch` in
  `MailThread.swift`); een vooruit opgehaald gesprek wordt één keer en binnen een minuut gebruikt.
- **Starten**: klantactiviteit en bewaarde lijsten worden buiten de hoofdthread ingelezen (`preload()` in
  `applicationDidFinishLaunching`); het Mail-paneel toont de inbox van de vorige keer (`GmailInbox.json`) tot Gmail
  is bijgewerkt. Bewaren gebeurt even later en buiten de hoofdthread.
- Klant per mail en de eigen adressen worden onthouden (werden per mail per weergave opnieuw bepaald).
- Mailboxknoppen: de naam reserveert de vette breedte (kiezen verschuift niets); in Puls zijn ze zo breed als hun
  naam met vaste marge (`SegmentRow` in `MailTheme.swift`).
- Ook tegelijk in plaats van na elkaar: dagafsluiting (`sentMails`), Wacht op klant (`waitingItems`), het
  concept-antwoord (`MailConcept.loadThread`), ⌘Z na bulk-archiveren (`restoreBulk`) en het bijwerken van
  klantcontact per mailbox (`MailActivityStore.sync`).
- Gmail-limiet: een 429 of een 403 met `rateLimitExceeded`/`userRateLimitExceeded` wordt tot drie keer opnieuw
  geprobeerd met oplopende wachttijd (`GmailSession.api`); eerder viel zo'n mail stil uit de lijst.
- Hertekenen: de maillijst rekent lijst, bundel en groepen één keer per weergave uit; het bord verdeelt de kaarten in
  één doorgang over de kolommen; bewaarde analyses per gesprek staan in het geheugen (`ThreadAnalysisStore`); de
  klantenlijst wijst alleen toe als er iets veranderde; de klantenkolom wordt buiten de hoofdthread uitgerekend.
- Logo's: eenmaal ontleed bewaard in `DecodedLogos` (`LogoService.swift`), zodat een rij die terug in beeld komt
  meteen het logo toont.
- Wisselen van mailbox, map of klant en het openen van de mailmodus zetten de bewaarde lijst en de eerste mail
  meteen neer (`MailModeStore.switchList`/`showStoredList`). Mislukt bijwerken helemaal, dan blijft de lijst staan
  met één melding (`reportedFailure`).
- WebKit wordt drie seconden na het starten voorverwarmd met een leeg, verborgen vlak (`WebKitWarmup` in
  `MailWindow.swift`); losgelaten tien seconden nadat een mail een eigen vlak heeft.
- Agenda: de dagkolom leest in zijn GeometryReader alleen de breedte (de plek komt uit een apart achtergrondje), en
  `CalendarService` haalt de periode ervoor en erna alvast op (`prefetchNeighbors`).
- Tijdlijst: de hoofdvraag haalt alleen open regels op; `WrittenTimeEntries` (met eigen `@Query`) alleen als Al
  geschreven open staat, dicht alleen `fetchCount`.
- Kaarten per kolom: `BoardService.grouped` (Mac en iPhone). Mailmodus, klantlogo's, Wacht op klant en het menubalk-
  paneel vragen alleen de kaarten op die ze nodig hebben (niet het archief).
- Inspreken: `VoiceWave`/`VoiceGlow` krijgen het niveau als functie en lezen het pas in hun animatie;
  `DictationLevel` leest het zelf.
- Inplannen (P): de afspraken rond het gekozen moment staan in `window` (één vraag aan EventKit); `CalendarService`
  haalt buurperiodes alleen op met `prefetchNeighbors: true` (week- en maandagenda).
- Dag afsluiten wacht 600 ms na een wijziging in het datumveld; het handtekeningvoorbeeld 300 ms na typen.
- `QuoteSplitter.split` zoekt na de eerste vondst alleen het stuk ervoor (met 4000 tekens marge) en kijkt eerst naar
  `<img`; `SiteIconFinder` haalt de icoonkandidaten tegelijk op (de eerste bruikbare in volgorde wint).
- `PreferencesSync.push` leest het iCloud-bestand niet als geen gedeelde instelling veranderde.
- Bewust niet gedaan (risico zonder te kunnen kijken, of weinig winst): de agenda tekent tijdens het slepen nog alle
  dagkolommen opnieuw (voorvertoning naar eigen kindviews halen); `AgendaEvent` haalt nog deelnemers, notities en
  organisator op voor elke afspraak (ook de dagafsluiting gebruikt die); de opvolgcontrole (elke vijf minuten) haalt
  gesprekken na elkaar op; alle kaarten luisteren naar één gedeelde subtakenlijst; de mailmodus haalt bij verversen
  nog alle koppen opnieuw op (daar veranderen labels wel: archiveren, mappen; de history-API van Gmail zou alleen
  wijzigingen geven).
- Mail-paneel verversen (`GmailSession.reload(key:)`): naast de inboxlijst één lijst van ongelezen inboxmails; alleen
  nieuwe mails krijgen hun kop, bekende houden hun gegevens en krijgen alleen gelezen/ongelezen bij. Lukt de lijst
  van ongelezen niet, dan alles opnieuw zoals eerst.
- Na te gaan op de Mac: of de lijst echt direct staat, of Gmail geen "rate limit" geeft bij vijf mailboxen tegelijk
  (dan `8` in `mailItems(ids:)` verlagen), en of de bewaarde lijst na archiveren niet even de oude mail toont.

## Open punten

- Citaten in de weergave per niveau gekleurd en ingesprongen zoals in Apple Mail (`MailWebView.document` met
  `QuoteColors.css`, voor `blockquote type="cite"` en `blockquote.gmail_quote`, ook over de grijze streep en tekstkleur
  van de afzender heen). Voorkeuren › Mail › Gesprekken: "Ken kleur toe aan geciteerde tekst" en per niveau een kleur
  (`QuoteColors`, standaard paars, groenblauw, groen; uit: grijze streep, tekst in de kleur van de mail; gaat mee naar
  je andere Macs). `QuoteLevels.nest` zet vooraf de niveaus:
  - platte tekst met ">" en een citaat dat platte tekst met `<br>` is: per ouder bericht een dieper citaat, na een
    aanhef ("On … wrote:", "Op … heeft … het volgende geschreven:") en vanaf een kop ("-----Oorspronkelijk bericht-----",
    "Van: … Verzonden: …"); `QuoteLevels.headerLevels`.
  - Outlook-HTML (`nestOutlookHistory`): vanaf elk kopblok (Word/Outlook voor Mac: `div` met `border-top:solid`,
    Outlook op het web: `divRplyFwdMsg`, met "Van:/From:" en "Verzonden:/Sent:" erin) tot het einde van het blok eromheen
    wordt het een citaat. Staat de kop als enige in een kaal `<div>` (Word), dan begint het daar. Na te gaan met echte
    Outlook-mails: sluit het citaat op de goede plek, en geen vreemde inspringing bij nieuwsbrieven met een lijn.
  Werkbank verstuurt een citaat zelf genest (en met ">>" in de tekstversie); de kop van een doorgestuurde mail staat op
  eigen regels. Doorsturen stuurt de mail zelf als HTML mee (`MailContent.forwardHTML`: de inhoud van `<body>` met de
  stijlen uit de kop, zonder scripts; `forwardImages`: de afbeeldingen met cid, en met alleen een naam een eigen
  Content-ID), als die samen met de bijlagen binnen 18 MB blijft; anders de tekst. Beantwoorden doet dat sinds 9 nov
  ook (de tekstversie blijft de tekst met ">").
- Handtekeningafbeeldingen: een afbeelding telt als "in de tekst" bij cid, Content-Location of bestandsnaam
  (`MailContentParser.imageReferences`/`isReferenced`, `inlineNamedImages` zet hem op zijn plek); een ingesloten
  afbeelding met cid tot 100 KB waar de tekst niet naar verwijst, is geen bijlage (`embeddedImageLimit`). In de
  bijlagen wordt een afbeelding nooit groter getoond dan hij is.
- Apple-citaten ("Op … schreef:") worden niet altijd ingeklapt in een gesprek (`QuoteSplitter` in
  `WerkbankCore/Sources/WerkbankCore/MailThreading.swift`). Een .eml van zo'n mail helpt; klantmails niet committen.
- Standaardfavicons worden herkend op URL, niet op beeld (`SenderAvatar.swift`, `SiteIcons.swift`).
- Wijzigingen aan herhalende afspraken zijn niet met ⌘Z terug te draaien.
- Na verplaatsen naar een andere mailbox staan eigen antwoorden daar niet onder Verzonden.
- Wacht op klant werkt alleen voor kaarten die sinds `dd37b1d` uit Gmail zijn gemaakt.
- De drempel voor inactiviteit staat vast op 10 minuten; eventueel instelbaar maken in Voorkeuren.
- TestFlight: na de nieuwe velden op `TodoCard` en `TimeEntry` (`dictatedRaw`) moet het CloudKit-schema opnieuw
  naar Production.
- WhisperKit (`argmax-oss-swift` 1.1.1) wordt door Argmax nog niet getest met Xcode 27.1 en niet meer op macOS 14.
- iPhone-inspreken is niet op een toestel uitgevoerd: geheugen van het grote model (geen
  `increased-memory-limit`-recht), hoe lang het eerste laden duurt, de drempel voor stilte (`SpeechRecorder.hasSpeech`)
  en of de snelle actie bij een koude start het blad opent.
- Instellingen die per Mac blijven: mailboxen (inloggen), Claude-sleutel (sleutelhanger), sneltoetsen, vensters.
- `DropInfo.location` gaf in `MailMoveZone` geen bruikbare posities; vandaar per vlak een eigen `onDrop`.
- **Notitieveld van contacten (voor het adresboek, punt 242): aanvragen door de eigenaar.** macOS geeft de notitie van
  een contact alleen aan een app met de entitlement `com.apple.developer.contacts.notes`; zonder die voegt de sync een
  groep met twijfel niet samen. Aanvragen met het Apple-account van het team (dat van `Config/Local.xcconfig`) via
  developer.apple.com/contact/request/contact-note-field ("Contacts Note Field Access Entitlement"): de app noemen
  (Zwoegbank, macOS), het bundle-id, en als reden dat bij het samenvoegen van dubbele contacten de afwijkende gegevens
  (naam, bedrijf, functie) in de notitie bewaard worden in plaats van weggegooid, en dat Outlook-links uit de notitie
  weg moeten. Apple antwoordt per mail, dat kan weken duren. Daarna: in Certificates, Identifiers & Profiles bij het
  App ID onder Additional Capabilities "Contacts Notes" aanzetten, `com.apple.developer.contacts.notes` = true in
  `macOS/Werkbank.entitlements`, bouwen met `-allowProvisioningUpdates`. De code hoeft niet te veranderen:
  `AddressBookStore` probeert de notitie al te lezen en valt terug als dat niet mag (`notesAvailable`).

## Ideeën die nog openstaan

Klein: afspraak voorbij → tijd schrijven met één klik; regels per afzender (altijd verplaatsen of archiveren); kaart
uit mail met titel, klant en subtaken van Claude. Middel: klantdossier; ⌘K zoeken en doen; opvolgen en later
versturen; timer op het iPhone-vergrendelscherm. Groot: rechtstreeks boeken in het urensysteem (welk systeem is nog
onbekend); plan mijn dag.

## Waar wat zit

| Onderdeel | Bestanden |
|---|---|
| Hoofdvenster, panelen, blur | `macOS/MainView.swift`, `macOS/PanelHost.swift` |
| Duo-vouw (openen en sluiten) | `macOS/DuoFold.swift` (model, duur, paneel openen), `macOS/DuoWindowFold.swift` (afbeeldingen) |
| Board en slepen | `macOS/BoardView.swift`, `macOS/DragCoordinator.swift`, `Shared/Services/BoardService.swift`, `Shared/Views/CardView.swift` |
| Agenda | `macOS/AgendaView.swift`, `macOS/EventDetailView.swift`, `Shared/Services/CalendarService.swift` |
| Tijd schrijven en timer | `Shared/Views/TimeListView.swift`, `Shared/Services/TimerService.swift`, `macOS/MiniTimer.swift`, `macOS/QuickEntry.swift`, `macOS/Dictation.swift` (inspreken) |
| Gmail | `macOS/GmailSession.swift` (API, mailboxen, verplaatsen), `macOS/GmailPanel.swift`, `macOS/MailWindow.swift`, `macOS/MailThread.swift`, `macOS/ComposeView.swift`, `macOS/SendFollowUp.swift` |
| Mailmodus | `macOS/MailMode/` (schil, toetsen, bladen, opvolgen, concept, aanvullen), `WerkbankCore/…/MailMode.swift`, `DateProposals.swift`, `AddressSuggestions.swift`, `MailBulk.swift` |
| Claude | `macOS/ClaudeAnalysis.swift` (aanvraag, streaming), `macOS/MailReview.swift`, `macOS/DayClose.swift` |
| Ongedaan maken | `Shared/Services/UndoCenter.swift` |
| Logica met tests | `WerkbankCore/` |

## Valkuilen

- Swift 5-modus; nieuwe UI-code is `@MainActor`.
- `ThemeStore` is bewust niet `@MainActor`: `ThingsColor` en `Font.werk` worden ook buiten views gelezen. Het is
  `@Observable`, dus views die een kleur lezen tekenen opnieuw bij een themawissel; AppKit-delen (opstelveld,
  vouwanimatie) niet.
- Een `PreferenceKey` met `reduce { value = nextValue() }` krijgt van views zonder eigen waarde `.zero` (de
  standaardwaarde) en verliest zo het echte frame. Frames meten met `reportFrame(in:)` (direct doorgeven) of met een
  woordenboek dat samenvoegt (`DayFrameKey`).
- Geen `try` of `await` rechts van `? :`; dat compileert niet.
- Een `DropDelegate` kan tijdens één sleepactie verouderde waarden vasthouden. Gebruik `onDrop(isTargeted:)` per
  vlak of een referentiemodel. Geneste dropzones: de binnenste wint.
- Een `layerEffect` of Metal-shader kan geen AppKit-inhoud lezen (WKWebView, `ScrollView`, tekstvelden): die worden
  niet of als vervangend plaatje getekend. Een shader per pixel op een heel venster was bovendien te zwaar (haperde).
  Animaties die vloeiend moeten blijven terwijl de app laadt: Core Animation (`CAKeyframeAnimation`), niet SwiftUI.
- Mail laden tijdens een animatie (WKWebView aanmaken) laat die haperen; zie `MailThreadModel.load(notBefore:)`.
  Tijdens de vouw wordt de inhoud van de mails die open gaan wel al opgehaald en ingelezen (`prefetch`, één ophaling
  per mail via `parsedTask`, gedeeld met `loadContent`); in beeld komt alles pas als het paneel open is.
- Kolommen hebben vaste sleutels (`inbox`, `todo`, `doing`, `waiting`); de namen zijn aanpasbaar.
- `GmailSession.api(_:query:method:body:account:)` regelt het token per mailbox en één nieuwe poging bij 401.

154. **Mac: zoeken in de balk en een zoekmodus over het hele venster** (13 dec). Ontwerp: canvas "Glas en diepte: knoppen", bord Zoeken.
    - `FuzzyMatch` (WerkbankCore, met tests): zonder hoofdletters en accenten; begin van de tekst, dan woordbegin, dan ergens, dan letters op volgorde. Alle woorden moeten passen.
    - `macOS/Search/SearchStore.swift`: zoekt in taken, subtaken, tijdregels, afspraken (vier maanden terug, een half jaar vooruit), contacten (Contacten van macOS) en mail (Gmail via `searchPreview`, in alle mailboxen). Testmodus: verzonnen contacten en mail (`TestSearchData`).
    - `SearchViews.swift`: veld midden in de balk; leeg met de muis erop komen druppels (Taken, Contacten, Mail, Tijd). Typen geeft een lijst met chips en rijen met een SF Symbol per soort. ↑↓ kiezen, ↩ openen, Tab naar mail alleen (Gmail-zoektaal), Backspace in een leeg veld laat Mail of de chip los, Esc sluit.
    - ⌘↩ of Weergave › Zoeken (⌘K): de zoekmodus, matglas over het hele venster met secties in drie kolommen. Met Mail alleen gaat ⌘↩ naar de mailmodus met de zoekopdracht.
    - Openen: een taak of subtaak opent het kaartvenster, een tijdregel scrolt in Tijd schrijven en licht op, een afspraak opent het afspraakvenster, een mail het mailpaneel, een contact de app Contacten.
    - Testargumenten: `-searchText Esmee`, met `-searchMode YES` in de zoekmodus.
    - Gezien in de testmodus (Glas, schermafbeeldingen van de lijst en de zoekmodus). Niet geprobeerd: toetsen, klikken en openen, echte Gmail en Contacten, andere thema's. Niet op een toestel gezien.
155. **Mac: agendakop met vaste breedte** (13 dec). De titel ("Week 3" en de data) neemt de breedte van de breedste week in, zodat Vorige, Vandaag en Volgende niet meer verspringen bij doorklikken. In Glas is "Week 3" 70% groter (25,5 pt). Geldt voor de thema's met de gewone kop. Niet op een toestel gezien.
156. **Mac: afspraak openen met een klik, hover-kaartje later, dunnere scheidingslijn** (13 dec).
    - Klikken op een afspraak opende niets: het hover-kaartje had een eigen tik-gebaar op de afspraak, en dat won van de tik die het afspraakvenster opent. Weg; de tik sluit nu zelf het kaartje.
    - Het kaartje komt na een halve seconde alleen bij afspraken korter dan een uur (daar staat alleen de titel op); bij de rest pas na twee seconden stilhouden.
    - Scheidingslijn tussen de panelen in Glas: bij de muis 1 pt in het oranje van het thema (zacht), het greepje ook oranje.
    - Testargument `-eventEditorOpen "<titel>"` opent die afspraak (gezien: het venster opent). De klik zelf en de hover niet geprobeerd (geen muis gebruikt). Niet op een toestel gezien.
157. **Mac: mailmodus in Glas, oranje als accent van Glas, lichtere vinkjes** (13 dec).
    - Mailmodus in Glas: het verloop (of eigen afbeelding) van de werkbank erachter; mappen, lijst, mail en klanten zijn losse matglazen tegels met lucht ertussen (het greepje tussen twee tegels oranje bij de muis). De kop is doorzichtig met "Mail" in Geist 30. Knoppen, handelingen en filterchips zijn capsules van wit glas; Archiveren, Nieuwe mail en een aangezette chip getint oranje (`GlasSheen`, gedeeld met het zoekveld).
    - Glas heeft oranje als accent (#F56300, donker #FF7A1F) in plaats van blauw: knoppen, selectie, vinkjes en schakelaars (die hadden een vast blauw), veldlabels (#E25A00). Een eigen aanpassing van de accentkleur in Voorkeuren gaat voor.
    - Lege ronde vinkjes (subtaken, kaarten) een tik lichter.
    - Testmodus: de mailmodus toont de verzonnen mails van het zoeken (`-mailMode YES` opent hem). De mail zelf laadt daar niet (geen Gmail).
    - Gezien in de testmodus, licht en donker. Niet op een toestel gezien; met echte mail niet bekeken.
158. **Mac: weekanimatie haperde** (13 dec). Oorzaken gevonden in de code (een opname van de testmodus liet de hoofdthread grotendeels vrij, maar daar is de agenda verzonnen en snel):
    - 300 ms na een stap haalde de agenda de week ervoor en erna op, op de hoofdthread, midden in het inschuiven; met een echte agenda (EventKit) kost dat tijd. Nu in een achtergrondtaak (`fetchEventsInBackground`), de kleuren per agenda vooraf op de hoofdthread.
    - De cache van opgehaalde perioden werd bij meer dan 12 helemaal leeggemaakt, waarna alles (ook de 60 dagen van de tijdlijn) synchroon opnieuw moest. Nu gaat alleen de oudste eruit (hooguit 16).
    - De nieuwe week staat 40 ms (was 20) op zijn beginplek voordat hij inschuift.
    - Testargument `-weekStepTest YES`: na vijf seconden zes keer een week verder.
    - Niet met een echte agenda gezien; of het haperen helemaal weg is, moet de eigenaar zien.
159. **Mac: afvinkrondje op een kaart even groot als de startknop van de timer** (13 dec). Glas: vak van 20 pt (was 12), gezien in de testmodus. Niet op een toestel gezien.
160. **Mac: Mail-paneel in Glas met lucht langs de rand** (13 dec). Het paneel krijgt dezelfde binnenrand als agenda en Tijd schrijven (de titel zat tegen de ronde hoek); kop en lijst laten het matglas door; titel in lijn met de mails; mailboxknoppen links uitgelijnd en bij te weinig breedte op een tweede regel (`WrapStack`). Testargument `-gmailVisible YES`. Gezien in de testmodus zonder mailboxen (dus zonder knoppen en mails); niet op een toestel gezien.
161. **Mac: zoeken toont de lijst zodra er tekst staat, één kruisje wist alles, glas nooit smaller dan rond, hoekjes van afspraken** (13 dec).
    - Zoeken: de eigenaar zag geen resultaten. Vermoedelijk volgde de focus van het veld in de werkbalk van macOS niet; de lijst kwam alleen bij focus. Nu bij tekst. De toetsen (↑↓, ↩, Tab, Esc) alleen als het tekstveld met de focus precies de zoektekst bevat, of in de zoekmodus. Het kruisje wist tekst, soort en Mail in één keer. Niet geprobeerd met typen en klikken.
    - `GlassHost`: breedte nooit kleiner dan de hoogte (een vaste breedte wordt opgehoogd, een vrije krijgt minstens de hoogte). De sluitknop van het afspraakvenster was 28 × 32.
    - Glas: afspraken met hoeken van 6 pt (was 12).
    - Gezien in de testmodus. Niet op een toestel gezien.
162. **Mac: snelle invoer (⌥⌘T, Tijd schrijven en Taak) in Glas** (13 dec). Glazen tabs in plaats van de keuze van macOS, witte velden met een rand van 8 % (`entryField`, ook in het +-venster van Tijd schrijven), duurkeuzes als capsules (gekozen oranje), Start timer helder glas en Log oranje glas (⌘↩ blijft). Testargument `-quickEntryPreview YES` toont het venster in het testvenster (het echte paneel pakt de focus). Gezien in de testmodus; niet op een toestel gezien.
163. **Mac: eerste ronde door de app (13 dec), met een losse testkopie** (eigen bundle-id, `-memoryStore`, bediend op de achtergrond).
    - **Fout gevonden en hersteld:** na Bewaar in Werkzaamheden omschrijven bleef de lopende rij in Tijd schrijven staan. De lopende rij en de gewone rij hadden in dezelfde lijst hetzelfde id; dat kwam uit mijn zoekwijziging (154). De lopende rij heeft nu een eigen id.
    - **Zoeken:** Tab zet alleen Mail aan of uit en houdt de focus in het veld. ↩ zonder treffer (de mail laadt nog) doet niets meer: eerder ging je dan naar de mailmodus. ⌘↩ gaat er nog wel heen. Tab zelf kon ik op de achtergrond niet indrukken.
    - **Glasknoppen en glazen vinkjes** zijn voor toegankelijkheid nu een knop of schakelaar (VoiceOver kon er niet op drukken). Het afvinkrondje op een kaart heet "Taak afronden".
    - **Werkzaamheden omschrijven** in Glas: glazen knoppen, Bewaar oranje (Esc en ⌘↩ blijven). In de andere thema's krijgt Bewaar de accentkleur in plaats van blauw.
    - **Maandagenda:** in elk thema dezelfde knoppen als de weekagenda; in Glas "Maandagenda" in Geist 25,5 en een glazen sluitknop.
    - **Tijd schrijven:** een klant zonder logo houdt de ruimte van het logo vrij (`ClientLogo keepsSpace`), zodat "Intern" in lijn staat.
    - **Uitlegzinnen weg:** leeg archief, agendatoegang, symboolkiezer en de synchronisatietelling.
    - **Nog open:**
      - in Donker zijn de afvinkrondjes in Tijd schrijven bijna onzichtbaar;
      - het raster van de achtergrond loopt door de rijen van Tijd schrijven;
      - op de kaart staat de timer als 0:00 en in de lijst als 0:00:03;
      - Werkzaamheden omschrijven heeft nog velden in verschillende stijlen;
      - het lampje start ook in de testmodus de microfoon en de download van het spraakmodel (626 MB). Dat gebeurde in de test; de halve download staat in de prullenmand.
    - **Niet getest:** menu's (thema, kolomopties), popovers en sneltoetsen. Die kunnen op de achtergrond niet.
    - Niet op een toestel gezien.
164. **Mac: Glas-iconen in het Dock en tweede ronde in de mailmodus** (13 dec).
    - **Dock:** in Glas staat automatisch het Glas-icoon, licht of donker zoals de app (`DockIconGlasLicht`/`DockIconGlasDonker`, gemaakt van de plaatjes van de eigenaar, even groot als Papier). Het wisselt mee met thema en weergave. In Glas staat de Dock-keuze niet in Voorkeuren. Dat het Dock echt wisselt is niet gezien: daarvoor zou een schermafbeelding van het hele scherm nodig zijn.
    - **Bladen van de mailmodus** (Taak maken, Tijd schrijven, Inplannen, …): in Glas glazen capsules, de handeling in oranje glas (`SheetButtonStyle`).
    - **Inplannen:** afspraken die overlappen staan in de mini-week naast elkaar (`EventLayout`); ze stonden over elkaar heen.
    - **Knopjes op een mail in de lijst** (Glas): matglas erachter, zodat de samenvatting er niet doorheen loopt.
    - Gezien in de losse testkopie; niet op een toestel gezien.
165. **Mac: hover op knoppen en losse iconen** (13 dec). De glazen capsules (mailmodus, bladen, zoekveld) worden onder de muis iets lichter en krijgen een zachte schaduw (`GlasSheen(interactive:)`). Losse icoonknoppen krijgen `.iconHover()`: in Glas een glazen rondje, in andere thema's een licht vlakje. Het staat op verversen, nieuwe mail, klanten, sluiten, de koppen van Tijd schrijven, kopiëren, de agendapijlen en de kolomknop. Niet op een toestel gezien.
166. **Mac: hover zichtbaar gemaakt** (13 dec). Hover loopt nu via een AppKit-volggebied (`View.hoverArea`, `ThingsComponents.swift`), dat op de plek reageert, ook achter het label van een knop. Het glas zwelt onder de muis 4% op; wit glas wordt een tikje grijzer, oranje glas lichter. Het rondje achter losse iconen is in licht getint, want wit viel weg op wit papier. Gezien in de echte app (Archiveren, filters in de mailmodus).
    - Let op bij testen met schermovername: een zwevend Claude-venster rechts op het scherm vangt daar de muis, dus hover is alleen links te testen.
167. **Mac: date-reel overal in Glas** (13 dec). `DateReel` (`EventEditorParts.swift`) zet de rollen van de afspraakeditor als datum en/of tijd in één vak. In Glas vervangt hij de systeemkiezer bij Inplannen, Opvolgen › Datum, Dag afsluiten (de dag), Later versturen en Van/Tot in het stopvenster (minuten per 1). Elke rol: Tab ernaartoe, scrollen, pijltjes, PageUp/PageDown (5), Home/End, en typen springt naar wat past ("vr", "dec", "9", "14"; eerst vooruit, `ReelMatch` in WerkbankCore met tests). De tijd per rij in Dag afsluiten blijft een veld, want een rol per rij is te hoog. Gezien in de echte app bij Inplannen (typen en Tab) en Opvolgen; Later versturen en het stopvenster niet gezien.
168. **Agendakleuren in Glas: canvas met tien stijlen, Glaskaart als keuze** (14 dec). Het canvas "Agenda in Glas – tien kleurstijlen" toont de huidige stijl en tien andere: Agenda, Google, Outlook, Spark, Glaskaart, Gloed, Verloop, Omlijnd, Rustig met accent en Duotoon. Glaskaart (wit matglas, afgeronde streep in de kleur, gewone letters, zacht schaduwtje) staat in Voorkeuren › Agenda's › Kleur van afspraken › Stijl (`SettingsKey.glasEventStyle`); standaard blijft Vol. Gezien in de echte agenda; de keuze in Voorkeuren zelf is niet gezien.
169. **Mac: Tijd schrijven in Glas en de timer op de kaart** (14 dec). De regels van Tijd schrijven liggen in Glas op een licht glazen vlak; het raster loopt eromheen en niet meer door de tekst. De lopende timer op een kaart (Glas en Standaard) toont seconden, net als de lopende regel in de lijst. Gezien in de echte app (de lijst), de kaarttimer niet. De vreemde streepjes onder "Week 50" zijn de draaiwieltjes voor dag en zoom (`AgendaWheels`); dat is geen fout.
170. **Mac: begin van een afspraak verzetten bleef niet bewaard** (14 dec, fout gevonden bij het testen). In de afspraakeditor schoof bij een ander begin alleen het einde mee: het begin zelf ging terug naar de oude tijd (06:00 → 07:15 bewaarde 06:00–08:25). Oorzaak: begin en einde werden apart in de binding geschreven, en na de eerste schrijfactie las de binding nog de oude waarde, zodat de tweede het oude begin terugzette. Nu in één keer (`dateFields`, ook voor een andere datum). Het duurlabel naast "Einde" is korter ("1u45") en past in de smalle kolom. Gezien in de echte agenda met een eigen testafspraak in oktober 2025 (gemaakt, verzet, bewaard, verwijderd). Bekend en niet aangepast: in een lage agendastrook is de editor maar ~200 pt hoog (Tab gaat naar de tijd en scrolt mee); de agenda vergroot niet vanzelf (punt 146). Scrollen met het wiel kon ik niet testen: de testtool scrolt nergens in de app, ook niet in de agenda.
171. **Mac: datum van een tijdregel met draaiwielen, Tijd schrijven niet te smal** (14 dec). In Glas opent dubbelklikken op Datum in de details van een tijdregel een `DateReel` (dag, uur, minuut per 1); Return bewaart, Esc laat het zoals het was. `DateReel` heeft daarvoor `width` en `focusOnAppear`. In een smal venster houdt Tijd schrijven minstens 300 pt (eerst brak het per letter af; de agenda geeft dan ruimte). Gezien in de echte app (wiel open, pijltje, Esc; niets bewaard). Bewaren met Return niet getest.
172. **iOS-widgets: weekdag in het Nederlands, tijd niet afgekapt** (14 dec). De widget Vandaag toonde "MON" (de extensie heeft geen Nederlandse vertaling, dus volgde de opmaak het Engels) en de eerste tijd als "09:…". Weekdag, dag, maand en tijd hebben nu een vaste taal (`W.nl`); de tijdkolom is 36 pt met vaste cijferbreedte. Gezien in de widgetgalerij van de simulator (testmodus). Niet op het toestel van de eigenaar gezien.
173. **Inplannen: duur als draaiwiel in Glas** (14 dec). Naast het draaiwiel van datum en tijd is de duur (15 min tot 4 uur) nu ook een draaiwiel in plaats van een systeemmenu; andere thema's houden het menu. Gezien in de echte app op een oude eigen mail: klikken en een pijltje zetten 1 uur op 45 min en het blok in het weekraster gaat mee; daarna geannuleerd, niets gemaakt.
174. **Agenda: duimwieltjes vangen alleen scrollen boven het wieltje** (14 dec). Het wieltje (dagen, inzoomen) zette bij hover een monitor die élke scroll in de app opslokte tot `onHover` het verlaten meldde; een gemist verlaten (venster wisselen, snelle muis) blokkeerde dan scrollen overal. Nu via `ScrollCatcher` (dezelfde vanger als de draaiwielen), die naar de plek van de muis kijkt. Gezien: hover kleurt, slepen schuift de week. Scrollen zelf kon de testtool niet nabootsen; niet met een muis gezien. Bewust geen draaiwiel in Dag afsluiten (tijd per regel): een rol is 104 pt hoog en maakt elke tabelregel vier keer zo hoog; daar blijft het tijdveld.
175. **iPhone Tijd: omschrijving niet herhalen** (14 dec). Is de omschrijving van een tijdregel gelijk aan de titel (zoals na een kaarttimer), dan stond dezelfde tekst twee keer onder elkaar; nu alleen de titel. Gezien in de simulator (testmodus); niet op het toestel gezien.
176. **Mac: hover op de laatste losse icoonknoppen** (14 dec). `.iconHover()` op het sluitkruisje van Nieuw contact, het kruisje bij een bijlage in Opstellen, het uitklappijltje van een blok in de mail, het vinkje van een aantekening en het wiskruisje in Zoeken. Een zoektocht naar platte icoonknoppen zonder hover vond geen andere meer. Gebouwd; hover zelf niet gezien (geen schermovername gekregen, de eigenaar sliep).
177. **Glas donker: lege afvinkrondjes weer zichtbaar** (14 dec, open punt uit 163). Het lege vak van `GlassCheckbox` was in donker wit op 6%, en "ingetogen" (kaarten, Tijd schrijven) maakte daar nog 55% van. In donker nu zonder die demping en met een dunne lichte rand (wit 28%) die wegvalt als het vinkje komt. Gezien in de echte app, donker en weer terug naar licht: rondjes in Tijd schrijven en bij subtaken zijn duidelijk. Niet op een toestel gezien.
178. **Werkzaamheden omschrijven: velden in één stijl** (14 dec, open punt uit 163). In Glas was Klant al een wit vlak met een rand van 8 % (`entryField()`), maar Case het systeemveld en Te factureren en Uitgevoerd een eigen rand van 1,5 pt. Case gebruikt nu ook `entryField()`, en Te factureren en Uitgevoerd krijgen in Glas hetzelfde witte vlak (`StopSheet.fieldBox`, rood bij een fout); andere thema's houden hun rand. Gezien in de losse testkopie (verzonnen gegevens, timer gestart en gestopt). Niet op een toestel gezien.
179. **Bord: kolommenu houdt zijn naam voor VoiceOver** (14 dec). Na een herteken (timer starten, weergave wisselen) heette het kolommenu voor VoiceOver "More" in plaats van "Kolomopties voor …": het label op een SwiftUI-`Menu` viel weg. Het label staat nu ook op de inhoud van het menu. Gezien in de losse testkopie: na het starten van een timer heet het nog steeds "Kolomopties voor Inbox". Niet met VoiceOver zelf gehoord.
180. **iOS-widgets volgen donker, net als de app** (14 dec). Staat de iPhone op donker, dan is de app Donker (oranje, bruin), maar de widgets bleven licht (er stond een `shortcut:`-opmerking voor). De kleuren van `W` zijn nu dynamisch (`UIColor { traits in … }`): iOS kiest per weergave licht of donker; de korrel van `WPaper` en de binnenschaduw volgen mee. Een eerste poging met een statische waarde gaf een mengsel (WidgetKit tekent licht en donker door elkaar) en is vervangen. Gezien in de widgetgalerij van de simulator: Donker (alle drie), Blauw licht, live wisselen. Niet op het toestel gezien.
181. **iPhone: startscherm in de papierkleur** (14 dec). Het startscherm was leeg (`UILaunchScreen {}`), dus iOS toonde bij het openen eerst wit (of zwart in donker) voordat het papier kwam. Nu de kleur `LaunchPaper` (`Shared/Assets.xcassets`): #F6F6F1 licht, #1B1914 donker, dezelfde als het papier van de app en de widgets. Gezien in de simulator direct na het starten, licht en donker. Niet op het toestel gezien (iOS bewaart startschermen; na installeren kan het een herstart duren).
182. **Mail na het starten: geen 404 meer bij mail uit een andere mailbox** (14 dec). De mailmodus toont bij het starten eerst de lijst van de vorige keer (`MailListCache`), maar die wist niet uit welke mailbox elke mail kwam. De gekozen mail werd dan bij de actieve mailbox opgevraagd: "Gesprek ophalen uit Gmail mislukt … 404" en het verkeerde mailboxlabel boven de mail, tot je een andere koos en terugging. De cache bewaart nu per mail en gesprek de mailbox (`accounts`, ontbreekt in oude bestanden) en meldt die bij het tonen aan `GmailSession`. Gezien in de echte app: Alle mail na herstarten, de eerste mail (SRVR) laadt meteen met het goede label.
183. **Vinkjes in de stijl van het thema in Opvolgen, Uitnodiging, Groepen en Handtekening** (14 dec). Daar stond nog het blauwe systeemvinkje (`.checkbox`); nu `ThemedCheckboxStyle`, zoals de andere bladen van de mailmodus. Gezien: Opvolgen in Glas. De rest niet apart bekeken.
184. **Mailmodus: geen "Mail bijwerken mislukt: cancelled" meer bij zoeken** (14 dec). Typen en dan Return start een tweede zoekopdracht en breekt de eerste af; die meldde het afbreken als fout in de pil. Een afgebroken laadbeurt stopt nu stil (`reload`, `Task.isCancelled`). Gezien in de echte app: zoeken in Alle mail zonder melding (komt niet altijd voor, dus één keer gezien is geen bewijs).
185. **iPhone: datums en tijden in de mail altijd Nederlands** (14 dec). Boven een mail stond de datum in de taal van het toestel ("14 Dec 2026 at 1:28"); nu `DutchDate.dayAndTime` ("14 dec · 01:29", met jaar als het niet dit jaar is). De tijd in de lijst, "Bijgewerkt" en iCloud in Voorkeuren gebruiken `DutchDate.time`. Gezien in de simulator (Engels ingesteld). Niet op het toestel gezien.
186. **iPhone Donker: de mail laadt op licht papier zonder donker gat** (14 dec). Het webvlak was doorzichtig tot de mail geladen was, dus eerst een leeg donker vlak en dan het lichte papier. In donker heeft het vlak nu meteen de papierkleur. Gezien in de simulator. Niet op het toestel gezien.
187. **Mac: tijden ook vast Nederlands** (14 dec). Zelfde als 185 voor de Mac: tijd van vandaag in het Mail-paneel, de tijden in de vraag van de minitimer, de tijden in de details van een afspraak over meerdere dagen en "laatst gesynchroniseerd" in Voorkeuren gebruiken `DutchDate`. Bouwt; niet op het scherm gezien.
188. **Mac: ook de synchronisatie-log, Afgerond en de datum in het Mail-paneel vast Nederlands** (14 dec). De Mac van de eigenaar staat op Engels: Voorkeuren › Overig toonde "gelukt 14 Dec 2026 at 1:42:57". Nu `DutchDate` (ook "Afgerond" in het archief en de datum van oudere mail in het Mail-paneel). Gezien in de echte app: "gelukt 14 dec · 01:43". De rest van 187/188 niet op het scherm gezien.
189. **Mac Glas: kolomkoppen allemaal even groot** (14 dec). Elke titel kromp los tot hij paste, dus "Inbox" stond groter dan "Zwoegende". Nu meet `BoardView` (`TitleFitKey`) hoeveel de langste titel moet krimpen en krijgen alle kolommen die ene maat (hoogstens 45). Gezien in de echte app: vijf koppen even groot. Andere thema's ongewijzigd (die krimpen nog per titel, maar passen bij de huidige namen).
190. **Agenda in Glas: stijl Agenda (zoals Apple Agenda), nu standaard** (14 dec, op verzoek van de eigenaar: stijl 1 van het canvas). Afspraken krijgen een lichte tint van de kleur (16 %, donker 28 %), links een volle streep van 3 pt en de letters in een donkere tint van dezelfde kleur (donker: een lichte tint; `GlasEventPalette.ink`). Hele-dag-afspraken net zo. In Voorkeuren › Agenda's › Kleur van afspraken › Stijl: Agenda, Vol, Glaskaart; de dekking geldt alleen voor Vol. Gezien in de echte agenda (licht); donker en de keuze in Voorkeuren niet gezien.
191. **Mac Glas: afvinkrondjes in Tijd schrijven even groot als op een kaart** (14 dec). `TodoCheckbox` heeft `glasBox` (standaard 12, voor subtaken); Tijd schrijven geeft 20, zoals het afvinkrondje op een kaart. Gezien in de echte app.
192. **Mac: afspraakeditor in een lage agenda over het hele agendavlak** (14 dec, op verzoek van de eigenaar). Is het raster lager dan 380 pt (agenda als strook onder het board), dan opent de editor niet meer in de dagkolommen (~200 pt hoog, niets paste) maar over het hele agendavlak, kop en dagen inbegrepen. Bij een laag venster (< 480 pt) vervalt de kop "Afspraak", is er minder lucht en heeft het notitieveld minder hoogte. In het brede venster staat Hele dag naast Toon als en staan Herhalen en Herinnering naast elkaar (die mogen onder de vouw vallen). Fout gevonden: de klik op Annuleren kwam ook bij de tijdlijn eronder aan en sprong naar een andere week; de tijdlijn negeert nu een tik binnen 0,4 s na het sluiten (`EventDetailStore.justClosed`). Gezien in de echte app met een concept (niet bewaard): alles past, na Annuleren blijft de week staan. Een bestaande afspraak niet geopend.
193. **Mac Glas: meer ruimte links van de afvinkrondjes in Tijd schrijven** (14 dec, op verzoek van de eigenaar). Het glazen vlak onder de regels heeft opzij 12 pt binnenruimte in plaats van 4, zodat de rondjes niet tegen de rand staan. Gebouwd, niet in de app gezien.
194. **Mac: knoppen bij een mail alleen iconen, in het Mail-paneel en de mailmodus dezelfde** (14 dec, op verzoek van de eigenaar). `MailActionBar` (MailWindow.swift): Archiveren, Verwijderen, de groep Beantwoorden / Allen beantwoorden / Doorsturen, Aantekening, Taak, Claude (analyse van het gesprek) en Contact toevoegen; de naam staat bij aanwijzen (in de mailmodus met de toets). In de mailmodus gaan Tijd schrijven, Inplannen, Opvolgen, Concept en (on)gelezen alleen nog met hun toets; de keuze welke knoppen er staan is uit Voorkeuren › Mail. Uit het Mail-paneel is de timerknop weg (niet in het lijstje van de eigenaar). Aantekening en analyse in de mailmodus lopen via `MailReplyTrigger` (`addNote`, `analyze`); Verwijderen via `MailModeStore.trashSelected`. In Glas is de pil van gecombineerde mailboxen in het Mail-paneel nu getint glas in plaats van plat oranje. Datumvoorstel: een losse weekdag ("aanwezig van maandag t/m vrijdag" in een handtekening) is alleen nog een voorstel met een tijd erbij; met "volgende week", "aanstaande" of "komende" blijft hij tellen. Gebouwd; niet in de app gezien (de testmodus op de Mac heeft geen mail).
195. **Mac mailmodus: geen zoekveld meer boven de lijst; zoekvenster in Glas opgeknapt** (14 dec, op verzoek van de eigenaar). Boven de lijst staat vooraan een knopje Zoeken (opent het zoekvenster, ook met ⌘F en /); een zoekopdracht staat daar als oranje knopje met kruisje. De filterknoppen zijn in Glas echt glas zoals de mailboxen (`MailGlassButton`). In het zoekvenster in Glas: ronde, zachte vinkjes in glas (`ThemedCheckboxStyle`, ook in de andere bladen), rondere velden, alle knoppen in glas, het blad ronder met een zachtere schaduw. De andere thema's houden hun uiterlijk. Gebouwd; niet in de app gezien (de testmodus op de Mac heeft geen mail).
196. **Mac: knoppen bij een mail schuiven bij aanwijzen uit met hun naam** (14 dec, op verzoek van de eigenaar). `MailActionBar`: onder de muis wordt een knop breder en staat de naam naast het icoon (veer van 0,3 s; met Beweging beperken zonder animatie). Korte namen (Taak, Claude); de lange uitleg en de toets staan in de hulptekst. Gebouwd; niet in de app gezien.
196. **iPhone: thema Glas** (14 dec, op verzoek van de eigenaar; ontwerp canvas "Werkbank iOS", pagina Glas). Voorkeuren › Weergave heeft nu Limoen, Blauw en Glas; staat het systeem op donker, dan wordt Glas vanzelf Glas donker (bijna zwart), zoals Etiket dan Donker wordt. Glas: grijze grond met raster, Geist, witte kaarten met ronde hoeken, glazen knoppen en sporen, diepblauw voor handelingen (Start, Archiveer, schrijven), oranje voor wat loopt en nu (lijn van nu, timerstip), een zwevende glazen tabbalk. Gebouwd in de gedeelde stijl: `PhRect` (recht in Etiket, rond in Glas) vervangt `Rectangle()` in alle iPhone-schermen, `Ph.rule` laat de inktlijnen van Etiket weg in Glas, `phCaps`/`phTracking` maken kapitalen in Glas gewone tekst. Etiket ziet er hetzelfde uit als voorheen. Afspraken in Glas getint zoals Apple Agenda. Widgets: Glas met Geist (zit nu in de extensie). Gezien in de simulator (testmodus): Mail, Agenda, Tijd en Board, licht en donker. Niet gezien: de widgets in Glas (de simulator ververste ze niet), de weekkop van het canvas (datums klein boven "Week 51") en de lopende tijd op 45 pt zijn niet apart nagebouwd, bladen (nieuwe taak, afspraak, opstellen) en liggend alleen via de gedeelde stijl. Niet op een toestel gezien.
197. **iPhone Glas: testronde, schermen nagelopen en bijgewerkt** (14 dec, op verzoek van de eigenaar). In de simulator (testmodus, Glas, licht, donker en liggend) doorgeklikt: Mail, mail lezen, opstellen, Agenda (dag, werkweek, lijst, nieuwe afspraak), Tijd (leeg, lopend, tijd schrijven), Board (lijst, kolommen, taak), Voorkeuren. Aangepast: Agenda-kop zoals het canvas (datums klein boven "Week 51"), het eerste uur niet meer half onder de dagenstrip, vandaag een oranje rondje in de strip, de nu-lijn en het label oranje (ook in de lijst), lijstkoppen zonder band; Tijd-cijfers 45 pt met grijze seconden; Board: witte lens voor lijst/kolommen, Gedaan als capsule, kolomtellers grijs, kleurstreep binnen de ronde hoek; taakblad: ronde blauwe ✓, notities lopen zacht weg onder de knoppen; mailfilter rond en van glas; een mail toont meteen de tekst en groeit vloeiend naar de opgemaakte mail (WebKit wordt na het eerste beeld opgewarmd); tabbalk-labels op één lijn; losse lijnen onder kaarten met velden weg (`phFieldCard`, `phRowLine`); laatste harde kapitalen weg (o.a. Tijd schrijven, Start timer, Pauze); hoge knoppen afgerond in plaats van ovaal; Ongedaan maken, Verstuurd en meldingen als ronde pil boven de tabbalk; liggend een glazen zijbalk. In Etiket veranderen alleen de plek van de meldingen (boven de tabbalk) en het eerste uur bij openen (niet meer onder de strip). Het lege scherm bij het starten: in de simulator ~1,3 s laden van frameworks (dyld) plus ~0,3 s app; op een toestel zou dat korter moeten zijn, niet gemeten. Niet gezien: widgets in Glas. Niet op een toestel gezien.
198. **iPhone Glas: nieuw maken groeit uit de knop** (14 dec, op verzoek van de eigenaar; voorbeeld: de popover van liquidglass.onemorethink.dev, maar vlotter). In Glas klapt een nieuwe mail, afspraak, taak of tijd niet meer van achter naar voren: de knop waarop getikt is wordt een vlak dat tot de kaart groeit (veer 0,3 s die iets voorbijschiet, de hoeken als laatste), de inhoud komt op als het vlak er bijna is; sluiten glijdt in 0,22 s terug in de knop. Waar getikt is onthoudt `PhTouchProbe` (een herkenner op het venster die meteen faalt). Andere thema's houden de klap; met Beweging beperken zonder animatie. In de simulator gezien bij Mail, Agenda en Bord (opname per frame); niet op een toestel gezien.
199. **iPhone Glas: opstelschermen opgeschoond** (14 dec, op verzoek van de eigenaar; voorbeeld: de componenten en bouwregels van liquidglass.onemorethink.dev). Nieuwe taak, afspraak, mail, tijd invoeren, tijdregel, tijd schrijven en het taakblad hebben in Glas één kop (`PhSheetBar`): links een klein rond kruisje, in het midden de naam (met de duur eronder), rechts de ene handeling als ronde blauwe knop met een icoon (`PhActionCircleStyle`; kan hij nog niet, dan een grijs putje). De brede knoppen Annuleer/Bewaar onderaan zijn daar weg. Het taakblad sluit met een pijl omlaag en vinkt af met een oranje rondje. Velden staan als regels in één kaart (naam links, waarde ernaast); de kolom van een taak en de dagen bij tijd zijn een glazen spoor met lens; de titel van een taak staat er alleen bij een `#klant`. Blauw is alleen nog de handeling, oranje is wat aan staat (schakelaar, chip, cursor, "Vandaag", opnemen). Een opstelscherm ligt op een egaal, lichter vlak (`Ph.sheet`, geen raster) met ronde hoeken van 30; kaarten hebben een zachtere schaduw. Etiket is niet veranderd. In de simulator gezien, licht (alle schermen) en donker (nieuwe taak); niet gezien: inspreken (geen microfoon in de testmodus), tijdregel, liggend. Niet op een toestel gezien.
200. **iPhone Glas: geen klap meer, de bewegingen van de glassite** (14 dec, op verzoek van de eigenaar; alle componenten van liquidglass.onemorethink.dev gelezen en aangeklikt, de veren en tijden uit `engine.ts`, MIT). `PhMotion` bundelt ze. Wisselen van onderdeel: de lens in de tabbalk glijdt naar het nieuwe onderdeel (één lens, onderweg helderder en iets uitgerekt), het vorige scherm vervaagt in 0,15 s terwijl het iets groeit (`PhLeavingImage`), het nieuwe komt 3% groter binnen en zakt op zijn plek (`PhArriving`). Nieuw maken: groeien uit de knop op de tijden van Menu (0,4 s open met een kleine doorschot, 0,27 s dicht; de inhoud komt iets groter binnen en is bij sluiten als eerste weg). Glazen knoppen zwellen onder een druk in plaats van te krimpen; de lens in een spoor (`PhSegmented`) glijdt; de knop van een schakelaar zwelt onderweg op; meldingen en de balken Ongedaan/Verstuurd groeien op vanaf 80% en vervagen weg; de melding is een vlak van berijpt glas (`PhToastOverlay`). Etiket houdt zijn klap (nagekeken). In de simulator per frame gezien: wisselen, nieuwe taak open en dicht, lens in het spoor, melding. Niet gezien: de schakelaar onderweg, de balken Ongedaan/Verstuurd, liggend, donker. De eerste keer dat een opstelscherm opent staat het rondje ongeveer 0,2 s stil (het scherm wordt dan opgebouwd). Niet op een toestel gezien.
201. **iPhone bord in kolommen: de actieve kolom bijna schermbreed** (14 dec, op verzoek van de eigenaar). `BoardKanban`: een kolom is zo breed als het scherm min 28 punten links en rechts (was vast 240), zodat de buren er net 18 punten naast uitsteken; vegen klikt per kolom vast (`scrollTargetBehavior(.viewAligned)`); liggend hoogstens 420 breed. Geldt ook in Etiket. In Glas zijn de kaarten ruimer: titel 16 punten over hoogstens drie regels, meer lucht, groter klantlabel, kolomkop 20 punten en een ronde plusknop van 36. In de simulator gezien in Glas, staand; niet gezien: Etiket, liggend. Niet op een toestel gezien.
202. **iPhone Glas: oranje ring om de gekozen dag, niets smaller dan een rondje** (14 dec, op verzoek van de eigenaar). Agenda-weekstrook: de gekozen dag heeft een oranje ring om het getal (om vandaag, het oranje rondje, met wat lucht ertussen); de ring glijdt naar de dag die je kiest. De staande witte lens om dagnaam en getal is weg. De regel voor Glas op de iPhone: een rond of afgerond onderdeel is nooit smaller dan hoog (een rondje of breder). Daarom ook: het vak met alleen een icoon in een spoor is zo breed als hoog; de staafjes links op bordkaarten zijn weg (nieuw is een blauwe stip voor de titel, zoals ongelezen mail; loopt er tijd dan oranje); liggend is de tabstrook geen staande glazen kolom meer maar losse glazen rondjes. In de simulator gezien: de ring in de dagweergave. Niet gezien: de ring bij drie dagen en week, het icoonvak, de bordkaarten met stip, liggend, donker. Niet op een toestel gezien.
203. **iPhone Glas: wielen voor datum en tijd, opstelschermen onderaan bij de duim** (14 dec, op verzoek van de eigenaar). Wielen (`PhoneDateReel.swift`, naar Date Reel van liquidglass.onemorethink.dev, MIT; maten uit `DATE_REEL`): dag, maand en jaar of uur en minuut als trommel (een rij draait 20 graden, wordt platter, smaller en vager naarmate hij wegdraait), een egale band over de keuze, na elkaar indraaien bij openen, tikken op een rij draait hem erin, het jaar houdt op en de rest gaat rond; minuten per vijf, tenzij de tijd er al tussenin ligt. Het uitlopen, landen op een regel en rekken voorbij het eind is het schuiven van iOS zelf. Een regel met datum of tijd (`PhReelRow`) toont de waarde als pil; tikken zet de wielen eronder (één regel tegelijk). Ingebouwd in afspraak (Dag, Begin, Einde), tijd invoeren (Begin, Einde) en inplannen vanuit een mail (Begin); Etiket houdt de kiezer van iOS. Opstelschermen: de kaart is zo hoog als zijn inhoud en ligt onderaan (`PhSheetBody`; mail en tijd inspreken vullen het scherm), de naam staat bovenaan (`PhSheetTitle`), het kruisje en de ronde handeling staan onderaan (`PhSheetBar`, 48 en 52 punten). In de simulator gezien, licht: afspraak met tijd- en datumwielen (vegen en tikken nemen de waarde over), nieuwe mail, taakblad. Niet gezien: tijd invoeren en inplannen met wielen, nieuwe taak en tijdregel op de nieuwe plek, het toetsenbord erbij, donker, liggend. Niet op een toestel gezien.
204. **iPhone taakblad: geen veld Logo van domein meer** (14 dec, op verzoek van de eigenaar: het logo komt vanzelf of niet). Het veld is weg uit het taakblad, in Glas en Etiket; een domein dat er al stond blijft bewaard. In de simulator gezien in Glas; niet gezien in Etiket. Niet op een toestel gezien.
205. **iPhone Glas: ronde velden, bladen zo hoog als hun inhoud, widgetblok over de volle breedte, maillijst zonder puntje** (14 dec, op verzoek van de eigenaar). Het titelveld van het taakblad is hoger en groter (20 punten) met ronde einden; veldkaarten hebben een straal van 25 en regels van 50 hoog, het notitieveld en het tekstvak van een nieuwe taak ronde hoeken. Een blad van iOS (taakblad, tijdregel) is in Glas zo hoog als zijn inhoud (`phSheetFrame` meet de inhoud en zet die hoogte als stand, met Groot als tweede); er staat geen leeg vlak meer boven de inhoud en er wordt onderaan niets afgesneden. Widget Tijd en volgende: de tijd van de volgende afspraak is in Glas een blok over de hele breedte van het vak. Maillijst: de rijen worden op de ronde hoeken van hun kaart afgeknipt (er stak een wit puntje uit de hoek). De regels van de eigenaar voor Glas op de iPhone staan nu in CLAUDE.md. In de simulator gezien: het taakblad en de maillijst. Niet gezien: de widget (de simulator ververst widgets niet), de tijdregel, nieuwe taak, donker. Niet op een toestel gezien.
206. **Nieuw app-icoon op de iPhone; Mac Glas: knoppen van alle vensters in glas (ronde half af)** (14 dec, op verzoek van de eigenaar). iPhone: het gewone icoon van de app is het nieuwe icoon van de eigenaar (lichte en donkere variant in `AppIcon`, beeldvullend gemaakt uit zijn twee bestanden); iOS wisselt zelf, zonder melding. Het heet Glas in Voorkeuren; Papier is een keuze geworden (`AppIconPapier`). De Mac houdt zijn icoon. Mac: `Shared/Design/WerkButtons.swift` met `werkProminent()`, `werkBordered()`, `glasButtons()` en `glasMenuLabel()`: in Glas is de handeling oranje glas en een gewone knop een glazen capsule; alle 19 knoppen met een systeemstijl zijn omgezet en `glasButtons()` staat op de inhoud van elk venster. Opstelvenster nieuwe mail: iconen in glas, oranje Verstuur, glazen menu Opvolgen en later versturen, rond glazen kruisje op een paneel, panelen met ronde hoeken. Het veld Logo van domein is ook van het Mac-taakblad af. In een testkopie (verzonnen gegevens) gezien in Glas: hoofdvenster, alle tabs van Voorkeuren, nieuwe mail, taakblad, afspraak. **Nog niet gedaan:** de schakelaars en segmentknoppen van macOS in glas (14 segmentknoppen, 31 schakelaars; `GlassTabs` en `GlassSwitch` bestaan al), de keuze Kantoor/Thuis bij een afspraak, de overige vensters (tijd schrijven, stopblad, archief, verbeteringen, handtekening, snippets, menubalk, minitimer, zoeken) en de hele ronde langs de iPhone. Niet op een toestel gezien behalve het icoon (geinstalleerd).
207. **Mac Glas: schakelaars, segmentknoppen en vinkjes van glas** (14 dec, op verzoek van de eigenaar). `glasButtons()` zet in Glas ook de schakelaars op `GlassSwitch` (`GlasSwitchToggleStyle`); `WerkSegmented` vervangt elf segmentknoppen door `GlassTabs` (Voorkeuren, menubalk, afspraak Kantoor/Thuis, handtekening, kolomicoon, verbeteringen); `werkSwitch()` en `werkCheckbox()` voor de plekken met een vaste systeemstijl. Niet omgezet: de uitlijning met iconen en de regelafstand in de handtekening-editor, de snelle invoer buiten Glas, en de keuzelijsten, schuiven, stappers en kleurvakken van macOS. In een testkopie gezien in Glas: Voorkeuren (Weergave, Agenda, Overig), tijd schrijven. Niet gezien: verbeteringen (de testkopie vroeg daar om toestemming van het systeem), archief, dagafsluiting, handtekening-editor, snippets, menubalkpaneel, minitimer, zoeken en alle mailvensters behalve nieuwe mail.
208. **iPhone Glas: maten van de site, snellere beweging, mail met glazen balken (ronde half af)** (14 dec, op verzoek van de eigenaar). `PhSize` legt de maten vast die aan liquidglass.onemorethink.dev zijn gemeten (rij 48, klein 40; blad straal 38, kaart 28; 8, 12 en 16 ruimte; letters 13, 14, 15 en 17) en knoppen, veldregels, spoor, chips, kaarten en putjes gebruiken ze. `PhMotion` is versneld (druk 0,24 s, lens 0,28 s, openen 0,32 s, sluiten 0,2 s). Een geopende mail heeft boven een glazen capsule terug en drie glazen rondjes, onder Antwoord als glazen knop en archiveren als de ene blauwe ronde handeling. Het taakblad en de tijdregel groeien in Glas uit waar je tikt (`phPanel`). In de simulator gezien: maillijst, geopende mail. **Nog niet gedaan:** Zoeken en Voorkeuren hebben nog de tekstknop Klaar bovenaan en hoekige velden (zoekveld, sleutel); de bladen Taak, Tijd, Inplannen, Verplaats en Contact uit een mail (`PhSheetHeader`), mappen, Claude, klantpagina, afspraakblad, Gedaan, stopblad en alle widgets zijn niet nagelopen; de bewegingen zijn niet opnieuw beeld voor beeld bekeken na het versnellen; het ontwerp van de customizer is niet gemaakt. Niet op een toestel gezien.
209. **iPhone Glas: maillijst krimpt bij scrollen, bord met kolomnaam als titel, tijd starten met schuiven, begin en einde van een tijdregel** (14 dec, op verzoek van de eigenaar). Mail: scrol je omlaag, dan zwiept de titel naar links weg en blijft er één rij knoppen over (de mailbox als oranje glazen knop met de andere mailboxen erachter, zoeken, mappen, kiezen, voorkeuren, filter); de sterren tonen dan alleen het onderwerp. Bovenin komt alles terug. Bord: altijd kolommen (de schakelaar is weg), de titel is de naam van de kolom in beeld in oranje, toevoegen met een grote oranje glazen plus rechtsonder; de kolom heeft geen eigen kop meer. Tijd: de startkaart heeft Klant, Case en schuiven om te starten (`PhSlideToConfirm`); zolang er tijd loopt blijft het scherm aan. Tijdregel: een klokknop naast de prullenbak opent Begin en Einde met de wielen, de duur volgt. Opstelschermen stuiteren ook als alles past en het vlak achter het toetsenbord heeft de kleur van het blad. Nieuwe mail: kruisje en versturen in de kop, Cc pas te kiezen vanuit Aan. In de simulator gezien: het bord en de startkaart. Niet gezien: het krimpen van de maillijst (de testmailbox is te kort om te scrollen), schuiven om te starten, begin en einde wijzigen, het toetsenbordvlak, nieuwe mail. **Niet gebouwd:** live voortgang op het vergrendelscherm (Live Activity), Bcc op de iPhone, subtaken verslepen, taakgroepen (ook op de Mac) en een melding per taak. Niet op een toestel gezien.
210. **iPhone: lopende timer op het vergrendelscherm en in het eiland** (14 dec, op verzoek van de eigenaar). Een Live Activity (`TimerLiveActivity` in de widgets, `TimerActivity` in de app, `NSSupportsLiveActivities`) toont klant, case en een klok die zelf doortelt; tikken opent Tijd. Getoond wordt de timer die het laatst gestart is (met "+n" als er meer lopen); bij pauze of stop verdwijnt hij. Bijwerken gaat mee met `WidgetBridge.update`. iOS vraagt de eerste keer op het vergrendelscherm of het mag. De plus op het bord is in Glas een rondje (was een te korte pil). In de simulator gezien: starten met schuiven en de kaart op het vergrendelscherm. Niet gezien: het eiland, pauze en stop, meer timers tegelijk. Niet op een toestel gezien.
211. **iPhone: feedbackronde vanaf het eiland; stoppen met schuiven** (15 dec, op verzoek van de eigenaar). Houd het eiland (of de strook er direct onder) twee seconden vast: de app neemt op (`FeedbackRound`, een oranje lampje met de tijd onder het eiland). Je praat en tikt gewoon door de app; elke tik krijgt een nummer, het moment en een schermfoto met de plek omcirkeld. Nog eens twee seconden vasthouden stopt; de ronde komt als map in iCloud Drive, `Werkbank/Verbeteringen/Ronde <datum tijd>/` met `ronde.md` (de tekst, [n] achter het woord dat je zei toen je tikte) en `n.jpg`. Claude leest die map op de Mac (staat in CLAUDE.md). Inspreken moet aan staan (Voorkeuren); de testmodus schrijft in de lokale map. Tijd (Glas): de lopende timer heeft een rond pauzeknopje en "Schuif om te stoppen" (daarna het blad met de details); de schuif is opnieuw gebouwd naar Slide to Confirm van de site (baan inkt 6%, witte duim met icoon, de opdracht rechts van de duim met een band licht, vulling achter de duim, het eind bevestigt zonder loslaten). In de simulator gezien: schuiven om te starten en te stoppen; vasthouden onder het eiland vraagt om de microfoon en meldt een weigering. Aanraken óp het eiland zelf deed in de simulator niets. Niet gezien: opnemen, tikken vastleggen, omzetten naar tekst en bewaren in iCloud. Het stopblad zelf is nog niet in Glas nagelopen (kop in kapitalen, tekstknoppen, een hoekig oranje vlak in een ronde kaart). Niet op een toestel gezien.
212. **iPhone Glas: wielen in het stopblad, mailboxen combineren met vinkjes** (15 dec, op verzoek van de eigenaar). Stopblad (Werkzaamheden omschrijven): Van en Tot zijn regels met de wielen (`PhReelRow`), Te factureren is één wiel in stappen van de eenheid (0,25 uur) met een pijltje terug naar de berekende waarde; `phReelBand()` is de omlijsting van een wiel. Maillijst, omlaag gescrold: het menu achter de oranje mailboxknop heeft vinkjes; meer mailboxen aanvinken voegt ze samen, de knop toont de namen. In de simulator gezien: het stopblad met de wielen en het draaien van Te factureren. Niet gezien: Van en Tot draaien, het menu met vinkjes. De kop en de knoppen van het stopblad zijn nog niet in Glas. Niet op een toestel gezien.
213. **iPhone Glas: stopblad toont het te factureren getal groot met het bedrag** (15 dec, op verzoek van de eigenaar). Het oranje hoekige vlak onderaan is in Glas vervangen door het getal groot (zoals de cijfers op de site) met "u" klein erachter, en eronder lichtgrijs het bedrag (uren × 105 euro, vast in de code) en de gewerkte tijd. In de simulator gezien. Niet op een toestel gezien.
214. **iPhone Glas: Van en Tot op één regel in het stopblad** (15 dec, op verzoek van de eigenaar). Twee tijden naast elkaar met een pijl ertussen; tikken op een tijd opent zijn wiel eronder (één tegelijk). In de simulator gezien. Niet op een toestel gezien. Opgevallen en nog niet gedaan: het volle scherm van een lopende timer (`TijdFocusView`) heeft nog tekstknoppen en een hoekig vak, en de kop en knoppen van het stopblad zijn nog niet in Glas.
215. **iPhone Glas: wielen overal te slepen, stopblad opgeschoond** (15 dec, op verzoek van de eigenaar). De wielen zijn zo breed als hun kaart (`PhReelWheel.align` houdt de cijfers bij elkaar), dus je kunt ook naast de cijfers slepen; geldt voor tijd, datum en Te factureren. Stopblad in Glas: de regel "Eerste start … onafgebroken" is weg, onder het wiel van Te factureren staat lichtgrijs het bedrag (105 euro per uur), Klant en Case zijn 56 hoog met grotere letters. In de simulator gezien (ook slepen aan de rand). Niet op een toestel gezien.
216. **iPhone Glas: mailboxpaneel met glazen vinkjes; Van en Tot even breed** (15 dec, op verzoek van de eigenaar). De oranje mailboxknop opent een eigen paneel in plaats van het systeemmenu: per mailbox de naam, het aantal ongelezen en erachter een glazen vinkje (`PhCheck`); de hele regel is de knop, meer aanvinken voegt samen. Met het paneel open blijft de kop staan (kiezen maakt de lijst korter en sloot het paneel). Regel in CLAUDE.md: vinkje van glas, altijd achter de naam, hele regel tikbaar. Stopblad: de pillen Van en Tot zijn even breed over de hele regel met gelijke rand. In de simulator gezien: de gekrompen maillijst, het paneel en twee mailboxen combineren. Niet gezien: de nieuwe pillen Van en Tot. Niet op een toestel gezien.
217. **iPhone Glas: detailronde over het hele scherm (raster, geen tekstknoppen, geen voorbeeldteksten)** (15 dec, op verzoek van de eigenaar: "dit soort schoonheidsfoutjes moeten eruit, overal"). Regels staan in CLAUDE.md (raster 16, rond in een ronde hoek even ver van boven als van opzij, knoppen zonder tekst, Klaar = vinkje, vinkje achter de naam, geen voorbeeldtekst). Gedaan en in de simulator gezien: **Mail** lijst (avatar 14/14, naam recht boven onderwerp, kop en tabbalk op 16, sterrenband met lucht en afgeknipt, pen op 30/14), bericht (kaart op 16, vijf ronde gereedschappen van rand tot rand, onderin antwoord/allen/doorsturen rond en archiveren blauw, "1 bericht" weg), opstellen (tekst op de lijn van de veldnamen, Van met keuzepaneel), zoeken (ronde balk met vinkje, wissen en zoeken; mailboxen als hetzelfde oranje spoor als boven de lijst: tikken kiest één, vasthouden zet erbij), mappen (ronde terugknop, iconen per map, kaarten afgeknipt), filter als keuzepaneel (`PhChoicePanel`, `PhPickButton`). **Tabbalk** alleen iconen. **Agenda**: rooster als ronde kaart op 16, ronde afspraken met ronde kleurstaaf, weergave als vier iconen (1, 3, 5, lijst) in plaats van een menu, lijst met kaarten afgeknipt, afspraak met ronde iconen onderin, bewerken met `PhTimeSpan`. **Tijd**: ronde plus rechtsonder, keuze inspreken/typen als één rij, tijdregel met Van → Tot en duur als wiel, stopblad met titel en ronde balk, volle scherm met ronde wijzerplaat en schuif. **Bord**: kolom begint op 16, taakblad op 20 en zonder voorbeeldtekst. **Voorkeuren**: vinkje, regels op 20, sleutelveld rond. Verder: bladen (`phPanel`) laten de pagina erachter weer zien (de achtergrond van het blad dekte het hele scherm), klantnamen en aantallen grijs in plaats van blauw (`Ph.tag`), logo zonder beeld is een rondje, een adres krijgt geen hoofdletter meer. **Nog niet nagelopen:** bladen vanuit een mail (taak, plan, tijd, contact, Claude, "…"), kiezen-modus, Gedaan, nieuwe taak, tijd invoeren met inspreken, week in Tijd, welkom, Donker, liggend, widgets, en de hele Mac. Niet op een toestel gezien.
218. **Vervolg detailronde: bladen bij een mail, kiezen-modus, donker, eerste Mac-punten** (15 dec, op verzoek van de eigenaar). iPhone Glas: de bladen bij een mail (taak, tijd, plan, verplaats, afzender) zijn compact met één kader (`PhActionFrame`) en ronde knoppen; de kolomkeuze bij "taak uit mail" viel weg omdat de kolommen pas bij het openen van het bord werden aangemaakt (nu bij het starten van de app). Geen menu "Meer" meer in een bericht: verplaatsen en prullenbak zijn knoppen. Kiezen-modus: vinkje even breed als de avatar, gekozen regel oranje getint, ronde iconen onderin. Claude-blad opgeschoond. "Hele dag" is een vinkje achter Van → Tot (`PhTimeSpan(allDay:)`). Geen voorbeeldtekst meer in lege velden (`Ph.hint`), lege lijsten tonen een streepje (`Ph.empty`). Tijd-week met ronde staven. Donker: de schuif had een wit icoon op een witte duim (hersteld, `Ph.stopFill`). In de simulator gezien, licht en (Mail, Agenda, Tijd, taakblad) donker. **Mac Glas:** kolomnaam op de rand van de kaarten, knoppen in een kaart 12 van elke rand, ronde kleurstaaf en rondere hoeken in agenda-afspraken, Werkdagen in Voorkeuren tonen weer welke dagen aan staan (`werkChipToggle`). Gezien in een testkopie: hoofdvenster en Voorkeuren › Agenda. **Nog niet nagelopen:** de rest van de Mac (alle andere voorkeurentabs, afspraak, taak, tijd, mailvensters, menubalk), iPhone liggend, widgets, welkom, Etiket na deze ronde. Niet op een toestel gezien.
219. **Mac Glas: wat van macOS blijft krijgt het accent** (15 dec). `glasButtons()` zet ook `.tint` op het accent, zodat schuiven en keuzelijsten in Voorkeuren oranje zijn in plaats van blauw naast oranje schakelaars. Alle voorkeurentabs in een testkopie bekeken (vóór deze wijziging); de wijziging zelf is niet lokaal gebouwd: Xcode is op 15 dec om 04:23 vanzelf bijgewerkt naar 27.3 en bouwt niet meer tot het één keer geopend is (onderdelen installeren, Metal Toolchain). CI bouwt de wijziging wel. Niet gezien.
220. **Mac Glas: velden met ronde einden, rondere vakken** (15 dec, vervolg detailronde). Een veld van één regel is op de Mac in Glas een capsule (`sheetInput`, `entryField`, het veld Klant in het taakvenster); `MailModeMetrics.radius` is in Glas 14 (wielvakken, notities, lijsten in de mailmodus); de kaart bij een afspraak heeft straal 14; het actieve wiel heeft een oranje rand in plaats van zwart; geen voorbeeldtekst bij "nieuwe subtaak". Xcode was vanzelf bijgewerkt naar 27.3: de Metal Toolchain voor 27C47 is opnieuw gedownload (839 MB). Gezien in een testkopie: taakvenster, afspraak bewerken, tijd-popover, snelle invoer. **Nog niet nagelopen op de Mac:** mailvensters en mailmodus (de testmodus heeft geen Gmail), menubalk, minitimer, dagafsluiting, handtekeningen, snippets, zoeken. Niet door de eigenaar gezien.
221. **iPhone: liggend nagelopen** (15 dec, vervolg detailronde). Glas liggend: de inhoud laat rechts ruimte voor de ronde knop (`phFabClearance`), zodat die geen tijd of duur meer afdekt (Mail, Agenda, Tijd); de pijlen vorige/volgende in de Agenda zijn glazen knoppen. Het labeltje van "nu" in de Agenda viel links buiten de kaart (en in Etiket buiten het scherm): het rooster springt zes in. In de simulator gezien: Mail, Agenda, Tijd en Bord liggend in Glas; Mail, Agenda, Tijd en Bord staand in Etiket (ongewijzigd). **Niet gezien:** widgets en de live activiteit in het eiland (niet op het beginscherm van de simulator gezet), het welkomscherm (de testmodus heeft altijd mailboxen). Niet op een toestel gezien.
222. **Nieuwe app-iconen; opnamepuntje; sluiten zonder bolletje; widget Vandaag recht; alleen nog Glas** (15 dec, op verzoek van de eigenaar). Iconen uit `Werkbank-Iconen-120` (map van de eigenaar, niet in git): iPhone licht en donker (`AppIcon`), het Mac-app-icoon (lichte versie, alle maten) en de Dock-iconen van Glas licht en donker. iPhone: zolang de microfoon opneemt staat er een rood puntje onder het eiland (`RecordDot`, aan het venster, dus ook boven een blad); het lampje van een feedbackronde is rood. Een opstelscherm of blad vervaagt aan het eind van het sluiten (er bleef een los bolletje over dat nog naar de knop vloog) en sluit zonder veer; de pagina erachter reageert niet meer op het toetsenbord (lijst en tabbalk sprongen bij het sluiten even omhoog). Widget Vandaag: de inhoud stond gecentreerd met links een leeg stuk; de lijst vult nu de breedte. CLAUDE.md: Glas is het thema waar we mee doorgaan; Etiket en de andere thema's krijgen voorlopig geen werk. In de simulator gezien: het nieuwe icoon op het beginscherm, sluiten van een nieuwe mail beeld voor beeld, de widgets in de galerij (in Etiket: het thema komt in de simulator niet bij de widgets aan, nog uitzoeken). Niet gezien: het opnamepuntje (de simulator heeft geen microfoontoegang), de iconen op de Mac. Niet op een toestel gezien.
223. **Glas: verzenden als vlucht met drukgolf, ook bij een nieuwe afspraak; iPhone: mail loopt onder de knoppen door** (15 dec, naar de overdracht "Mail versturen" van de eigenaar, versie 3; daar alleen voor de Mac beschreven, op verzoek ook op de iPhone en bij een nieuwe afspraak). Het vlak kantelt 70° (0–350 ms), staat een halve seconde stil, schiet naar een punt op de helft van de breedte en een derde van de hoogte (850–1030 ms) en daar loopt één golf door wat eronder ligt (tot 1780 ms; straal 170/828 van de kleinste maat, hooguit 14 punten verplaatsing). Gedeeld: `Shared/Design/Verzendvlucht.swift` (`Verzendpad`, de laag) en `Verzendgolf.metal`. Mac: `SendFlight` (doorzichtig venster zonder invoer over het hoofdvenster; afbeelding van alleen het eigen venster, geen schermopname-recht; de golf vervormt een uitsnede die elke 0,1 s ververst en stopt als het venster verschuift), aangehaakt in `ComposeView.closeAfterSend(flies:)` (nieuw, antwoord, doorsturen, los venster; niet bij later versturen) en bij een nieuwe afspraak in `EventDetailView`; paneel en los venster sluiten dan zonder eigen vouw. iPhone: `PhSendFlight` (eigen venster boven de app), bij versturen in `PhoneComposeView` en bij een nieuwe afspraak; het opstelscherm sluit dan zonder krimpen. Verminder beweging: alleen 120 ms vervagen. Afwijkingen van de overdracht: het glas achter het paneel vervaagt met de bestaande 0,2 s (geen eigen klok); bewegingsonscherpte met vier tijdmonsters in plaats van twaalf; geen zeven vervagingsniveaus; bij een antwoord in een paneel is het gesprek meteen weg terwijl het antwoord vertrekt; de uitsnede onder de golf is tot 0,1 s (iPhone 0,25 s) oud. iPhone, gesprek: de knoppenbalk onderaan zweeft boven de mail (de mail brak er recht op af met een grijze strook ertussen). In de simulator gezien (Glas licht): antwoord versturen en nieuwe afspraak, beeld voor beeld. In de Mac-testkopie gezien (Glas donker): nieuwe afspraak, het vluchtvenster beeld voor beeld (kanteling, stilstand, golf, eindbeeld). Niet gezien: mail versturen op de Mac (de testmodus heeft daar geen Gmail en in echte mailboxen wordt niet verstuurd), los venster, ander scherm, volledig scherm, snel achtereen, Verminder beweging, 120 Hz, een lange mail onder de knoppenbalk. Niet op een toestel gezien.
224. **Zoeken in mail: eigen datumreeks** (15 dec, op verzoek van de eigenaar). Periode heeft een keuze "Van–tot" erbij: Mac (zoekvenster van de mailmodus) twee dagwielen "Van" en "Tot en met", iPhone (Zoeken) twee regels met het dagwiel. Beide dagen tellen mee (`MailSearchForm.rangeTerms`: `after:` de eerste dag, `before:` de dag na de laatste; omgekeerd ingevuld wordt gewisseld); de reeks begint op de laatste maand. Test erbij in `MailFoldersTests`. Gezien: de keuze en de wielen in de simulator (Glas licht) en in de Mac-testkopie (Glas donker). Niet gezien: zoekresultaten van een reeks op de Mac (de testmodus heeft daar geen Gmail) en op de iPhone (de verzonnen Gmail filtert niet op datum). De wielen rollen per dag, dus een reeks van jaren terug is ver draaien. Niet op een toestel gezien.
225. **Glas: een nieuwe afspraak landt in de agenda** (15 dec, naar de film "Werkbank-Afspraak" van de eigenaar; vervangt bij afspraken de verzendvlucht van punt 223, die alleen nog voor mail geldt). De kaart van de editor komt iets los, de details vervagen, hij krijgt de tint en de streep van de agenda met titel en tijd, en krimpt in 0,75 s met een boogje naar zijn blok in de agenda; dat blok staat zolang bleek op zijn plek en heeft na de landing kort een rand in het accent. `Shared/Design/Afspraaklanding.swift` (`EventLanding`: de blokken melden hun plek met `.eventLanding`; `Afspraaklanding`: de laag), Mac `SendFlight.land`, iPhone `PhSendFlight.land`. Staat het blok niet in beeld (andere week, hele dag), dan vervaagt de kaart waar hij staat. Verminder beweging: 120 ms vervagen. In de simulator gezien (Glas licht, dagweergave): beeld voor beeld tot en met de rand. In de Mac-testkopie gezien (Glas donker): de kaart getint en krimpend onderweg (twee beelden van de laag) en de afspraak op zijn plek; of de kaart op de Mac precies op het blok eindigt is niet beeld voor beeld gezien. Niet gezien: week- en lijstweergave op de iPhone, de zwevende editor op de Mac, donker op de iPhone. Niet op een toestel gezien.
226. **De agenda schuift naar de nieuwe afspraak; de hele regel zet de cursor (iPhone)** (15 dec). (a) Bij het bewaren van een nieuwe afspraak schuift de agenda naar het uur van die afspraak als dat buiten beeld staat (`EventLanding.arrive`/`arrivalHour`; Mac `AgendaView`, iPhone dag- en weekraster), op de iPhone ook naar de dag als die niet in beeld is; de kaart volgt het blok tot hij landt. Op de Mac niet naar een andere week, en een afspraak buiten de uren van het raster heeft geen blok om op te landen. (b) iPhone: tikken waar dan ook in een veldregel (de veldnaam, de rand, de lege ruimte) zet de cursor in het tekstveld en opent het toetsenbord (`phTapFocus`, in `PhFieldRow` en op de losse velden: klant, zoeken, vraag aan Claude, taaktitel, subtaken, nieuwe taak, uitgevoerd). In de simulator gezien: tikken op "Waar" en "Titel" zet de cursor; een afspraak om 21:00 terwijl de agenda op 08:00 stond landt in beeld. In de Mac-testkopie gezien: de agenda schoof van 14:00 naar 09:45 voor de nieuwe afspraak. Niet gezien: de andere velden dan die in de afspraak-editor, weekweergave iPhone, andere dag. Niet op een toestel gezien.
227. **Mac: beeldmeter en eerste ronde snelheid** (15 dec; opdracht van de eigenaar: de hele Mac-app doorklikken, niets onder 60 beelden per seconde, belasting binnen de perken). Dit is een begin, niet af. (a) `macOS/FrameMeter.swift`: start de app met `-frameMeter <bestand>` en elk beeld van de hoofddraad dat langer dan 1/60 s duurt komt met tijd in dat bestand, net als elke klik, toets en schuifbeweging; zonder het argument doet hij niets. Hij meet de hoofddraad, niet de tekenserver; een systeemblad (`.sheet`, zoals de taakkaart) telt als één lang beeld omdat AppKit dat blokkerend animeert, dat is geen echte hapering. De testtool zelf geeft ook haperingen (toegankelijkheid uitlezen) vlak vóór elke klik: die niet meetellen. (b) Verholpen: `TeamViewerWatcher` las elke 3 seconden op de hoofddraad de vensterlijst van het hele systeem (25–45 ms hapering, ook in rust); dat gebeurt nu buiten de hoofddraad. In rust daarna: 120 beelden per seconde, geen trage beelden, ±1% processor, ±180 MB. (c) De kaart bij een afspraak met adres komt 0,35 s na het openen van de editor (Kaarten tekent zijn eerste beeld op de hoofddraad): openen ging van ±250 naar ±180 ms; de kaart geeft daarna nog ±50 ms. (d) Gemeten in de testkopie (Glas donker, Release én Debug scheelt weinig: de tijd zit in SwiftUI zelf), nog NIET verholpen: afspraak-editor openen ±180 ms (koud ±320 ms); agenda uitklappen en inklappen 8–13 trage beelden van 20–65 ms; week vooruit/terug 2 beelden van ±40 ms; popover Tijd schrijven ±100 ms; bij het starten ±145 ms na 3 s (WebKit opwarmen) en ±120–240 ms na ±5 s (oorzaak niet gezocht). Schuiven in de agenda en editor sluiten: geen trage beelden. Niet gemeten: mailmodus en alles met mail (de testmodus heeft op de Mac geen mailboxen), Voorkeuren, zoeken, snelle invoer, slepen, typen, de andere thema's, het lichte uiterlijk. Mogelijke volgende stap voor de editor: een stilstaand kaartje (`MKMapSnapshotter`) in plaats van een levende kaart; dat kost het slepen en zoomen in het kaartje.
228. **Mac: snelheid, tweede ronde (meten zonder testtool; nog niets sneller gemaakt)** (15 dec). (a) De testtool vertekent: zijn kliks en schermfoto's geven zelf haperingen. Zonder tool (de app opent zelf, Release) kost de afspraak-editor openen 65–115 ms (eerste keer ±215 ms) en geeft de kaart 0,35 s later nog 60–90 ms; de getallen in punt 227(d) zijn dus te hoog. Met een lege editor is het ±25 ms: de tijd zit in het opbouwen van de editor zelf (SwiftUI, geen eigen code), verdeeld over alle velden (elk 5–15 ms); er is geen enkele boosdoener. Geprobeerd en teruggedraaid: de editor pas bouwen als zijn maat bekend is (hij bouwt nu eerst smal en dan breed) scheelde ±15% en is het risico niet waard. Wat wel zou helpen maar een grotere verbouwing is: de editor vooraf klaarzetten en alleen tonen, en het kaartje als plaatje (`MKMapSnapshotter`) in plaats van een levende kaart. (b) `FrameMeter`: `-frameMeter log` schrijft de trage beelden en de kliks (geen toetsen) naar het systeemlogboek, zodat het ook in de gewone app (zandbak) werkt: `/usr/bin/log show --last 10m --predicate 'subsystem == "werkbank.beeldmeter"'` (`log` zonder pad is in zsh iets anders). `-frameMeterRonde YES` (alleen testmodus, samen met `-frameMeter <bestand>`): de app opent zelf vijf keer een afspraak en klapt zes keer de agenda uit en in; de regels "ronde …" in het bestand zeggen wanneer. (c) Meten kan alleen met het scherm aan en ontgrendeld: met een vergrendeld scherm tekent macOS niets en staat er geen enkel beeld in het bestand (zo zijn de agenda uitklappen, week wisselen en het venster verslepen deze ronde NIET gemeten; een meting van het verslepen van vóór die ontdekking is ongeldig). (d) Venster verslepen op een grote monitor voelt soms stotterend (eigenaar): oorzaak niet gevonden. In rust doet de app niets (0–1% processor), er is geen code die op het verplaatsen van het hoofdvenster reageert, en de vensterachtergrond staat op "Geen" (geen wazig glas achter de panelen). De hapering van punt 227(b) (elke 3 s) kan het zijn geweest. Vervolg: de eigenaar versleept het venster terwijl de app met `-frameMeter log` draait; staan er dan trage beelden in het logboek, dan ligt het aan de app, anders aan de tekenserver of het scherm (een grote monitor op 60 Hz naast het scherm van de laptop op 120 Hz).
229. **Mac, mail in kolommen: een map als vaste kolom** (16 dec, niet gezien: de eigenaar was een mail aan het opstellen, dus niet in de echte app geklikt; de testmodus heeft op de Mac geen mailboxen). Achter de mailboxen in de kop staat een plusje; het opent een venstertje met de mailboxen en daaronder de mappen (labels) van de gekozen mailbox (`ColumnFolderPicker`, de labels komen uit `MailModeStore.labelsByAccount`). Een klik zet de map vast (`MailColumnsStore.folders`, voorkeur `mailColumns.folders`, gaat mee naar andere Macs) en zet hem als kolom erbij. De map staat daarna als knop achter de mailboxen en werkt als een mailbox: klik toont alleen die, ⌘-klik zet hem erbij of haalt hem weg. Rechtsklik op de knop › "Map weghalen". Een mapkolom is om te bekijken: er valt geen mail op te laten vallen; archiveren, weggooien, ster en slepen naar een mailbox werken op de mails erin zoals in een inbox. Na archiveren of weggooien haalt de mapkolom zichzelf na 2 s opnieuw op (gearchiveerd blijft in de map staan, weggegooid verdwijnt). Nog te bekijken: het plusje en het venstertje in Glas (licht en donker), een lange lijst mappen, en de kop van een mapkolom (mapnaam met de mailbox erachter). De knoppen in het venstertje en "Map weghalen" hebben tekst (de Mac-knoppen zijn nog niet omgezet naar iconen).
230. **Geluiden: tien voorstellen** (16 dec, niet beluisterd). `Geluiden-voorstel/Verzenden en afspraak/` (niet in git, net als de eerdere voorstellen): vijf voor "mail verzonden" (Zwiep, Lift, Glij, Vouw, Ver) en vijf voor "afspraak gemaakt" (Land, Stempel, Klik-klak, Belletje, Plof), met `Luisteren.html` en `maak.py` (maakt ze opnieuw). Nog niets in de app: verzenden speelt Rimpel, een nieuwe afspraak is stil. Na de keuze: het bestand naar `macOS/Sounds`, `MailSounds.sent` aanpassen en bij "Afspraak opgeslagen" afspelen; de iPhone heeft nog geen geluiden.
231. **Mac, opstellen: het Van-veld als glazen keuze, met Tab en ⇧Tab** (16 dec, niet gezien: de testmodus heeft op de Mac geen mailboxen en de eigenaar was in de echte app een mail aan het opstellen). ⇧Tab vanuit Onderwerp ging naar Cc, omdat het menu bij Van geen focus kon krijgen. In Glas is Van nu een glazen knop in het accent (`ComposeView.fromSelect`) die de focus krijgt; met de focus (Tab, ⇧Tab of een klik) zwelt hij uit tot de lijst met alle adressen onder elkaar: het gekozen adres in het accent, de rest helder glas. ↑ en ↓ kiezen, ↩, spatie of Esc gaan door naar het onderwerp, een klik op een adres kiest het en gaat ook naar het onderwerp. De regel groeit mee (het onderwerp schuift op), er hangt niets over de tekst. Het is niet de Select van liquidglass.onemorethink.dev met de hals die rekt en knapt: alleen een veer waarmee de lijst uit de knop groeit. De andere thema's houden het menu. Te bekijken: of Tab vanuit Cc en ⇧Tab vanuit Onderwerp echt op Van landen, de uitlijning van "Van:" met de knop, en het donkere uiterlijk.
233. **Verzenden: geluid Vouw op de drukgolf, grotere drukgolf** (16 dec, niet gezien en niet gehoord in de app). Mac: het geluid na versturen is Vouw (`macOS/Sounds/Vouw.wav`, Rimpel.wav is weg): papier dat wegschiet en een volle plof, harder dan de andere geluiden (piek 0,85 tegen 0,5). In Glas speelt `SendFlight` het zelf: het begint 0,2 s voor de inslag (als het vlak de diepte in schiet), zodat de plof op het begin van de drukgolf valt (`MailSounds.sentThump`); `GmailSession.send` speelt het alleen nog als er geen vlucht vertrekt (ander thema, gepland verstuurd, geen hoofdvenster). De drukgolf is groter, ook op de iPhone: straal 300/828 van de kortste zijde van het venster (was 170/828) en de grootste vervorming 24 punten (was 14). Het voorstel in `Geluiden-voorstel/Verzenden en afspraak/` (niet in git) heeft dezelfde Vouw; `maak.py` maakt hem. Te bekijken: of de plof echt op de golf valt, of de golf niet te groot is op de iPhone, en of het bijhouden van het grotere stuk venster (elke 100 ms) geen beelden kost. De iPhone heeft nog geen geluid; het geluid voor een nieuwe afspraak is nog niet gekozen.
234. **Mac: geluid Plof bij een nieuwe afspraak** (16 dec, niet gehoord in de app). `macOS/Sounds/Plof.wav` (gekozen door de eigenaar uit het voorstel): zakt naar zijn plek en stuitert zacht na. In Glas speelt `SendFlight.land` het zo dat de plof (0,16 s na het begin, `MailSounds.addedThump`) valt als de afspraak in de agenda landt; zonder landing (ander thema, geen hoofdvenster) of met Verminder beweging meteen na het opslaan. Alleen bij een nieuwe afspraak uit de editor, niet bij wijzigen, en niet bij een afspraak die op een andere manier ontstaat (mail naar de agenda slepen, uitnodiging aannemen). Geen voorkeur om het uit te zetten. Te beluisteren: of de plof op de landing valt en of hij niet te zacht is naast Vouw (piek 0,5 tegen 0,85). De iPhone heeft nog geen geluid.
235. **Mac, opstellen: Van opent met een klik, dicht oranje tekst, ⇧Tab uit de tekst** (16 dec, niet gezien: de testmodus heeft op de Mac geen mailboxen en de eigenaar was in de echte app een mail aan het schrijven). Bij 231 opende een klik op Van de lijst niet (de knop wiebelde alleen): de lijst hing aan de focus, en die bleef niet op Van. Nu staat de lijst open via een eigen stand (`ComposeView.pickingFrom`): een klik op het adres of Tab/⇧Tab naar Van opent hem, een ander veld kiezen sluit hem. Dicht is Van weer gewoon oranje tekst; open zijn het glazen opties met het gekozen adres in het accent. ⇧Tab in de tekst van de mail gaat naar Onderwerp (`ReplyTextView.onBacktab`; elders, zoals het antwoordblok in een mail, doet ⇧Tab wat het deed). Te bekijken: of de klik nu opent, of ⇧Tab vanuit de tekst op Onderwerp landt en daarna nog eens ⇧Tab op Van.
236. **Mac: het oude verzendgeluid weg** (16 dec, niet gehoord). Bij verzenden speelde naast Vouw ook nog het verzendgeluid van Apple Mail (`SendSound` in `ComposeView.send`, uit 233 over het hoofd gezien). Dat is weg; Vouw (`MailSounds.sent`, via `SendFlight`/`GmailSession.send`) is het enige verzendgeluid.
237. **Agenda: bladeren door de weken zonder haperen** (16 dec, niet gezien met de echte agenda). Twee oorzaken. (1) Het alvast ophalen van de vorige en volgende week schoof de periode op met het aantal getoonde dagen: bij een werkweek van 5 dagen dus 5 in plaats van 7, waardoor de buur nooit in het geheugen stond en elke weekstap EventKit op de hoofdthread ophaalde. `CalendarService.events` heeft nu `step:`; de Mac-agenda geeft 7 (dag: 1), de iPhone-werkweek 7. De 3 dagen-weergave op de iPhone bladert onregelmatig (over het weekend) en haalt soms nog op tijdens het bladeren. (2) Een paar seconden na het starten laadde het spraakmodel (WhisperKit) zijn tokenizer op de hoofdthread: een beeld van ~220 ms, dat in de meting op de eerste weekstap viel. `WhisperModel.load` draait nu los van de hoofdthread. Gemeten in de testmodus (`-frameMeter log -weekStepTest YES`): eerst 221 ms en 62 ms bij de eerste stappen, nu één beeld van 67 ms in zes stappen; in de profiler is daarbij geen werk van de app op de hoofdthread te zien (waarschijnlijk tekenwerk van het systeem), niet verder uitgezocht. Te bekijken: bladeren in de echte agenda op de Mac.
238. **Glas: selectie lichtblauw** (16 dec, niet gezien). Op verzoek van de eigenaar is de selectiekleur van Glas #CCDCF1 in plaats van oranje op 14 %; in donker #22324A (zelf gekozen, niet gevraagd). Het is de themarol Selectie, dus alles wat die gebruikt verandert mee: de gekozen mail in de lijst en de kolommen (aanwijzen op 50 %), bijlagen, de mailmodus, de menubalk. Het accent blijft oranje.
239. **iPhone: Vouw en Plof** (16 dec, niet gehoord). `iOS/Phone/PhoneSounds.swift` speelt dezelfde wav's als de Mac (in `project.yml` als resource bij de iOS-app) als systeemgeluid: volgt de stilschakelaar en raakt de audiosessie van het inspreken niet. Vouw bij versturen (`PhoneCompose`), in Glas met de plof op de drukgolf; Plof bij een nieuwe afspraak (`AgendaEventEditor`), in Glas op de landing; met Verminder beweging of zonder vlucht meteen. Gebaseerd op de vaste tijden (`Verzendpad.inslag`, `EventLanding.duur`), niet gemeten op het toestel.
240. **Maandagenda: inplannen** (16 dec, niet gezien). In de maandagenda kon je kijken en bladeren, maar niets inplannen: de weekpagina's gaven `DayColumn` geen `onCreate`. Nu span je net als in de weekagenda een tijdvak op met slepen over een leeg stuk; de nieuwe afspraak opent in het zijpaneel (`PanelKind.newEvent`, `EventDetailView` met `.new`), zoals een bestaande afspraak daar al opende. Niet nagelopen: waar de landing (Glas) heen vliegt terwijl de maandagenda open staat; die zoekt het blok in de weekagenda eronder.
241. **Maandagenda: de nieuwe afspraak landt zichtbaar** (16 dec, niet gezien). Bij 240 zocht de landing het blok in de weekagenda onder de maandagenda. Nu melden de blokken in de maandagenda hun plek apart (`EventLanding.monthFrames`, via `\.inMonthAgenda` in `DayColumn`) en kiest de landing die zolang de maandagenda open is (`EventLanding.target`).
242. **Adresboek (⌘4) en contacten onder de mail** (16 dec, in de testmodus gezien op de Mac, niet met echte contacten). Naar het ontwerp "Werkbank adresboek". `macOS/AddressBook/`: `AddressBookStore` leest alle adresboeken die macOS kent (iCloud, en Google of Exchange als die in Systeeminstellingen › Internetaccounts met Contacten aan staan; geen eigen Google-koppeling, daarvoor zou de Gmail-login een extra scope en opnieuw toestemming nodig hebben) per kaart, niet samengevoegd. Vier tabbladen: Contacten (adresboeken, lijst, kaart; rechtsklik op een adresboek: "Nieuwe contacten hierin", ster = standaard), Suggesties (wie je de laatste 30/60/90 dagen mailde en nog niet in het adresboek staat; gegevens uit de handtekening van de nieuwste mail; + voegt toe aan het standaardadresboek of voegt samen met wie het al is), Uit mail bijwerken (afzenders en/of ontvangers, per tien met wat er nieuw is, aan te vinken), Synchroniseren (twee adresboeken naast elkaar, beide kanten aangevuld, dubbele kaarten samengevoegd; Outlook-links `ms-outlook:` weghalen). De logica staat in WerkbankCore (`AddressBookLogic.swift`, met tests): zelfde persoon = gedeeld e-mailadres, telefoonnummer, of voor- en achternaam met hetzelfde of geen bedrijf; bij samenvoegen blijft wat er staat en gaat een afwijkende naam, bedrijf of functie naar de notitie. **Let op:** macOS geeft een app de notitie van een contact alleen met de entitlement `com.apple.developer.contacts.notes` (aan te vragen bij Apple). Zonder die entitlement voegt de sync een groep met twijfel niet samen (blijft dubbel, staat onder Twijfel met een melding). Vóór elke wijziging of verwijdering gaat een vCard van de oude kaarten naar Application Support/Werkbank/Adresboek-reservekopie. De contactenkolom staat onder het Mail-paneel (de helft van de kolom), uit te zetten in het menu Weergave › "Contacten onder de mail". Niet gedaan: elke dag vanzelf synchroniseren, ongedaan maken in het venster. Testen: `-memoryStore -adresboek [-adresboekTab Synchroniseren] [-gmailVisible YES]`.
243. **Adresboek: crash bij ⌘4 opgelost** (16 dec, in de testmodus gezien, niet met echte contacten). Zonder de entitlement voor de notitie laat macOS de notitie stil weg; `CNContact.note` lezen gaf dan een uitzondering en de app viel om. `AddressBookStore` kijkt nu eerst met `isKeyAvailable(CNContactNoteKey)`. Er is niets aan de echte contacten veranderd.
244. **Adresboek gelijk aan het ontwerp** (16 dec, in de testmodus gezien op de Mac). Alle vier de tabbladen en de contactenkolom onder de mail volgen de borden van "Werkbank adresboek": grote titel met aantallen, oranje tabbladen, zoeken, + (nieuw contact, `ContactEditor`) en sluiten rechtsboven; adresboeken per soort (iCloud blauw, Google groen) en groepen; lijst met letters, initialen en stippen per adresboek waar dezelfde persoon in staat; kaart met Mail, Bellen, Bewerken, velden in twee kolommen, "nieuw uit mail" (velden die de laatste 14 dagen via Uit mail bijwerken binnenkwamen), Staat in en Laatste mail. Suggesties als kaarten met filters, telling en Ongedaan; Uit mail bijwerken als tabel per veld met bron (handtekening, onderwerp, datum) en mailboxen; Synchroniseren met Twijfel-tabel, regels en Opruimen. Onderdelen in `macOS/AddressBook/AddressBookParts.swift`. Afwijkend van het ontwerp: periode 30/60/90 d (geen jaar), de eerste drie regels liggen vast. Rechtsboven in de werkbank staat een knop Adresboek naast de maandagenda.
245. **Contactkaart landt in het water** (16 dec, in de testmodus gezien op de Mac, niet in de echte app). Naar `Claude-Contact-water` (niet in git): bij het bewaren van een contact uit een mail wipt de kaart op, valt en verdwijnt onder een waterlijn met een golf door wat eronder staat (`Shared/Design/Watergolf.metal`, `macOS/Waterlanding.swift`, `ContactCardOverlay`). Alleen in Glas; met Beweging verminderen de oude wegvlieg. Niet nagelopen: donkere weergave, kleine vensters. Testen: `-memoryStore -contactWater`.
246. **Dock-icoon** (16 dec, niet gezien). Het limoen icoon in het Dock bij een gesloten app kwam uit de cache van macOS; de app zelf heeft het Glas-icoon. `Scripts/update-and-run.sh` meldt de app nu opnieuw aan (`lsregister -f`). Blijft het limoen, dan `killall Dock`.
247. **Adresboek snel met duizenden contacten** (16 dec, gemeten in de echte app met ruim 6.000 contacten). Met `sample` tijdens scrollen: Suggesties hield de hoofddraad 100% bezig (elke suggestie werd bij elke tekenbeurt tegen alle contacten gelegd), Synchroniseren rekende bij elke tekenbeurt het hele plan uit (~0,7 s), Contacten sorteerde alles opnieuw (~0,9 s), Uit mail bijwerken telde alle mail opnieuw. Nu: zoeken op dezelfde persoon via een register (`ABIndex` in WerkbankCore, met test), sorteren, dubbelen en bedrijfstellingen eenmalig in de achtergrond na elke wijziging (`AddressBookStore.rebuildDerived`), suggesties bewaard tot de contacten of de mail veranderen, het synchronisatieplan in de achtergrond (`SyncTab.analyse`), de kandidaten van Uit mail bijwerken eenmalig per instelling. Na de wijziging is het adresboek bij scrollen minder dan 1% van de hoofddraad. Contacten met alleen een telefoonnummer tonen dat nummer als naam (eerst lege regels).
248. **Elke dag vanzelf synchroniseren** (16 dec, niet gezien). Vinkje bij Synchroniseren › Regels (`addressBook.dailySync`, standaard uit). De app kijkt elk uur (vanaf het starten van het hoofdvenster) of de laatste sync meer dan 23 uur geleden is en synchroniseert dan de twee gekozen adresboeken, met de gewone reservekopie vooraf en een melding met het aantal kaarten. Niet in de testmodus.
249. **Suggestie openen: wat er nu staat, wat er bij komt, welke kaarten** (16 dec, in de testmodus gezien zonder bestaande kaarten, niet met echte contacten). Klik op een suggestiekaart: bovenaan wat de mail zegt, daaronder elke kaart van die persoon in al je adresboeken (`ABIndex.all`) met per veld "erbij" of "wijzigt" en een vinkje. Bijwerken verwerkt de aangevinkte kaarten; staan er in één adresboek meerdere kaarten van die persoon, dan worden die eerst één (`ABUpdatePlan` in WerkbankCore, met tests; de rest gaat weg, vooraf in de reservekopie). Zonder de entitlement voor de notitie worden kaarten met tegenstrijdige gegevens niet samengevoegd, alleen elk aangevuld. Geen ongedaan maken voor deze handeling. Testen: `-memoryStore -adresboek -adresboekTab Suggesties -adresboekDetail YES`.
250. **Adresboek bewaard op schijf** (16 dec, niet gezien). De contacten zoals de vorige keer gelezen (`Application Support/Werkbank/Adresboek-cache.json`) staan meteen in beeld; daarna wordt vers gelezen en de cache bijgewerkt. Kaarten uit de mail (handtekening, onderwerp, datum) blijven twee weken bewaard (`Adresboek-mailkaarten.json`), zodat Suggesties en Uit mail bijwerken niet elke keer alle mails opnieuw ophalen. Niet in de testmodus.
251. **Adresboek is een weergave, geen eigen venster** (16 dec, in de testmodus gezien). ⌘4 (en de knop in de werkbalk, en een klik in de contactenkolom) zet het adresboek over het venster dat voor staat, zoals de kolommen; terug met "‹ Zwoegbank", het kruisje, Esc of ⌘1.
252. **⌥⌘N: nog een Zwoegbank-venster** (16 dec, het tweede venster in de testmodus gezien; verhuizen van de mail niet). Elk venster heeft zijn eigen weergave (`WindowViews`): ⌘2/⌘3 zet de mail in het venster dat voor staat (stond hij in een ander venster, dan verhuist hij), ⌘1 laat de mail in het andere venster staan. De mail en het adresboek bestaan één keer: twee vensters met elk de mail gaat niet. Open mailpanelen, zoeken en meldingen staan in het venster dat het laatst voor stond.
253. **Concept elke 10 seconden naar Gmail** (16 dec; iPhone in de simulator gezien: één concept in Concepten, niet twee; Mac niet gezien, de Mac-testmodus heeft geen Gmail). Mac (`ComposeView`): naast 4 s na de laatste wijziging nu ook elke 10 s tijdens doortypen, en bij het sluiten van het paneel of venster. iPhone (`PhoneCompose`): nieuw, elke 10 s en bij sluiten (ook Annuleer: wat er staat blijft als concept); een geopend concept wordt bijgewerkt in plaats van verdubbeld; na versturen gaat het concept weg. Aanleiding: een antwoord ging verloren toen de Mac-app om 16:05 crashte (een lus in de opmaak terwijl SwiftUI een venster van maat veranderde; eenmalig, oorzaak niet gevonden).
254. **Mailmodus in elk venster** (16 dec, in de testmodus twee vensters met elk de mailmodus gezien). Elk venster heeft een eigen `MailModeStore` (`store(for:)`); `MailModeStore.shared` is die van het venster dat voor staat (menu's, sneltoetsen, meldingen), weergaven in de mailmodus krijgen die van hun venster via `\.mailMode`. Nieuwe mail, regels en archiveren buiten de app werken alle mailmodi bij. Mail in kolommen en het adresboek bestaan nog één keer.
255. **Werkbalk zonder grijs in een venster dat niet voor staat** (16 dec, in de testmodus gezien). In Glas staat het gedeelde vlak van macOS achter de knoppen rechts uit (`sharedBackgroundVisibility(.hidden)`); elke knop heeft zijn eigen glas.
256. **Wateroppervlak van de waterlanding onderin** (16 dec, niet gezien: de val is te snel voor losse vensteropnames). Het oppervlak ligt vlak boven de onderrand van het venster in plaats van op 83 %; een deel van de rimpel valt eronder weg.
257. **Testmodus Mac zonder venster.** Een testinstantie die je uit Terminal start opent soms geen venster; `open <pad naar de gebouwde app>` erachteraan (heropen, zoals een klik in het Dock) haalt het hoofdvenster.
258. **Archiveren: de open mail zakt in het water** (16 dec, in de testmodus in de mailmodus gezien; in een mailpaneel niet gezien). Glas, zonder "Verminder beweging": archiveer je de open mail (mailmodus, mailpaneel, ⇧⌘A), dan wordt het leesvlak vastgelegd zoals het was en zakt die opname door het water onderin, met de rimpel van de contactkaart (`WaterDrop`, `WaterDropOverlay`; vlakken melden zich met `.waterSinkable`). Eronder staat meteen de volgende mail. Een mailpaneel gaat nu eerst dicht en daarna pas naar Gmail. Testen: `-memoryStore -mailMode YES -archiefDemo YES` (archiveert na een paar tellen de open mail).
259. **Poef in de maillijst** (16 dec, in de testmodus gezien, alleen de lijst van de mailmodus). Gaat een mail uit de lijst (archiveren, verwijderen, verplaatsen), dan zwelt de regel op, vervaagt met een wolkje (`PoofEffect`), en 0,26 s later schuiven de mails eronder met een veer op (`MailModeStore.remove`). De volgende mail is meteen gekozen. Het Mail-paneel en Mail in kolommen hebben dit nog niet.
260. **Poef ook in het Mail-paneel en Mail in kolommen** (16 dec, niet gezien: de testmodus op de Mac heeft geen Gmail). `PoofForEach` (in `WaterDrop.swift`) laat een regel die uit de lijst gaat eerst poefen en schuift de rest daarna veerkrachtig op. Verdwijnen er meer dan drie tegelijk (een andere mailbox, verversen), dan gaat het zonder poef.
261. **iPhone: tabblad Contacten** (16 dec, in de simulator in Glas gezien; niet op een toestel). Een vijfde tabblad onderin (`ContactenHome`): alle kaarten uit Contacten (alleen lezen), een rond zoekveld, en per kaart een blad met de adressen (aantikken begint een mail) en nummers (aantikken belt). Het bijwerken, samenvoegen en de suggesties van het adresboek op de Mac staan er niet in.
262. **Mac: niets aan te klikken na b510170, opgelost** (16 dec). De laag van de waterlanding (`WaterDropOverlay`) lag over het hele venster met een `WindowReader` (een NSView) die alle klikken en hover ving. `WindowReader` laat nu alles door (`hitTest` nil). Niet zelf geklikt in de app, wel de oorzaak gevonden en verholpen.
263. **⌥⌘N in het menu Archief** (16 dec, niet gezien). Twee groepen vervingen `.newItem`; alleen die van de mail (`MailFileCommands`) kwam in het menu. Nieuw venster staat nu daar bovenaan.
264. **iPhone: Contacten bijwerken en samenvoegen** (16 dec, in de simulator gezien met twee verzonnen dubbele kaarten). Eén regel per persoon (kaarten uit alle adresboeken samen, `ABMatch.groups`). Het blad toont wat de nieuwste mail van dat adres toevoegt ("Uit mail") en per adresboek een vinkje; de blauwe handeling werkt bij en voegt dubbele kaarten samen (`ABUpdatePlan`, zoals op de Mac). Rechtsboven een knop met het aantal personen met dubbele kaarten: alles in één keer samenvoegen. Schrijven gaat via `Shared/Services/ContactsIO.swift` (ook de Mac gebruikt dat nu), met eerst een reservekopie als vCard in Application Support. iOS geeft de notitie niet: kaarten die alleen via de notitie samen kunnen blijven apart.
265. **iPhone: na versturen 2,5 s, knopjes rechtsonder** (16 dec, in de simulator gezien). In Glas twee ronde knoppen rechtsonder: Ongedaan maken (met een ring die leegloopt) en Gesprek archiveren. De uitbak wacht 2,5 s in plaats van 6.
266. **iPhone: feedbackronde rechtsboven starten** (16 dec, in de simulator gezien: net onder de statusbalk werkt het, óp de statusbalk niet). Twee seconden vasthouden rechtsboven (bij de batterij), net onder de statusbalk. Het eiland zelf geeft iOS niet aan de app.
267. **Contactkaart uit een mail: eerst kijken, dan goedkeuren** (16 dec, niet gezien). `ContactCapture` zoekt de afzender eerst in alle adresboeken (`AddressBookStore`, op e-mail, telefoon of naam). Staat hij er al, dan toont het kaartje wat nieuw is en onder "Staat in" per adresboek een vinkje ("2 kaarten worden 1"); pas Bijwerken schrijft (`ABUpdatePlan` + `AddressBookStore.apply`, met reservekopie). Een nieuw contact gaat zoals voorheen.
268. **Geluiden bij water en poef** (16 dec, niet gehoord). Zelf gesynthetiseerd met `Scripts/maak-watergeluiden.py` in `macOS/Sounds`: Plons (een mail zakt in het water), Poef (een mail uit de lijst) en Kaart (een contact bewaard: plons en twee zachte tonen). De klap op het water valt op het moment dat de kaart het oppervlak raakt (`MailSounds.play(_:hittingWaterAfter:)`, `splashHit` 0,12 s). Zakt de open mail al in het water, dan klinkt alleen de plons. Op de iPhone Plons en Poef (`PhSounds`).
269. **iPhone: archiveren in het water en poef in de lijst** (16 dec, in de simulator gezien: de mail wipt op en is weg, de lijst staat eronder; de val zelf te snel voor de schermopnames). `Waterlanding`, `Watergolf` (`Shared/Design/Waterlanding.swift`) en `PoofEffect` (`Shared/Design/Poof.swift`) zijn nu gedeeld. `PhoneWaterDrop`: de titel en de mail worden vastgelegd en vallen in een eigen doorzichtig venster boven de app, door het water net boven de tabbalk; de rimpel vervormt wat er dan onder ligt. In de lijst (vegen, kiezen en archiveren, tot drie tegelijk) eerst een poef, daarna verdwijnen de regels met een veer.
270. **iPhone: ongedaan maken na versturen op de plek van de plus** (16 dec, in de simulator gezien, Glas). Na versturen staat rechtsonder, waar de pen of de plus staat (rechts 30, onder 14), een glazen rondje van 58 met het ongedaan-icoon en een oranje ring die in 2,5 s leegloopt (`PhCountdownRing`, per beeld uit de klok). Bij een antwoord staat ernaast een even groot glazen rondje Gesprek archiveren; de blauwe archiveerknop van het gesprek wijkt zolang. Op iOS 26 echt Liquid Glass (`glassEffect`), daaronder `PhGlass`.
271. **Poef klinkt nu als een plopje** (16 dec, gekozen door de eigenaar uit vijf voorstellen). Heel klein belletje dat knapt (520 naar 880 Hz, 0,09 s), veel zachter dan de oude poef; zelfde bestand `Poef.wav` op Mac en iPhone. De nieuwe animatie voor archiveren uit de lijst (letters zakken naar binnen weg, regel leeg, regels schieten omhoog, deuk en terugveren) staat als vier frames op het ontwerp Werkbank iOS, pagina Glas; nog niet gebouwd, wacht op akkoord.
272. **Archiveren uit de lijst: letters zakken weg, deuk en terugveren** (16 dec, op het ontwerp Werkbank iOS, Glas; iPhone in de simulator gezien, Mac niet gezien: de testmodus op de Mac heeft geen mailboxen). Vervangt de poef. `ListRemoval` (`Shared/Design/ListRemoval.swift`): de inhoud van de regel zakt in 14 stroken, links eerst, achterover kantelend, kleiner en wazig weg binnen het kader van de regel (0,22 s); er blijft een kuiltje. Dan het plopje, 80 ms niets, de regels eronder schieten omhoog (veer 0,3/0,8) en de regel erboven wordt ingedrukt (88% hoog, iets breder, schaduwkuiltje onderaan) en veert terug (veer 0,36/0,4). iPhone: maillijst (vegen en kiezen, tot drie mails); Mac: mailmodus, Mail-paneel en Mail in kolommen.
273. **Mac: wegzakken uit de lijst als opname** (16 dec, niet gezien). De regels op de Mac bevatten AppKit-onderdelen die SwiftUI niet in stroken tekent, waardoor er niets viel. Nu legt `SinkAwayEffect` op de Mac eerst een opname van het venster op die plek vast (`WaterDrop.installRowSnapshot`) en laat die wegzakken; op de iPhone zakt de inhoud zelf.
274. **Adresboek, suggestie openen** (16 dec, niet gezien). Bestaat de persoon al: per kaart eerst wat erbij komt ("erbij"), dan wat weggaat, doorgestreept ("weg", zoals Outlook-links, die het samenvoegen al weghaalde maar niet liet zien), dan de rest grijs. Op de kaart in de lijst staan de waarden zelf ("Erbij: … · Weg: Outlook-link"). Een nieuwe: meteen alle velden om te bewerken en te plakken (`ContactFields`, ook gebruikt door Bewerken), Toevoegen bewaart wat er staat. Het tellerblok in de zijbalk is één regel geworden ("207 mensen, 26 al in adresboek"); filteren gaat onder Tonen. Zoeken in mail (de handtekening) doorzoekt al Alle mail, niet alleen de inbox.
275. **Adresboek, plusje op een suggestie** (16 dec, niet gezien). Als de actieknop met sweep van liquidglass.onemorethink.dev, maar binnen de kaart: de kaart buigt even naar het plusje, een ring van vier blauwen gaat vanuit het plusje open, achter de ring staat "Toegevoegd aan …"; daarna gaat de kaart weg en schuiven de andere op (`ABSweep`). ⌘Z zet hem terug. Alleen in Glas.
276. **Adresboek: bijwerken mislukte altijd** (16 dec, opgelost in code, niet op de Mac gezien). De reservekopie vóór elk schrijven las de kaarten als vCard en vroeg daarmee ook de notitie op, waar de app geen recht op heeft: het systeem weigerde de hele vraag ("The operation couldn't be completed"), dus Suggesties, Uit mail bijwerken en Synchroniseren schreven niets meer. De reservekopie is nu JSON zonder notitie (Application Support/Werkbank/Adresboek-reservekopie).
277. **Adresboek: importeren** (16 dec, niet gezien). Onder in de lijst met adresboeken een dropzone (ook klikken om te kiezen): CSV (ook het VoIP-telefoonboekformaat), Excel (.xlsx, eigen kleine zip-lezer), vCard, pdf (tekst, een scan via tekstherkenning) en afbeeldingen (tekstherkenning, tabellen op één hoogte met tabs). Daarna per persoon nieuw / vult aan (met wat erbij komt) / staat er al, aanvinken en verwerken (`ContactImporter.swift`, logica in `ContactImport`). Bedrijfsregels uit het VoIP-formaat (voor- en achternaam = bedrijf) worden een bedrijf. Testmodus: `-adresboekImport <pad>`. De CSV van de eigenaar is bewust niet verwerkt: die wil hij zelf als oefening importeren.
278. **Adresboek: VoIP-export** (16 dec, niet gezien). Knop met de telefoon rechtsboven bij Contacten: wat je ziet als nieuwe_contacten.csv (en niet_geplaatste_contacten.csv met reden) in Downloads, volgens de regels van de eigenaar (`VoIPExport`, met test). +31 en 0031 worden eerst 0, anders vielen bijna alle nummers als buitenlands af. Nooit overschrijven: dan "nieuwe_contacten 2.csv". Regel 10 (nummers uit het huidige VoIP-adresboek overslaan) zit in de logica (`existing`) maar heeft nog geen knop. Nieuw recht: Downloads lezen en schrijven.
279. **Adresboek: raster** (16 dec, in de testmodus gezien: vervangen en bewaren). Knop met het tabelletje: wat je ziet als raster om in te typen (twaalf kolommen, eerste waarde per veld), met zoeken en vervangen (alle velden of één kolom). Wijzigingen blijven bewaard tot "N bewaren"; ⌘Z zet ze terug.
280. **iPhone Contacten: wat weggaat** (16 dec, niet gezien). Bij een persoon staat onder "Gaat weg" doorgestreept wat bijwerken uit de kaarten haalt (zoals Outlook-links). Suggesties en een bewerkscherm zijn er op de iPhone niet.
281. **Mailkolommen: ⌘R ververst** (16 dec, niet gezien).
282. **Mac: één mail opent altijd even breed** (16 dec, niet gezien). De breedte van één paneel (60% van het venster, gecentreerd) wordt niet meer bewaard: smal slepen geldt alleen voor die mail, de volgende opent weer op 60%. Twee panelen naast elkaar en hun verdeling blijven zoals ze waren.
283. **Mac: mail losslepen als bubbel** (16 dec, niet gezien; in de testmodus is er op de Mac geen mail). Het greepje is een AppKit-sleepbron (`MailGrabSource`): het sleepbeeld is een donkere pil zoals de timer-pil (`MailDragBubble`) en schiet bij loslaten naast een doel niet meer terug de app in. Het paneel is dan meteen weg (geen vouw) en op de plek van loslaten blijft de bubbel staan; het losse venster groeit eruit met een veer, zoals de popover van liquidglass.onemorethink.dev (`DuoWindowFold.showBubble`/`grow`, `LooseMailHook`). Met ⌘O verschijnt een los venster zoals altijd.
284. **Adresboek: VoIP-export met regel 10** (16 dec, niet gezien). De telefoonknop bij Contacten is een menu: "Alleen wat nog niet in VoIP staat…" vraagt om het huidige VoIP-adresboek (de export van het platform, CSV of Excel) en slaat elk nummer over dat daarin staat (reden "Staat al in het huidige VoIP-adresboek" in niet_geplaatste_contacten.csv); "Alles" exporteert zoals eerst. Het lezen is nagerekend op een echte VoIP-export van ±3.800 regels (alleen geteld, niets verwerkt): elke regel gelezen, ±3.700 geldige nummers.
285. **iPhone Contacten: lege kaart, vegen en alfabet** (16 dec, in de simulator gezien, niet op een toestel). Een kaart zonder gegevens is niet meer schermvullend leeg: `PhSheetBody` meet een lege inhoud als 0 hoog, dus alleen de naam en de knoppen. Een paneel (`phPanel`, Glas) volgt de vinger omlaag waar je ook begint, ook in de lijst, zolang die bovenaan staat (`PhSheetAtTopKey`); het sluit na een derde van zijn hoogte (hooguit 90 pt) of bij genoeg vaart. Opstelschermen houden alleen het greepje. Rechts staat bij meer dan 20 contacten (en zonder zoekwoord) een alfabet A–Z, 0 (begint met een cijfer) en # (al het andere); tikken of slepen springt naar de eerste kaart van die letter, letters zonder kaarten zijn grijs. De lijst sorteert in die volgorde (`ContactIndex`, accenten tellen als hun letter).
286. **Adresboek: bijwerken en samenvoegen van kaarten met een notitie** (16 dec, niet gezien). Op macOS 26 weigert Contacts het opslaan van een kaart die een notitie heeft als de app geen notitierecht heeft (Core Data-fout 134092, "permission denied" volgens Apple DTS, FB23452026); ook kaarten uit een vCard-import hebben zo'n onzichtbare notitie. Dat recht (`com.apple.developer.contacts.notes`) krijg je alleen op aanvraag bij Apple. Nu: weigert het systeem een opslag, dan probeert `ContactsIO.write` het per kaart, en wat dan nog geweigerd wordt gaat via Contacten zelf (`ContactsScript`, AppleScript met vaste handlers; de gegevens gaan als parameters, niet als scripttekst). Alleen wat verschilt wordt aangeraakt, de notitie blijft staan. De eerste keer vraagt macOS of Zwoegbank Contacten mag besturen (rechten: `automation.apple-events` en een uitzondering voor `com.apple.AddressBook`, in project.yml). Het script is alleen gecompileerd (osacompile), nog niet op een echte kaart uitgevoerd.
287. **Suggesties: afwijzen** (16 dec, kruisje op de Mac gezien, de implosie niet). Op elke suggestie staat links van het plusje een kruisje: afwijzen onthoudt dat je die suggestie niet wilt (de lijst Overgeslagen, terug te zetten met het contextmenu of ⌘Z). De kaart implodeert naar het kruisje (`ABSweep` met `inward`: het golfeffect van het plusje andersom, versnellend naar binnen) en de andere kaarten schuiven op. Buiten Glas of met Verminder beweging gaat hij zonder effect weg.
288. **Suggestie open: elk veld bewerkbaar** (16 dec, op de Mac gezien; opslaan niet geprobeerd). Bij een suggestie die op een bestaande kaart lijkt is elk veld van de kaart zoals hij wordt (erbij en wat blijft) een tekstveld; het kruisje erin maakt het leeg en dan gaat dat veld bij bijwerken weg. Wat Outlook-links zijn blijft doorgestreept ("weg"). De wijzigingen gelden per soort veld en oude waarde (`ABFieldEdit` in WerkbankCore, met test; een adres wordt uit één regel teruggelezen).
289. **Testmodus Mac: verzonnen suggesties** (16 dec). Met `-memoryStore` leest de mailactiviteit niet meer het echte bestand (dat gaf echte adressen in de testmodus) maar vier verzonnen adressen op voorbeeld.nl, en schrijft niets weg. Let op: een testinstantie deelt de voorkeuren (UserDefaults) met de echte app, dus ook de lijst Overgeslagen.
290. **Mac: navigatie met vier knoppen** (16 dec, op de Mac gezien). Links in de werkbalk staan de vier modi als één glazen capsule met iconen: zwoegbank (tegeltjes), mail, kolommen en adresboek; de gekozen is oranje (`ModeSwitch` in MainView). Ze doen hetzelfde als ⌘1–⌘4 (`WindowRouter`); de gekozen nog eens aanklikken doet niets. Het mailpaneel-knopje staat alleen op de zwoegbank, rechts van de vier. Het losse Adresboek-knopje rechts in de balk is weg, en daarmee ook de oude wisselknoppen "‹ Zwoegbank" en "Mail ›".
291. **Afspraak openen in Google Agenda** (16 dec, op de Mac gezien; de eigenaar bevestigt dat de juiste afspraak opent). Bij een afspraak uit een Google-agenda staat op de Mac onderaan een knop naar Google Agenda: in de bewerker (waar een klik op een afspraak opent) het icoon ↗ naast prullenbak en Tijd schrijven, in de leesweergave "Google Agenda" naast Tijd schrijven. De link (`GoogleCalendarLink` in WerkbankCore, met test) gaat naar de afspraak zelf: `calendar.google.com/calendar/event?eid=` met base64 van "afspraak-id agenda-id". Het agenda-id komt uit het CalDAV-pad van de agenda ("/calendar/dav/<id>/events/"); EventKit geeft dat alleen via de niet-openbare `externalID` (valt die weg, dan geen knop). Het afspraak-id: in Google gemaakt is de UID "<id>@google.com"; afspraken van de Mac of iPhone hebben een UUID als UID, en die zet Google om naar "_" plus de base32hex van de UID. Die omzetting klopt: nagerekend op een Exchange-id en door de eigenaar op zijn eigen afspraken geprobeerd. Bij een herhaling gaat de link naar die ene keer (id + "_" + oorspronkelijke begintijd in UTC). Zonder UID gaat hij naar de dag (`/calendar/r/day/j/m/d`). Geen `authuser`: het account staat in de Agenda alleen als "Google". Op de iPhone nog niet.
292. **Mac: maandagenda ⌘5, weken met ⌘←/⌘→, archiefknop weg** (16 dec, niet gezien). De maandagenda gaat open en dicht met ⌘5 (was ⌥⌘A). ⌘← en ⌘→ schuiven een week: in de maandagenda, in de grote agenda, en op de zwoegbank zolang de muis boven de agenda staat (`WeekArrowKeys` in AgendaView; niet terwijl je in een tekstveld typt, daar blijft ⌘← naar het begin van de regel gaan). Het knopje Archief (afgeronde taken) is weg, en daarmee `ArchiveView`.
293. **Mac: vier modusknoppen zoals de knoppen rechts** (16 dec, niet gezien). In Glas lag de capsule met de vier knoppen in het gedeelde glas van macOS (een capsule in een capsule). Nu zijn het, net als rechts in de balk, losse ronde werkbalkknoppen zonder gedeeld glas (`ModeButton` in MainView); de gekozen heeft oranje glas (`glassProminent`). Het mailpaneel-knopje is ook een gewone werkbalkknop.
294. **Adresboek: Outlook-links weg, Contacten in één opdracht per honderd** (16 dec, uitgevoerd in de echte app). Op verzoek van de eigenaar zijn alle `ms-outlook://people/…`-links uit het adresboek gehaald (Synchroniseren › Opruimen › Links weghalen): 1.294 links in 1.253 kaarten, daarna "0 links in 0 contacten"; reservekopie in Application Support/Werkbank/Adresboek-reservekopie (16 dec 22:20). Wat macOS weigert (kaarten met een notitie) gaat nu per honderd kaarten in één AppleScript-opdracht naar Contacten met één keer bewaren (`ContactsScript.update([...])`, `bijwerkenAlle`); een kaart die daar mislukt houdt de rest niet tegen en wordt geteld in de melding. Outlook-links in notities zijn niet aangeraakt (de app mag notities niet lezen).
295. **Bedrijf: suggesties van klanten en uit het adresboek** (16 dec, niet gezien). Het veld Bedrijf op een kaart in het adresboek (en in een geopende suggestie) geeft tijdens het tikken suggesties zoals bij Tijd schrijven: eerst klanten, dan bedrijfsnamen uit het adresboek (`CompanyField`, pijltjes, Tab of Return neemt over, Esc sluit). Die bedrijfsnamen staan ook in de suggesties van het klantveld elders (Tijd schrijven, agenda), na de klanten en alleen als tekst: ze worden geen klant (`ClientDirectory.companies`, gevuld door `AddressBookStore`; het adresboek wordt daarom bij het starten van de Mac-app ingelezen).
296. **Handtekening alleen van de afzender zelf** (16 dec, niet gezien). Bij kaarten uit de mail telde soms de handtekening van iemand anders in het gesprek (jij of een collega: hetzelfde nummer en dezelfde functie bij kaarten van verschillende bedrijven). Nu telt alleen de tekst tot het eerste geciteerde of doorgestuurde bericht ("Op … schreef …:", "Van: … Verzonden: …", ook bij doorgestuurde mail), en een handtekening met het domein van een eigen mailbox telt niet, tenzij de afzender zelf dat domein heeft (`ContactCard.ownPart`, `isOwnSignature`). De opgehaalde kaarten uit de mail worden opnieuw gelezen (nieuw cachebestand `Adresboek-mailkaarten-2.json`).
297. **Ruimte tussen de knoppen in de balk** (16 dec, gezien in een testkopie op de Mac). Zonder het gedeelde vlak van macOS stonden de ronde knoppen links (modi) en rechts tegen elkaar aan; nu 6 pt ertussen (`toolbarGap()`, 3 pt aan elke kant buiten het glas). `ToolbarSpacer(.fixed)` deed hier niets.
298. **Mac: Mailpaneel-knop links naast de verkeerslichten** (16 dec, gezien in een testkopie op de Mac). Op verzoek van de eigenaar staat de knop voor het Mailpaneel (⇧⌘L) nu vóór de vier modi in plaats van erachter. Hij staat er in elke modus, zodat de modi niet verspringen, maar werkt alleen op de zwoegbank; in Mail, Kolommen en Adresboek is hij uitgeschakeld (`navigationItems` in `macOS/MainView.swift`). Uitgeschakeld in een andere modus niet bekeken.
299. **Adresboek: golf ook na verwerken in een geopende suggestie** (16 dec, niet gezien). Met het plusje kreeg een suggestie de blauwe golf en verdween hij; via de geopende kaart (Toevoegen of bijwerken) bleef hij zonder animatie als "Toegevoegd"-kaart staan. Nu krijgt hij na het sluiten van het venster (0,3 s later, anders valt de golf weg achter het verdwijnende venster) dezelfde golf en gaat hij weg (`sweepAway` in `SuggestionsTab`). Alleen in Glas en zonder "Verminder beweging" (`WaterDrop.isOn`), net als het plusje.
300. **Agenda: wieltjes met pijltjes, per dag, klikken zet terug** (16 dec, gezien in een testkopie op de Mac, alleen hoe ze eruitzien; klikken niet geprobeerd). Op verzoek van de eigenaar: de buitenste ribbels zijn kleine pijltjes die oplichten onder de muis. Het dagenwieltje (liggend) gaat per dag, ook met slepen en scrollen: in de weekweergave schuiven de werkdagen één werkdag op (`dayShift`; na vrijdag loopt het door in de volgende week); ⌘←/⌘→ en de knoppen bij de titel blijven per week. Klikken op de ribbels: terug naar deze week vanaf maandag (ook Vandaag zet `dayShift` terug). Het zoomwieltje staat rechtop (ribbels liggend, pijltjes omhoog en omlaag: omlaag is inzoomen); klikken op de ribbels geeft deze week met precies 7 tot 17 uur in beeld (binnen de ingestelde uren; zoom en scrollen in `fitRequest`). De rij met wieltjes is daardoor iets hoger.
301. **Importeren: schermafbeelding van een tabel, bedrijf uit het domein** (16 dec, gezien in een testkopie op de Mac met een nagemaakte schermafbeelding met verzonnen gegevens; niet met een echte). Op verzoek van de eigenaar, die vaak een schermafbeelding van een contactenlijst uit een ander systeem in de importzone zal laten vallen (kolommen Titel, Voorletters, Roepnaam, Tussenvoegsel, Achternaam, Telefoonnr., E-mail, Relatiegroep; zonder kolom Bedrijf). (a) Tekstherkenning houdt de kolommen vast: elke cel komt onder de kop waar hij staat, ook bij lege cellen (`ContactImport.aligned`); Vision-regels met een groot gat worden twee cellen; de kop mag lager staan (tabbladen of "CP" erboven). (b) Roepnaam is de voornaam, Titel doet niet mee, Relatiegroep (en Afdeling) is de functie en niet het bedrijf; "Privé" daar maakt de nummers van die regel thuisnummers. (c) Zonder bedrijf stelt het importvenster per domein een bedrijf voor (meest voorkomende eerst, aan te passen met de klantsuggesties): een klant of adresboekbedrijf met dat domein of dezelfde letters, anders het domein in losse woorden met de Nederlandse en Engelse woordenlijst van macOS (`ClientNaming.companyName`: drukkerijnoord.example → "Drukkerij Noord", ict-beheer.example → "ICT Beheer"; onbekend blijft één woord). Op naam koppelen aan een bestaande kaart gebeurt met dat bedrijf, dus niet meer aan iemand met dezelfde naam bij een ander bedrijf.
302. **Plusknop rechtsboven: kiezen wat je nieuw maakt** (16 dec, gezien in een testkopie op de Mac: openen, ↓↑, Esc en ↩ op Nieuwe mail; afspraak, contact en taak niet geprobeerd). Op verzoek van de eigenaar (punt 9 en 11): de plus opent een glazen menu onder de knop (`NewMenu`, `macOS/NewMenu.swift`) met Nieuwe mail, Nieuwe afspraak (volgend heel uur, een uur lang), Nieuw contact (adresboek, nieuwe kaart) en Nieuwe taak (snelle invoer). Muis of ↓↑ kiezen, ↩ opent, Esc of ernaast klikken sluit. ⌥⌘T maakt nog overal direct een kaart.
303. **Opstellen: Tab en ⇧Tab komen bij Van** (16 dec, gezien in een testkopie op de Mac met twee verzonnen afzenders). Op verzoek van de eigenaar (punt 10 en 11). macOS sloeg Van over in de Tab-volgorde (geen tekstveld); een onzichtbaar tekstveld houdt het er nu in. Tab of ⇧Tab naar Van opent de glazen lijst, ↑↓ kiezen, ↩ (of spatie, Esc) gaat door naar Onderwerp; ↑↓↩Esc via een toetsmonitor in `ComposeView`. Ook opgelost: de lijst was een `Group`, die zijn modifiers aan elk kind geeft, zodat de focus wegviel zodra de lijst openging (daarom deden de pijltjes eerder niets). Testhaak: `-testAfzenders '("a@voorbeeld.nl", "b@voorbeeld.nl")'` geeft in de testmodus op de Mac afzenders (versturen kan daar niet).
304. **Balk: maandagenda als knop, themaknop weg** (16 dec, gezien in een testkopie op de Mac). Feedbackronde 16 dec 23:06 (D5): de maandagenda staat als ronde knop tussen Kolommen en Adresboek (⌘5, oranje als hij open is) en niet meer in het plusmenu; de themaknop is weg (thema kies je in Voorkeuren).
305. **Kaart: lange lijst subtaken ingeklapt** (16 dec, gezien in een testkopie op de Mac). Feedbackronde 16 dec 23:06 (D1–D3): open subtaken staan bovenaan; ingeklapt zie je de eerste drie open en aangevuld met afgevinkte tot vier, met "+N meer". De eerste klik op de kaart (of op "+N meer") klapt uit, daarna opent een klik de kaart; "Minder" klapt weer in. De testmodus heeft een kaart met zeven subtaken ("Offerte werkplekken versturen").
306. **Tijd schrijven: kleiner vinkje, minder knoppen** (16 dec, gezien in een testkopie op de Mac zonder muis erboven; het verschijnen van de plus niet gezien). Feedbackronde 16 dec 23:06 (D4): het vinkje van een regel is zo groot als dat van een subtaak (12); de Claude-knop en de deelknop zijn weg (Dag afsluiten blijft onder ⇧⌘E); de plus voor support verschijnt alleen met de muis boven de kop.
307. **Kolom: grote blauwe plus, nieuwe kaart bubbelt op** (16 dec, niet gezien). Feedbackronde 16 dec 23:06 (D4, D5): in Glas staat met de muis boven een kolom een grote blauwe ronde plus in de kop (veert in); een nieuwe kaart groeit bovenaan uit de hoek van die plus en staat meteen open om te typen.
308. **Adresboek: Contact bijwerken typte één teken per keer** (16 dec, niet gezien; de testmodus op de Mac heeft geen mailsuggesties). Gemeld door de eigenaar: na elke letter in een veld van een geopende suggestie was de cursor weg (met een tik van macOS). Oorzaak: de rijen hadden als id een `UUID()` die bij elke tekening nieuw was, zodat SwiftUI de velden opnieuw maakte; nu op volgorde.
309. **Agenda (Glas): meer ruimte voor de uren** (17 dec, gezien in een testkopie op de Mac; de tijdlijn onder de muis niet geprobeerd). Feedbackronde 16 dec 23:12 (D1). (a) De wieltjes staan in de kop, direct na ‹ Vandaag › (geen eigen rij meer). (b) De hele-dagafspraken staan op de regel met de dagen, naast het dagnummer (dat staat in Glas nu links in de kolom); meerdere op één dag delen de breedte. (c) Het raster loopt door tot onderaan en vervaagt in de laatste 44 pt; de tijdlijn ligt daaroverheen als dunne strook (15 pt hoog, een volle dag 13 pt, half zo hoog als eerst) en is alleen daar aan te wijzen. Een afspraak die tot het eind van de dag loopt, vervaagt onderin mee. De testmodus heeft nu ook verzonnen hele-dagafspraken (di–wo en twee op vrijdag).
310. **Agenda: zoomwieltje korter, dagenwieltje ruimer** (17 dec, gezien in een testkopie op de Mac). Op verzoek van de eigenaar, na 309: het staande zoomwieltje is kort en dicht (vijf ribbels op 18 pt, kleinere pijltjes), zodat het niet boven en onder de knoppen in de kop uitsteekt; het liggende dagenwieltje is ruimer (38 pt, meer tussenruimte). Het meedraaien van de ribbels loopt rond per ribbelafstand.
311. **Agenda: wieltjes zetten eerst klaar, een tegel laat zien waar je landt** (17 dec, gezien in een testkopie op de Mac met de pijltjes; scrollen met een echt muiswiel of trackpad niet geprobeerd: gepost scrollen komt niet in de app aan). Op verzoek van de eigenaar, na ontwerp op het canvas "Werkbank agenda": draaien aan een wieltje (scrollen, slepen of de pijltjes) verschuift de agenda niet meteen; de stappen staan klaar, de agenda wordt even lichter en een glazen tegel naast het wieltje toont het doel. Dagen: rechts bij vooruit, links bij terug, met de week ("Week 52 +1 week", "21 dec – 25 dec") of de dagen ("do 17 – wo 23 −2 dagen"). Zoomen: rechts naast het wieltje, bij inzoomen naar beneden, bij uitzoomen naar boven (boven het wieltje is geen plek in de kop), met de uren in beeld ("07:00 – 09:30", "2,5 uur in beeld"; halve uren). Landen: trackpad en Magic Mouse zodra de vingers los zijn (het uitlopen van de veeg telt niet mee), slepen bij loslaten, muiswiel en pijltjes na 0,45 s stil. Eén muiswieltik is één stap, hoe hard je ook draait (was meerdere); een trackpad elke 28 pt. Richting naar hoe je beweegt, ook met "natuurlijk scrollen": omhoog is uitzoomen (meer uren), omlaag inzoomen; omlaag of naar links vegen is latere dagen. Bij landen met zoomen staat het eerste uur uit de tegel bovenaan. (`AgendaWheel`, `WheelTile`, `dayPreview`, `zoomPreview`, `landZoom` in `macOS/AgendaView.swift`.)
312. **Crash bij de muis op een kolom verholpen** (17 dec; de crash staat drie keer in de crashrapporten van de echte app, 00:15, 00:17 en 00:37; na de fix geen crash meer in een testkopie, de plus zelf niet gezien omdat gepost muisbewegen geen hover geeft). De grote blauwe kolomplus uit 307 is een `GlassButton`; glas zoekt een `GlassPointer` van een glasvlak, en de kolomkop lag niet in zo'n vlak (`Fatal error: No ObservableObject of type GlassPointer found` in `GlassHost.aim`). De knop krijgt nu zijn eigen vlak met `.glassSurface(ThemeStore.shared.rgb(.column))`, zoals de knoppen in de maandagenda en de snelle invoer. Andere glasknoppen die sinds 16 dec zijn bijgekomen (`ABGlassButton`, `MailGlassButton`) geven hun vlak al zelf mee.
313. **Plusmenu: Nieuwe taak opent de snelle invoer op Taak** (17 dec, gezien in een testkopie op de Mac: tabblad Taak staat aan en typen landt in het veld). Was Tijd schrijven. `QuickEntryController.show(task:)`, `QuickEntryView.startWithTask`.
314. **Agenda (Glas): tijdlijn onder de dagen, niet over de uurlabels** (17 dec, gezien in een testkopie op de Mac). De tijdlijn onderaan liep over het laatste uurlabel; hij begint nu na de urenkolom.
315. **Verbruik: minder opnieuw tekenen en rekenen** (17 dec, gebouwd; niet op een toestel gemeten). Na een doorloop van de code van 16–17 dec: (a) de muis op de kop van Tijd schrijven tekent alleen nog de kop opnieuw (`HeaderHover`), niet de hele lijst met de telling in de database; (b) typen in een cel van het adresboekraster rekent zonder zoektekst niet meer alle contacten door; (c) `abPanel` legt zijn schaduw op de vorm in plaats van op de hele inhoud (scrollen in het adresboek hoeft geen vervaging over het paneel meer te tekenen); (d) een mailregel schrijft zijn kader bij scrollen in een doosje in plaats van in `@State` (`SinkAwayEffect`), en het kuiltje van `DentEffect` staat er alleen tijdens het indeuken; (e) een focuswissel (elke appwissel) tekent het hoofdvenster niet meer helemaal opnieuw (`WindowKeyWatcher`; `becameKey` schrijft alleen bij verandering); (f) de opnames van het venster tijdens de verzendgolf gaan buiten de hoofdthread (`DuoWindowFold.imageInBackground`). Stilstaand gebruikt de app in de testkopie ~0% CPU; 20 keer wisselen tussen de modi laat het geheugen niet oplopen (290 MB).
316. **Testdomeinen in WerkbankCore verzonnen gemaakt** (17 dec). In `ClientNamingTests` (en OVERDRACHT 301 en een commentaar) stonden domeinen op .nl die echt kunnen bestaan; nu allemaal op de gereserveerde extensie `.example`. Ze staan nog wel in de geschiedenis van git (commit 8bb3532).
317. **Kolomplus zo hoog als de knopjes op een kaart** (17 dec, niet gezien). Op verzoek van de eigenaar ("veel te groot"): 26 pt in plaats van 40, met een nieuwe glasmaat `GlassButtonSize.xs`.
318. **Maandagenda ⌘4, adresboek ⌘5** (17 dec, niet gezien). Op verzoek van de eigenaar: de toetsen volgen nu de knoppen in de balk (zwoegbank, mail, kolommen, maand, adresboek).
319. **Kleine reparaties na nalezen** (17 dec, gebouwd; niet gezien tenzij genoemd). Badge op Contacten (iPhone) in `Ph.onAccent`; een contact uit een mail bewaren laat het adresboek meteen herladen (nog eens vastleggen geeft dan geen dubbele); ⌘R in de mailkolommen ververst alleen als er geen mail open staat (anders is het allen beantwoorden); "te vinden in het archief" weg uit de melding bij afronden (de Mac heeft geen archief meer); de uitleg "klik: …" uit de tooltip van de wieltjes; ↑↓↩ in Van van een opstelscherm pakken geen toetsen meer uit een ander venster; slepen over de ribbels laat ze gelijk met de vinger lopen; trackpadvingers stil laten liggen landt niet meer (alleen loslaten); de Excel-lezer leest niet buiten een kapot bestand en reserveert geen gigabytes.
320. **Hagelslag: de letters vallen zichtbaar weg** (17 dec, gezien in de iPhone-simulator in Glas; op de Mac niet gezien). De eigenaar zag het wegzakken bij archiveren uit de lijst niet: het duurde 0,22 s met 14 brede stroken. Nu 0,55 s, stroken van ongeveer een letter breed (14–40), elk met een eigen begin, vallend tot achter de onderrand van hun regel; geen vervaging per strook meer (zwaar bij veel stroken). `ListRemoval.sinkTime`, `SinkStrips`.
321. **Archiveren uit een lijst (Mac): opname buiten de hoofdthread** (17 dec, gebouwd; niet gezien). Het wegzakken legde bij elke archivering eerst een opname van het venster vast op de hoofdthread (kan een beeld kosten op het moment dat de animatie begint). Nu op de achtergrond (`DuoWindowFold.imageInBackground`); tot de opname er is blijft de regel gewoon staan. `SinkAwayEffect.snapshot` is async, `WaterDrop.screenRect`. Nog op de hoofdthread: de twee opnames bij de waterlanding van een kaart (`WaterDrop.sink`, `Waterlanding.opname`).
322. **Adresboek leest niet meer dubbel** (17 dec, gebouwd; niet gezien). Vroegen opslaan, de Contacten-melding en vastleggen uit een mail tegelijk om herladen, dan las elk alle contacten opnieuw in. Nu wacht een tweede vraag op de lopende lezing, met hoogstens één ronde erachteraan (`AddressBookStore.reload`/`load`).
323. **Gesprekken openklikken in de maillijst (Mac)** (17 dec, gebouwd naar het canvas "Werkbank threads"; niet gezien: de testmodus op de Mac heeft geen Gmail). In de mailmodus en in Mail in kolommen staat onder het logo van een regel het aantal mails van het gesprek (alleen als het er meer dan één zijn; per zichtbare regel één lichte aanvraag, eerst van schijf, tien minuten onthouden: `MailThreadRowsStore`). Klik erop (of →) en het gesprek klapt open op een witte kaart: de andere mails eronder, nieuwste eerst, elk een regel met afzender (of "Aan: …"), begin van de tekst en datum, op een draadlijn met een stip (oranje = ongelezen). ← klapt dicht (vanaf een mail eronder eerst terug naar de bovenste). J/K lopen ook langs die mails. Mailmodus: een mail eronder aanklikken opent hem rechts in het gesprek en zet hem in beeld (`MailRef.focus`). Kolommen: klik kiest, dubbelklik opent het gesprek als paneel met die mail in beeld; met één gekozen mail werken →, ←, J, K en E nu ook in de kolommen (de toetsen uit Voorkeuren › Sneltoetsen). E archiveert altijd het hele gesprek. Nieuw in Voorkeuren: "Gesprek openklappen" (→) en "Gesprek dichtklappen" (←); ← en → zijn nu als toets toegestaan. De selectie in Glas is nu afgerond (14) en 6 pt binnen de rand. Kern: `MailThreadRows` (volgorde en j/k-stappen, met tests).
324. **Zoeken en mappen laden verder dan vijftig** (17 dec; iPhone gezien in de simulator met de testmailboxen en tijdelijk twee per bladzijde; Mac niet gezien, de testmodus heeft daar geen Gmail). Zoeken liep al via Gmail over de hele mailbox, maar de app toonde per mailbox alleen de nieuwste 50 (Mac) of 40 (iPhone). Nu laadt een lijst verder als je onderaan komt: per mailbox de volgende bladzijde van Gmail (`nextPageToken`), net zo lang als er meer is. Mac: elke lijst van de mailmodus (zoeken, mappen, Postvak IN; `MailModeStore.loadMore`, `GmailSession.mailPage`); verversen laat wat verder geladen is staan. iPhone: de resultaten van Zoeken (`PhoneGmail.searchPage`, lijst nu lazy). De testmailboxen kennen bladzijden (`TestGmail`). Bij meer mailboxen kan een nieuwe bladzijde mails tussen de al getoonde zetten (de lijst blijft op datum). Niet in de kolommen en niet in het voorbeeld van uitgebreid zoeken.
325. **⌘4 vanuit mail, kolommen en adresboek** (17 dec, in de testkopie gezien vanuit de kolommen). De eigenaar meldde dat ⌘4 vanuit Mail in kolommen niets deed: de maandagenda ging open achter de kolommen. Nu gaat ⌘4 (en de knop) eerst naar Zwoegbank en opent daar de maand (`MainView.toggleMonthAgenda`).
326. **Contact uit het zoeken opent in het eigen adresboek** (17 dec, gebouwd; niet gezien: in de testmodus doet een contact in het zoeken niets). Opende eerst Contacten van macOS; nu het adresboek (⌘5) met dat contact gekozen, onder Alle contacten (`SearchStore`, `AddressBookNavigation`).
327. **Eerste vensteropname opgewarmd** (17 dec, gebouwd; gemeten, niet gezien). Gemeten: de eerste vensteropname van het proces kost ~70 ms (4 beelden), daarna <1 ms. Drie seconden na het starten maakt de app één opname van één pixel buiten de hoofdthread, zodat het eerste wegzakken of de eerste waterlanding geen beelden overslaat (`WaterDrop.installRowSnapshot`). Nagelopen en in orde gelaten: het adresboek bouwt zijn lijsten al buiten de hoofdthread en onthoudt de suggesties; ContactsScript bewaart de rest als één kaart mislukt; de paneelbreedte gaat alleen bij nul panelen terug (zoals bedoeld). Nog open: ContactsScript loopt op de hoofdthread (een grote reeks kan het scherm even stilzetten), en het zoeken leest alle contacten apart in naast het adresboek.
328. **Kolommen: een opengeklapt gesprek opent als paneel met alleen de aangeklikte mail; kolommen en uitgebreid zoeken laden verder** (17 dec, gebouwd; niet gezien: de testmodus op de Mac heeft geen Gmail). Klik in Mail in kolommen op een regel van een opengeklapt gesprek (de bovenste of een mail eronder): het gesprekspaneel opent (of het open paneel wisselt), alleen die mail staat open en in beeld, de andere zijn dicht, ook ongelezen (`MailRef.focus`, `MailThreadModel.initiallyOpen`/`focus`). Een dicht gesprek werkt zoals altijd (klik kiest, dubbelklik opent); ⌘- en ⇧-klik kiezen ook in een open gesprek. In de mailmodus zet een mail eronder aanklikken nu ook de andere mails rechts dicht. Een kolom (Postvak IN of map) laadt onderaan de volgende bladzijde van Gmail (`MailColumnsStore.loadMore`, verversen laat het staan), net als de resultaten in het venster van uitgebreid zoeken (`searchPreviewMore`, lijst nu lazy). Het zoeken van de werkbank (`SearchStore`) niet.
329. **Zoomwieltje: ook in een klein venster helemaal uit** (17 dec, in de testkopie gezien bij 1200×760). De eigenaar: in een kleine weergave zoomde het wieltje niet uit tot 07–17. Een uur was nooit lager dan 46 pt; nu 22 (`AgendaView.minHourHeight`), zodat de hele dag past.
330. **Maandagenda is een onderdeel** (17 dec, in de testkopie gezien). De maand bleef op de achtergrond openstaan als je naar mail, kolommen of adresboek ging. Nu is hij een onderdeel zoals de andere (`WindowViews.month`): een ander onderdeel kiezen (knop of ⌘1/2/3/5) sluit hem, en terwijl hij open is is alleen de maandknop oranje.
331. **Uren in Tijd schrijven op één regel** (17 dec, gebouwd; niet gezien). In een smal paneel brak "1,25 u" over twee regels.
332. **Contacten: bijwerken en zoeken lichter** (17 dec, gebouwd; niet getest met echte contacten). (a) Kaarten bijwerken of weghalen via Contacten (`ContactsScript`) liep op de hoofdthread: een grote reeks (bijvoorbeeld "Uit mail bijwerken") zette het scherm seconden stil. Nu in een eigen rij erbuiten, één tegelijk (elke uitvoering maakt een eigen NSAppleScript). Let op bij het eerste gebruik: lukt bijwerken via Contacten niet meer, dan is dit de oorzaak. (b) Het zoeken las alle contacten nog eens apart uit Contacten; nu neemt het die van het adresboek als dat al geladen is.
333. **⇧⌘F zoekt overal; Tab per onderdeel** (17 dec, in de testkopie gezien). Punt 12 van de lijst van 16 dec: ⇧⌘F opent overal het schermvullende zoeken (naast ⌘K). Tab loopt door de onderdelen: Alles, Mail, Contacten, Afspraken, Tijd schrijven en weer Alles; ⇧Tab terug (`SearchStore.cycleSection`). Was: Tab zette alleen Mail aan of uit. Nog niet gedaan uit punt 12: eerst een klant kiezen met suggesties en daarna een zoekterm, en het filter van/naar boven de mail.
334. **Adresboek: samenvoegen met ⌘-klik** (17 dec, in de testkopie gezien met verzonnen kaarten; ⌘-klik zelf niet, want geposte klikken komen in de testkopie niet aan: getest met `-adresboekKies "Jan Vos"`). Punt 6 van de lijst van 16 dec. Met ⌘-klik kies je twee of meer kaarten. Daarna staat onder de lijst een oranje glazen pil "Samenvoegen (n)" (ook ⌘↩). Die opent de editor met de samengevoegde kaart: de volste kaart is de basis (`ABMerge.merge`) en wat afwijkt komt onder "Notitie" te staan. Bewaren (↩ of ⌘↩) werkt de basiskaart bij en haalt de andere weg (`ContactEditor.removing`).
335. **Adresboek: logo van het domein** (17 dec, gebouwd; in de testkopie alleen gezien dat de initialen blijven als er geen logo is). Punt 13 van de lijst van 16 dec. Een kaart met een e-mailadres op een eigen domein toont het logo of favicon van dat domein in een wit rondje, net als de maillijst (`ABAvatar`, via `SenderLogoService`, dezelfde cache). Gratis maildomeinen en standaardpictogrammen, zoals dat van WordPress, leveren niets op; dan blijven de initialen staan. Punt 14 (bedrijfsnamen uit het adresboek in de suggesties) stond er al (295).
336. **iPhone: afspraak openen in Google Agenda** (17 dec, in de simulator gezien in Glas, met een verzonnen afspraak; de link zelf niet geopend). Wat op de Mac al kon (291): in het afspraakscherm van een afspraak uit een Google-agenda staat een ronde knop ↗ in de rij onderin, tussen "In Agenda openen" en Bewerken. Hij opent `event.googleLink` (dezelfde `GoogleCalendarLink`), dus in de Google Agenda-app als die erop staat, anders in Safari.
337. **Zoeken: eerst een klant, van/naar boven de mail, schaduwen heel** (17 dec, in de testkopie gezien met verzonnen klanten en mail; echte Gmail-zoekopdrachten met van/naar niet geprobeerd). De rest van punt 12 van de lijst van 16 dec.
   - Tik je een klantnaam ("stud"), dan staan de klanten erbij als suggestie (`ClientDirectory.suggestions`). Tab neemt de eerste over, net als bij Tijd schrijven; een spatie ook, als een woord van de naam zo begint; klikken kiest een andere. De klant staat daarna als chip in het veld, en wat je dan tikt zoekt alleen binnen die klant: kaarten, subtaken en tijdregels van die klant, afspraken met de naam erin, contacten van dat bedrijf of domein. Mail zoekt van, aan en cc op de domeinen van de klant, en anders op de naam. Backspace in een leeg veld haalt eerst de soort weg, dan de klant.
   - Met Tab in Mail staat erboven Alles · Van · Naar. Met een klant is dat van of naar zijn domeinen, zonder klant van of naar het zoekwoord. Buiten Mail springt het terug op Alles.
   - De zoekmodus snijdt de schaduwen van de kaarten niet meer recht af (ruimte binnen de scrollweergave). Bij ⇥ staat "Volgend onderdeel", of "Klant" als er een suggestie is. Een lege sectie zegt "Niets gevonden" in plaats van "Zoeken…".
338. **Pil Samenvoegen echt rond** (17 dec, in de testkopie gezien). `.glassProminent` geeft standaard een afgeronde rechthoek; met `.buttonBorderShape(.capsule)` is de oranje pil onder de adreslijst nu een pil, zoals Glas vraagt (alles rond).
339. **Klantversie van de Mac-app** (17 dec; in een testkopie gezien in de testmodus met een wegwerpsleutel: licentiescherm met foutmelding, openen met een geldige sleutel, hoofdvenster zonder lamp en timers, Voorkeuren zonder Integraties en Overig, ⌘2–⌘5; daarna het licentiescherm in Glas gezet (capsuleveld gezien; glasknoppen als capsule niet gezien); niet ondertekend, niet genotariseerd, niet bij een klant geprobeerd). Op verzoek van de eigenaar: Zwoegbank voor één medewerker van een klant, met één Google Workspace-account. Zelfde naam en bundle-id; de gewone build verandert niet.
    - **Build**: configuratie `Klant` in project.yml (vlag KLANT, zonder ICLOUD). In de code `Klantversie.aan` (`Shared/Services/Klantversie.swift`, een gewone `Bool`, zodat beide builds dezelfde code compileren). Rechten in `macOS/Klant.entitlements` (geen iCloud, push of microfoon, dus geen profiel nodig voor Developer ID); XcodeGen zet per configuratie altijd het rechtenbestand uit project.yml, daarom geeft het script ze mee (`CODE_SIGN_ENTITLEMENTS=…`). De database staat lokaal in een eigen bestand (`Klant.store`), zodat een proef op de Mac van de eigenaar nooit zijn gesynchroniseerde database opent. CI bouwt de klantversie ook.
    - **Weg in de klantversie**: Tijd schrijven (de lijst, timers op kaarten en bij mail, Reeds besteed, "Toevoegen aan Tijd schrijven", de menubalk, F16; de snelle invoer is alleen Taak), klanten (`ClientDirectory.refresh` doet niets, geen klantenkolom in de mailmodus), Claude (`ClaudeKeychain.read` geeft nil, de knoppen zijn weg, de toetsen Tijd schrijven en Claude-concept staan niet in `MailModeAction.available`), inspreken en feedback (lampje), inactiviteit, TeamViewer-wachter, iCloud Drive-sync, VoIP-export in het adresboek, glasconcept, "GH:" en vdm/ndm bij afspraken en inplannen, het weglaten van "Vrije dagen" vóór 7 uur, vaste mailboxen (gh/support/info/notify, nieuwe mail vanaf support@) en het kantooradres. Zoeken zonder het filter Tijd (ook niet in de Tab-ronde), zonder tijdregels en zonder klantkeuze (Van/Naar boven de mail blijft). Voorkeuren zonder Integraties en Overig. Blijft: Mail, Agenda, Board (met Wacht op klant), Contacten/adresboek, zoeken.
    - **Licentie**: `License` in WerkbankCore (Ed25519 via CryptoKit, met tests): een sleutel "<domeinen>.<handtekening>" in base64url, met één of meer domeinen; alleen mailadressen van precies die domeinen. `Scripts/licentie.sh sleutelpaar` maakt eenmalig de geheime sleutel (in ~/Library/Application Support/Zwoegbank-licentie, nooit in de repo; reservekopie maken) en toont de regel `LICENTIE_SLEUTEL = …` voor Config/Local.xcconfig (de publieke sleutel, via de Info.plist `LicentieSleutel` in de app). `Scripts/licentie.sh maak klant.example [ander.example …]` geeft de sleutel voor de klant. Een domein erbij is een nieuwe sleutel met alle domeinen; in de app is de sleutel dan (nog) niet te vervangen: met de app dicht `defaults write ~/Library/Containers/<bundle-id>/Data/Library/Preferences/<bundle-id> klant.licentie <sleutel>`. In de app (`macOS/KlantLicentie.swift`): het hoofdvenster opent pas na het plakken van een geldige sleutel en inloggen bij Google met een account van het domein; `GmailSession.signIn` weigert een ander domein en trekt de toegang weer in. In de testmodus volstaat de sleutel. Grenzen: wie de Info.plist aanpast en de app opnieuw ondertekent komt erlangs; geen vervaldatum; niet aan één Mac gebonden.
    - **Uitleveren**: `Scripts/klantversie.sh` archiveert (Klant), exporteert met Developer ID, controleert (handtekening, geen iCloud-rechten, licentiesleutel aanwezig), notariseert met het notarytool-profiel `zwoegbank-notaris`, zet het ticket vast (stapler) en maakt `build-klant/Zwoegbank.zip`. Het stopt als de checkout commits van origin/main mist (de klantversie krijgt alle verbeteringen van main). De archiefstap is geprobeerd (met de ontwikkelaarshandtekening); exporteren met Developer ID en notariseren niet.
    - **Google**: de app vraagt alleen `https://www.googleapis.com/auth/gmail.modify` (een "restricted" scope); de agenda loopt via de Agenda van macOS (EventKit), niet via deze OAuth-app: de medewerker zet zijn Workspace-account in Systeeminstellingen › Internetaccounts aan met Agenda (gedeelde agenda's zo nodig aanvinken op calendar.google.com/calendar/syncselect). De beheerder van de klant zet de OAuth-app (op client-id) op Vertrouwd: Admin-console › Beveiliging › Toegangs- en gegevensbeheer › API-beheer › Toegang van apps van derden beheren › App toevoegen › OAuth-app-naam of client-ID. De publicatiestatus van het OAuth-toestemmingsscherm moet In productie zijn (in Testen alleen testgebruikers, en verloopt de toegang na 7 dagen).
340. **Klantversie: agenda's rechtsonder in plaats van Tijd schrijven** (17 dec; de lijst met glazen vinkjes gezien in de testkopie; niet geprobeerd: slepen om te sorteren). Op verzoek van de eigenaar: in de klantversie staat op de plek van Tijd schrijven een lijst van de agenda's (`macOS/AgendaLijst.swift`): kleur, naam en rechts een glazen vinkje; de hele regel zet de agenda aan of uit, dezelfde keuze als de chips boven de agenda (`SettingsKey.agendaHidden`), dus ook in de maandagenda. Slepen zet ze op volgorde (`SettingsKey.agendaOrder`, lokaal); `CalendarService` houdt die volgorde aan (`ColumnOrdering.ordered`, met test), ook voor de chips. Agenda's die in Voorkeuren uit staan komen niet in de lijst. De agenda's komen uit de Agenda van macOS (EventKit), niet uit de Google Calendar-API: zonder het Workspace-account in Internetaccounts staat er niets. De gewone build heeft geen bewaarde volgorde en blijft op naam gesorteerd.
341. **Klantversie: domeinen in de build in plaats van een licentiesleutel** (17 dec, op verzoek van de eigenaar: "die licentietest hoeft niet, als ik maar kan aangeven welke domeinen er mogen worden gebruikt"). Debug en Klant bouwen en de tests slagen. Het inlogscherm is niet gezien: de testmodus slaat het over, en buiten de testmodus deelt de Klant-build de voorkeuren met Zwoegbank (zelfde bundle-id).
   - De Google-domeinen die mogen inloggen staan in `Config/Local.xcconfig` (niet in git) als `KLANT_DOMEINEN = klant.example`, met komma of spatie ertussen. Ze komen in de Info.plist als KlantDomeinen. `License` in WerkbankCore leest alleen die lijst (`domains`) en kijkt of een adres erbij hoort (`allows`, met test).
   - De app opent pas met een Gmail-account van zo'n domein (`LicentiePoort`: label, de domeinen, Inloggen bij Google). Een ander account weigert `GmailSession.signIn`.
   - Weg: de ondertekende sleutel, het hulpprogramma `licentie` en `Scripts/licentie.sh`. `Scripts/klantversie.sh` stopt als KLANT_DOMEINEN ontbreekt.
   - Het echte klantdomein staat alleen in Local.xcconfig, nooit in deze openbare repo.
342. **Tijdlijn af: lege dag een rondje, zelf kiezen welke agenda's meetellen** (17 dec, in een testkopie op de Mac gezien; hover en klikken op de tijdlijn nog steeds niet, want geposte muis komt niet aan). De laatste twee wensen van 13 dec.
   - Een werkdag zonder afspraken is een leeg oranje rondje, één afspraak een puntje, drukker een hoger streepje. Het weekend blijft een grijs bolletje en vandaag de grotere ring.
   - Voorkeuren › Agenda › Tijdlijn: per agenda een vinkje of hij meetelt voor druk of rustig (`SettingsKey.timelineIgnored`). Standaard tellen alle zichtbare agenda's mee. Gezien met Werk uitgevinkt: dan telt alleen Privé.
343. **Agenda: minder haperen bij een sprong naar een verre week** (17 dec, de eigenaar: "nog steeds best stotterend" bij klikken op de tijdlijn). Gemeten in een testkopie met `-frameMeter log` en een tijdprofiel. Elke weekwissel geeft één beeld van 40–90 ms: het moment dat de oude week weg is en SwiftUI de nieuwe opbouwt. In de testkopie is na deze wijziging geen verschil te meten, want daar is geen EventKit. Met echte agenda's niet gemeten.
   - Een verre week (tijdlijn, Vandaag) stond nog niet in het geheugen en werd op het moment van wisselen op de hoofddraad uit EventKit gehaald. Nu haalt `go` de nieuwe week op de achtergrond op terwijl de oude wegschuift (`CalendarService.prefetch`).
   - De tijdlijn telde per dag alle afspraken van 60 dagen (60 × n datumvergelijkingen), bij elke wissel en elke hover. Nu is het één berekening per afspraak.
   - Nog open: het opbouwen van de nieuwe week zelf (alle afspraken worden nieuw gemaakt), 40–60 ms in de testkopie.
344. **Agenda: weekwissel hapert minder** (17 dec, vervolg op het vorige punt; gemeten in een testkopie met `-frameMeter log` en een tijdprofiel, niet op de echte agenda gezien). Bij een losse weekstap ging het trage beeld bij de wissel van ongeveer 60 ms naar 25–42 ms. De eerste stap na het openen en Vandaag zitten nog op ongeveer 70 ms.
   - De dagkolommen en dagkoppen hadden de datum als identiteit, dus bij elke weekstap maakte SwiftUI ze allemaal nieuw (raster, gebaren, sleepvlak). Nu is de identiteit "datum min de stappen die `go` schoof" (`slidSteps`, `columnID`). Een weekstap houdt dezelfde kolommen; een dagstap van het wieltje schuift ze op zoals voorheen (niet opnieuw geprobeerd: geposte scroll komt niet aan).
   - De stand van de schuifbeweging staat in een los object (`WeekSlideState`), zodat wegschuiven en inschuiven niet meer de hele agenda laten doorrekenen.
   - Geprobeerd en weer weggelaten: de afspraken op positie in plaats van op id. Dat scheelde bijna niets.
345. **Werkbank tijdlijn (⌘6), stap 1: opnemen en bekijken** (17 dec, naar het ontwerp "Werkbank tijdlijn" op Claude Design, borden Main en Verticaal; in een testkopie met `-memoryStore` bekeken, horizontaal en rechtop op verschillende zoomstanden; met echte gegevens en het knijpen of ⌘-scrollen zelf nog niet gezien). Een eigen modus naast het adresboek: knop in de werkbalk, menu Weergave › Tijdlijn (⌘6), Esc of het kruisje sluit. Niet in de klantversie.
   - Opnemen (`macOS/Timeline/TimelineStore.swift`, start bij het opstarten): elke 5 s de app die voor staat (`NSWorkspace`) en de titel van zijn voorste venster (`CGWindowListCopyWindowInfo`; titels van andere apps alleen met Schermopname, anders alleen de app), of er in die 5 s muis of toetsenbord gebruikt is (`IdleWatcher.secondsIdle`), en de open TeamViewer-sessies (zelfde filter als `TeamViewerWatcher`). 5 min niets aangeraakt: weg van de Mac, die minuten vallen weg. Klembord: elke seconde `changeCount`; vluchtig (nspasteboard Transient/AutoGenerated) niet bewaard, verborgen (Concealed, 1Password) als "verborgen". De inhoud wordt alleen gelezen als Privacy › Plakken uit andere apps op Sta toe staat (anders vraagt macOS het bij elke kopie); anders staat er "niet gelezen".
   - Bewaard per dag in Application Support/Werkbank/Tijdlijn/jjjj-mm-dd.json in de zandbak (niet in iCloud, niet in git), elke minuut en bij afsluiten.
   - Logica in WerkbankCore (`Timeline.swift`, 14 tests): metingen samenvoegen tot stukken, weg van de Mac afknippen, sessies van ≥ 10 min met onderbrekingen tot 3 min, klant raden (`TimelineClients`: domein of mailadres in de titel via de klantenlijst, klantnaam als heel woord, persoon uit het adresboek met bedrijf, bij TeamViewer ook alleen een voornaam als die bij één bedrijf hoort, telefoonnummer), titels opschonen (zoals Timing doet), klembordsoort.
   - Weergave (`macOS/Timeline/TimelineView.swift`, `TimelineLanes.swift`): kop met dag vooruit en terug, horizontaal of rechtop, Op de Mac, Invoer, Geschreven; kaarten voor sessies van ≥ 10 min (venster, TeamViewer, gesprek) met klant, "via …" en of er een tijdregel overlapt; banen Vensters (open licht, invoer donker, weg gestreept), TeamViewer, Bellen (alleen als er gesprekken zijn), Gekopieerd, Agenda, Geschreven (tijdregels van die dag); tijdstip met de muis over de banen, klikken of de schuif; zoomen traploos rond de muis met knijpen op het trackpad of ⌘ en scrollen, tot 5 min in beeld (`TimelineViewport`; streepjes per minuut, uur, kwartier, naar wat past), scrollen zonder ⌘ schuift door de dag als je ingezoomd bent, en − en + springen naar Dag, 3 uur, 1 uur, 15 min, 5 min; een TeamViewer-venster krijgt de klant zoals de TeamViewer-baan; onder of rechts het venster op dat tijdstip, het klembord in dat venster en de tijdregel. Zonder toegang staan rechtsboven de knoppen Vensternamen en Klembord.
   - Testmodus (`-memoryStore`, `-tijdlijn` opent hem): elke werkdag de verzonnen dag van het ontwerp (`TimelineTestData`), klanten geraden uit de verzonnen klanten en het verzonnen adresboek; er wordt niets opgenomen.
   - Nog niet: stap 2, de voorstellen (Voorgesteld, Alles schrijven, het bord Ochtend in Tijd schrijven). Plakken is niet te zien zonder Invoercontrole (alleen kopiëren staat erop). Bellen heeft geen bron: de VoIP-koppeling is alleen de export van het telefoonboek. Oude dagen worden niet opgeruimd. Zwoegbank zelf heet in de vensterlijst steeds "Zwoegbank" (geen onderwerp van het opstelvenster).
346. **Tijdlijn: nu-lijn en Naar nu** (17 dec, de eigenaar: "kan 'nu' heel duidelijk op de tijdlijn en als een knop dat ik ingezoomd altijd naar 'nu' kan vliegen"; in een testkopie bekeken, horizontaal en rechtop, de knop via toegankelijkheid ingedrukt; met echte gegevens nog niet gezien). Nu is een donkere lijn met een label "Nu 12:50" (horizontaal onderaan, rechtop rechts, boven het oranje tijdstip), die elke 5 s met de klok mee schuift (`TimelineNow`). De ronde knop met het vizier naast − en + (Naar nu) zet het tijdstip op nu en laat wat in beeld is er in een halve seconde naartoe glijden (`TimelineViewport.fly`); zoomen of scrollen onderweg breekt dat af. Op een andere dag springt hij naar vandaag. Op 17 dec nagekeken: sinds de herstart neemt de echte Zwoegbank vensters met titel en klembord met tekst op (alleen tellingen bekeken), Schermopname en Plakken stonden dus al aan.
347. **Tijdlijn, stap 2: voorstellen in Tijd schrijven** (17 dec, de eigenaar: "Maak nu stap 2: de voorstellen in Tijd schrijven"; in een testkopie bekeken: de kaart in Tijd schrijven, aanvinken, schrijven, Overslaan in de tijdlijn, horizontaal en rechtop; ⌘Z niet, het Herstel-menu staat uit zolang de testkopie niet vooraan staat; met echte gegevens nog niet gezien). Werk voor een klant dat de tijdlijn zag (vensters van ≥ 10 min, TeamViewer, gesprekken) en dat nog niet voor de helft onder een tijdregel valt, wordt een voorstel; werk voor dezelfde klant met minder dan 10 min ertussen wordt één voorstel, met de stukken samen als tijd (zonder de gaten en zonder wat al geschreven is) en een korte omschrijving uit de titels ("Kassa storing, Kassa-pc via TeamViewer", zonder Re: en zonder de klantnaam) (`Timeline.proposals`, WerkbankCore, met tests).
   - Tijd schrijven (Mac, niet in de klantversie): bovenaan een kaart met de voorstellen van de vorige dag met opnames (tot een week terug), per klant aan te vinken; de blauwe knop schrijft de aangevinkte als afgeronde tijdregels op de dag van het werk en slaat de rest over; Tijdlijn opent die dag (`TimelineMorningCard`, `TimelineWriter`).
   - Tijdlijn: Voorgesteld in de kop met Alles schrijven; in de baan Geschreven staan voorstellen gestreept met "x u ?"; op een voorstel toont de kaart rechtsonder klant, uren, omschrijving, Overslaan en Schrijven. Overgeslagen voorstellen staan in `Tijdlijn/overgeslagen.json` (14 dagen, in de testmodus alleen in het geheugen).
   - Nog niet: de omschrijving aanpassen vóór het schrijven; een kaart zegt "geschreven" zodra er een tijdregel overlapt, ook als een deel ervan nog als voorstel staat.
348. **Tijdlijn: Appgebruik met een rij per app** (17 dec, de eigenaar: "Vensters moet Appgebruik heten, openklikken toont je de top 6 gebruikte Apps van die dag, (meer als optie) en dan kan ik scrollen door de dag over die Apps waar ook Safari Tabs, Brave tabs, etc worden uitgelezen"; in een testkopie bekeken: open, Meer, ingezoomd en rechtop; scrollen met trackpad en muis niet, geposte gebaren komen in een testkopie niet aan; met echte gegevens nog niet gezien). De baan Vensters heet Appgebruik; klik op de naam klapt eronder een rij per app uit (de zes die die dag het langst vooraan stonden, met het icoon van de app; "n meer" toont ze allemaal), en de stand blijft bewaard. In de rij van een app staat per blok de venstertitel, bij een browser dus het tabblad (`TimelineModel.apps`, `appBlocks`). Liggend scrollen de banen dan onder de uren door: op het trackpad op en neer langs de rijen, opzij door de dag; het muiswiel schuift ingezoomd door de dag zoals voorheen. Rechtop staan alleen de zes, met alleen het icoon boven de kolom. De testdag heeft nu een tabblad meer in Safari en twee in Brave.
   - Nog niet: van een tabblad wordt alleen de titel gelezen, niet het adres (dat vraagt toegang tot de browser per browser).
349. **Agenda: knijpen en ⌘-scrollen zoomen in de uren** (17 dec, de eigenaar: "in de agenda wil ik met trackpad kunnen inzoomen en uitzoomen voor meer/minder uren zichtbaar in de view. met muis met scrollwiel als ik cmd ingedrukt hebt zoomt in de tijdweergave"; in een testkopie bekeken met `-agendaZoomTest 2`: van 06–18 naar ongeveer 09:40–15:40, het midden bleef op zijn plek; het knijpen en ⌘-scrollen zelf niet, geposte gebaren komen in een testkopie niet aan). Boven het raster van de agenda zoomt knijpen op het trackpad of ⌘ met het scrollwiel traploos tussen de hele werkdag en een derde ervan (dezelfde grenzen als het zoomwieltje), en het tijdstip onder de muis blijft onder de muis (`AgendaPinchZoom`). Niet als de tijdlijn, het adresboek of de mail eroverheen ligt.
350. **Tijdlijn: nieuw icoon** (17 dec, de eigenaar koos uit acht voorstellen, eerst de klok met vraagteken, daarna toch de agenda met tijdlijn; in een testkopie gezien in de werkbalk). De knop Tijdlijn (⌘6) in de werkbalk heeft `calendar.day.timeline.left` in plaats van `timeline.selection`.
351. **Tijd schrijven: knop Tijdlijn met het nieuwe icoon** (17 dec, de eigenaar; niet op een toestel gezien, alleen gebouwd). De glazen knop Tijdlijn op de kaart met voorstellen heeft nu ook `calendar.day.timeline.left`, net als de werkbalk.
352. **Opstellen: Van met Tab en ↩, in één bubbel** (17 dec, de eigenaar: "als ik in veld cc zit, en op tab druk, of vanuit onderwerp shift+tab naar van veld hoef je hem niet uit te klappen … als ik in dat veld op enter druk geef je me de selectie … de opties wat subtieler in 1 bubbel … de keuze … met de tekst in het oranje"; in een testkopie met `-testAfzenders` met Tab, ⇧Tab, ↩, ↓ en Esc gelopen, klikken niet: geposte klikken komen in een testkopie niet aan; in Glas). Tab of ⇧Tab naar Van zet het adres in een glazen bubbel, zonder lijst. ↩ of spatie (of een klik) opent in diezelfde bubbel alle mailboxen onder elkaar, als tekst, het gemarkeerde adres in oranje; ↑ ↓ lopen erdoor, ↩ of spatie kiest en gaat naar Onderwerp, Esc sluit zonder te kiezen, Tab loopt verder. De toetsen van Van gelden nu voor het venster waarin het opstelscherm staat (`WindowReader`), niet meer voor het venster dat vooraan stond toen Van de focus kreeg. Van een nieuwe mail is (zoals het al was) support, tenzij in Voorkeuren een andere mailbox bij "Vanuit" staat; bij een antwoord de mailbox waar de mail binnenkwam.
353. **Tijd schrijven: de kaart komt uit een sneetje in het papier** (17 dec, de eigenaar: "een schaduw … waardoor het lijkt alsof de kaart met tijd door een sneetje in papier uit de achtergrond wordt gestoken", daarna "subtieler en iets meer diepte … een flinterdun sneetje"; ontwerp in Design "Werkbank tijdkaart", akkoord van de eigenaar; in een testkopie in Glas licht bekeken, donker niet). In Glas heeft de kaart met tijdregels onderaan geen ronde hoeken meer maar loopt hij een sneetje in (`SlitCard` in `TimeListView`): een haarlijn die naar de uiteinden uitloopt en 7 punten voorbij de kaart steekt, een lichtrandje eronder, de kaart die over de onderste 28 punten donkerder wordt, een zachte schaduw achter de kaart die naar het sneetje toe verdwijnt en een flauwe schaduw onder de onderlip. In donker dezelfde opbouw met sterkere schaduw en een zwakke lichtrand.
354. **Panelen: een mail naast het zoeken en twee mails met dezelfde ruimte als het zoeken** (18 dec, de eigenaar: "De zoekfunctie houdt netjes wat ruimte over links, rechts en boven, maar de mail niet. Bij 2 open vensters, 2 mails, of zoeken en een mail moet de spacing netjes blijven"). Het zoeken staat in het vak van de mailmodus (`panelGap` binnen de vensterrand); de panelen rekenden vanaf de vensterrand zelf, waardoor de mail naast het zoeken 20 hoger en tegen de rechterrand stond. `PanelOverlay` legt twee panelen en een mail naast het zoeken nu in hetzelfde vak (`panelGap`), met 16 opzij en ertussen (`besideMargin`, ook de sleeplijn tussen twee panelen) en 20 boven en onder (`besideTop`); het zoeken naast een mail houdt onderaan ook 20 vrij. Eén paneel in het midden is niet veranderd. In een testkopie in Glas licht bekeken met een tijdelijke proefhaak (zoeken met een mail ernaast, en twee mails); niet met echte mail en niet in donker.
355. **Raster: stippen, ruimer bereik, "Kleur"** (18 dec, de eigenaar: "Het raster in weergavevoorkeuren moet ook een dotted grid kunnen zijn. De sliders voor dichtheid … verder kunnen worden gesleept naar kleiner en groter. lijnen of dots moeten ook een eigen gekozen kleur kunnen worden"). Voorkeuren › Weergave (Glas): Raster Lijnen of Stippen (`SettingsKey.glasGridDots`), Afstand 8–160 pt (was 20–80), Lijndikte (bij stippen "Stip", twee keer de dikte breed) 0,5–4 pt, en Kleur (bestond al als Lijnkleur; geldt nu ook voor de stippen). `GlassSpanGrid` tekent per vervaagtrede één pad, zodat een fijn raster niet duizenden tekenopdrachten wordt; stippen zijn 2,5× zo dekkend als lijnen. In een testkopie gezien: stippen op 16 pt op het bord, en het voorkeurenvenster; niet in donker.
356. **Accentkleur voor de hele app** (18 dec, de eigenaar: "een keuze voor de accentkleur in de héle App waar je nu oranje gebruikt … naar een eigen kleur die óveral doorwerkt"). Voorkeuren › Weergave › Accentkleur (met Standaard) zet de vier rollen die samen het accent zijn (Accent, Veldlabel, Loopt, Vandaag; `ThemeStore.accentRoles`) als eigen kleur van het gekozen thema, licht en donker dezelfde. De losse `Color.orange` in de Mac-app (ingesproken-icoon, minitimer, spellingsbolletje) is nu het accent. De iPhone heeft zijn eigen thema's (`PhThemeStore`) en doet hier niet aan mee. In een testkopie gezien met een verzonnen paars (via de argumenten, niet opgeslagen): knoppen, vinkjes, vandaag, de nu-lijn, het raster en de tijdkaart werden paars; het kiezen zelf met de kleurkiezer niet geprobeerd.
357. **Tijd schrijven: voorstellen per dag om open te klappen, per regel ✓ of ×** (18 dec, de eigenaar: "Gisteren 17 december kun je openklappen als een 'Suggestie tijd 17 December', en de dag ervoor etc. Elk onderdeel kun je afwijzen als suggestie, en niet de blauwe knop, maar gewoon 'Naar Tijdlijn' … En die tegel heeft nu de tekst heel groot, dat moet zich qua grootte in teksten houden aan de kaarten in de Todo kolommen"; gekozen: per regel ✓ en ×). `TimelineMorningCard` toont elke dag van de afgelopen week met open voorstellen als regel "Suggestie tijd 17 december" met de uren, dicht tot je erop klikt. Open: per voorstel × (afwijzen, `TimelineWriter.skip`) en ✓ (meteen schrijven), onderaan "Naar Tijdlijn" op die dag. De blauwe knop en de vinkjes om te kiezen zijn weg. Tekstmaten van de kaarten (`cardFont`, nu ook buiten `CardView` te gebruiken). In een testkopie gezien: vijf dagen, 17 december opengeklapt, × haalde een regel weg en ✓ schreef er een (totaal 4:00 → 4:30); niet in donker.
358. **Tijd schrijven: het sneetje is een dun vouwtje** (18 dec, de eigenaar: "sneetje dat ik nu zie ziet er niet echt uit als een vouwtje … het is een dun vouwtje"). De donkere haarlijn met lichtrand (353) is weg. Onder de kaart nu een smalle rug zonder harde lijn (`SlitCard.slit`): de kaart zakt over 6 punten zacht weg in de schaduw, een lichte rand van 3 punten (de omgevouwen rand) en daaronder een zachte schaduw van 13 punten die uitloopt in het papier; aan beide kanten 7 punten breder dan de kaart en naar de uiteinden toe vervagend. De rand van de kaart loopt niet meer als lijn langs de onderkant (verdwijnt over de onderste 10 punten). Vooraf vijf varianten naast elkaar gerenderd (licht en donker); in een testkopie in Glas licht bekeken, donker alleen in die losse rendering.
359. **Tijd schrijven: schaduw alleen binnen het vouwtje** (18 dec, de eigenaar bij een schermafbeelding van 358, met een pijltje van binnen de kaart naar de rand: "Schaduw alleen aan de binnenkant, kant van het pijltje"). De zachte schaduw van 13 punten onder de lichte rand, op het ruitjespapier, is weg. Over blijven: de kaart die naar de vouw toe donkerder wordt (28 punten, en de laatste 6 punten sterker) en de lichte rand van 3 punten. In een testkopie in Glas licht bekeken; donker niet.
360. **Snelle invoer (⌥⌘T): los te halen met het greepje of ⌘O** (18 dec, de eigenaar: "Tijd schrijven wil ik kunnen openen, loshalen ook met cmd+o en als een los venster even opzij kunnen slepen zodat ik elders in de Zwoegbank iets erbij kan zoeken, zónder dat het venster verdwijnt … Ook in de snelle modus die ik oproep met option+cmd+t"; in een testkopie het greepje en het kruisje gezien, slepen, ⌘O en ernaast klikken niet zelf geprobeerd: dat paneel pakt het toetsenbord van de eigenaar). Bovenaan het paneel (`QuickEntry.swift`) een greepje: slepen haalt het los en zet het waar je wilt (`performDrag`). ⌘O doet hetzelfde zonder te verplaatsen; het paneel vangt ⌘O vóór het menu (`performKeyEquivalent`), waar ⌘O de mail in een eigen venster opent. Losgehaald blijft het staan als je elders klikt (zwevend boven de vensters) en staat rechts naast Tijd schrijven/Taak een rond kruisje; Esc, het kruisje of schrijven sluit het, en een volgende keer opent het weer gewoon vast. ⌥⌘T op een losgehaald paneel dat achter iets anders staat haalt het naar voren. Geldt voor elke weg naar het paneel (⌥⌘T, F16, plusmenu Nieuwe taak, inspreken, TeamViewer). Het blad Tijd schrijven in de mailmodus (S) niet: dat eindigt in archiveren en de volgende mail.
361. **Verzenden in Glas: geen pauze meer tussen kantelen en wegvliegen** (18 dec, de eigenaar: "in de mail versturen animatie mag de vertraging tussen kantelen en wegvliegen wel weg"; niet op een toestel gezien). `Verzendpad`: na het kantelen (0–350 ms) schiet het vlak meteen weg (350–530 ms), de inslag en de drukgolf schuiven een halve seconde naar voren; samen 1,28 s in plaats van 1,78 s. Geldt ook voor een nieuwe afspraak en op de iPhone (zelfde `Verzendpad`); het geluid hangt aan de inslag en schuift mee.
362. **Vensteropname liet de app vallen** (18 dec, gevonden in een testkopie: "Not enough bits to represent the passed value" in `DuoWindowFold.captureArea`, 3 s na het starten bij het opwarmen van de eerste opname). Een vensternummer wordt nu met `CGWindowID(exactly:)` omgezet (ook in `FeedbackScreenshot`); past het niet, dan geen opname in plaats van een crash. Waarom het nummer niet paste is niet uitgezocht; de echte app is er niet aan gevallen.
363. **Tijdlijn: de baan Bellen neemt echte gesprekken op uit ContactDesktop** (18 dec, de eigenaar: "Ja, bouw het" na een meting tijdens een gesprek; niet in de echte app gezien). Tijdens een gesprek opent ContactDesktop (de softphone, Electron) een venster "Contact Desktop gesprek"; zolang dat open staat, is er een gesprek (`TimelineStore`, elke 5 s, ook als je de Mac niet aanraakt, zodat een lang gesprek niet als "weg van de Mac" wegvalt). Herkend aan de Nederlandse vensternaam, dus met toestemming Schermopname (Vensternamen). ContactDesktop opent per gesprek een nieuw belvenster: een ander vensternummer is een nieuw gesprek (`Timeline.recordCall`, `newCall`). Nummer of naam leest Zwoegbank via toegankelijkheid uit dat venster: na de kop (de status: "Verbonden", "Uitgaande oproep", "Inkomende oproep", of bij een groepslijn "<groep> Groepsgesprek") de eerste tekst die geen deel van de kop en geen looptijd is (`Timeline.caller`); een naam vervangt een kaal nummer, want ContactDesktop toont bij een intern nummer eerst het nummer en een seconde later de naam. ContactDesktop bouwt die boom pas als erom gevraagd wordt (`AXManualAccessibility`, na het gesprek weer uit), dus de beller staat er na een meting of twee in. De sandbox laat Zwoegbank zelf geen andere app via toegankelijkheid lezen (getest met een eigen programma in een sandbox: "kan niet voltooien", ook met uitzonderingen) en macOS stelt de vraag om toegang dan ook niet; daarom leest System Events het belvenster (`runSystemEvents`, uitzondering `com.apple.systemevents` in de rechten, op de AppleScript-wachtrij van `ContactsScript`), met de toegang Toegankelijkheid van Zwoegbank. Die toegang geef je zelf: Systeeminstellingen › Privacy en beveiliging › Toegankelijkheid › +, Zwoegbank kiezen (de knop Bellers in de tijdlijn opent die plek; alleen als ContactDesktop er staat en de toegang er nog niet is). Bij het eerste gesprek vraagt macOS daarna of Zwoegbank System Events mag bedienen. Lezen kost via System Events een seconde of twee per keer; het gebeurt alleen tijdens een gesprek, tot er een naam staat. Zonder die toegang heet het blok "Gesprek" en wordt geen klant geraden. Gemeten tijdens vijf gesprekken van de eigenaar (verbonden, groepslijn, uitgaand intern, gemist inkomend; het venster vervaagt bij ophangen en is een kwart tot 2,5 s later weg; een gemiste oproep geeft daarna een venster "Contact Desktop notificatie", dat niet meetelt). In de echte app (7c75337) zag de tijdlijn alle vier gesprekken van die ronde, zonder beller: Zwoegbank had nog geen Toegankelijkheid en kwam ook niet in die lijst. De knop Bellers liet geen vraag zien (sandbox); de eigenaar heeft Zwoegbank daarna zelf toegevoegd. Het script is getest op het hoofdvenster van ContactDesktop (zonder sandbox: de boom komt na de tweede keer lezen) en System Events vanuit een programma in een sandbox met dezelfde uitzondering werkt (Finder). In de echte app (e5f93f7, na Sta toe voor System Events) kwamen twee gesprekken via een groepslijn binnen met de groepsnaam als beller: via System Events is de AXValue van een kop zijn niveau (een getal), waardoor de kop leeg leek. Het script neemt nu alleen tekst aan; die twee blokken van 18 dec houden de groepsnaam. Niet gezien: de beller na die reparatie. Na een gesprek opent Tijd schrijven niet vanzelf (zoals bij TeamViewer); dat is niet gevraagd.
364. **Tijdlijn: elke categorie opent rechts een kolom met een eigen tijdlijn en lijst** (18 dec, de eigenaar: "alle categorieën willen kunnen openen en in een kolom aan de rechterkant een duidelijke tijdlijn+lijst met tijdstempels voor die specifieke groep activiteiten"; in een testkopie gezien, liggend en staand, niet in de echte app). Elke baannaam (Appgebruik, TeamViewer, Bellen, Gekopieerd, Agenda, Geschreven, en onder Appgebruik elke app) is een knop met een pijltje; de open categorie staat in een oranje waas, nog eens klikken of het kruisje sluit. Appgebruik klapt daarbij ook zijn apps open (en bij sluiten weer dicht). De kolom (`TimelineCategoryColumn`, 340 breed): naam, aantal en totale duur, de hele dag als één baan met de uren en het tijdstip (klikken kiest een tijdstip), en daaronder de regels met begin- en eindtijd langs een lijn met stippen in de kleur van de klant. Een regel aanklikken zet het tijdstip erop; wat op het tijdstip loopt staat in een oranje vlak en de lijst scrollt er bij openen naartoe. Vensters korter dan een minuut staan niet in de lijst (Appgebruik meet om de vijf seconden). Bij Geschreven staan de voorstellen er in oranje bij. Liggend staat de kolom naast de banen en de kaarten van het tijdstip; rechtop neemt hij de plek van die kaarten in.
365. **Zoekmodus: alle mail van Gmail, en verder zoeken onderaan** (18 dec, de eigenaar: "Bij zoeken vind ie 12 mailtjes, maar hij moet wel verder gaan zoeken … bij Gmail"; gebouwd, niet gezien: de Mac-testmodus heeft geen Gmail). Het zoeken vroeg Gmail al rechtstreeks (de hele mailbox, 40 per mailbox), maar de zoekmodus toonde er hooguit 12 (het veld in de balk 6, daar blijft het). Nu staat de hele eerste bladzijde erin; heeft Gmail meer, dan staat er een + achter het aantal ("Alle 40+"), en in de lijst met alleen mail (Tab of Alle) zoekt een regel Zoeken… onderaan de volgende bladzijde zodra hij in beeld komt (`SearchStore.loadMoreMail`, met `MailModeStore.searchPreviewMore`). Lukt een bladzijde niet (geen verbinding), dan blijft die regel staan tot je opnieuw zoekt.
366. **Zoeken: de toetsen onderaan zijn ook knoppen** (18 dec, de eigenaar: "ik kan niet op die elementen klikken … een hover licht die optie ook op"; niet gezien). ⇥ Klant/Volgend onderdeel, ↩ Openen, ⌘↩ Alles in de zoekmodus (of In de mailmodus) en esc Terug onder het zoekveld en in de zoekmodus doen bij een klik hetzelfde als de toets; onder de muis krijgen ze een licht capsule-vlak en donkerder tekst (`SearchKeyButton`).
367. **Mail: een gesprek dat elders is gearchiveerd blijft niet meer in de kolommen staan** (18 dec, de eigenaar: in een los venster beantwoord en gearchiveerd, in de kolomweergave stond hij er nog tot verversen; niet gezien). De kolommen onthouden twee minuten wat de app zelf uit de inbox haalde (`MailColumnsStore.removedAt`): een verversing die al onderweg was of een Gmail die nog even achterloopt zet het niet terug (een nieuwere mail in dat gesprek wel). ⌘Z en opvolgen (terug in de inbox) heffen dat op. De kolommen verversen nu ook elke minuut zolang ze open staan en zodra je terugkomt in Zwoegbank. Archiveren buiten de mailmodus haalt het gesprek ook uit de mailmodus van elk venster en zijn bewaarde lijst (zoals al bij de knop op een melding).
368. **Mac: snelheid, ronde in de echte app (18 dec)**. De eigenaar gaf toestemming om in de echte Zwoegbank te testen. Gemeten met `-frameMeter log` en een nieuwe kijkronde (`-frameMeterRonde YES` buiten de testmodus, `FrameMeter.lookRound`: wisselt twee keer langs mail, kolommen, adresboek, tijdlijn, zwoegbank en maandagenda, drie weken heen en terug, agenda groot en klein, zoeken; verandert niets aan gegevens; zonder testtool, die zelf 100–260 ms per schermfoto kost), plus een tijdprofiel (Time Profiler, `xctrace --attach`). Gemeten vóór de reparaties hieronder: zoekmodus openen 2 × ±420 ms; agenda groot/klein ±0,5 s op 10–20 beelden/s; maandagenda openen ±260 ms; tijdlijn openen 130–250 ms; wisselen naar mail en kolommen eerst 120–230 ms, dan schuiven op ±35 beelden/s; week verder/terug één beeld van 40–100 ms; starten van de app een paar seconden 60–370 ms. Verholpen (gebouwd, niet opnieuw gemeten: het scherm ging op slot):
   - Zoeken: de klantsuggesties (`SearchStore.clientSuggestions`) zochten bij elke weergave van het zoeken opnieuw in alle bedrijven van het adresboek (in het profiel 1,7 s); nu één keer per zoekwoord. De 300 dagen agenda voor het zoeken kwamen elke toets op de hoofddraad uit EventKit (de periode begon bij `Date()`, dus nooit uit het geheugen); nu vanaf het begin van de dag en de eerste keer buiten de hoofddraad (`CalendarService.eventsInBackground`). Het adresboek wordt niet meer bij elke toets omgezet.
   - Agenda: na een synchronisatie (`EKEventStoreChanged`) haalt de app wat in het geheugen stond eerst buiten de hoofddraad opnieuw op en wisselt dan; eerder haalde elke weergave (week, buren, maand, tijdlijn) het daarna op de hoofddraad op.
   - Maillijsten: open/dicht en het aantal mails van een gesprek staan per gesprek (`MailThreadRowsStore.Thread`), zodat een gesprek dat binnenkomt of openklapt niet elke zichtbare regel opnieuw laat tekenen. Kolommen: een regel loopt niet meer alle mails van alle kolommen langs voor "één mail gekozen". Aantekeningen bij mail: een iCloud-melding laat de regels alleen opnieuw tekenen als er echt iets veranderde.
   - Tijdlijn: wat per venstertitel aan klant is geraden blijft bewaard over de opbouw heen (vandaag bouwt elke vijf seconden opnieuw).
   - Tijd schrijven: "Al geschreven" las bij het sorteren per vergelijking de datums uit de database opnieuw; nu één keer per regel.
   - Zwoegbank: de maten van de kaarten (voor slepen) gaan rechtstreeks naar de sleepcoördinator (`onGeometryChange`) in plaats van via een voorkeur die bij elk beeld langs de hele boom werd samengevoegd.
   Nog open (gemeten, niet verholpen): het schuiven bij wisselen naar mail en kolommen (lay-out van de lijsten bij elk beeld), agenda groot/klein, maandagenda en tijdlijn openen (één groot beeld), de contextmenu's van afspraken die bij elke weergave van een dag worden opgebouwd, het starten. Volgende stap: opnieuw meten met een ontgrendeld scherm.
369. **Mac: schoonheidsfoutjes en snelheid, tweede ronde in de echte app (18 dec)**. Opnieuw gemeten met het scherm aan (kijkronde, zie 368): zoekmodus openen ging van 2 × ±420 ms naar één beeld van ±190–280 ms. Gezien in de echte app en verholpen:
   - Kolommen: verversen en nieuwe mail waren twee kleine losse icoontjes, lager dan de mailboxen; nu dezelfde knoppen als in de kop van de mailmodus (rond verversen, oranje "Nieuwe mail").
   - Adresboek en mail: de letters in het rondje sloegen haakjes en leestekens mee ("A(" bij "Amber (Agent …)"); nu telt wat tussen haakjes staat niet mee en alleen letters en cijfers.
   - Tijdlijn: kopieën die dicht op elkaar zaten werden een veeg van pilletjes over elkaar; nu een stip als er geen ruimte is (eerst alle witte randen, dan de stippen), en één schaduwlaag voor alle pilletjes. Afspraken die over elkaar vallen: de tekst loopt tot de volgende, met …
   - Agenda: in een kort blok liep de tijd (en een tweede regel) over de afspraak eronder; nu valt weg wat niet past.
   - Snelheid agenda: per afspraak geen doorzichtige schaduwen en lege tooltip meer, de plek van een afspraak wordt alleen gemeten bij hover of tijdens een landing, en een blok wordt pas opnieuw opgebouwd als er een regel bij of af kan. Klanten: bij het bijwerken van de klantenlijst wordt per klant één keer de datum gelezen. Toegankelijkheid: Nederlandse namen voor verversen, kolommen sluiten en het VoIP-menu.
   - Beeldmeter: `-frameMeterAlleen agenda` doet alleen tien keer de agenda groot en klein.
   Gemeten, nog niet opgelost: agenda groot/klein blijft ±9 trage beelden per keer (±45 ms). Proef: zonder afspraken ±1/3 daarvan; zonder tekst, schaduwen of de andere modifiers per afspraak niet sneller. De kosten zitten in het opnieuw opbouwen en plaatsen van alle afspraken bij elk beeld (de breedte en de uurhoogte veranderen). Echte oplossing: de afspraken van een dag plaatsen met een eigen `Layout` (begin, eind, baan als layoutwaarden), zodat een andere maat alleen opnieuw plaatst en niets opbouwt; dat raakt ook slepen en vergroten van afspraken. Wisselen naar mail: eerste beeld ±200 ms, daarna ±17 beelden van 20–40 ms (vooral tekenen). Niet op een toestel gezien door de eigenaar.
370. **Mac: agenda groot/klein en bladeren per week vloeiend (18 dec)**.
   - Groot/klein (`AgendaResize`): een afbeelding van de agenda groeit of krimpt in een eigen laag van Core Animation boven het venster (zelfde veer als eerder), die ook doorloopt als de hoofddraad bezig is. De echte agenda staat in één keer op zijn nieuwe maat en wordt bijna onzichtbaar opgebouwd; daarna vloeit de afbeelding in 0,15 s over. Bij groeien is de tekst even uitgerekt (keuze van de eigenaar). Opname van alleen de Zwoegbank-vensters (ScreenCaptureKit): ±100–120 beelden per seconde tijdens de beweging. Een eigen `Layout` voor de afspraken (369) is niet gebouwd: proeven lieten zien dat dat het opnieuw rekenen bij elke maat niet weghaalt.
   - Bladeren: de agenda kende zijn eigen maat niet (de maat kwam als voorkeur nooit binnen en bleef 0). Een week schoof daardoor maar 600 punten weg; op een brede agenda bleef de rechterhelft midden in beeld staan tot de nieuwe week kwam (de stotter in de opname van de eigenaar). Nu met `onGeometryChange`. Daardoor klopt ook het agendavlak bij het slepen van een kaart naar de agenda (was een schatting uit de dagkolommen) en de plek van het keuzevlak van een concept. Wisselen naar de nieuwe week kost nog één beeld van ±55 ms, terwijl het vlak leeg is.
   - Per afspraak geen taak meer buiten de testmodus (`-eventEditorOpen`). Beeldmeter: `-frameMeterAlleen week` bladert vijf weken heen en terug.
   Getest in de echte app (bladeren, groot/klein) en in de testmodus (kaart naar de agenda slepen en annuleren). Niet door de eigenaar gezien.
371. **Mac: tijdlijn, door de tijd boven de banen en alles in de banen aan te klikken (18 dec)**.
   - Het tijdstip volgt de muis alleen nog op de uren boven de banen (rechtop: de uren links); daar klikken en slepen ook. In de banen loopt de tijd niet meer mee.
   - In de banen licht wat onder de muis ligt op (minstens 160 breed, binnen zijn baan) en loopt de tekst door zoals de titel van een taak op een kaart (`Marquee`); een stip op Gekopieerd wordt dan een pilletje. Handje als cursor.
   - Klikken toont dat onderdeel in de kaarten eronder, met een oranje rand in de baan: een venster of app links (en het klembord van dat venster in het midden), een TeamViewer-sessie, gesprek of afspraak (met agendanaam) links, iets gekopieerds helemaal in het midden, geschreven tijd of een voorstel (met overslaan en schrijven) rechts. Nogmaals of ernaast klikken, door de tijd gaan of een sessiekaart bovenaan kiezen laat het weer los.
   - Wat er getekend is, schrijven de banen per baan in `TimelineHitMap`; de muis zoekt daarin, dus een klik klopt met wat je ziet (stippen, ingekorte blokken). Knijpen, ⌘-scrollen en schuiven werken op de uren en op de banen.
   Getest in de testmodus, liggend en rechtop, ook met de apps open. Het meelopen van de tekst is met kliks van buitenaf gezien, niet met de echte muis. Niet door de eigenaar gezien.
372. **Mac: tijdlijn, geschreven tijd per kaart, liniaal en apps verbergen (18 dec)**.
   - Een sessiekaart toont van elke tijdregel alleen het deel dat in tijd met de sessie overlapt (naar rato), niet meer de hele regel op elke kaart die hem raakt (`Timeline.writtenShare`, met test). Minder dan 0,005 u: "Niet geschreven". Overlappen twee sessies elkaar (een gesprek tijdens een venster), dan telt dezelfde tijd bij beide.
   - De uren boven de banen zijn een liniaal: haardunne streepjes (één beeldpunt), lang bij een tijd en kort ertussen, zodat je ziet dat je daar door de tijd gaat. Rechtop langs de rechterkant van de uren.
   - Apps verbergen bij de apps onder Appgebruik: rechtsklik op een app › Verbergen in de tijdlijn, of Voorkeuren › Weergave › Verborgen in de tijdlijn (oogje om weer te tonen, menu met de apps van vandaag). Gaat mee naar andere Macs. Alleen de rijen van de apps; de baan Appgebruik en de kaarten tonen de app nog wel.
   Getest in de testmodus (streepjes, verdeelde uren, Mail verborgen via het startargument, de sectie in Voorkeuren). De rechtsklik, het oogje en het menu niet aangeklikt (contextmenu's en menu's kan ik van buitenaf niet openen). Niet door de eigenaar gezien.
373. **Mac: tijdlijn, zoeken in alles wat vastligt en gesprekken van de iPhone (18 dec)**.
   - Zoekveld in de kop van de tijdlijn (⌘F, Esc wist). Zoekt in alle opgenomen dagen: vensters (ook het tabblad dat in een browser vooraan stond: de venstertitel), apps, TeamViewer-sessies, gesprekken en wat er gekopieerd is. Hoofdletters en accenten tellen niet; alle woorden moeten erin staan. Rechts per dag een regel per venster (eerste keer, totale tijd, aantal keer); aanklikken gaat naar die dag en dat tijdstip (`Timeline.search`, met test; `TimelineSearchColumn`). Adressen van tabbladen worden niet opgenomen, alleen hun titel. Niet in het gewone zoeken (bovenaan) opgenomen.
   - Gesprekken van de iPhone: macOS zet de belgeschiedenis van de iPhone via iCloud op de Mac (~/Library/Application Support/CallHistoryDB). `PhoneCallHistory` leest een kopie (met het logboek, dus ook de laatste uren), hooguit eens per minuut, buiten de hoofddraad, en zet Telefoon- en FaceTime-gesprekken in de baan Bellen (en zo in de kaarten, voorstellen en het zoeken). Naam: zoals de iPhone hem kende, anders uit het adresboek (nu van iedereen met dat nummer, niet alleen met een bedrijf), anders het nummer. De sandbox mag die map alleen lezen (`temporary-exception.files.home-relative-path.read-only` in project.yml; niet in de klantversie, die neemt niets op). Nagekeken: ZDATE telt vanaf 2001 (laatste gesprek van vandaag klopte), en de kaart van een gesprek zegt "iPhone".
   - WhatsApp-gesprekken staan niet in die belgeschiedenis (alleen Telefoon en FaceTime), dus die komen er zo niet in.
   Getest: zoeken en springen naar een andere dag in de testmodus; gesprekken van de iPhone in de echte app (alleen bekeken). Niet door de eigenaar gezien.
374. **Mac: het gewone zoeken (bovenaan) zoekt ook in de tijdlijn (18 dec)**.
   - Nieuwe soort Tijdlijn (chip, kolom in de zoekmodus, ook met Tab te kiezen): vensters en tabbladen, TeamViewer, gesprekken (ook van de iPhone) en het klembord, uit `TimelineStore.search` (hetzelfde zoeken als in de tijdlijn zelf). Hetzelfde venster op meer dagen staat er één keer, met de laatste dag en "n dagen"; gekopieerde tekst per keer. Ze staan onder taken, mail en afspraken. Aanklikken opent de tijdlijn op die dag en dat tijdstip, met de kaart van dat venster (`WindowRouter.showTimeline(on:at:)`). Met een klant gekozen: wat die naam noemt. Niet in de klantversie.
   - De chips in het kleine zoekveld passen niet meer met iconen: dan zonder iconen.
   Getest in de testmodus: treffers, vandaag en een andere dag openen terwijl de tijdlijn al open stond, de zoekmodus. Niet in de echte app. Niet door de eigenaar gezien.
375. **Mac: zoeken zonder een woord, met een min (19 dec)**.
   - In het gewone zoeken (balk en zoekmodus): "-woord" laat alles met dat woord weg, al tijdens het typen. Met een spatie, Tab of ↩ erna (19 dec: ↩ en Tab erbij, de eigenaar typte "-docs" zonder spatie en kreeg geen chip) wordt het een rode chip "zonder woord" in het veld, met een kruisje om hem weg te halen; Backspace in een leeg veld haalt eerst de laatste weg; het grote kruisje wist alles. Meer van zulke chips kan.
   - Werkt op taken (titel, klant, notities, afzender), subtaken, Tijd schrijven, afspraken, contacten en de tijdlijn (`Timeline.matches`, met test: dus ook in het zoekveld van de tijdlijn zelf, daar zonder chip). Mail: Gmail krijgt "-woord" in de zoekvraag; ⌘↩ (mailmodus) neemt het mee.
   Getest in de testmodus: chip met spatie, tijdlijn- en mailtreffers vallen weg, kruisje, Backspace (in de zoekmodus). Niet in de echte app. Niet door de eigenaar gezien.
376. **Mac: in mail zoeken met aan:, cc: en een keuze van mailboxen (19 dec)**.
   - Nederlandse zoekwoorden in de zoekvraag naar Gmail (`MailSearchForm.dutchOperators`, met test): "aan:x" en "naar:x" worden "to:x", "van:x" wordt "from:x", cc:/bcc: blijven. Een veld zonder waarde hoort bij het woord erna of anders ervoor: "adres aan: cc:" zoekt mail met dat adres in Aan of Cc. Geldt in het gewone zoeken, in de mailmodus en in het zoekvenster daar.
   - Met Mail gekozen staan achter Alles/Van/Naar de mailboxen als chips met een vinkje (alleen bij meer dan één); uitzetten haalt die mailbox uit het zoeken, de laatste gaat niet uit. Standaard alle; Esc, het kruisje en een treffer openen zetten ze weer allemaal aan. ⌘↩ neemt de keuze mee naar de mailmodus (`applySearch`).
   Getest: de WerkbankCore-test; in de echte app de chips (alle mailboxen aan, twee uit: alleen treffers uit de rest, kruisje wist). aan:/cc: niet in de echte app geprobeerd. Let op: bij de eerste start na het bouwen was Zwoegbank niet bij Gmail ingelogd en had hij geen agendatoegang; na nog een keer starten wel. Niet door de eigenaar gezien.
377. **Mac: ↩ zoekt, collega's als suggestie (19 dec)**.
   - ↩ opent alleen een treffer die je met ↑↓ gekozen hebt; zonder keuze zoekt ↩ op wat er staat (de zoekmodus met alle treffers). De muis laat een rij alleen oplichten (`hovered`) en kiest niets meer; ook de eerste rij licht niet meer vanzelf op. Onderaan: "↩ Zoeken" of "↩ Openen".
   - Klantsuggesties alleen als een woord van de naam zo begint ("pv" geeft geen klant met "Opvoedhulp" of "van").
   - Collega's: een woord als "pv" geeft een suggestie met het adres op het domein van je eigen mailboxen (uit wie je mailde, Contacten en de mailboxen; geen vaste lijst in de code, gewone maildomeinen als gmail.com tellen niet). Tab of klikken zet het adres in het veld; een collega gaat voor een klant.
   Getest in de testmodus: ↩ zonder keuze opent de zoekmodus zonder iets te openen. In de echte app: "pv" geeft alleen de collega als suggestie, geen klanten, onderaan "⇥ Collega" en "↩ Zoeken". ↓↩ niet opnieuw. Niet door de eigenaar gezien.
378. **Mac: afspraken zoeken twee jaar terug, nieuwste bovenaan (19 dec)**.
   - Het zoeken kijkt nu 730 dagen terug (was 120) en 180 vooruit, en zet de afspraken op datum, de nieuwste bovenaan (was: dichtst bij vandaag eerst). Daardoor staan afspraken in de komende maanden boven die van vandaag. Bij de datum staat nu het jaar.
   - De eerste zoekopdracht van de dag haalt die periode uit de agenda (buiten de hoofddraad, een paar seconden); daarna uit het geheugen.
   - Per soort toonde het zoeken hooguit 30; voor afspraken nu alle (de lijst is lui, `LazyVStack`; in de gemengde lijst staan afspraken onder de beste andere treffers), anders vulden terugkerende afspraken van de komende maanden de 30 en viel het verleden weg.
   Getest in de echte app: "pv" › Afspraken gaf eerst precies 30, allemaal in de toekomst; met een grens van 200 ook precies 200, dus de grens is eraf. Nu 567 afspraken voor "pv", de onderste van 19 dec 2024, scrollt vlot. Niet door de eigenaar gezien.
379. **iPhone: tab Tijdlijn, de tijdlijn van de Mac via iCloud (19 dec)**. Ontwerp: canvas "Werkbank iOS", pagina Glas, "Zoeken en tijdlijn".
   - De Mac zet elke dag ook in iCloud Drive, Werkbank/Tijdlijn/jjjj-mm-dd.json (alles: vensters, TeamViewer, gesprekken, klembord), met de gesprekken van de iPhone erbij (uit de belgeschiedenis van de Mac; de iPhone kan die zelf niet lezen). Vandaag hooguit elke vijf minuten en bij afsluiten; 30 s na het starten de laatste dertig dagen die er nog niet staan. Niet in de testmodus en de klantversie.
   - Op de iPhone een zesde tab, Tijdlijn: één dag van boven naar beneden, vensters van minstens vijf minuten (sessies), TeamViewer, gesprekken en wat je kopieerde, zo hoog als ze duurden, een uurlijn bij elk nieuw uur en een oranje lijn voor nu. Pijlen voor de vorige en volgende dag; omlaag trekken leest opnieuw. `TimelineTestData` staat nu in Shared (ook de testmodus van de iPhone).
   - De tabbalk heeft nu zes iconen en rechts ernaast een ronde loep (liggend: onder de iconen in de strook).
   Getest in de simulator (testmodus, Glas): tabbalk, de dag van vrijdag met alle soorten blokken, vorige/volgende dag. Het schrijven naar iCloud op de Mac en het lezen op een echte iPhone niet gezien. Niet door de eigenaar gezien.
380. **iPhone: zoeken over alles, de loep naast de tabbalk (19 dec)**.
   - Zoekt zoals op de Mac in contacten, taken, subtaken, tijd, afspraken (twee jaar terug, nieuwste bovenaan), de tijdlijn (via iCloud) en mail (Gmail, de eerste bladzijde; met Mail gekozen laadt het verder bij scrollen). Treffers per soort in een kaart, in "Alles" de eerste drie per soort (de kop opent de soort).
   - Onderin bij de duim: soorten als chips (Mail staat er altijd), een collega als suggestie (adres op het domein van je eigen mailboxen, zoals op de Mac), en het veld met het kruisje ernaast. "-woord" en een spatie wordt een chip "zonder woord". Mail gekozen: Alles/Van/Naar en de mailboxen met een vinkje (de laatste blijft aan); aan:/cc: werken in het veld.
   - Een treffer opent de taak, de tijdregel, de afspraak, de mail of het contact over het zoeken heen; een tijdlijntreffer gaat naar de tab Tijdlijn op die dag en scrollt naar dat moment.
   - Niet gedaan: klanten als suggestie (zoals op de Mac); de oude loep in Mail (zoeken op criteria) staat er nog.
   Getest in de simulator (testmodus, Glas): "offerte" in alle soorten, "-robin" als chip, de collega-suggestie, Mail met mailboxen (gh uit: die mail weg), een tijdlijntreffer en een taak openen. Niet door de eigenaar gezien.
381. **iPhone: iconen per soort in het zoeken, zonder kleur (19 dec)**. Ontwerp: canvas "Werkbank iOS", pagina Glas, "Iconen zonder kleur", gekozen: D3.
   - De kop van elke soort heeft een glazen rondje (`PhGlass`, 30 pt) met een inktlijn, in plaats van een gekleurd vierkantje met een SF-symbool. De kleuren per soort (blauw, oranje, paars…) zijn weg op de iPhone; de Mac houdt ze.
   - Nieuwe lijniconen in `GlassIcon` in dezelfde stijl: person, taskCheck, checklist, timeline en calendarBlank (de agenda zonder stippen). `GlassIconView` heeft een lijndikte (`weight`, standaard 1,5).
   - De chip "alleen mail" in het zoekveld is grijs met de envelop van Glas in plaats van paars.
   Getest in de simulator (testmodus, Glas): mail, taken, subtaken, tijd, afspraken en tijdlijn, en de mailchip in het veld. Contacten (geen contacten in de simulator) en donker Glas niet gezien. Niet door de eigenaar gezien.
382. **iPhone, donker Glas: de oranje plusknop van Board minder flets (19 dec)**. Op verzoek van de eigenaar: in donker loopt het oranje naar onderen 20 % donkerder, en de witte glans (10 % in plaats van 28 %), de witte rand en de gloed zijn zachter. Licht is gelijk gebleven.
   Gezien in de simulator (testmodus, donker Glas). Niet door de eigenaar gezien.
383. **iPhone, agenda: knijpen en spreiden om in en uit te zoomen (19 dec)**. Op verzoek van de eigenaar. In de dag-, 3-dagen- en weekweergave maakt knijpen de uren lager en spreiden hoger (van 0,45 tot 3,5 keer de gewone uurhoogte); het tijdstip tussen je vingers blijft op zijn plek. De zoom blijft bewaard (`AgendaPinchZoom`, `phone.agenda.zoom`, alleen op dit toestel). Een veeg of tik vlak na het knijpen bladert niet en opent geen afspraak.
   Getest in de simulator (testmodus, Glas): dag en werkweek, in- en uitzoomen, het uur blijft onder de vingers, geen dag verder en geen afspraak open na het loslaten. Liggend niet gezien. Knijpen in de eerste halve seconde na het openen van de agenda kan naast het juiste uur uitkomen (de scrollpositie is dan nog niet bekend). Niet door de eigenaar gezien.
384. **iPhone, agenda: knijpen loopt soepeler (20 dec)**. De eigenaar vond het zoomen schokkerig. Tijdens het knijpen schreef elke stap de zoom naar de voorkeuren en rekende het hele agendascherm (afspraken ophalen en filteren) opnieuw; nu houdt alleen het grid de zoom vast (`liveZoom`) en wordt hij pas bij loslaten bewaard. Het knijpen reageerde ook pas op stappen van 2% (`minimumScaleDelta`), nu op elke beweging.
   Getest in de simulator (testmodus, Glas): dag, uit- en weer inzoomen, het uur blijft onder de vingers, een tweede keer knijpen gaat verder vanaf de vorige zoom. Hoe soepel het voelt alleen op een toestel te beoordelen. Niet door de eigenaar gezien.
385. **Mac, agenda vergroten en verkleinen: raster groeit mee, afspraken schieten erin (20 dec)**. De eigenaar vond het vergroten er raar uitzien (een uitgerekte afbeelding met wazige letters en twee agenda's door elkaar) en vroeg: eerst de agenda groter met lijnen en tijden, dan de afspraken in één regen heel snel van achteren op hun plek. Nu verdwijnen de afspraken, groeit of krimpt de echte agenda met een veer (lijnen, uren en dagen bewegen mee) en schieten de afspraken daarna van klein en onzichtbaar naar hun plek, bovenaan iets eerder dan onderaan (`AgendaResize`, `landFromBehind`). De afbeelding in een eigen laag is weg. Het knopje Vergroten (`AgendaEnlargeButton`) en het agendapaneel (`AgendaPanel` in `MainView`) zijn eigen onderdelen, zodat omschakelen niet de hele agenda en het hele venster opnieuw opbouwt.
   Gemeten met `-frameMeter log -frameMeterRonde YES -frameMeterAlleen agenda` (echte app, alleen kijken): bij het begin hooguit 25–33 ms, tijdens het groeien meestal binnen het beeld, bij het terugzetten van de afspraken ~60 ms (dan zijn ze nog onzichtbaar). Eindstanden klein en groot gezien; de beweging zelf niet, de app stond niet in beeld. Niet door de eigenaar gezien.
386. **Mac, agenda: naar een week via de tijdlijn twee keer zo snel (20 dec)**. Op verzoek van de eigenaar. Een tik op de tijdlijn onder de agenda schuift met dezelfde beweging als bladeren, maar alle tijden en vertragingen maal 0,5 (`WeekSlide.pace`); bladeren met de pijlen en het wieltje blijft zoals het was.
   Gebouwd; niet in beeld bekeken. Niet door de eigenaar gezien.
387. **Mac, tijdlijn: dubbelklik op een kaart bovenaan schrijft een tijdregel (20 dec)**. Op verzoek van de eigenaar. Een dubbelklik op een sessiekaart (venster, TeamViewer, bellen) zet een afgeronde regel in Tijd schrijven: de hele sessie als tijd, de naam van de kaart als omschrijving, de klant van de kaart (anders Geen klant), op de dag van de sessie; ⌘Z haalt hem weg (`TimelineWriter`, `TimelineProposal(card:)`). Een enkele klik werkt meteen, zoals eerst. De kaart is daarvoor geen knop meer maar een klik met een dubbelklik ernaast (zoals de adressen in de mailmodus). Al geschreven sessies kun je nog eens schrijven.
   Gebouwd; enkele klik gezien in de testmodus. De dubbelklik zelf niet getest (de bediening op de achtergrond geeft alleen een druk op de knop). Niet door de eigenaar gezien.
388. **Voorkeuren › Weergave (Glas): raster in fijnere stappen (20 dec)**. Op verzoek van de eigenaar. Afstand gaat nu per 0,5 pt (was 2), Stip/Lijndikte per 0,125 pt lijndikte, een stip dus per 0,25 pt (was 0,5 en 1). De waarden staan met een komma en zonder overbodige nullen.
   Gebouwd (Mac en iPhone); niet in beeld bekeken. Niet door de eigenaar gezien.
389. **Mac, panelen: geen kale stroken meer naast de kop bij twee panelen (21 dec)**. Op aanwijzing van de eigenaar (twee mails naast elkaar, het rechter had lichte stroken links en rechts van de kop). Oorzaak: de opmaakbalk van het opstellen was minstens ~695 pt breed (lettertypemenu vast 128 pt); het paneel kreeg minder, de inhoud werd gecentreerd en stak 7 pt buiten de rand, de kop hield daardoor 7 pt van de rand op. Nu krimpt het lettertypemenu als het krap is (64–128 pt) en houdt elk paneel zijn eigen breedte (`PanelChrome`): wat toch te breed is, wordt binnen de ronde rand afgesneden in plaats van ernaast te steken.
   Gezien in de testmodus met twee nieuwe mails naast elkaar: beide koppen lopen tot de rand, 16 pt tussen de panelen. Een mail lezen (mailpaneel) en heel smal schuiven niet bekeken. Niet door de eigenaar gezien.
390. **Mac, opstellen: na plakken typ je verder in Helvetica 13 (21 dec)**. Op aanwijzing van de eigenaar (na plakken van een website ging de volgende tekst in Times). Het geplakte werd al omgezet naar de standaardopmaak, maar het tekstvak hield de opmaak van het klembord vast voor wat je daarna typt. Nu zet `normalizePasted` die terug naar Helvetica 13 en de tekstkleur, zonder link, streep of markering; de vorm van de alinea (lijst, inspringen) blijft.
   Gebouwd. Oorzaak nagebootst met een los NSTextView (na plakken en omzetten bleef de typopmaak Times); plakken in de app zelf kon ik niet nadoen (de testtool raakt het klembord niet aan). Niet door de eigenaar gezien.
391. **Mac, opstellen: wie je net mailde, vult meteen aan (21 dec)**. Op aanwijzing van de eigenaar (een adres dat hij minuten eerder mailde, kwam niet als suggestie). Het aanvullen kwam al uit verzonden en ontvangen mail van drie maanden (`MailActivityStore`), maar die wordt maar één keer per dag uit Gmail bijgewerkt. Nu onthoudt versturen (`GmailSession.send`, ook gepland versturen) de ontvangers (Aan, Cc, Bcc, met naam) meteen, onder het id dat Gmail teruggeeft, zodat het dagelijks bijwerken hem niet dubbel telt. `EMLParser.recipients` leest ze uit de verstuurde mail (test erbij, ook een naam met een komma).
   Gebouwd, WerkbankCore-tests groen. Niet echt verstuurd (de testmodus op de Mac heeft geen Gmail). Mail van vóór deze build komt pas met het dagelijks bijwerken. Niet door de eigenaar gezien.
392. **Mac, Tijd schrijven: minder kopieerknopjes in een uitgeklapte regel (21 dec)**. Op aanwijzing van de eigenaar. Klant, Uren en Datum hebben geen kopieerknop meer; de knop links (case en uitgevoerd samen) blijft. De knopjes achter Case en Uitgevoerd staan er alleen als je over die regel gaat (doorzichtig, zodat de tekst niet verspringt).
   Gebouwd. Hover niet nagedaan (de testtool beweegt de muis niet). Niet door de eigenaar gezien.
393. **Mac, mail: een mail naar Finder slepen geeft een .eml (21 dec)**. Op verzoek van de eigenaar. De sleeplading van een mailrij (`GmailSession.dragProvider`: mailpaneel, mailmodus, kolommen) heeft naast de Gmail-lading nu ook een bestand: de ruwe mail, pas opgehaald als het doel erom vraagt, met het onderwerp als naam. De drops in de app kijken eerst naar de Gmail-lading, dus een kolom of de agenda doet hetzelfde als eerst. Het handvat bovenaan een open mail (losmaken tot venster) is niet veranderd.
   Gebouwd. Niet naar Finder gesleept (de testmodus op de Mac heeft geen Gmail, en de testtool sleept niet tussen programma's). Niet door de eigenaar gezien.
394. **Mac, mail afdrukken: deze mail of het hele gesprek (21 dec)**. Op verzoek van de eigenaar, naar het ontwerp "Werkbank afdrukken" op het Design-canvas (akkoord 21 dec). ⌘P (Archief › Mail afdrukken…: een los mailvenster vooraan, anders het bovenste mailpaneel, anders de gekozen mail in de mailmodus) en Afdrukken… in het rechtsklikmenu van een mailrij (paneel, mailmodus, kolommen). Het gewone printvenster van macOS (printer of PDF), met een eigen regel "Afdrukken: Deze mail / Hele gesprek (n)" als het gesprek meer mails heeft. `MailPrintHTML` (WerkbankCore, tests erbij) maakt de A4-HTML in Geist; `MailPrint` (macOS) zet die met WebKit in een onzichtbaar venster op pagina's (een WKWebView buiten een venster afdrukken blijft hangen) en tekent op elke pagina onderaan de afdrukdatum en "n / N". Eén mail met citaten; in een gesprek per mail alleen het nieuwe deel (`QuoteSplitter`). Koppen van berichten en de bijlagen zijn inline-blocks: WebKit snijdt bij afdrukken anders dwars door flex- en gridblokken.
   Gebouwd. De pagina's (ook een gesprek van drie pagina's) en de voet nagekeken met een los afdrukscript en verzonnen mails. Niet in de app afgedrukt (de testmodus op de Mac heeft geen Gmail): het printvenster, de keuze en het bijwerken van het voorbeeld na wisselen niet gezien. Niet door de eigenaar gezien.
395. **Mac, afdrukken: het printrecht van de sandbox (21 dec)**. De eigenaar kreeg bij ⌘P "This application does not support printing": de app in de sandbox had `com.apple.security.print` niet. Staat nu in `project.yml` (en dus `macOS/Werkbank.entitlements`) en in `macOS/Klant.entitlements`.
   Gebouwd; het recht staat in de ondertekende app (`codesign -d --entitlements`). Niet zelf afgedrukt (de testmodus op de Mac heeft geen Gmail). Niet door de eigenaar gezien.
396. **Mac, TeamViewer: duur en van-tot in de regel (21 dec)**. Op verzoek van de eigenaar. Na een TeamViewer-sessie opent Tijd schrijven met bij Uitgevoerd "TeamViewer <naam>, 22m 13:00-13:22" (boven het uur "1u 05m"), niet alleen de naam (`TeamViewerWatcher`). Zat in dezelfde commit als punt 395 (het printrecht).
   Gebouwd. Geen sessie nagespeeld. Niet door de eigenaar gezien.
397. **Mac, mail: platte tekst in de gewone letter (21 dec)**. Op aanwijzing van de eigenaar (een mail zonder HTML kwam binnen in een typemachineletter). Platte tekst staat als `<pre class="plain">`; die had een monospace-letter (en WebKit viel terug op Courier). Nu `font: inherit`, zoals de iPhone al deed, ook bij afdrukken.
   Gebouwd. Niet met een echte platte-tekstmail bekeken (de testmodus op de Mac heeft geen Gmail). Niet door de eigenaar gezien.
398. **Mac, Tijd schrijven (Glas): de vouw onderaan altijd in beeld (21 dec)**. Op aanwijzing van de eigenaar (vouw en schaduw zag je alleen helemaal onderaan de lijst). De vouw en het donkerder worden van de kaart (`SlitFold`) staan nu vast onderaan het zichtbare deel; de kaart (`SlitCard`) schuift eronderdoor en loopt bij een korte lijst door tot de vouw.
   Gebouwd (macOS en iOS). Op de Mac bekeken in de Werkbank van de eigenaar (alleen gekeken): bovenaan de lijst staat de vouw onderaan in beeld en de regels schuiven eronderdoor. Niet in de lichte en donkere weergave naast elkaar nagelopen. Niet door de eigenaar gezien.

399. **Mac, tijdlijn: kleur uit het app-icoon, de werkdag in beeld, leesbaarder en sneller (22 dec)**. Op verzoek van de eigenaar (de tijdlijn uitwerken tot een leesbaar en consistent geheel, de blokken in de kleur van het app-icoon, de werkdag van 8 tot 18 uur weer in beeld, en performance).
   - **Kleur** (`TimelineTint.swift`, nieuw): wat er op de Mac gebeurde (Appgebruik, de rijen per app, Gekopieerd, de kaart "Venster", de stippen in de kolom) heeft de kleur van de app, uit zijn icoon. Niet het gemiddelde van alle beeldpunten (een icoon met veel kleuren wordt dan grijsbruin), maar de overheersende felle tint, binnen de zachte familie van het ontwerp; de inkt is zo donker dat hij ook op een invoerstreep te lezen is (contrast minstens 4,5). Een icoon zonder kleur is grijs. De tinten staan in `timeline.appTints` (UserDefaults), zodat ze er bij het openen meteen zijn. Voor wie het was (TeamViewer, Bellen, Agenda, Geschreven, de klant op een kaart) blijft de kleur van de klant. Gevolg: op een vensterblok staat de klantkleur niet meer.
   - **Werkdag**: de ronde knop met het koffertje naast "Naar nu" zet 8 tot 18 uur in beeld (oranje als hij er staat; `TimelineModel.workHours`, vast, niet de werktijden van de agenda). Bij het openen van een dag staat de werkdag in beeld als het tijdstip erin valt, anders de hele dag. De zoomknoppen lopen Dag, Werkdag, 3 uur, 1 uur, 15 min, 5 min.
   - **Leesbaar**: smalle blokken van dezelfde app achter elkaar zijn één vlak (bij Appgebruik met de naam van de app); de naam van een blok staat in het deel dat in beeld is (ook als het blok links buiten beeld begint); de uren tellen vanaf middernacht (stappen van 2 uur vallen op even uren); het uur onder het oranje tijdstip blijft weg en de lijn van nu begint onder de uren; met de apps open is de kolom met namen breder (132) en loopt de onderkant zacht uit als er nog rijen onder staan; in een smal venster past de kop (korte datum, zoeken als rond knopje, alles schrijven als ronde knop) en knijpen de banen niet meer dicht; de kaart rechtsonder is alleen wit met schaduw bij een voorstel.
   - **Sneller**: de banen worden per kleur in één pad getekend, met vaste kleuren (een kleur die zelf licht of donker kiest kostte bij elke vulling tijd) en zonder een laag per blok. Het venster is opgesplitst: zoomen tekent alleen de banen en de uren opnieuw, door de tijd gaan alleen de lijn en de kaarten eronder (`TimelineLaneArea`, `TimelineZoomedLanes`, `TimelineRuler`, `TimelineLines`, `TimelineDetailCards`; het tijdstip staat in `TimelineViewport.playhead`). Gemeten op de drukste echte dag (1438 vensters, 269 keer gekopieerd, apps open), per beeld: inzoomen van 41–52 ms (elk beeld te laat) naar onder de 17 ms met 0–4 gemiste beelden op 110; uitzoomen van 54–56 ms naar 0 gemist; door de tijd slepen van 42–55 te late beelden op 120 naar 21–28, waarvan 1 gemist. Het opbouwen van de dag kost 10–25 ms (elke 5 tellen op vandaag); dat is niet aangepakt.
   - **Testmodus**: `-tijdlijnEcht YES -tijdlijnDag 2026-12-18` leest de echte opgenomen dagen (alleen lezen, klembordtekst gemaskeerd); `-tijdlijnKolom gekopieerd` opent de kolom van een baan; `-vensterMaat 1760x1000` zet het hoofdvenster op die maat (niet bewaard); `-frameMeter <bestand> -frameMeterRonde YES -frameMeterAlleen tijdlijn` meet opbouwen, zoomen, schuiven en door de tijd gaan (`-frameMeterDeel tijdstip`: alleen dat laatste).
   Gebouwd (macOS). In de testmodus bekeken in Glas, licht en donker, liggend en staand, met de apps open en dicht, op 1100×772 en 1760×1000, en met echte dagen op de venstermaat van de eigenaar (alleen gekeken). Niet nagelopen: de staande weergave in een smal venster (de namen van de banen breken daar af met …), de iPhone (de tijdlijn daar heeft geen app-kleuren). Niet door de eigenaar gezien.

400. **iPhone, donker: niets blijft meer licht (22 dec)**. Op aanwijzing van de eigenaar (in donker bleef de strook onder de tabbalk licht). Wisselt iOS rond het openen van de app naar donker, dan loopt het scherm (`UIScreen.traitCollection`) achter; de app keek pas na een halve minuut opnieuw en wisselde dan midden in gebruik, terwijl het papier onder de tabbalk (`PhPaper`) niet opnieuw tekende. Nu kijkt hij elke seconde (`PhThemeStore.readSystem`) en krijgen papier en raster de kleur als invoer.
   Nagespeeld in de simulator: vijf van de vijf keer bleef de oude build licht, de nieuwe werd vijf van de vijf keer donker. Wisselen met de app open geeft op alle zes onderdelen hetzelfde beeld als een verse start. De strook zelf is niet nagespeeld; niet op een toestel gezien.

401. **iPhone, Tijd: schrijven zonder timer en eerder begonnen (22 dec)**. Op verzoek van de eigenaar. Op de startkaart zet een schuif het begin tot 120 minuten terug in stappen van 5; de timer loopt dan vanaf dat moment. Het potlood naast de startbalk opent meteen het formulier Tijd schrijven, met klant, case en de minuten van de schuif al ingevuld; inspreken zit onderin. Het tussenscherm met kiezen tussen typen en inspreken is er in Glas niet meer.
   In de simulator gezien (licht en donker). Niet op een toestel gezien.

402. **iPhone: geluid per stuk zachter of harder (22 dec)**. Op verzoek van de eigenaar ("50% zachter ongeveer", daarna een keuze met voorbeeld per geluid). Voorkeuren › Geluid: per geluid een schuif van 0 tot 100% (standaard 50%, op het oor half zo hard) en een knop om het te horen. Systeemgeluiden kennen geen volume (ze volgen het belvolume en de stille stand), dus de app maakt per stand een zachtere kopie van de WAV (`WAVVolume` in WerkbankCore, met test). Bij 0% klinkt er niets.
   In de simulator: de keuze blijft bewaard en vegen in de lijst gebruikt hem. De kopieën zijn nagemeten (-10 dB bij 50%), niet op het gehoor beoordeeld.

403. **iPhone: ongedaan maken na archiveren en afvinken als klein rondje, 2,5 s (22 dec)**. Op verzoek van de eigenaar; vervangt de balk van zes seconden uit punt 72. In Glas hetzelfde glazen rondje met oranje ring als na versturen (punt 270), op de plek van de blauwe knop. Staat er een mail open, dan links naast de archiveerknop, zodat doortikken archiveren blijft. De grotere oranje plus van het bord wijkt zolang. Etiket houdt de balk, ook 2,5 s.
   Twee oude fouten in "Na archiveren: Volgende" kwamen daarbij boven en zijn hersteld: na het openen van een ongelezen mail ging hij naar de lijst in plaats van de volgende mail, en de volgende mail hield de inhoud van de vorige (een antwoord zou naar de verkeerde zijn gegaan). In de simulator gezien, licht en donker, met terugdraaien vanuit de lijst en de open mail. Niet op een toestel gezien.

404. **iPhone, Voorkeuren: eigen schermen (22 dec)**. Op verzoek van de eigenaar. Inbox, Geluid en Weergave staan elk op een eigen scherm (`PhonePreferencesPage`), met de terugknop in de ronde hoek even ver van boven als van opzij, ook bij een mailbox. De kleine groepen (Mail en privacy, Agenda, Tijd, Claude) staan nog op de hoofdpagina. In de simulator gezien, licht en donker.

405. **iPhone: sneller (22 dec)**. Een mail staat er meteen met opmaak: er ligt altijd één webvlak klaar met een lopend proces (`PhoneMailWebView.take`), in plaats van een nieuw proces per mail. In de simulator van ongeveer 2 s naar 30 tot 70 ms; op een toestel niet gemeten. Verder: de zoekfunctie toont eerst wat lokaal staat en vult de afspraken daarna aan, de mailcache wordt buiten de hoofdthread weggeschreven, en het scherm met de lopende tijd animeert niet meer onafgebroken.
   Het spraakmodel wordt na een update van de app teruggevonden (`WhisperModel.savedFolder`; het bewaarde pad wees naar de oude app-map, waardoor het opnieuw gedownload werd). Niet ingesproken om te testen.

406. **Mac: sneller wisselen, mail opent sneller (22 dec)**. Op verzoek van de eigenaar (de app grondig doorlopen op performance).
   - **Panelen**: een paneel met ronde hoeken wordt eerst samengevoegd en dan één keer afgeknipt (`panelClip`). SwiftUI knipte elk onderdeel apart af (de agenda dertien keer over het hele vlak) en macOS rekende dat bij elk beeld van een beweging opnieuw uit. In de testmodus om en om gemeten (oud, nieuw), gemiste beelden bij vijf keer wisselen: naar mail 44 en 43 tegen 22, 17 en 17; terug 30, 21 en 18 tegen 13, 12 en 10. Het beeld is gelijk gebleven (vergeleken per beeldpunt).
   - **Schuiven** (`SlideX`): de verschuiving telt niet meer mee voor de indeling, zodat lijsten en knoppen niet bij elk beeld een nieuwe plek zien.
   - **Mail openen**: er ligt altijd één leeg webvlak klaar met een lopend proces (`WebKitWarmup.take`), en alle webvlakken delen één proces-groep (`WKWebViewConfiguration.mail`; de waarschuwing dat dat verouderd is, is bekend). Los gemeten 15 ms in plaats van 70 tot 100 (de eerste keer 350).
   - **Verder**: voorbeelden van bijlagen (foto, pdf) worden buiten de hoofdthread gemaakt; de kolommen laden bij openen één keer in plaats van twee keer en tekenen de minutenverversing alleen als er iets veranderde; bij snel scrollen vraagt een regel met een gesprek pas na 0,4 s iets aan Gmail; zoeken toont eerst wat lokaal staat en daarna de afspraken; na mail naar de kolommen schuift de zwoegbank niet meer onzichtbaar mee.
   - **Niet sneller**: de agenda groot en klein maken (40 tot 57 gemiste beelden op tien keer, oud en nieuw gelijk).
   - **Meten**: `-frameMeterAlleen mail` wisselt vijf keer naar mail en terug, net als `agenda` en `week` ook in de testmodus.
   In de echte app bekeken (alleen gekeken, met al gelezen mails): de mails staan er meteen goed bij, met afbeeldingen, geschiedenis en de juiste hoogte. Niet op het scherm bekeken: de voorbeelden van bijlagen.

407. **iPhone: mail in donker tot de rand van de kaart, aftellen na het wegzakken (22 dec)**. Zelf gezien bij het nalopen van 400 tot 405.
   - **Donker**: een bericht lag als licht blok met rechte hoeken los in zijn donkere kaart. Het papier loopt nu van rand tot rand, met de tekst op de lijn van de afzender en onder net zoveel ruimte als boven; een ouder bericht volgt onderaan de ronde hoeken. Hetzelfde bij het citaat in een antwoord.
   - **Openen**: de tekst die er staat tot de opmaak klaar is, staat op dezelfde regels als de mail zelf, en het papier ligt er vast onder. De tekst verspringt niet meer en het papier knippert niet meer.
   - **Wisselen tussen licht en donker** met een open mail maakte het bericht elke keer 16 punten langer; dat is weg.
   - **Bijlagen** staan op dezelfde lijn als de rest van de kaart.
   - **Aftellen**: na het archiveren van een open mail begint de 2,5 s om ongedaan te maken pas als het water stil is (`PhoneWaterDrop.settled`). Eerst was ruim de helft al om voordat het knopje in beeld kwam. De knoppen na versturen staan in een open mail op de hoogte van de rij ernaast.
   - **Testmodus**: de mailcache begint leeg (de verzonnen mails hebben elke keer dezelfde id's) en "Kassa start niet op" heeft een echte bijlage.
   In de simulator gezien, licht en donker, met een gesprek van twee berichten en beide keuzes bij "Na archiveren". Niet op een toestel gezien.

408. **Mac en iPhone: datum boven een citaat in het Nederlands (22 dec)**. Op verzoek van de eigenaar. Boven het citaat in een antwoord stond de datum zoals hij in de kop van de mail staat ("Op Tue, 22 Dec 2026 18:47:13 +0100 schreef …"). Nu "Op 22 december 2026 om 18:47 schreef …", in de eigen tijd, en bij doorsturen net zo achter "Datum:" (`ReplyBuilder.quoteIntro`).
   - Het inlezen staat op één plek (`EMLParser.date`): ook zonder weekdag of seconden, met GMT of met "(CET)" erachter. Een datum die niet te lezen is, blijft staan zoals hij is. Het adresboek had een eigen lezer; die is weg.
   - Op de Mac stond dezelfde ruwe datum op de kaart met de oorspronkelijke mail in het opstelvenster en achter "Datum" in het voorbeeld van een zoekresultaat (mailmodus); daar staat nu "22 dec · 18:47".
   Getest in WerkbankCore; in de simulator een antwoord verstuurd en de mailtekst teruggelezen. Niet op het scherm bekeken: de twee plekken op de Mac (de testmodus heeft daar geen mail). Niet op een toestel gezien.

409. **iPhone en Mac: velden sluiten aan op hun naam (23 dec)**. Op verzoek van de eigenaar. Een veldnaam kreeg altijd een kolom van 96 punten, dus achter "Klant" of "Aan" gaapte een gat.
   - **De regel**: een veld begint 12 punten na de langste veldnaam, en de velden staan onder elkaar op één lijn. De breedte wordt gemeten (`phNameColumn` in `phNameScope`), per kaart (`phFieldCard`) en op een blad over al zijn kaarten samen (`PhSheetBody`). Een heel lange naam (Onderwerp, Uitgevoerd) telt niet mee en duwt alleen zijn eigen veld op. Een nieuw veld gaat dus vanzelf goed; zet nergens meer een vaste kolombreedte.
   - **Waar**: Tijd, Tijd schrijven, Tijdregel, Nieuwe mail, het zoekfilter, Taak, Tijd en Inplannen vanuit een mail, afspraak bekijken en maken, nieuwe taak, taak en mailbox. Op de Mac alleen het stopvenster (Klant en Case, een `Grid`); de andere Mac-vensters sloten al aan.
   - **Voorstellen** staan recht onder wat je typt: adressen in Nieuwe mail en klantnamen onder de titel van een afspraak.
   - **Datum en tijd**: de pil was in donker bijna de kleur van de kaart (`Ph.pill`), waardoor de tijd scheef onder de velden leek te staan.
   - **Agenda**, onderweg gezien: het oranje tijdlabel was links afgesneden en het uur stak erachter uit; de band met hele dagen heeft geen rechte lijn meer onder zijn ronde hoeken, staat aan drie kanten even ver van de rand en heeft geen lege kolom meer tussen "Hele dag" en de afspraak.
   - Ook: de lijn onder de laatste recente zoekopdracht stak buiten de ronde kaart, en de microfoon in Nieuwe taak was kleiner dan de knoppen ernaast.
   In de simulator elk genoemd scherm gezien, in licht of donker en de belangrijkste in allebei; bij het openen verspringt er niets. Niet in de app gezien: het stopvenster op de Mac (alleen de opbouw nagetekend). Niet op een toestel gezien. De klantpagina (alle mail van een bedrijf): punt 413.

410. **Mac en iPhone: het logo van een afzender vult zijn rondje (23 dec)**. Op verzoek van de eigenaar: een vierkant logo stak met zijn hoeken uit het rondje.
   - **De regel** (`LogoWindow` in WerkbankCore, met tests): een logo met een eigen vlak wordt bijgesneden tot het rondje vol is; een los beeldmerk staat op wit, zo groot dat het net past. Er steekt nooit iets uit. Letters tot in de hoeken van een logo verliezen daar een randje.
   - **Eén onderdeel** (`SenderLogo`) tekent nu alle rondjes met een logo: maillijst, open mail, mailmodus en adresboek op de Mac, mail en contacten op de iPhone. Dat waren vier eigen versies met elk een eigen marge. De kleine afgeronde klantlogo's (`ClientLogo`) staan nergens in een rondje en zijn gebleven.
   Nagelopen met 65 logo's van bekende sites, licht en donker, buiten de app getekend; in de simulator gezien in de maillijst en in een open mail. Niet op een toestel gezien.

411. **Mac: archiveren van een open mail zonder klap (23 dec)**. Op verzoek van de eigenaar, met een opname: het paneel zakte in het water en vouwde tegelijk weg. In Glas blijven alleen het zakken en het wegbrokkelen in de lijst over.
   - Het zakken begint nu op één plek (`PanelStore.remove`, `archived`) en geldt voor de knop, ⇧⌘A, een taak maken, archiveren na versturen (punt 15) en een open mail die uit de lijst verdwijnt. Bij de laatste drie was er eerst alleen de klap. Een los mailvenster gaat zonder vouw dicht (`DuoWindowFold.skipFold`).
   - Het kruisje, Esc, een klik ernaast en de prullenbak vouwen nog steeds.
   Gemeten in een onzichtbare testkopie met verzonnen mails: bij archiveren geen enkele vouw, bij het kruisje, de prullenbak en een los venster precies één. Niet met een echte mail geprobeerd.

412. **Mac: geen icoon meer in de menubalk (23 dec)**. Op verzoek van de eigenaar. Het klokje en zijn paneel zijn weg; een timer starten en stoppen kan in het venster, in de zwevende timer en met de snelle invoer.
   - Het icoon bewaarde ook hoe vensters geopend worden. Dat doet nu het menu (`MailFileCommands`, `WindowRouter.install`), dat net zo lang leeft als de app; de klantversie had daar een eigen oplossing voor en gebruikt nu hetzelfde.
   - Het startargument `-glasconcept` is mee weg (Venster › Glasconcept blijft).
   In een losse proef nagegaan: ook zonder open venster gaan het hoofdvenster en een los mailvenster open.

413. **iPhone: de klantpagina in Glas (23 dec)**. Op verzoek van de eigenaar, vervolg op 409. Dit is alle mail van een bedrijf of persoon, vanaf het contactblad.
   - **Knoppen** rond en onderin: sluiten, tijd starten en nieuwe mail; de lijst loopt eronder door. Loopt er al tijd voor deze klant, dan is de startknop oranje (de melding daarover viel achter dit scherm).
   - **Raster**: titel, cijfers en lijsten op 16, de drie cijfers even hoog, taken en mails met dezelfde kolommen (datum, titel, waar hij staat) en ongelezen als stip in de kantlijn. De maand is een gewone kop en blijft niet meer staan bij het scrollen. De rij met mailboxen boven de lijst is weg, want die staat al per regel; boven de naam staat het domein of adres.
   - **Cijfers**: "Mails 2026" krijgt een plus als er meer zijn dan opgehaald (hooguit 100 per mailbox), en een mail die je hier leest telt daarna niet meer als ongelezen.
   - **Onderweg gezien en hersteld**: het labeltje van de mailbox was in donker onzichtbaar (`PhBoxTag`, nu `Ph.pill`; ook in de maillijst en op het bord), en bij een mail in een blad (klantpagina, zoeken) stak de prullenbak net uit de ronde hoek (`PhoneThreadView.inSheet`).
   In de simulator gezien, licht en donker, voor een bedrijf en een persoon, met lopende tijd en een geopende mail. Niet gezien: de plus. Niet op een toestel gezien.

414. **Mac en iPhone: Uitgevoerd met regels, gewone hoeken en tekst binnen het kader (23 dec)**. Op verzoek van de eigenaar, met een schermafbeelding: het veld in Tijd schrijven was bij meer regels helemaal rond.
   - **Mac, Tijd schrijven** (snelle invoer en het plusje): Enter maakt een nieuwe regel, ook die van het cijferblok; loggen is ⌘↩. Het vak heeft hoeken van 14 en groeit tot 12 regels, daarna schuift de tekst erin. De rode rand volgt de vorm. In de lijst zelf bewaart Enter nog steeds (daar is ⌥↩ een nieuwe regel).
   - **Dezelfde vakken op de Mac** (`EntryField.glasBox`, `sheetInput(height: nil)`): stopvenster, Tijd schrijven en het concept in de mailmodus en de notities van een afspraak hebben dezelfde hoeken, en de tekst begint op de lijn van de velden erboven.
   - **iPhone**: na Enter typte je onder de knoppen door. De bladen schuiven nu mee met de cursor (`phFollowsCaret`). In Afronden en het typblad staat de tekst op de lijn van de andere velden; de cursor is daar en in Tijdregel oranje, zoals op de andere bladen.
   - **`TimeEntry.workLine`**: waar maar plek is voor een of twee regels (tijdlijn, dagafsluiting, de lijst en de lopende tijd op de iPhone) staan de regels achter elkaar met " · ".
   Nagelopen met de echte schermen in een onzichtbare testkopie (Mac, ook met echte toetsen, zoals een half getypt accent en dan Enter) en in de simulator, licht en donker, met verzonnen gegevens. Niet gezien: de popup in de gewone Mac-app, het concept in de mailmodus en de tijdlijn met zo'n regel. Niet op een toestel gezien.

415. **Mac: een melding opent altijd de goede Zwoegbank (23 dec)**. Onderweg gezien, met akkoord van de eigenaar: een klik op een mailmelding startte een kopie van 17 dec uit een werkmap (`.claude/worktrees`), naast de lopende app en op dezelfde database.
   - **Oorzaak**: elke build heeft dezelfde bundle-id en had versie 1. macOS kiest dan de eerste map op alfabet, en `.claude` komt vóór `DerivedData`. Voor maillinks gold hetzelfde.
   - **Nu** zet de bouwstap `Bouwversie` (`project.yml`) het aantal commits als `CFBundleVersion` in de Debug-app van de hoofdmap. Werkmappen, de klantversie en proefbuilds blijven op 1 en gaan nooit voor; oude kopieën mogen dus blijven staan.
   Nagegaan met een verzonnen proefapp en daarna bij Zwoegbank zelf: de app in `DerivedData` is eerste keus, ook voor maillinks en na een klantbouw. Niet op een echte melding geklikt.

416. **iPhone: oranje cursor en ronde knoppen in heel Glas (23 dec)**. Op verzoek van de eigenaar, vervolg op 413.
   - **Tekstcursor** (en wat je selecteert) is overal oranje: één tint op `RootView`, die ook geldt in alles wat daarboven opent.
   - **Typblad** (`TimeEntrySheet`; vanuit een afspraak, de widget en de snelle acties) opent in Glas meteen op het formulier en is zo hoog als de velden. Onderin rond: sluiten, inspreken, timer starten en blauw loggen; de duur staat onder de titel. Ga je alsnog inspreken, dan blijft staan wat je al typte en neemt het eerste lege veld op.
   - **De andere tekstknoppen** zijn een icoon: terug naar de standaardtijden in Afronden, een mailbox toevoegen of verwijderen in Voorkeuren, agendatoegang, het slot en het welkomscherm (dat nu ook op het raster staat).
   - **De vraag bij verwijderen** (tijdregel, Afronden, afspraak, mailbox) groeit uit de prullenbak; hij stond bovenaan, ver van de duim.
   - **Toetsenbord**: een blad van iOS (Tijd, Taak en Inplannen bij een mail) blijft zo hoog als zijn inhoud (`PhSheetFrame`, zonder Groot); het scherm erachter schemert niet meer door onder de toetsen (`PhFlipIn`); een wiel opent zonder toetsenbord en vangt geen tikken meer op de regel erboven; een vak met meer regels en het sleutelveld in Voorkeuren staan helemaal in beeld.
   - **Lopende timer** op het vergrendelscherm en in het eiland: de klok vraagt niet meer ruimte dan nodig, zodat de case past (op het vergrendelscherm op twee regels).
   - **Verder**: een melding staat boven de plus, een ronde knop die uit staat is grijs (`PhIconButtonStyle`), "1 contact", en het contactscherm van iOS heeft een blauw vinkje en loopt tot de onderrand.
   In de simulator gezien, licht en donker, met verzonnen gegevens; het welkomscherm en de agendatoegang met een tijdelijke aanpassing, want de testmodus toont ze niet. Niet op een toestel gezien.
   Open: teksten van iOS zelf staan in de app in het Engels ("New Contact"), want `CFBundleDevelopmentRegion` is `en`. Tijd schrijven vanuit een afspraak neemt klant en duur niet over.

417. **Agenda: een afspraak verschuiven op de iPhone, en een vinkje naar "Gedaan" (23 dec)**. Op verzoek van de eigenaar.
   - **Verschuiven (iPhone)**: houd een afspraak vast in Dag, 3 dagen of Werkweek; hij komt los en schuift per kwartier mee, met de nieuwe tijd bij de uren. Loslaten legt hem vast, met het ongedaan-rondje. Bij een herhaling komt eerst de vraag "Alleen deze" of "Deze en alle volgende". Vasthouden zonder te schuiven opent de afspraak. Zie `AgendaShift` en `AgendaShifting`; de rekenregel is die van de Mac (`EventDragMath`).
   - **Vinkje (iPhone en Mac)** op de plek van "Openen in Google Agenda": de afspraak gaat naar de agenda met de naam "Gedaan" (`CalendarService.doneCalendar`), bij een herhaling alleen deze keer, en je kunt het ongedaan maken. Met deelnemers komt eerst een vraag, want zij kunnen een afzegging krijgen. Staat de afspraak er al in, of mag je hem niet wijzigen, dan is er geen vinkje. Zonder agenda "Gedaan" (de klantversie) blijft de link naar Google Agenda staan.
   - **Fout opgelost**: EventKit neemt bij een andere agenda altijd de hele reeks mee, ook met `.thisEvent`. "Alleen deze verplaatsen" op de Mac (menu, slepen, bewerker) verhuisde dus alles. Eén keer gaat nu als losse afspraak mee (zonder deelnemers, die kan EventKit niet zetten) en verdwijnt uit de reeks; voor deze en alle volgende wordt de reeks eerst gesplitst (`CalendarService.place`).
   - **Mac**: de prullenbak bij een afspraak met deelnemers deed niets; de vraag hing aan het leesscherm, terwijl een klik meteen de bewerker opent.
   - **Verder op de iPhone**: gevonden afspraken in Zoeken volgen de agenda (`scheduleLocal`), en het oranje blok voor een nieuwe afspraak heeft ronde hoeken.
   In de simulator gezien, licht en donker, met verzonnen gegevens; de Mac in een onzichtbare testkopie; EventKit met een proefapp en lokale agenda's. Niet geprobeerd in een echte Google-agenda. Niet op een toestel gezien.
   Open: verschuiven naar een andere dag en meescrollen aan de rand. Eén keer uit een echte reeks verschuiven is niet ongedaan te maken (op de Mac ook niet).
