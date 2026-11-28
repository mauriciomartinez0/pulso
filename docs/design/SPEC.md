# Pulso — Phase 1 design spec

Status: draft for implementation · Scope: Phase 1 (local core, offline, no parser) · Platform: iOS 17, SwiftUI, no third-party libraries.

This spec is the single source of truth for the Phase 1 UI. Prose is English; **every UI string is Spanish (Colombia) and must be used exactly as written** (put them in the String Catalog under the key shown or the literal itself). Where a string has a placeholder, `%@` / `{name}` marks it.

Principles, in priority order:
1. **Numbers are the hero.** Amounts are the largest, boldest element on any screen; everything else is quiet.
2. **System first.** Standard SwiftUI containers (`NavigationStack`, `List` `.insetGrouped`, `Form`, `.sheet`, `.confirmationDialog`, `.alert`, `.searchable`, `.swipeActions`). No custom nav bars, no custom fonts, no gradients, no card shadows.
3. **One accent color.** Everything interactive uses it; nothing decorative does.
4. **Accessible by construction.** Dynamic Type text styles only, VoiceOver labels on every control and amount, 44×44 pt minimum targets, meaning never carried by color alone.

---

## 1. Design tokens

Implement as a `Theme` namespace (static members) plus color assets in `Assets.xcassets` with Any/Dark appearances. Never hardcode a color or font in a view.

### 1.1 Accent color

| Token | Light | Dark | Contrast check |
|---|---|---|---|
| `AccentColor` (asset, set as app accent) | `#0A7A6F` | `#3DD6C3` | Light: 5.22:1 on `#FFFFFF`, 4.67:1 on `#F2F2F7`. Dark: 11.6:1 on `#000000`, 9.4:1 on `#1C1C1E`, 7.7:1 on `#2C2C2E` |
| `onAccent` (text/glyph on accent fill) | `#FFFFFF` | `#000000` | 5.22:1 / 11.6:1 |

The accent is a deep teal ("pulse" without the medical red). Use it for: tint of buttons/links/toggles/progress, selected tab, selected chip fill, the "+" button. Do not use it for amounts.

### 1.2 Semantic colors

All pass WCAG AA (≥ 4.5:1) as text on `systemBackground`, `systemGroupedBackground` and `secondarySystemGroupedBackground` in both modes.

| Token | Light | Dark | Use | Non-color companion (mandatory) |
|---|---|---|---|---|
| `spent` | `Color.primary` (label) | `Color.primary` | Expense amounts | No sign; expenses are the default |
| `income` | `#1E7B34` | `#4ADE80` | Income amounts | Leading "+" sign and `arrow.down.left` icon in rows |
| `overBudget` | `#C4211A` | `#FF6961` | Over-budget amounts, bars | `exclamationmark.triangle.fill` + text "Te pasaste por {monto}" |
| `needsReview` | `#A65A00` | `#FFB340` | "Por revisar" badge (Phase 2) | `questionmark.circle.fill` + count text |
| `warning` (≥ 80 % of budget) | same as `needsReview` | same | Budget bar 80–99 % | Text "Quedan {monto}" stays; bar label "{n} %" |
| Secondary text | `Color.secondary` | `Color.secondary` | Captions, metadata | — |
| Backgrounds | `Color(.systemGroupedBackground)` for screens, `Color(.secondarySystemGroupedBackground)` for rows/cards | system | — | — |

### 1.3 Spacing, radii, sizes

Spacing scale (pt), named `Theme.Space`: `xxs 2 · xs 4 · s 8 · m 12 · l 16 · xl 24 · xxl 32 · xxxl 48`.
- Screen horizontal margin: use the system inset of `List`/`Form` (do not add padding). For custom stacks outside a List: `l` (16).
- Gap between sections in custom stacks: `xl` (24). Inside a row: `m` (12) between icon and text, `xs` (4) between title and subtitle.

Radii, `Theme.Radius`: `chip = capsule`, `card 12` (matches inset grouped list), `sheetControl 10` (keypad keys, segmented-like controls), `icon = circle`, `bar 4` (progress bars, height 8).

Sizes: category icon circle 32 pt in rows, 28 pt in chips, 44 pt in the category editor; minimum hit area 44×44 (use `.contentShape(Rectangle())` and `.frame(minHeight: 44)`).

### 1.4 Typography

Only Dynamic Type text styles. Money always uses `.monospacedDigit()` so columns and live-typing don't jitter.

| Token | Style | Weight | Use |
|---|---|---|---|
| `moneyHero` | `.largeTitle` | `.bold`, `.monospacedDigit()`, `.fontDesign(.rounded)` | Inicio month total, entry sheet amount |
| `moneyLarge` | `.title2` | `.semibold`, monospaced digits, rounded | Budget totals, detail sheet amount |
| `moneyRow` | `.body` | `.semibold`, monospaced digits | Transaction rows, budget rows |
| `moneyCaption` | `.subheadline` | `.regular`, monospaced digits | Day totals, "vs. mes pasado", remaining |
| `title` | `.headline` | default | Row titles |
| `meta` | `.subheadline` / `.footnote` | default, `Color.secondary` | Category name, time, notes |
| `sectionHeader` | system List header | — | Never restyle headers |

The entry sheet amount uses `.system(size: 56, weight: .bold, design: .rounded)` scaled with `@ScaledMetric(relativeTo: .largeTitle)` and `.minimumScaleFactor(0.4)` + `lineLimit(1)` so 9-digit amounts fit.

### 1.5 Default categories

Icon rendering: white SF Symbol (`.font(.system(size: iconSize * 0.5, weight: .semibold))`) centered on a circle filled with the category color. The glyph is the informative part (all fills give ≥ 3:1 against white); the circle is decorative, so the same fills are used in light and dark. Category is **always** shown with its name or a VoiceOver label — color is never the only cue.

