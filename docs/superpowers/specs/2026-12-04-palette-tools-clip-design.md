# Narzędzia palety: pakiet PaletteTools i konwerter schowka (`clip`)

Data: 2026-12-04. Feat nr 28, gałąź `feat/palette-tools-clip` (z `develop`, tylko fork).

## Po co

Użytkownik ma własny launcher nextsol (`~/code/my/ai/nextsol`, ok. 17 tys. linii, ok. 12 modułów wyników pod
prefiksami: konwerter schowka, kalkulator, historia schowka, kolory, waluty, pliki, foldery, karty, porty, mocki,
podsieci, tłumacz). **Docelowo wszystkie te funkcje mają trafić do palety piWardena**, a nextsol przestaje być
potrzebny. Pierwszy moduł: konwerter schowka (`clip`): JSON, wielkość liter i styl tekstu, Base64.

## Cele

- Mechanizm modułów („narzędzi”) palety w osobnym pakiecie `Packages/PaletteTools`, do którego kolejne moduły
  z nextsol dochodzą jako nowe pliki, bez przebudowy palety.
- Konwerter schowka jako pierwszy moduł, zachowaniem jak w nextsol (z różnicami niżej).
- Działa także przy zablokowanym sejfie.
- W ustawieniach: włącznik całej funkcji narzędzi palety i osobny włącznik każdego narzędzia (prośba użytkownika).

## Poza zakresem (teraz)

- Pozostałe moduły nextsol (każdy osobnym featem). Historia schowka.
- Zmiana prefiksów w ustawieniach: prefiks `clip` jest stały.
- Wiersz „Konwerter” bez prefiksu z nextsol (zastępuje go polecenie palety, niżej).

## Anty-cele (porażka, nawet gdy działa)

- Konwerter czyta albo przetwarza hasło: treść oznaczona jako concealed (tak piWarden oznacza skopiowane sekrety),
  transient albo auto-generated nigdy nie jest czytana.
- Treść schowka trafia do logów, komunikatów błędów albo pamięci na dysku.
- Paleta zacina się przy dużym schowku: odczyt najwyżej 1 MB, parsowanie poza głównym wątkiem.

## Ograniczenia

- piWarden działa w piaskownicy macOS. Schowek jest w niej dostępny; dla przyszłych modułów (porty, pliki) to
  ograniczenie wróci.
- Języki aplikacji: en, pl, es, el; każdy nowy tekst w czterech.
- Swift 6.2, macOS 26, jak `Packages/VaultCore`.

## Podejścia (rozważone)

1. **Wspólny mechanizm modułów w osobnym pakiecie** (wybrany przez użytkownika). Paleta pyta moduły obok sejfu;
   kolejne moduły to nowe pliki w pakiecie; testy przez `swift test` bez budowania aplikacji.
2. Jednorazowo, jak `gen`: nowy rodzaj wiersza w `CommandPalette.swift`. Najszybsze teraz, ale każdy kolejny
   moduł dokłada wyjątek do pliku z ok. 1400 liniami. Odrzucone.
3. Linkowanie `LaunchBoxCore` z repo nextsol. Build forka zależny od drugiego repo, teksty tylko po polsku,
   a nextsol ma zniknąć. Odrzucone.

## Pakiet `Packages/PaletteTools`

- Produkt-biblioteka `PaletteTools`, cel testów `PaletteToolsTests` (Swift Testing), bez zależności zewnętrznych,
  `defaultLocalization: "en"`, własny `Localizable.xcstrings` (en, pl, es, el) w zasobach pakietu.
