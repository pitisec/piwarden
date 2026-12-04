# Narzędzia palety: kalkulator (#29) — plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans (inline, wybór użytkownika z #28).

**Goal:** W trybie Narzędzia tekst bez prefiksu liczy wyrażenie (kalkulator z nextsol); mechanizm narzędzi zna narzędzia bez prefiksu, kilka prefiksów, ⌥↩ i podpis ↵.

**Architecture:** Pakiet `PaletteTools`: `PaletteTool.prefixes` + `answersWithoutPrefix`, `ToolRegistry.route`; `CalculatorTool` nad kodem kalkulatora z nextsol. Aplikacja: paleta pyta równolegle wszystkie narzędzia bez prefiksu i pokazuje ich sekcje w kolejności rejestru.

**Tech Stack:** Swift 6, Swift Testing, SwiftUI, xcstrings.

**Spec:** `docs/superpowers/specs/2026-12-04-palette-tools-launcher-design.md`

## Global Constraints

- Nowe teksty: en + pl/es/el; katalog aplikacji dopisywany bez sortowania.
- Kopia wyniku kalkulatora to zwykły tekst (`ClipboardTextAccess.write`), nie concealed.
- Ustawienia kalkulatora stałe: `CalculatorSettings.default` (format systemowy, stopnie).
- Tylko lokalne commity; bez Co-Authored-By.

## Review Focus

- Odpowiedź dla starego tekstu nie może pojawić się pod nowym (klucz na narzędzie).
- `clip ` z prefiksem nie pyta kalkulatora; `2+2` bez prefiksu nie pyta konwertera.
- Tekst nie będący wyrażeniem (`safari`) — brak sekcji kalkulatora, bez pustych nagłówków.
- ⌥↩ na wierszu bez `alternate` nic nie robi.
- Wyłączony kalkulator w Ustawieniach — brak wiersza.

---

### Task 1: Mechanizm — prefiksy, narzędzia bez prefiksu, ⌥↩

**Files:** `Sources/PaletteTools/Tools/PaletteTool.swift`, `Tools/ToolRegistry.swift`, `Converter/ConverterTool.swift`, `Tests/PaletteToolsTests/ToolRegistryTests.swift`, `ConverterToolTests.swift`.

**Interfaces — Produces:**
- `PaletteTool.prefixes: [String]` (zastępuje `prefix`), `answersWithoutPrefix: Bool` (domyślnie false).
- `ToolQuery(prefix: String?, text: String)`.
- `ToolAction(title: String, perform: @MainActor @Sendable () async -> ToolOutcome)`; `ToolResult` + `returnTitle: String?`, `alternate: ToolAction?`.
- `enum ToolRoute { case prefixed(any PaletteTool, ToolQuery); case unprefixed([any PaletteTool], ToolQuery) }`; `ToolRegistry.route(_ raw: String) -> ToolRoute?` — nil dla pustego tekstu i gdy nic nie odpowiada bez prefiksu.

- [ ] Testy `ToolRegistryTests`: dotychczasowe przez `route`; `routesUnprefixedTextToToolsWithoutPrefixInOrder`, `emptyTextRoutesNowhere`, `prefixWinsOverUnprefixed`, `toolWithTwoPrefixes` (`f x` i `d x` → to samo narzędzie, prefiks w zapytaniu), `noUnprefixedToolsGivesNil`.
- [ ] RED (`swift test` nie kompiluje), implementacja, GREEN (wszystkie testy pakietu).
- [ ] Commit.

### Task 2: Kalkulator w pakiecie

**Files:** `Sources/PaletteTools/Calculator/{Calculator,CalculatorFormat,IntegerCalculator,CalculatorSettings,CalculatorTool}.swift`, testy `CalculatorTests`, `CalculatorFormatTests`, `IntegerCalculatorTests` (kopie z nextsol, `@testable import PaletteTools`), `CalculatorToolTests` (z `CalculatorProviderTests`).

**Interfaces — Produces:** `CalculatorTool(access: any ClipboardTextAccess, system: CalculatorFormat.Separators = .init(locale: .current))`, id `calculator`, `prefixes: []`, `answersWithoutPrefix: true`, symbol `equal.square`, nazwa „Calculator”, sekcja „Calculator”. Wiersz id `result`, tytuł `"2+2 = 4"`, `returnTitle` „Copy”, ↵ kopiuje `copyText`, `alternate` „Copy with a dot” (`plainText`) albo dla systemu ≠ dec „Copy with prefix” (`IntegerFormat.prefixed`); wynik `.dismiss(flash: "Copied")`. Brak wyrażenia → sekcja bez wierszy.

- [ ] Testy CalculatorToolTests: przypadki z `CalculatorProviderTests` (tytuły, kopie, `nonExpressionsGiveNothing`, `prefixedQueryGivesNothing`) na nowym API.
- [ ] RED, kopia plików + `CalculatorTool`, GREEN, commit.

### Task 3: Paleta i ustawienia

**Files:** `App/Sources/CommandPalette.swift`, `PaletteToolSettings.swift`, `ToolsSettings.swift`, `App/Resources/Localizable.xcstrings`.

- `toolAnswers: [String: (key: String, section: ToolSection)]` (po id narzędzia); `.task(id: toolKey)` pyta wszystkie narzędzia trasy równolegle (`withTaskGroup`), każdą odpowiedź wstawia od razu, gdy przyjdzie.
- Sekcje: w kolejności trasy, tylko z wierszami i z aktualnym kluczem. Bez tekstu: wiersz-podpowiedź jak w #28.
- `run`: ⌥ i `alternate` → `alternate.perform`, wspólna obsługa `ToolOutcome`.
- Stopka: `returnTitle ?? "Run"` przy ↵, `alternate.title` przy ⌥↵.
- Rejestr: `[CalculatorTool(access:), ConverterTool(access:)]`; polecenie narzędzia bez prefiksu wchodzi do Narzędzi z pustym polem.
- Ustawienia: keycapy wszystkich prefiksów (brak przy pustej liście).
- Podpowiedź pustego pola: „Calculate, or type clip and a space for the clipboard” (do czasu #30/#31).
- [ ] Build (`scripts/swap-local.sh`), commit, feats.md.