| Order | Name (exact) | SF Symbol | Fill | White-on-fill |
|---|---|---|---|---|
| 1 | Mercado | `cart.fill` | `#2E8540` | 4.6:1 |
| 2 | Restaurantes | `fork.knife` | `#D9480F` | 4.3:1 |
| 3 | Transporte | `bus.fill` | `#1C6DD0` | 5.1:1 |
| 4 | Hogar | `house.fill` | `#8B5E34` | 5.6:1 |
| 5 | Servicios | `bolt.fill` | `#B7791F` | 3.6:1 |
| 6 | Salud | `cross.case.fill` | `#D6336C` | 4.6:1 |
| 7 | Entretenimiento | `popcorn.fill` | `#7048E8` | 5.6:1 |
| 8 | Compras | `bag.fill` | `#9C36B5` | 5.8:1 |
| 9 | Educación | `book.fill` | `#0B7285` | 5.6:1 |
| 10 | Transferencias | `arrow.left.arrow.right` | `#7A828A` | 3.9:1 |
| 11 | Otros | `square.grid.2x2.fill` | `#6C757D` | 4.7:1 |

Income transactions use the same category list; a new income-only category is not needed in Phase 1 ("Transferencias" or "Otros" are typical).

Custom-category palette (color picker in Ajustes, 12 swatches): the 11 fills above plus `#099268` (mint green, 4.0:1). Pure red is deliberately excluded: it is reserved for over-budget. Icon picker offers these symbols: the 11 above plus `car.fill`, `fuelpump.fill`, `airplane`, `gift.fill`, `pawprint.fill`, `figure.run`, `tshirt.fill`, `wifi`, `phone.fill`, `creditcard.fill`, `banknote.fill`, `heart.fill`, `gamecontroller.fill`, `cup.and.saucer.fill`, `wrench.and.screwdriver.fill`, `graduationcap.fill`, `stethoscope`, `building.columns.fill`.

---

## 2. Money formatting (COP)

Amounts are `Int64` minor units (ADR-0006). One formatter, `MoneyFormatter`, in PulsoCore or the app — views never format money themselves.

### 2.1 Standard format (everywhere except widgets)

Locale `es_CO`: thousands separator `.`, decimal separator `,`, symbol `$` prefix with **no space**.

| Minor units | Display | VoiceOver |
|---|---|---|
| 4 590 000 | `$45.900` | "45.900 pesos" |
| 4 590 050 | `$45.900,50` | "45.900 pesos con 50 centavos" |
| 0 | `$0` | "0 pesos" |
| 123 456 789 00 | `$123.456.789` | "123.456.789 pesos" |

Rules:
- If `minorUnits % 100 == 0` show no decimals; otherwise always show exactly two (`,05`, never `,5`).
- Build on `FormatStyle.Currency(code: "COP").locale(Locale(identifier: "es_CO"))` with `.precision(.fractionLength(0))` or `(2)` per the rule above; then strip any space/NBSP between `$` and the digits (Foundation may emit `$ 45.900`). Unit-test the exact output string.
- Never show "COP" in the UI except in Ajustes → Moneda.
- VoiceOver: never read the `$` glyph (it reads "dólar"). Every `MoneyText` sets `accessibilityLabel` to the spoken form above; numbers spoken with `.` grouping are read correctly by the es-CO voice.

### 2.2 Sign and direction

- **Expense**: no sign, `spent` color: `$45.900`.
- **Income**: leading `+`, `income` color: `+$1.200.000`. VoiceOver: "Ingreso, 1.200.000 pesos".
- **Totals that can go negative** (e.g. remaining budget, net month): use the minus sign `−` (U+2212) before `$`: `−$12.000`. Over-budget remaining is never shown as negative; it is shown as "Te pasaste por $12.000" (see §4.4).
- **Comparison deltas** ("vs. mes pasado"): `↑ $85.000 más que el mes pasado` / `↓ $40.000 menos que el mes pasado` / `Igual que el mes pasado`. The arrow is an SF Symbol (`arrow.up.right` / `arrow.down.right`), in `Color.secondary` — spending more is not shamed with red.

### 2.3 Compact format (widgets only)

Used only when the standard string does not fit the widget family; never inside the app.

| Range | Format | Example |
|---|---|---|
| < 1 000 000 | standard, no decimals | `$845.900` |
| 1 000 000 – 999 999 999 | millions, 1 decimal, `,` separator, ` M` (space + M) | `$1,2 M`, `$12,5 M` |
| ≥ 1 000 000 000 | thousands of millions, `mil M` | `$1,3 mil M` |

Drop a trailing `,0` (`$2 M`, not `$2,0 M`). Round half-down to avoid overstating (`1.259.000 → $1,2 M`). VoiceOver for compact values still speaks the exact amount.

### 2.4 Amount input

The entry keypad builds an integer of **whole pesos** by default. A `,` key switches to cents entry (max 2 digits). Max 12 integer digits. Live display uses the standard format as you type (`4` → `$4`, `45` → `$45`, `4590` → `$4.590`). Leading zeros ignored. Delete removes the last typed digit (or the `,` if cents empty).

---

## 3. Navigation

Root: `TabView` with 4 tabs, each wrapping its own `NavigationStack` with `.navigationBarTitleDisplayMode(.large)`.

| Tab | Label | SF Symbol | Nav title |
|---|---|---|---|
| 1 | Inicio | `house` (system fills when selected) | Inicio |
| 2 | Movimientos | `list.bullet.rectangle` | Movimientos |
| 3 | Presupuestos | `chart.pie` | Presupuestos |
| 4 | Ajustes | `gearshape` | Ajustes |

