# Core360 – Design System

Source: `mobile/lib/core/theme/` (tokens + Material 3 theme) and `mobile/lib/core/widgets/widgets.dart` (components). Material is imported from `package:material_ui` (Flutter ≥ 3.47).

## Colour

| Token | Light | Dark | Use |
|---|---|---|---|
| `AppColors.navy` (primary) | `#0B1B3F` | primary `#93C5FD` | App identity, primary buttons, selection |
| LifeOS accent | `#2563EB` electric blue | `#60A5FA` | Life tab, tasks, planner, habits |
| FinTrack accent | `#047857` emerald 700 (was `#059669`; darkened for WCAG AA with white text) | `#34D399` | Finance tab, money UI |
| CareerOS accent | `#7C3AED` royal purple | `#A78BFA` | Career tab, applications, learning |
| DevDesk accent | `#115E59` teal-800 | `#2DD4BF` | Dev tab, projects, bugs, snippets, infrastructure (light value chosen for WCAG AA small text on 12 % tints; use `context.onAccent` for text on filled accent surfaces) |
| success / warning / danger / info | `#16A34A` / `#D97706` / `#DC2626` / `#0284C7` | same | Status only – never decoration |
| background | `#F6F7FB` | `#0A0F1C` | Scaffold |
| surface | `#FFFFFF` | `#121A2B` | Cards, sheets, inputs |
| border | `#E3E7EF` | `#243049` | 1 px borders (cards are flat, bordered – no shadows) |
| text / muted | `#0F172A` / `#5B6476` | `#E7ECF5` / `#9AA6BD` | Body / secondary |

Rules: module colour comes from `context.accentOf(AppModule.x)`; status colours carry meaning (green income, red expense/over budget, amber warning). Dark-mode accents are lighter tints chosen for ≥ 4.5:1 contrast on dark surfaces. Primary navy on white and white on navy both exceed WCAG AA.

## Typography
Material 3 type scale with tightened headings (`headlineSmall`/`titleLarge` w700, letter-spacing −0.2…−0.3), `titleMedium` w600, labels w600. Monetary values use tabular figures (`AmountText`). System font (Roboto on Android) – no bundled fonts.

## Spacing, radius, motion
* Spacing scale `2 · 4 · 8 · 12 · 16 · 24 · 32` (`Spacing.*`); page padding 16 × 12.
* Radius `8` chips · `12` inputs/buttons · `16` cards · `24` sheets.
* Motion: 150 ms (micro), 250 ms (transitions), `easeOutCubic`; fade-forward page transitions. Only purposeful animation (skeleton pulse, progress, drag feedback).

## Components
| Component | Purpose |
|---|---|
| `AppCard` | Bordered surface; optional module accent bar; tappable. |
| `StatTile` / `StatGrid` | KPI tile with icon + caption; responsive 2/3/4 columns. |
| `SectionHeader` | Section title with optional action. |
| `HubTile` | Navigation tile inside module hubs. |
| `ModuleHeader` | Module identity header (icon + title + subtitle). |
| `RecordTile` | Standard list row (leading, title, subtitle, trailing, accent). |
| `TaskTile` | Task row with checkbox, priority accent, due/subtask meta. |
| `KanbanBoard` | Drag-and-drop columns (tasks, job applications). |
| `ProgressLine` | Accessible linear progress (semantics label + value); turns red above 100 %. |
| `Pill` | Status/label chip. |
| `AmountText` | INR formatting from minor units, optional sign/colour/compact. |
| `EmptyState` / `ErrorState` / `SkeletonList` / `AsyncBody` | Meaningful empty, error and loading states for every async view. |
| `confirmDestructive` | Confirmation dialog for every destructive action. |
| `EntityFormScreen` + `FieldSpec`s | Schema-driven forms: text, money, int, decimal, date, date-time (user zone), time, enum, reference, bool, slider – consistent validation and error messages. |
| `EntityListScreen` | Live list with search, chip filters, grouping, pull-to-sync, FAB, empty state. |
| `PinPad` | Accessible PIN entry (semantic labels on keys). |

## Navigation
Bottom bar: **Home · Life · Finance · Career · Dev** (`NavigationBar`, 68 px), with **Quick Add** as a floating button that opens a context-aware sheet (current module's actions first). Danger text uses `context.dangerText` (lighter red in dark mode). Accessibility guideline tests (`test/devdesk_a11y_test.dart`) check 48 dp tap targets, labelled tap targets and WCAG text contrast in both themes. Secondary navigation in the app bar of every top-level screen: sync indicator, search, insights/notifications, menu (reports, settings). Stateful branches keep each tab's position.

## UX standards checklist
Skeleton loading · empty states with a next action · error states with retry · pull-to-refresh (triggers sync) · confirmation before delete/sign-out/account deletion · ≥ 48 px touch targets (Material defaults, 72 px PIN keys) · tooltips/semantics on icon buttons · responsive grids · lazy `ListView`s · light & dark themes (System/Light/Dark setting).