- Dołączony w `project.yml` jak `VaultCore` (tylko do celu aplikacji).
- **Mechanizm** (wzorowany na nextsol `Search/`, okrojony do tego, czego potrzebuje paleta):
  - `PaletteTool` (protokół, `Sendable`): `id`, `prefix` (np. `clip`), nazwa, opis, symbol (do ustawień),
    `results(for: ToolQuery) async -> ToolSection`, `sessionDidEnd()` (domyślnie nic).
  - `ToolSection`: `title` (nagłówek sekcji w palecie, może zależeć od treści, np. „Clipboard · JSON · snake_case”)
    i `rows: [ToolResult]`. (Wybór Claude'a po przeglądzie.)
  - `ToolQuery`: tekst po prefiksie; prefiks rozpoznany jak w nextsol (`Query.parse`): pierwsze słowo równe
    prefiksowi (bez wielkości liter) **i po nim biały znak**. Samo `clip` bez spacji to zwykłe wyszukiwanie.
  - `ToolResult`: `id`, `title`, `subtitle`, `symbol` (SF Symbol), `isEnabled` (wiersz informacyjny bez akcji),
    `perform: @MainActor () async -> ToolOutcome`.
  - `ToolOutcome`: `.dismiss(flash: String?)` (zamknij paletę, opcjonalnie z krótkim komunikatem w stopce, jak
    „Password copied”), `.keepOpen`, `.setQuery(String)`.
  - `ToolRegistry`: lista narzędzi i rozpoznawanie prefiksu (`tool(for: raw) -> (PaletteTool, ToolQuery)?`).
- **Konwerter** (przeniesiony z nextsol `Sources/LaunchBoxCore/Converter/` i `Providers/ConverterProvider.swift`):
  `JSONDocument`, `KeyCase`, `TextCase`, `Base64Text`, `ClipboardFormat` (+ `JSONFormat`), `Base64Format`,
  `TextFormat`, `ConverterOperation`/`AvailableOperation`/`RecognizedContent`/`ConverterPreview`,
  `ClipboardTextAccess` (protokół schowka) i `ConverterTool` (z `ConverterProvider`). Logika i reguły bez zmian,
  w tym: kolejność formatów Base64 → JSON → Tekst, słowa całe dla operacji tekstowych i Base64, prefiksy słów (min. 2
  znaki) dla operacji JSON, `case` wybiera wszystkie operacje tekstowe, pominięcie opcji z wynikiem równym tekstowi,
  kolizja kluczy wyłącza opcję, pamięć rozpoznania po `changeCount`, zapis tylko gdy schowek się nie zmienił
  i wynik jest inny niż tekst.
  - Testy nextsol (`KeyCaseTests`, `TextCaseTests`, `TextFormatTests`, `Base64FormatTests`, `Base64TextTests`,
    `ClipboardFormatTests`, `ConverterProviderTests`) przeniesione i dostosowane do `ConverterTool`.

### Różnice względem nextsol

- **Bez historii schowka**: pod `clip ` (pusty tekst) widać opcje „domyślne” (`isShownByDefault`) oraz te, które
  w nextsol szły pod historię (`isShownBelowHistory`, czyli „Zakoduj do Base64” przy JSON i tekście) na końcu
  listy. Pola `isPinned`/`isTrailing` odpadają.
- **Tekst pod prefiksem bez pasującej opcji** (np. `clip xyz`) i **schowek bez rozpoznanej treści** (pusty, obraz,
  hasło, ponad 1 MB): jeden nieaktywny wiersz „Nothing to convert on the clipboard” / „Brak tekstu do zamiany
  w schowku”, bez akcji. (Wybór Claude'a.)
- **Teksty w czterech językach** (tytuły opcji, wiersz informacyjny, komunikat). Słowa wybierające opcje: angielskie
  i polskie jak w nextsol (`format`, `sformatuj`, `snake`, `upper`, `wielkie`, `decode`, `odkoduj`…); bez
  hiszpańskich i greckich słów (wybór Claude'a, łatwo dodać).
- Podpis opcji: podgląd wyniku (`ConverterPreview.line`, 80 znaków); w nagłówku sekcji format i styl
  („Clipboard · JSON · snake_case”).
- Wynik zapisany zwykłym tekstem (nie concealed), bez znacznika źródła nextsol. Nie uruchamia czyszczenia schowka
  piWardena (to dotyczy tylko sekretów).
- Akcja zwraca `.dismiss(flash:)` z komunikatem „Replaced on the clipboard” / „Zamieniono w schowku”, a gdy nic nie
  zapisano (schowek się zmienił, wynik bez zmian), `.dismiss(flash: nil)`.

## Aplikacja

- `PasteboardTextAccess` (w `App/Sources`, z nextsol): `NSPasteboard.general`; treść z typami
  `org.nspasteboard.ConcealedType`, `org.nspasteboard.TransientType`, `org.nspasteboard.AutoGeneratedType` jest
  wrażliwa (nieczytana); tekst nie-UTF-8 to brak tekstu; nic nie jest logowane.
- **Paleta** (`CommandPalette.swift`):
  - Nowy rodzaj wpisu `Entry.tool(ToolResult)` (jeden, ogólny dla wszystkich przyszłych modułów).
  - Prefiks narzędzia jest rozpoznawany tylko w polu tekstowym i tylko, gdy nie ma żadnego chipa (`>`, `#…`, `@…`,
    `card:`…). Pod prefiksem narzędzia `promoteScopes()` nic nie zamienia w chipy (`clip #x` zostaje tekstem dla
    narzędzia). (Wybór Claude'a po przeglądzie.)
  - Gdy zapytanie zaczyna się prefiksem narzędzia, paleta pokazuje **tylko** wyniki
    tego narzędzia w sekcji nazwanej przez narzędzie (konwerter: „Clipboard”), bez sejfu, poleceń i generatora —
    i bez względu na to, czy sejf jest odblokowany.
  - Wyniki narzędzia liczone asynchronicznie (`.task(id:)` na zapytaniu); spóźniona odpowiedź dla starego zapytania
    jest odrzucana.
  - ↩ (i ⌘1–⌘9) uruchamia `perform`; `.dismiss(flash:)` używa istniejącego `flashThenClose` / `close`;
    `.setQuery` wpisuje tekst w pole. Wiersz nieaktywny: ↩ nic nie robi.
  - Wiersz rysowany ogólnym widokiem `ToolLine` (ikona, tytuł, podpis jednoliniowy), w stylu `ItemLine`.
  - Polecenie palety „Clipboard Converter” / „Konwerter schowka” (symbol `arrow.triangle.2.circlepath`, słowa
    `clip`, `convert`, `converter`, `konwerter`, `json`, `base64`): wpisuje `clip ` w pole i zostaje otwarte.
    Dostępne także przy zablokowanym sejfie (poza blokiem `isUnlocked` w `commands(model:)`), znajdowane po słowach
    i pod `>`; nie dochodzi do krótkiej listy poleceń przy pustym polu. (Wybór Claude'a po przeglądzie.)
- **Zablokowany sejf**:
  1. Paleta otwiera się jak dziś: kursor w polu hasła.
  2. **Esc w polu hasła** przenosi kursor do pola wyszukiwania i chowa wiersz odblokowania.
  3. **Esc w pustym polu wyszukiwania** zamyka paletę, jak dziś.
  4. Wpisanie `clip ` pokazuje konwerter. Wpisanie innego tekstu (nie prefiksu narzędzia ani `>`) przywraca wiersz
     odblokowania (bez przenoszenia kursora do pola hasła).
  5. Następne otwarcie palety zaczyna od pola hasła.
- **Ustawienia** (nowa karta „Tools” / „Narzędzia”, symbol `wand.and.stars`, po „Shortcuts”):
  - Włącznik „Tools in the command palette” / „Narzędzia w palecie” (cała funkcja). Wyłączony: prefiksy nie działają
    (`clip ` to zwykłe wyszukiwanie), polecenie „Konwerter schowka” znika, a Esc przy zablokowanym sejfie działa jak
    dziś (zamyka paletę).
  - Pod nim lista narzędzi, każde z włącznikiem, nazwą, prefiksem i jednym zdaniem opisu (na razie jedno: „Clipboard
    converter” / „Konwerter schowka”, `clip`: „JSON, letter case and Base64 of the text on the clipboard”).
    Wyłączone narzędzie: jego prefiks nie działa i jego polecenie znika. Lista nieaktywna, gdy cała funkcja wyłączona.
  - Domyślnie wszystko włączone (wybór Claude'a). Zapis w `UserDefaults`: `paletteToolsEnabled` (Bool) i
    `paletteToolsDisabled` (lista id wyłączonych narzędzi, więc nowe narzędzia przychodzą włączone).
  - Pakiet nie zna ustawień: aplikacja buduje `ToolRegistry` tylko z włączonych narzędzi (i odświeża go po zmianie).
    Każde narzędzie w pakiecie ma `id`, nazwę, opis i symbol do listy w ustawieniach.
- Tryby demo/zrzutów i reszta aplikacji bez zmian.

## Testy

- `swift test` w `Packages/PaletteTools`: przeniesione testy nextsol + rozpoznawanie prefiksu w `ToolRegistry`
  (`clip` bez spacji nie pasuje, `CLIP ` pasuje) + wiersz informacyjny + atrapa schowka (`ClipboardTextAccess`):
  wrażliwa treść nie daje opcji, ↩ zapisuje wynik i zwraca komunikat, zmieniony w międzyczasie schowek nie jest
  nadpisywany.
- Aplikacja: build (`scripts/swap-local.sh`) i ręczne sprawdzenie: JSON, tekst, Base64, hasło skopiowane
  z piWardena (brak opcji), zablokowany sejf z Esc.

## Do sprawdzenia przy budowie

- Czy macOS 26 pokazuje pytanie o dostęp do schowka przy odczycie bez działania użytkownika. piWarden już czyta
  schowek (`CodeEntry.swift`), a nextsol robi to samo bez pytań, więc raczej nie. Jeśli tak: jednorazowa zgoda jest
  do przyjęcia; zanotować w raporcie.

## Dla wykonawcy

Nazwy typów poza wymienionymi, rozmieszczenie plików w pakiecie (np. `Sources/PaletteTools/Tools/`,
`Sources/PaletteTools/Converter/`), wygląd `ToolLine` (zgodny z `ItemLine`), dokładne brzmienie tekstów
w es/el, sposób podpięcia `.task(id:)`.

## Zmiana 2026-12-04: dwa tryby palety (na prośbę użytkownika, zastępuje sprzeczne punkty wyżej)

Paleta ma dwa tryby: **Sejf** (jak dotąd: loginy, polecenia, generator) i **Narzędzia** (en „Tools”, es „Herramientas”,
el „Εργαλεία”; w rozmowie roboczo „duperele”): narzędzia z nextsol — teraz `clip`, później aplikacje, pliki, foldery,
kalkulator itd.

1. **Wejście do Narzędzi**: Esc w trybie Sejf (odblokowany, także z wpisanym tekstem) przełącza do Narzędzi z pustym
   polem. Przy zablokowanym sejfie: Esc w polu hasła (jak wyżej).
2. **W Narzędziach**: Esc zamyka paletę; ⌫ w pustym polu wraca do trybu Sejf (przy zablokowanym — do pola hasła).
3. **Oznaczenie**: chip „Tools” (symbol `wand.and.stars`) na początku pola i podpowiedź w pustym polu
   „Type clip and a space for the clipboard” / „Wpisz clip i spację, by zamienić schowek”.
4. **W trybie Sejf prefiksy narzędzi nie działają** (`clip ` to zwykłe wyszukiwanie w sejfie). Polecenie „Clipboard
   Converter” zostaje w Sejfie i przełącza do Narzędzi z wpisanym `clip `.
5. **W Narzędziach** tekst bez prefiksu na razie nie daje wyników (wiersz „Type a tool's word and a space, like clip ”
   / „Wpisz słowo narzędzia i spację, np. clip ”, bez akcji). Polecenia sejfu tu nie występują.
6. **Skrót globalny „Tools”** (Ustawienia › Skróty, nowa pozycja „Open the palette's tools” / „Narzędzia palety”,
   domyślnie bez klawiszy): otwiera paletę od razu w Narzędziach, także przy zablokowanym sejfie (bez pola hasła).
   Gdy paleta jest otwarta w Narzędziach, ten skrót ją zamyka (jak skrót palety).
7. **Wyłączenie całości** w Ustawieniach › Narzędzia wyłącza tryb: Esc zamyka paletę jak dawniej, skrót „Tools” nic nie
   robi. Wyłączenie wszystkich narzędzi zostawia tryb (z wierszem z punktu 5).
8. Każde otwarcie zwykłym skrótem palety zaczyna w trybie Sejf.

## Zmiana 2026-12-04 (2): każda paleta tylko ze swojego skrótu

Prośba użytkownika: „usuń możliwość wejścia do palety [narzędzi] przez Esc z palety sejfu; do każdej palety wejście tylko
z jej skrótu klawiszowego”. Zastępuje punkty 1, 2, 4 i 7 poprzedniej zmiany:

- Esc w Sejfie (i w polu hasła) zamyka paletę, jak przed #28. W Narzędziach Esc też zamyka.
- Brak powrotu ⌫ i brak polecenia „Konwerter schowka” w Sejfie; chip „Narzędzia” to tylko etykieta.
- Skrót „Narzędzia palety” (domyślnie ⌥Spacja): zamknięta → otwiera w Narzędziach; otwarta w Sejfie → przechodzi do
  Narzędzi; otwarta w Narzędziach → zamyka. Skrót palety (⇧⌘Spacja) symetrycznie: otwarta w Narzędziach → do Sejfu.