### Manual entry ("+")
- **Inicio and Movimientos** both show a **floating action button** bottom-trailing, above the tab bar: 56 pt circle, accent fill, `plus` symbol `.title2.weight(.semibold)` in `onAccent`, `l` (16) from the trailing edge and bottom safe area. Shadow: none in dark, `0 2 8 rgba(0,0,0,0.15)` in light (the only shadow in the app).
- VoiceOver label "Agregar movimiento", hint "Registra un gasto o ingreso manual".
- Do **not** also add a toolbar "+" on these screens (avoid two "+" on one screen).
- The FAB hides (fade + scale 0.8, 0.15 s) while the search field in Movimientos is focused, and when Dynamic Type is an AX size the FAB stays but list bottom content gets `safeAreaInset(edge: .bottom)` of 72 pt so the last row is never covered.
- Tapping it presents the **Entrada manual** sheet (§4.3). The sheet can also be opened via the URL `pulso://nuevo` (used later by the widget and Shortcuts).

---

## 4. Screens

Shared state patterns:
- **Loading**: SwiftData fetches are local and fast; show nothing (no spinner) for < 300 ms, then `ProgressView()` centered. No skeletons.
- **Error**: inline `ContentUnavailableView` with symbol `exclamationmark.triangle`, title "No pudimos cargar tus datos", description "Intenta de nuevo. Tus datos siguen guardados en este iPhone.", button "Reintentar". If the store can't be opened the same view replaces the whole app (nothing is deleted) and the widget shows "Abre Pulso para ver tus datos". Save failures show an `.alert` (§5.4).
- **Empty**: `EmptyState` component (§6) — always with one clear action.

### 4.1 Inicio

Container: `ScrollView` with a `VStack(spacing: xl)` on `systemGroupedBackground`, content in `secondarySystemGroupedBackground` cards (radius 12, internal padding `l`). Nav title "Inicio". Toolbar leading: nothing. Toolbar trailing: "Por revisar" badge (Phase 2 placeholder, see below).

Top to bottom:

1. **Month hero** (no card, sits on the background, leading-aligned)
   - Caption `meta`: "Gastado en {mes}" → "Gastado en noviembre" (month name lowercase, es-CO).
   - `MoneyText` `moneyHero`: total expenses of the current calendar month (income excluded).
   - Delta line `moneyCaption`, secondary: see §2.2 (compares to the **same day-of-month range** of last month, e.g. Nov 1–28 vs Oct 1–28). If last month has no data: "Primer mes con Pulso".
   - If any income this month, one more caption: "Ingresos: +$1.200.000" (income color on the amount only).
   - VoiceOver: combine into one element: "Gastado en noviembre, 845.900 pesos. 85.000 pesos más que el mes pasado."

2. **Presupuestos summary card** (only if ≥ 1 budget exists)
   - Header row: "Presupuestos" (`headline`) + trailing "Ver todos" (accent, navigates to tab 3).
   - One overall `BudgetProgressRow` (style `.compact`) for the sum of all budgets: title "Total del mes", "Quedan $354.100 de $1.200.000".
   - Below, up to 2 rows for the budgets with the highest % used (show over-budget first).
   - If no budgets: a single-row card "Define un presupuesto para saber cuánto te queda." with button "Crear presupuesto" (opens the budget sheet).

3. **Top categorías card**
   - Header "En qué gastas más".
   - Up to 4 rows: category icon (32) · name · trailing amount `moneyRow` · below the name a thin bar (height 4, category color, width = share of month spend) and "%" caption ("32 %"). Percent text is always present, the bar is supplementary.
   - Tapping a row opens Movimientos filtered by that category and current month.

4. **Últimos movimientos card**
   - Header "Últimos movimientos" + trailing "Ver todos" (switches to tab 2).
   - 5 most recent `TransactionRow`s (style `.compact`: no date header, time shown as relative "Hoy, 2:15 p. m." / "Ayer" / "24 nov").
   - Tapping a row opens the detail sheet (§4.2.4).

5. Bottom inset 72 pt for the FAB.

**"Por revisar" badge (Phase 2 placeholder).** Toolbar trailing button: `questionmark.circle` + count in a capsule (`needsReview` color, text `.caption.bold()`, e.g. "3"). In Phase 1 the count source returns 0 and **the button is hidden when the count is 0**. Wire the view, model property and VoiceOver label now: "Por revisar: 3 movimientos". Tapping opens the review queue (Phase 2): section "Movimientos" lists every `needsReview` transaction (all of them already count in totals) with buttons "Confirmar" (one tap, undo toast "Movimiento confirmado"), "Editar" (opens the edit sheet; saving confirms) and "Descartar" (soft delete with undo); messages from Atajos follow in their own section. Empty: "Nada por revisar".

States:
- **Empty (no transactions ever)**: hero shows "$0" with caption "Gastado en noviembre"; below it, `EmptyState` card: symbol `sparkles`, title "Empieza registrando un gasto", message "Toca + para agregar tu primer movimiento. Pronto podrás registrarlos automáticamente desde los mensajes de tu banco.", button "Agregar gasto" (opens entry sheet). Hide cards 2–4.
- **Empty month (data in past months only)**: hero "$0", delta "Sin gastos este mes todavía", hide top categories, keep last movements.
- **Loaded**: as above.
- **Error**: shared error view replacing the cards.

### 4.2 Movimientos

`List` `.insetGrouped`, nav title "Movimientos", `.searchable(text:, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Buscar comercio o nota")`.

#### 4.2.1 Filters
Toolbar trailing: `Menu` with symbol `line.3.horizontal.decrease.circle` (filled variant `…circle.fill` when any filter is active), label "Filtrar".
- Section "Mes": `Picker` (inline) of months that have data, newest first, plus "Todos los meses". Format "Noviembre 2026". Default: current month.
- Section "Categoría": "Todas" + each visible category with its icon.
- Section "Tipo": "Todos", "Gastos", "Ingresos".
- Button "Quitar filtros" (only when any filter ≠ default).

Active filters show as a horizontally scrolling row of removable chips directly under the search bar (first List row, no background, `listRowInsets` zero): e.g. "Noviembre 2026 ✕", "Mercado ✕". Chip VoiceOver: "Filtro: Mercado. Toca dos veces para quitar."

