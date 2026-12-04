# Narzędzia palety: kalkulator, aplikacje, pliki i foldery

Data: 2026-12-04. Featy nr 29 (kalkulator), 30 (aplikacje), 31 (pliki i foldery); każdy na własnej gałęzi, kolejno
na sobie, pierwsza z `feat/palette-tools-clip` (#28). Tylko fork. Ciąg dalszy:
`docs/superpowers/specs/2026-12-04-palette-tools-clip-design.md` (mechanizm narzędzi, tryby Sejf/Narzędzia).

## Po co

Przenoszenie launchera nextsol (`~/code/my/ai/nextsol`) do trybu Narzędzia palety. Ten etap: kalkulator, wyszukiwanie
aplikacji, plików i folderów — to, czego użytkownik używa w nextsol najczęściej.

## Cele

- W Narzędziach tekst **bez prefiksu** daje naraz: wynik kalkulatora (gdy tekst jest wyrażeniem), pasujące aplikacje,
  a od 3 znaków do 5 plików/folderów — jak w nextsol.
- Prefiks `f ` = tylko pliki (do 50), `d ` = tylko foldery (do 50), jak w nextsol.
- Działa w piaskownicy (sprawdzone próbą 2026-12-04: `/Applications` i `/System/Applications` czytelne, Spotlight
  znajduje aplikacje; pliki w katalogu domowym niewidoczne bez zgody).
- Każde narzędzie z osobnym włącznikiem w Ustawieniach › Narzędzia (mechanizm z #28).

## Poza zakresem

- Ustawienia kalkulatora (format liczb, stopnie/radiany): stałe domyślne nextsol — format systemowy, stopnie.
- Podsieci (`192.168.1.0/24`), kolory, waluty, karty, porty, mocki, tłumacz, historia schowka: osobne featy.
- Historia zapytań (↑) i znacznik „anywhere” (`⎵`) z nextsol.
- `~/Applications` (piaskownica go nie czyta; Spotlight może go zwrócić — wtedy jest, ale nie gwarantujemy).

## Anty-cele

- Okno zgody wyskakuje samo przy starcie aplikacji (piWarden często startuje schowany przy logowaniu).
- Wyszukiwanie zacina paletę: skan aplikacji i Spotlight zawsze poza głównym wątkiem; wynik dla starego zapytania nigdy
  nie zastępuje nowego (mechanizm `toolKey` z #28).
- Ścieżki plików i nazwy w logach.

## Podejścia (rozważone dla plików i folderów)

1. **Foldery wskazane w Ustawieniach, zgoda zapamiętana na stałe** (wybrane przez użytkownika): domyślnie `~`, zgoda
   jednym kliknięciem, pytana raz. Nowe uprawnienie `com.apple.security.files.bookmarks.app-scope`.
2. Pomocnik poza piaskownicą (jak „Triwarden Auto-Type”): szuka wszędzie bez zgody; więcej pracy i drugi proces z
   szerokim dostępem do dysku obok menedżera haseł. Odrzucone.
3. Wyłączenie piaskownicy w forku: osłabia ochronę menedżera haseł. Odrzucone.

## Mechanizm (zmiany w pakiecie `PaletteTools`, w #29)

- `PaletteTool.prefix` staje się `String?`; narzędzie bez prefiksu (kalkulator, aplikacje) odpowiada na tekst bez
  prefiksu. Pliki: jedno narzędzie `files` z prefiksami `f` (pliki) i `d` (foldery) **oraz** odpowiedzią bez
  prefiksu — więc protokół dostaje `prefixes: [String]` (pusta lista = tylko bez prefiksu) i flagę
  `answersWithoutPrefix: Bool`. `ToolQuery` niesie rozpoznany prefiks albo `nil`.
- `ToolRegistry.match` → `route(raw) -> ToolRoute`: `.prefixed(tool, query)` albo `.unprefixed([tool], query)`
  (narzędzia z `answersWithoutPrefix`, w kolejności rejestru). Pusty tekst bez prefiksu: brak zapytań (wiersz-podpowiedź jak w #28).
- Paleta bez prefiksu pyta narzędzia równolegle i pokazuje **sekcje w stałej kolejności**: Kalkulator, Aplikacje,
  Pliki. Sekcja pojawia się, gdy jej narzędzie odpowie (nie czeka na najwolniejsze); każda odpowiedź ma klucz zapytania.
- `ToolResult` dostaje: `icon: ToolIcon` (`.symbol(String)` albo `.file(path)` — ikona pliku/aplikacji z
  `NSWorkspace`, z pamięcią podręczną w aplikacji), `alternate: (title, perform)?` dla ⌥↩, `returnTitle` (podpis ↵
  w stopce, np. „Open”, „Copy”). Istniejący `symbol` zastępuje `icon`.
- **Ranking i dopasowanie**: `FuzzyMatcher` z nextsol (bez zmian). Pamięć użycia (`UsageStore` z nextsol) jako plik
  JSON w kontenerze aplikacji zamiast SQLite: uruchomienie aplikacji z palety podbija ją w kolejnych wynikach.

## Kalkulator (#29)

- Z nextsol: `Calculator`, `CalculatorFormat`, `IntegerCalculator` (+ testy), zachowanie `CalculatorProvider`:
  wyrażenie (`2+2`, `sin(90)`, `35 dec in hex`, `0xff and 0x0f`) → jeden wiersz: tytuł `2+2 = 4`, ikona `equal.square`.
  ↩ kopiuje wynik w formacie systemu (`3,5` w polskim), ⌥↩ kopiuje z kropką (`3.5`); dla wyniku całkowitego w innym
  systemie ↩ kopiuje cyfry, ⌥↩ z prefiksem (`0x23`). Kopia to zwykły tekst (nie concealed), stopka „Copied”.
- Narzędzie `calculator`, bez prefiksu, nazwa „Calculator” / „Kalkulator”.

## Aplikacje (#30)

- Z nextsol: `AppScanner` (foldery `/Applications`, `/System/Applications`, `/System/Applications/Utilities`,
  `/System/Library/CoreServices/Applications` oraz — gdy czytelny — `~/Applications`), `AppEntry`, `DirectoryWatcher`
  (przeskanowanie po zmianie w folderach), zachowanie `AppsProvider` (do 8 wyników, dopasowanie rozmyte po nazwie
  wyświetlanej i nazwach alternatywnych, ranking z pamięcią użycia).
- Wiersz: ikona aplikacji, nazwa, podpis = folder (`/Applications`), ↩ uruchamia (`NSWorkspace.openApplication`) i
  zamyka paletę, ⌥↩ pokazuje w Finderze.
- Skan przy pierwszym wejściu do Narzędzi (nie przy starcie aplikacji), potem obserwacja folderów.
- Narzędzie `apps`, bez prefiksu, nazwa „Applications” / „Aplikacje”.

## Pliki i foldery (#31)

- Z nextsol: `FileFilter`, `NamePattern`, `FileSearching`, `FileSearchSettings` (bez `anywhereMarker`),
  zachowanie `FilesProvider` (bez prefiksu: od 3 znaków, do 5 wierszy plików i folderów, poniżej aplikacji o tym samym
  dopasowaniu; `f `: pliki od 1 znaku, do 50; `d `: foldery, do 50), wyszukiwanie przez Spotlight
  (`SpotlightFileSearch`, z opóźnieniem 120 ms i anulowaniem przy pisaniu).
- Wiersz: ikona pliku, nazwa, podpis = folder z `~`, ↩ otwiera, ⌥↩ pokazuje w Finderze.
- **Foldery i zgoda**:
  - Lista folderów do przeszukiwania domyślnie `~`; pomijane `~/Library` i wzorce nextsol (`node_modules`, `.git`,
    `.build`, `DerivedData`, `Pods`, `build`, `*.log`, `*.tmp`, `.DS_Store`); ukryte pliki pomijane.
  - Każdy folder z listy ma zapamiętaną zgodę (security-scoped bookmark, `UserDefaults`). Folder bez zgody nie jest
    przeszukiwany.
  - **Zgoda pytana raz** (prośba użytkownika: „domyślnie dodane i tylko przy pierwszym uruchomieniu pytaj o zgodę”):
    przy pierwszym wejściu do Narzędzi po instalacji #31 (nie przy starcie aplikacji — piWarden startuje schowany przy
    logowaniu), gdy `~` nie ma zgody, paleta się zamyka i otwiera się systemowe okno wyboru folderu ustawione na `~`,
    z opisem „piWarden searches files here only from the command palette's Tools” i przyciskiem „Allow” / „Zezwól”.
    Wybranie `~` zapisuje zgodę; innego folderu — zastępuje nim `~` na liście. Po zamknięciu okna (zgoda albo
    anulowanie) paleta otwiera się ponownie w Narzędziach. Znacznik „już pytano” zapisany na stałe: drugi raz okno
    samo się nie pokazuje.
  - Po anulowaniu: bez wierszy zgody w palecie; pliki i foldery nie dają wyników, a `f ` / `d ` pokazują jeden wiersz
    informacyjny „Allow searching files in Settings › Tools” / „Zezwól na szukanie plików w Ustawieniach › Narzędzia”
    (↩ otwiera tę kartę).
  - Ustawienia › Narzędzia › Pliki i foldery: lista folderów (dodaj przyciskiem — od razu z oknem zgody; usuń), przy
    folderze bez zgody ostrzeżenie i przycisk „Allow…”.
  - Spotlight pytany z zakresem = foldery ze zgodą, w trakcie zapytania `startAccessingSecurityScopedResource`;
    otwieranie pliku też w zakresie zgody.
- **Pierwszy krok #31**: sprawdzić ręcznie z użytkownikiem, że Spotlight znajduje pliki w folderze ze zgodą
  (próba z 2026-12-04 tego nie objęła). Jeśli nie — wrócić z alternatywą (np. przeszukiwanie `FileManager` w tle).
- Narzędzie `files`, prefiksy `f` i `d`, nazwa „Files and Folders” / „Pliki i foldery”.

## Paleta (Narzędzia)

- Podpowiedź pustego pola: „Search apps and files, calculate, or type clip” / „Szukaj aplikacji i plików, licz albo
  wpisz clip”; wiersz-podpowiedź bez tekstu: to samo.
- Stopka dla wiersza narzędzia: `returnTitle` przy ↵ i tytuł `alternate` przy ⌥↵.
- ⌘1–⌘9 jak dotąd.

## Testy

- Pakiet: przeniesione testy nextsol (`CalculatorTests`, `CalculatorFormatTests`, `IntegerCalculatorTests`,
  `AppScannerTests`, `AppsProviderTests`, `FuzzyMatcherTests`, `UsageStoreTests`, `FileFilterTests`,
  `NamePatternTests`, `FilesProviderTests`, `FileSearchSettingsTests`) dostosowane do API narzędzi; nowe:
  `ToolRegistry.route` (prefiksy `f`/`d`, bez prefiksu, kolejność).
- Aplikacja: build + ręcznie (kalkulator, uruchomienie aplikacji, zgoda na `~`, `f`, `d`, Finder po ⌥↩).

## Dla wykonawcy

Rozmieszczenie plików w pakiecie, sposób zapisu pamięci użycia (plik JSON w kontenerze, format dowolny), pamięć ikon
w aplikacji, dokładne brzmienie es/el.