Above the list (first section, no header) a summary line: "Gastos: $845.900 · Ingresos: +$1.200.000" for the current filter result (`moneyCaption`).

#### 4.2.2 List
- One `Section` per day, newest first. Header: leading day label, trailing day total of expenses (`moneyCaption`, monospaced). Day label: "Hoy", "Ayer", otherwise "Lunes 24 de noviembre" (year appended if not current year: "Lunes 24 de noviembre de 2025").
- If a day has income, the header total shows expenses only; income is visible per row.
- Rows: `TransactionRow` (style `.full`).
- Search matches merchant and note, case- and diacritic-insensitive ("exito" finds "Éxito"), across the current month filter. Results keep day grouping.
- Pagination: load by month; infinite scroll appends the previous month when "Todos los meses" is selected.

#### 4.2.3 Row actions
- **Trailing swipe** (full swipe allowed): destructive "Eliminar" (`trash`). Deletes immediately, no confirmation, shows the undo toast (§5.3).
- **Leading swipe**: "Editar" (`pencil`, accent tint) → opens detail sheet in edit mode.
- **Context menu** (long press) with the same two actions plus "Duplicar" (`plus.square.on.square`, creates a copy dated now and opens it for edit).
- VoiceOver: these appear as custom actions automatically via `.swipeActions`; also add `.accessibilityAction(named: "Duplicar")`.

#### 4.2.4 Detail / edit sheet
`.sheet` with `.presentationDetents([.large])`, `NavigationStack` + `Form`. Title "Movimiento". Toolbar: leading "Cerrar", trailing "Editar" → becomes "Guardar" in edit mode (leading becomes "Cancelar").

Read mode (top to bottom):
1. Header (no section background): category icon 44 pt, amount `moneyLarge` (income with "+"), merchant (`headline`) or "Sin comercio", date "Lunes 24 de noviembre, 2:15 p. m." (`meta`).
2. Section: "Categoría" → name with icon · "Tipo" → "Gasto"/"Ingreso" · "Nota" → text or "Sin nota" (secondary).
3. Section "Origen": "Manual" (Phase 1 always). Phase 2 adds "Mensaje de Bancolombia", etc.
4. Section with destructive button "Eliminar movimiento" → confirmation dialog (§5.4) → dismiss sheet → undo toast.

Edit mode reuses the Entrada manual layout fields as `Form` rows: Monto (tap opens the keypad sheet inline as a `.sheet` with the same keypad), Tipo (segmented), Categoría (`NavigationLink` to a category picker list), Comercio (`TextField`), Fecha (`DatePicker` `.compact`, date + hour), Nota (`TextField` axis vertical, 1–4 lines). "Guardar" disabled when amount is 0. Discarding unsaved edits with "Cancelar" asks: dialog "¿Descartar cambios?" with "Descartar cambios" (destructive) / "Seguir editando" (cancel).

States:
- **Empty (no transactions ever)**: `EmptyState` symbol `list.bullet.rectangle`, title "Aún no hay movimientos", message "Tus gastos e ingresos aparecerán aquí.", button "Agregar movimiento".
- **Empty filter/month**: `ContentUnavailableView` symbol `line.3.horizontal.decrease.circle`, title "Nada por aquí", description "No hay movimientos con estos filtros.", button "Quitar filtros".
- **Empty search**: `ContentUnavailableView.search(text:)` (system copy, localized automatically).
- **Error**: shared error view.

### 4.3 Entrada manual (sheet) — target < 5 s

Presentation: `.sheet`, `.presentationDetents([.large])`, `.presentationDragIndicator(.visible)`, `interactiveDismissDisabled` only when an amount has been typed (then swipe-down asks "¿Descartar este movimiento?" → "Descartar" destructive / "Seguir editando").

Layout top to bottom (single screen, no scrolling at default text size on a 6.1" iPhone):

1. **Top bar** (custom `HStack`, inside a `NavigationStack` toolbar): leading "Cancelar"; principal: **type toggle** `Picker` `.segmented` with "Gasto" | "Ingreso" (default "Gasto", width 200); trailing: nothing (Guardar lives at the bottom for thumb reach).
2. **Amount display**: centered, `moneyHero` 56 pt scaled, shows `$0` in `Color.tertiaryLabel` until first digit, then `spent` (or `income` with "+" prefix when Ingreso). Below it, a quiet caption with the date: "Hoy, 2:15 p. m." as a button (accent) → opens a `DatePicker` (`.graphical` + hour) in a small sheet `.presentationDetents([.medium])` titled "Fecha", with "Listo". VoiceOver on amount: "Monto, 45.900 pesos" (or "Monto, vacío").
3. **Category chip row**: horizontal `ScrollView` of `CategoryChip`s, 1 line, order = **last used first**, then by frequency in last 90 days, then default order; hidden categories excluded. The most recently used category is **preselected** (first launch: "Mercado"). Selected chip: accent fill + white text + `checkmark` leading; unselected: `tertiarySystemFill` + label text. Trailing extra chip "Más…" opens the full category list. VoiceOver: "Categoría Mercado, seleccionada".
4. **Comercio** field: single-line `TextField`, placeholder "Comercio (opcional)", `.textInputAutocapitalization(.words)`, `submitLabel(.done)`. As the user types, up to 3 suggestion chips of previously used merchants appear above the field; choosing one also selects the category last used with that merchant (if the user hasn't manually picked one in this session).
5. **Nota** is hidden behind a small accent button "Agregar nota" under Comercio; tapping reveals a 1–3 line field "Nota". (Keeps the default path short.)
6. **Custom keypad** (bottom, fills width): 4×3 grid `1 2 3 / 4 5 6 / 7 8 9 / , 0 ⌫`, keys 64 pt tall min (`@ScaledMetric`), `.title` digits, `secondarySystemGroupedBackground` fill, radius 10, spacing 8. `⌫` is `delete.left` with label "Borrar"; long-press `⌫` clears the amount. `,` label "Coma decimal". No haptic per key (too noisy); haptics only on save and chip selection.
7. **Guardar** button: full width, `.borderedProminent`, `.controlSize(.large)`, label "Guardar" (with Ingreso selected: "Guardar ingreso"; Gasto: "Guardar gasto"). Disabled while amount is 0.

Why a custom keypad instead of the system number pad: it is visible immediately (no keyboard animation), autofocus is implicit, and it supports `,` cents consistently. When the Comercio field is focused, the system keyboard replaces the keypad; tapping the amount display returns to the keypad.

**Autofocus:** the keypad is active the instant the sheet appears; no field needs a tap before typing digits.

**5-second tap path (expense, usual category, no merchant):**
1. Tap "+" (FAB) — sheet opens with keypad active, last category preselected, date = now. (~0.5 s)
2. Tap digits, e.g. `4` `5` `9` `0` `0` → `$45.900`. (~2 s)
3. *(Only if the category differs)* tap one chip in the row. (~0.7 s)
4. Tap "Guardar gasto". (~0.5 s)

= **6 taps, ≤ 4 s**. No scrolling, no keyboard switch, no confirmation.

After Guardar: success haptic, sheet dismisses, the new row animates into the list/Inicio, and a toast "Gasto guardado · $45.900" with "Deshacer" appears for 4 s (§5.3). Remember the selected category as "last used".

Validation copy (inline, `footnote`, `overBudget` color + `exclamationmark.circle` icon, below the amount): "Ingresa un monto mayor a $0" only if the user taps a disabled Guardar via VoiceOver (button is disabled otherwise). Max amount reached: "Monto máximo alcanzado".

Over-budget heads-up: if saving this expense pushes its category over budget, the toast text becomes "Gasto guardado · Te pasaste en Mercado" with the warning icon.

### 4.4 Presupuestos

`List` `.insetGrouped`, nav title "Presupuestos", toolbar trailing `Button` "Agregar" (`plus`, VoiceOver "Agregar presupuesto"). Budgets are monthly, per category, and repeat every month until edited (amount applies from the current month forward).

Top to bottom:
1. **Month switcher** (first section, no background): `‹ Noviembre 2026 ›` — chevron buttons 44 pt (VoiceOver "Mes anterior"/"Mes siguiente"), next disabled on the current month. Title is `headline`.
2. **Summary section**: `BudgetProgressRow` (`.prominent`) for the total: title "Total", amount spent `moneyLarge`, "de $1.200.000", bar, and remaining line.
3. **Section "Por categoría"**: one `BudgetProgressRow` per budgeted category, sorted by % used descending. Tap → edit budget sheet. Swipe trailing "Eliminar" → confirmation "¿Eliminar el presupuesto de Mercado?" / message "Tus movimientos no se borran." / "Eliminar presupuesto" (destructive) / "Cancelar".
4. **Section "Sin presupuesto"** (collapsed by default via `DisclosureGroup` "Categorías sin presupuesto (5)"): rows with category and month spend, trailing "Definir" (accent) → create sheet prefilled with that category.

Progress row rules (`BudgetProgressRow`):
- `< 80 %`: bar accent; line "Quedan $354.100" (`moneyCaption`, secondary).
- `80–99 %`: bar `warning`; line "Quedan $54.100" plus `exclamationmark.circle` icon.
- `≥ 100 %`: bar full in `overBudget`; line "Te pasaste por $12.000" with `exclamationmark.triangle.fill`, both in `overBudget`; the trailing percent text "108 %" is always shown.
- Past months: line becomes "Sobraron $54.100" / "Te pasaste por $12.000".
- VoiceOver (one element): "Mercado. Gastado 245.900 de 300.000 pesos, 82 por ciento. Quedan 54.100 pesos." Over: "…108 por ciento. Te pasaste por 12.000 pesos." Add `.accessibilityValue` with the percent.

**Create/edit budget sheet**: `.sheet` `.presentationDetents([.medium, .large])`, `NavigationStack` + `Form`. Title "Nuevo presupuesto" / "Editar presupuesto". Toolbar "Cancelar" / "Guardar" (disabled until category + amount > 0).
- Section: "Categoría" `Picker` (navigationLink style; categories that already have a budget are shown disabled with caption "Ya tiene presupuesto"). Locked (read-only row) in edit mode.
- Section: "Monto mensual" — row that shows the amount in `moneyLarge`; tapping presents the same keypad as Entrada manual. Footer: "Gastaste $268.300 en Mercado el mes pasado." (helpful anchor; hide if no data). Below, quick-fill chips: "Igual al mes pasado" (rounds up to nearest $10.000).
- Edit mode only: destructive section button "Eliminar presupuesto".

States:
- **Empty**: `EmptyState` symbol `chart.pie`, title "Sin presupuestos", message "Ponle un límite mensual a tus categorías y mira cuánto te queda en cada una.", button "Crear presupuesto".
- **Loaded**, **Error** as shared.

### 4.5 Ajustes

`Form`, nav title "Ajustes". Sections in order:

1. **"General"**
   - `NavigationLink` "Categorías" (`square.grid.2x2`) → Categorías screen.
   - Row "Moneda" · trailing value "Peso colombiano (COP)" (secondary, not tappable). Footer: "Por ahora Pulso solo maneja pesos colombianos."
2. **"Conexiones"** (Phase 2)
   - `NavigationLink` "Gmail (Nequi)" (`envelope`) with trailing status "No configurado" / "Desconectado" / "Conectado" / "Vencida" → **Gmail screen**.
3. **"Privacidad y seguridad"**
   - `Toggle` "Guardar texto original de mensajes" — **disabled** in Phase 1, off. Row subtitle (`footnote`): "Disponible pronto". Section footer: "Si lo activas, Pulso guardará el texto del mensaje del banco junto al movimiento, cifrado con una llave que solo existe en este iPhone. Está apagado por defecto."
   - `Toggle` "Bloquear con Face ID" — disabled placeholder, subtitle "Disponible pronto". (Phase 2+: on device without biometrics the label becomes "Bloquear con código".)
   - `NavigationLink` "Cómo protegemos tus datos" (`hand.raised`) → Privacy screen.
4. **"Datos"**
   - `Button` "Borrar todos los datos" with `role: .destructive` (red system text, `trash` icon). Double confirmation, §5.4.
5. **"Acerca de"**
   - Row "Versión" · trailing "1.0 (12)" from `CFBundleShortVersionString` (`CFBundleVersion`). Long-press copies.
   - Row "Ver introducción" → re-presents onboarding.

**Gmail screen** (Phase 2, ADR-0010): `Form`, inline title "Gmail (Nequi)". First section by state: disconnected → "Conectar con Google"; connected → "Cuenta", "Última sincronización" ("Nunca"), "Sincronizar ahora"; expired → "La conexión venció" + "Conectar de nuevo"; no client ID → "Estado · No configurado". Then "Desconectar" (destructive, dialog "¿Desconectar Gmail?") and "Qué lee y qué guarda". Results use toasts: "3 movimientos de Nequi importados", "No hay movimientos nuevos de Nequi", errors with the warning icon. "2 correos de Nequi no se pudieron leer" appears as a warning row (and toast) when a verified email could not be read. Movimientos supports pull-to-refresh while connected.

**Categorías screen**: `List`, title "Categorías", toolbar "Agregar" (`plus`, VoiceOver "Agregar categoría"). Section "Visibles": rows icon(32) + name, `.onMove` reorder via the system `EditButton` in the toolbar leading position (its label localizes to "Editar" automatically). The custom order is the default order used by the chip row tie-breaker and pickers. Section "Ocultas" (only if any): same rows in secondary color with `eye.slash`. Footer: "Las categorías ocultas no aparecen al registrar movimientos, pero tus movimientos anteriores las conservan."
- Tap row → **Category editor** (`Form`, title = category name):
  - Preview: icon 44 pt + name, centered.
  - "Nombre" `TextField` (max 24 chars; empty or duplicate name → Guardar disabled with footer "Ya existe una categoría con ese nombre.").
  - "Color": `LazyVGrid` of 12 swatches (44 pt targets, selected shows `checkmark` in white + 2 pt `Color.primary` ring). VoiceOver labels by name: "Verde", "Naranja", "Azul", "Café", "Mostaza", "Rosado", "Violeta", "Morado", "Azul petróleo", "Gris", "Gris oscuro", "Verde menta".
  - "Ícono": `LazyVGrid` of the symbol set in §1.5 (44 pt cells). VoiceOver label: Spanish descriptive name (e.g. "Carrito", "Cubiertos", "Bus", "Casa", "Rayo", "Botiquín", "Crispetas", "Bolsa", "Libro", "Flechas", "Cuadrícula"…).
  - Toggle "Ocultar categoría".
  - Default categories: no delete button; footer "Las categorías predeterminadas no se pueden eliminar, solo ocultar."
  - Custom categories: destructive "Eliminar categoría" → dialog "¿Eliminar {nombre}?" / message "Sus movimientos pasarán a Otros." / "Eliminar categoría" / "Cancelar". ("Otros" itself can be hidden from the picker but always exists as the fallback.)
  - Toolbar "Guardar" (changes are not live until saved; "Cancelar" discards).

**Privacy screen** ("Cómo protegemos tus datos"), plain scroll text, `body` style, headings `headline`:
- "Tus datos se quedan en tu iPhone" — "Pulso guarda tus movimientos solo en este dispositivo. No necesitas cuenta y no se envían a ningún servidor nuestro."
- "Sin acceso a tus mensajes" — "iOS no permite que las apps lean tus SMS. Más adelante podrás enviar a Pulso los mensajes de tu banco con Atajos, y solo esos."
- "Gmail, solo si lo conectas" — "El permiso de Google cubre técnicamente todo tu buzón, pero Pulso solo busca correos de Nequi, revisa sus encabezados y lee completos únicamente los de movimientos verificados. Solo guarda el monto, la fecha, el comercio o la persona, tu dirección de Gmail y el identificador de cada correo. El texto de los correos no se guarda ni se envía a nadie."
- "Tú decides" — "Puedes borrar todos tus datos cuando quieras desde Ajustes."

### 4.6 Onboarding

Shown on first launch as `.fullScreenCover` over the TabView. `TabView` with `.tabViewStyle(.page(indexDisplayMode: .always))` and `.indexViewStyle(.page(backgroundDisplayMode: .always))`. Each page: big SF Symbol (`.system(size: 72)` scaled, accent, `.symbolRenderingMode(.hierarchical)`), title `.largeTitle.bold()`, body `.body` secondary, centered, max width 340. Toolbar trailing on pages 1–2: "Omitir". Bottom: full-width `.borderedProminent` `.large` button.

| # | Symbol | Title | Body | Button |
|---|---|---|---|---|
| 1 | `waveform.path.ecg` | Tus gastos, al día | Registra un gasto en segundos y mira cuánto llevas en el mes. | Siguiente |
| 2 | `lock.shield` | Tus datos no salen de tu iPhone | Pulso funciona sin internet y sin cuenta. Nadie más ve tus movimientos. | Siguiente |
| 3 | `envelope.badge` | Nequi, automático | Si conectas tu Gmail, Pulso registra tus movimientos a partir de los correos de Nequi. Es opcional y puedes hacerlo después en Ajustes. | Empezar (plus text button "Conectar Gmail" → Gmail screen, only when configured and not connected) |

"Omitir" and "Empezar" both set `hasSeenOnboarding = true` and dismiss. No permissions are requested in Phase 1. With Reduce Motion, page changes use the default but no symbol effects; otherwise page 1's symbol plays `.symbolEffect(.pulse)` once.

---

## 5. Interaction details

### 5.1 Haptics (`.sensoryFeedback`)
| Event | Feedback |
|---|---|
| Transaction / budget / category saved | `.success` |
| Delete (swipe or button) | `.impact(weight: .medium)` |
| Undo | `.impact(weight: .light)` |
| Category chip selected, type toggle | `.selection` |
| Budget crosses 100 % on save | `.warning` (replaces `.success`) |
| Keypad digits | none |
| "Borrar todos los datos" completed | `.success` |

### 5.2 Animation
- Default: `.snappy(duration: 0.25)` for list inserts/removals, chip selection, filter chips. Amount display uses `.contentTransition(.numericText())` when digits change and for Inicio hero updates.
- Progress bars animate width on appear and on change, `.easeOut(duration: 0.4)`.
- Toast: slides from bottom + fade, 0.2 s.
- **Reduce Motion** (`@Environment(\.accessibilityReduceMotion)`): replace all movement with opacity fades (0.15 s), no numeric-text roll (use `.identity`), bars render at final width, no symbol effects.
- No celebratory/confetti animation anywhere.

### 5.3 Undo pattern
A single app-level `ToastCenter` shows one toast at a time, bottom of the screen above the tab bar (and above the FAB area: offset so it doesn't overlap — toast spans the width minus 16 pt margins, FAB hides while a toast is visible).
- Toast: capsule-rounded rectangle (radius 12), `.regularMaterial` background, `subheadline` text, trailing button "Deshacer" (accent, `.bold`, 44 pt min). Duration 4 s (6 s when VoiceOver is running). Swipe down to dismiss.
- On appear post `AccessibilityNotification.Announcement` with the toast text ("Movimiento eliminado").
- Copy: "Movimiento eliminado" · "Gasto guardado · $45.900" · "Ingreso guardado · +$1.200.000" · "Cambios guardados" · "Presupuesto eliminado".
- Delete is **soft** until the toast expires (set `deletedAt`, hide from queries); undo clears `deletedAt`. This also matches the sync tombstone model (ADR-0007). Undo after save deletes the just-created record.
- Shake-to-undo is not supported.

### 5.4 Confirmation dialogs and alerts (exact copy)
All use `.confirmationDialog` (action sheet) unless noted.

| Trigger | Title | Message | Buttons |
|---|---|---|---|
| Delete from detail sheet | ¿Eliminar este movimiento? | — | "Eliminar movimiento" (destructive), "Cancelar" |
| Discard new entry | ¿Descartar este movimiento? | — | "Descartar" (destructive), "Seguir editando" |
| Discard edits | ¿Descartar cambios? | — | "Descartar cambios" (destructive), "Seguir editando" |
| Delete budget | ¿Eliminar el presupuesto de {categoría}? | Tus movimientos no se borran. | "Eliminar presupuesto" (destructive), "Cancelar" |
| Delete custom category | ¿Eliminar {nombre}? | Sus movimientos pasarán a Otros. | "Eliminar categoría" (destructive), "Cancelar" |
| Borrar todos los datos — step 1 | ¿Borrar todos los datos? | Se eliminarán todos tus movimientos, presupuestos y categorías personalizadas de este iPhone, y se desconectará Gmail. Esta acción no se puede deshacer. | "Continuar" (destructive), "Cancelar" |
| Borrar todos los datos — step 2 (`.alert` with `TextField`) | Confirma que quieres borrar todo | Escribe BORRAR para confirmar. | TextField placeholder "BORRAR"; "Borrar todo" (destructive, enabled only when text equals "BORRAR", case-insensitive, trimmed), "Cancelar" |
| Save failed (`.alert`) | No se pudo guardar | Intenta de nuevo. Si el problema sigue, reinicia la app. | "OK" |

After deleting all data: success haptic, reset to Inicio empty state, toast "Se borraron todos los datos" (no undo), onboarding is **not** shown again.

---

## 6. Component inventory

All components take plain values (no SwiftData models) so they are previewable and reusable by the widget.

### `MoneyText`
| Prop | Type | Default | Notes |
|---|---|---|---|
| `amount` | `Money` | — | Minor units |
| `kind` | `.expense / .income / .neutral / .overBudget` | `.neutral` | Controls sign + color (§2.2) |
| `style` | `.hero / .large / .row / .caption` | `.row` | Maps to typography tokens |
| `compact` | `Bool` | `false` | Widget only (§2.3) |
Always applies `.monospacedDigit()`, `lineLimit(1)`, `minimumScaleFactor(0.5)`, and the spoken `accessibilityLabel`.

### `CategoryIcon`
Props: `symbol: String`, `color: Color`, `size: CGFloat = 32`. Decorative (`accessibilityHidden(true)`) — the parent supplies the label.

### `CategoryChip`
| Prop | Type | Notes |
|---|---|---|
| `name` | `String` | |
| `symbol`, `color` | | Leading `CategoryIcon` size 22 |
| `isSelected` | `Bool` | Selected: accent fill, `onAccent` text, `checkmark`; else `tertiarySystemFill` |
| `onTap` | `() -> Void` | |
Height ≥ 44, horizontal padding 12, `subheadline.weight(.medium)`. Traits `.isButton` + `.isSelected` when selected. At AX sizes the chip row wraps into a 2-row `ScrollView` grid instead of growing a single line taller than 88 pt.

### `TransactionRow`
| Prop | Type | Notes |
|---|---|---|
| `merchant` | `String?` | Fallback: category name |
| `categoryName`, `symbol`, `color` | | |
| `amount` | `Money` | |
| `isIncome` | `Bool` | "+" and income color |
| `date` | `Date` | `.full`: time "2:15 p. m."; `.compact`: relative |
| `note` | `String?` | Shown as 1-line secondary subtitle after category: "Mercado · Almuerzo con Ana" |
| `needsReview` | `Bool` | Phase 2: `needsReview` icon + "Por revisar" text in subtitle |
| `sourceName` | `String?` | Phase 2: small gray capsule ("Nequi") before the subtitle for movements imported from email; also spoken by VoiceOver |
| `style` | `.full / .compact` | |
Layout: `HStack(spacing: 12)`: icon 32 · `VStack(alignment: .leading, spacing: 4)` title (`headline`, 1 line) + subtitle (`meta`, 1 line) · `Spacer` · `MoneyText(.row)` + time beneath (`caption`, secondary) trailing-aligned. At AX sizes switch to a vertical layout (`ViewThatFits` or `dynamicTypeSize.isAccessibilitySize`): icon+title row, then amount on its own line leading-aligned. VoiceOver (combined): "Éxito, Mercado, 45.900 pesos, 2:15 p. m." / "Ingreso, Nómina, 1.200.000 pesos, ayer".

### `BudgetProgressRow`
| Prop | Type | Notes |
|---|---|---|
| `title` | `String` | Category name or "Total" |
| `symbol`, `color` | optional | Absent for totals |
| `spent`, `limit` | `Money` | |
| `isPastMonth` | `Bool` | Switches "Quedan" → "Sobraron" |
| `style` | `.compact / .standard / .prominent` | prominent uses `moneyLarge` |
Bar: `Capsule` track `systemFill`, height 8, fill per §4.4 thresholds; clamp visual width at 100 %. Percent text trailing (`caption`, monospaced). Accessibility per §4.4, `.accessibilityElement(children: .ignore)`.

### `EmptyState`
| Prop | Type | Notes |
|---|---|---|
| `symbol` | `String` | 48 pt, secondary, hierarchical |
| `title` | `String` | `title3.bold()` |
| `message` | `String` | `body`, secondary, centered |
| `actionTitle` | `String?` | `.borderedProminent` button |
| `action` | `(() -> Void)?` | |
Thin wrapper over `ContentUnavailableView` with `actions:`.

### `Toast`
Props: `message: String`, `actionTitle: String? = "Deshacer"`, `action`, `duration`. Managed by `ToastCenter` (§5.3).

### `AmountKeypad`
Props: `amount: Binding<Money>`, `allowsCents: Bool = true`, `maxDigits: Int = 12`. Each key is a `Button` with `accessibilityLabel` = digit, "Coma decimal", "Borrar". Shared by Entrada manual, edit sheet and budget sheet.

### `FloatingAddButton`
Props: `action`. Spec in §3.

---

## 7. Widget — "Gastado este mes" (spec only, built in Phase 4)

WidgetKit, `containerBackground(.fill.tertiary, for: .widget)` → use the system default widget background; supports light/dark and tinted (iOS 18 accented mode: amounts use `.widgetAccentable()`). Tapping opens `pulso://inicio`; medium "+" opens `pulso://nuevo`. Data read from the App Group store; timeline refreshes at midnight and after each save (`WidgetCenter.reloadAllTimelines()`).

**Small (systemSmall)**, leading-aligned, padding default:
1. `waveform.path.ecg` 14 pt accent + "Pulso" `caption2.bold()` secondary.
2. `Spacer`.
3. "Gastado este mes" `caption` secondary.
4. Amount `.title.bold()` rounded, monospaced; use compact format (§2.3) only if the standard string exceeds 9 characters (`$1.234.567` → `$1,2 M`).
5. Delta `caption2` secondary: "↑ $85.000 vs. oct." (symbol + abbreviated month). If budget exists, replace with a 6 pt total budget bar and "Quedan $354.100" / "Te pasaste" (with triangle icon).

**Medium (systemMedium)**: two columns.
- Left (same as small, standard format unless > 12 chars).
- Right: "Por categoría" `caption` secondary, top 3 categories: icon 20 + name `caption` + amount `caption.monospacedDigit()` (compact allowed). Bottom-trailing a 44 pt `Link` circle with `plus` (accent) — VoiceOver "Agregar movimiento".

Empty: amount "$0", caption "Toca + en Pulso para empezar". Placeholder/redacted: `.redacted(reason: .placeholder)` system default. Widget VoiceOver: "Gastado este mes, 845.900 pesos".

---

## 8. Accessibility checklist (implementer must verify)

- [ ] Every amount has a spoken label without "$" (§2.1); income says "Ingreso".
- [ ] All icon-only buttons have Spanish labels: "Agregar movimiento", "Filtrar", "Mes anterior", "Mes siguiente", "Borrar", "Agregar presupuesto", "Agregar categoría", "Por revisar: {n} movimientos".
- [ ] Rows are single combined VoiceOver elements with swipe actions exposed as custom actions.
- [ ] Layout verified at `.xSmall`, `.large`, `.accessibility3`, `.accessibility5`; no truncated amounts (scale factor), rows switch to vertical layout at AX sizes.
- [ ] Every target ≥ 44×44 pt (chips, swatches, keypad, chevrons, toast action).
- [ ] Over budget = color + triangle icon + "Te pasaste por …" text; warning = color + icon + percent.
- [ ] Reduce Motion and Reduce Transparency (toast falls back to `secondarySystemGroupedBackground` when `accessibilityReduceTransparency`) respected.
- [ ] Increase Contrast: color assets provide High Contrast variants: accent `#065F56` / `#6EE7D8`, overBudget `#9B1711` / `#FF8A84`. Dark variants are only used as text/fill on dark backgrounds (≥ 7.4:1 on `#1C1C1E`) and always carry black foreground content (≥ 9.2:1); never put white text on them (2.3:1).
- [ ] Both appearances checked on every screen; no hardcoded `.white`/`.black` except `onAccent`.
