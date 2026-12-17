# DESIGN.md

The iPhone app's design tokens, shared pieces and patterns, in one place
for UI work and the design reviewer. It records what the code already has
(gathered 2026-11-22 from `ios/HealthApp/Theme.swift`,
`ios/HealthApp/Views/Shared.swift` and `docs/architecture.md` "Views and
the look"; the Patterns on 2026-11-24 from the user's three model
screens: the main Food tab, Today and the log saved meal screen); it
decides nothing new.
The code is the source: a value changes there and here in the same commit.
A visible choice these tokens don't settle is the user's to make.

Paths below are under `ios/HealthApp/` unless they start otherwise.

## Colours

| Token | Light | Dark | Use | Source |
|---|---|---|---|---|
| `Theme.background` | #f2f2f7 | #000000 | Behind the cards; a chip, field or track inside a card | `Theme.swift` |
| `Theme.surface` | #ffffff | #1c1c1e | A card, a pill, a field, the segmented control | `Theme.swift` |
| `Theme.goalBand` | #d5e6e2 | #164a31 | Gym's hard-sets band, from 10 to the end of the scale | `Theme.swift` |
| `Theme.onTrack` | #6cbf98 | #4fa37c | A muscle on track on Gym | `Theme.swift` |
| `AccentColor` (default accent) | #e8590c | #ff6b1a | The accent until one is picked in Settings | `Assets.xcassets/AccentColor.colorset`, `HealthCore/Accent.swift` (`defaultLight`, `defaultDark`) |
| `Theme.accent(_:)` | the picked accent | the same | `profile.accent_color`, the same in both modes | `Theme.swift` |
| `Theme.onAccent(_:)` | #ffffff or #111111 | the same | Text on an accent fill, whichever reads better (`Accent.labelOn`, at least 3:1) | `Theme.swift`, `HealthCore/Accent.swift` |
| `Color.protein` | #30a46c | the same | Protein and "on target" | `Views/FoodView.swift` |
| `Color.over` | #e5484d | the same | Over target | `Views/FoodView.swift` |

- Background, surface and separator are Apple's grouped-list colours at
  their base level, set everywhere, a tab or a sheet alike (iOS would draw
  a sheet one step lighter). Outlines use `Color(.separator)`; destructive
  text `Color.red`; muted text `.secondary`.
- Accent: `.tint` for foreground styles, `@Environment(\.accent)` and
  `\.onAccent` for fills and colour parameters; never `Color.accentColor`
  (it ignores the picked accent) (`Theme.swift`).
- An accent-tinted card: `.accentCard()`, the surface with the accent at
  10 % on top (`Views/Shared.swift`).
- Light or dark on every window: `AppTheme` (System, Light, Dark;
  `Views/SettingsView.swift`).

## Text

Fixed sizes, named like Tailwind's; the app doesn't follow the iPhone's
Text Size (`RootView.swift` pins `.dynamicTypeSize(.large)`). Never
`.body` or other text styles. Text without a size is `.base`.
Source: `Views/Shared.swift` (`extension Font`).

| Token | Size (pt) |
|---|---|
| `.tiny` | 11 |
| `.xs` | 12 |
| `.sm` | 14 |
| `.base` | 16 |
| `.lg` | 18 |
| `.xl` | 20 |
| `.xl2` | 24 |
| `.xl3` | 30 |
| `.xl4` | 36 |

- A tab's title: `.titleLine()`, `.xl3` bold, tracking −0.75, alone on
  its line (no date or other line under it), centred in a row 44 pt high
  on every tab (`TabScreenMetrics.titleRow`), with or without buttons, so
  the title and the first card sit at one height on all five
  (`Views/TabScreen.swift`).
- `CardHeader`: `.sm` medium, `.secondary`: a heading above a card.
- `CardTitle`: the same size in the text colour, a Today card's title
  inside it at its top left (Calories, Protein, Last night, Calories this
  week, Last week review), as Food's and Insights' titles inside a card
  (your pick, 2026-11-28; `Views/TodayTiles.swift`). A Today tile's label
  is one size smaller (`.xs` medium), also in the text colour; what sits
  beside or under a title stays grey (units, targets, counts, times,
  Last night's labels).
- A bold header outside the cards (`SectionTitle`) only over a group of
  rows (Today's AM/PM supplements, as on Substances).
- `SectionTitle`: `.lg` semibold in `Color(.label)`, something on its
  right; a section header moved 12 pt out and 6 pt down
  (`.padding(.horizontal, -12)`, `.padding(.bottom, -6)`).
- `CardFooter`: `.xs`, `.secondary`, under a card.
- A value on a date heading: the date left (`.sm` medium), the value right
  on the same line (`.sm`, monospaced digits), both `.secondary`, the
  number and unit alone ("62.1 kg"); no value, the date alone (Photos'
  days, `PhotoViews.swift`).
- Number fields: `.monospacedDigit()` (`DecimalFieldRow`).

## Spacing and shape

Source: `Views/Shared.swift` unless named.

- `CardList` is every List and Form: 16 pt between cards
  (`.listSectionSpacing(.custom(16))`), 16 pt side margins, no 44 pt
  minimum row height.
- Row padding `.rowPadding(12)`: 16 at the sides, 12 + 2 above and below.
- Corner: `Theme.cardRadius` 26 pt continuous, `Theme.cardShape`, for
  anything card-sized (`Theme.swift`). Smaller pieces: 16 pt (the Undo
  bar, `UndoBar.swift`), 12 pt (pill, chips, in-card button, segmented
  control), 10 pt (the segmented thumb).
- Under an inline title (`.inlineTitle`), the first card starts after
  the cards' own 16 pt gap. `.inlineTitle` also puts `Theme.background`
  behind the whole pushed screen or sheet, under its bar too
  (`containerBackground(_, for: .navigation)`), so a screen that isn't one
  `CardList` (Photos' grid) keeps the grey to the top.
- A tab's edges (`EdgeFade`, `Views/TabScreen.swift`), each a strip as
  tall as that edge's safe area over the content, taking no taps. Top (a
  tab has no navigation bar): `Theme.background` solid behind the clock
  (to 75 %, `TabScreenMetrics.clockSolidPart`), fading to clear at its
  lower edge. Bottom (on the tab's stack, so pushed screens get it, not
  sheets): an even fade from clear at the floating tab bar's top edge to
  solid at the screen's edge; with the keyboard up it sits behind it.
- A card that only peeks over the tab bar (Gym's rows under Hard sets:
  Archived templates, Recent sessions, Your exercises; `.peekHidden()`,
  `Views/PeekHidden.swift`, on a tab with `TabScreen(hidesPeeking:)`):
  measured, not spaced away. Under half of it above the bar's top edge
  (`PeekHide.peekingBelow`), it is hidden, from the tab's opening. A move
  down the page fades every card in; a move back up fades each with its
  place, as it came in through the bar's fade (full while wholly above
  the bar's top edge, gone at half under, on a smoothstep). Once the list
  has been still for `Motion.peekQuiet` (4 s) the rest rule is back. Each
  switch between these runs on `Motion.peekFade` (ease in-out, 0.6 s).
- Shadow: `Theme.capShadow` (black at 25 %), `Theme.capShadowRadius`
  2 pt, only at the leading end of a ring's second lap (`Theme.swift`,
  `Ring` in `Views/TodayTiles.swift`).
- Today's ring cards: the calorie ring 112 pt with an 11 pt line, the
  protein ring 72 pt with an 8 pt line, each with eaten / target inside
  and what's left beside it. Calories: `.xl` bold over `.tiny` inside,
  `.xl3` bold + `.base` unit + `.sm` line beside; protein the same a step
  smaller: `.base` bold over `.tiny`, `.xl2` bold + `.sm` unit + `.xs` line.
- A bar past its target (`ProgressBar`, `overflow`): a tick 2 pt wide,
  3 pt above and below the 10 pt bar, in `.primary`.
- The Gym tile's pills: 12 pt high, 4 pt apart, the accent when done,
  `Theme.background` when not, on the line of the tile's number, with
  the count after them in `.sm` semibold secondary, 8 pt away.
- The two tiles share one height (the taller one's), and so do the two
  tiles in a row of Substances' grid (`BigButton`, `SubstanceButtons.swift`;
  the dashed "+ Drink" and Edit's "+ Add", `SubstancesView.swift`); a
  shorter tile keeps its text at the top, the dashed tile its label centred.
  Caffeine, Nicotine, Alcohol and As needed are such grids under a
  `SectionTitle`, always open (2026-12-15). A tile's name uses the tile's whole
  width; while the count badge or Edit's × shows it keeps 32 pt clear on its
  right, and a long one first shrinks to 85 %, then wraps
  (`BigButton.nameTrailing`, `nameShrink`). A tile's second line: a drink its serving and
  strength, "330 ml, 5 %"; a caffeine drink with calories its mg first,
  then the serving a tap logs and its kcal, "160 mg, 500 ml, 235 kcal"
  (`DrinkTile`); a calorie-free product its strength, "per cigarette"; an
  As needed item its dose and, when it affects sleep, from when the next
  counts as late, "5 mg, late from 17:30" (`LateDoses.statusLine`).
- Full-width buttons get their own `Section` with `.bareRow()`.

## Buttons

`WebButtonStyle`, never `.bordered` (`Views/Shared.swift`). Pressed:
opacity 0.6; disabled: 0.4.

| Style | Look | Example |
|---|---|---|
| `.accentFill` | The main action of a screen: `.base` semibold, accent fill, card shape, full width | + Add food |
| `.accentFillLarge` | `.lg` semibold, the same, 16 pt vertical padding | Start a night out (the Night out sheet) |
| `.accentFillInCard` | `.sm` semibold, accent fill, 12 pt corners | Save targets |
| `.card` | `.sm` semibold accent text on the surface, card shape; red when destructive | Suggest a meal |
| `.dashed` | `.sm` semibold accent text, dashed separator outline (1 pt, 5/4) | + Drink |
| `.pill` | `.sm` medium accent text on the surface, 12 pt corners | Insights, Substances' Library |
| `.round` | 32 pt circle on the background, accent sign | − / + |
| `.roundAccent` | 40 pt accent circle, `.xl` semibold | log a saved meal |
| `.chip` | `.sm` semibold on the background, 12 pt corners; red when destructive | inside a card |
| `.chipAccent` | the same filled with the accent | |

- A link to a web page: `SourceLink`, `.sm` medium accent text with
  `arrow.up.right` (`.xs`), borderless so several in a row each take
  their own tap; opens Safari (`Views/SourcesView.swift`).
- A form screen's main action: `thumbAction`, floating at the bottom
  right in the accent (`Views/ThumbActions.swift`).
- A sheet: `SheetScaffold`, `.sheetButtons` (Cancel left, confirm right),
  `.closeButton`; a question with its own buttons: iOS's glass × instead
  of Cancel ("A question before a delete").
- Settings and Insights: each a sheet from the bottom with its own
  `NavigationStack`, an inline title and Done on the right; their rows
  that open a screen push it inside the sheet (the user's ask,
  2026-12-08: Insights pushed from the side didn't match Settings).
  Insights opens from Today's pill and Last week review and from Gym's
  deload card, which therefore has `ScreenChevron`, not iOS's push chevron
  (`SettingsView.swift`, `InsightsView.swift`).
- `.press` (`PressStyle`): scales to 0.97 when pressed, with the tick
  (`Theme.swift`).

## Controls

- Anything on or off: iOS's own switch (`Toggle`, in the accent from
  `RootView`), the preferred control for it in this app (your choice,
  2026-11-26): its title on the left, a grey line under it when it needs
  one (Supplement, Affects sleep, Show in Insights, Track blood pressure).
  A switch whose settings open inside its own row: `Motion.appear`; in
  rows of their own (Zing): `Motion.change` ("Motion and haptics").
  A switch that heads its settings (Affects sleep): the settings rows of
  one kind under it, a `Hairline` between each and one before the next
  switch. Every row title on such a card, the switch's too, is `.base`
  regular (your pick, 2026-11-26): its place says which heads which, the
  typed number alone is semibold. A switch that swaps a card's input (Several
  ingredients): the switch first, a `Hairline`, then only the input that
  counts; the hidden one stays saved.
- A number typed inside a card that has other rows: `BoxField`, a grey box
  (`chipBackground`, radius 12) with the unit inside it; with a label and
  a grey line on its left it is `HoursFieldRow` (Late within, Half-life;
  `Views/LateWithinViews.swift`). A card of plain number rows keeps
  `DecimalFieldRow`.
- A form card's row titles are one style, `.base` regular in black (your
  picks, 2026-11-26: the supplement cards, Food's ingredient form). Grey
  inside a card is for notes, captions, values and placeholders, and for
  a row title that only labels a control on its right ("Per 100 g" with
  g / ml, "Scan a barcode" with the scan button; your pick, 2026-11-26).
  A list's heading and its class rows inside a card are grey too, the
  items under them black (Food's ingredient form: "Micronutrients per
  100 g" on a card of its own, then Fats, Vitamins…; your pick, 2026-11-26). A card's grey heading sits above the
  card (`CardHeader`), and a screen's title is not repeated in its card.
- A scan button: `barcode.viewfinder` at `.xl2` (24 pt) in a 44 pt tap
  area, in the accent (Food's ingredient form, the meal builder's search).
- One of a few choices: `WebSegmented`, the preferred control for it (your
  choice, 2026-11-26): the chosen one's fill slides to it. Not
  `.pickerStyle(.segmented)`: on the background the chosen one is filled
  with the accent; inside a card (`inCard`) it is the surface on the
  background (`Views/Shared.swift`).
- One of many choices (more than fit a row): `ChoiceGrid`, the user's pick
  2026-11-27. A grey title (`.sm` medium secondary, 6 pt above), then
  equal cells in rows of 3 on the background, `WebSegmented`'s
  sizes; the chosen one a pill filled with the accent that slides there
  first, the card's result following when it lands. Groups 10 pt apart
  (Substances and sleep's Substance and Metric, Eating before bed's Metric;
  `Views/ChoiceGrid.swift`).
- `Chevron` on the right of every row that opens in place: down when
  closed, up when open. A right chevron only on a row that opens a
  screen. No row shows both. (`Chevron` and `ScreenChevron` in
  `Views/OpenClose.swift`.)
- Hierarchy by frequency on a title line: a tool used daily as a `.pill`;
  tools used now and then (Food's Goal, Library, Export, Mark a day not
  logged, in that order; Substances' Edit, Library, Mark a day not
  logged, with a Done pill beside ⋯ while editing) in `MoreMenu`, an `ellipsis.circle` drawn as
  the gear (`.xl2`, accent, 44 pt), each item with its SF Symbol
  (`Views/TabScreen.swift`).
- An occasional mode on a title line (the user's pick, 2026-12-15): its SF
  Symbol left of ⋯, the same size and accent (`.xl2`, 44 pt tap), always
  the outline, with an accessibility label; a tap opens its small sheet.
  Substances' `moon.stars` for Night out, shown on the day screen while
  Settings' Show Night out is on and not while editing (`SubstancesView.swift`).
- Row swipes: `.swipeButtons(_, fullSwipe:, py:)`, never a destructive
  role (`Views/SwipeButtons.swift`).
- Number fields: typing replaces the amount (`NumberFields`, greyed to
  alpha 0.4 until then); the keyboard goes 2 s after the last key
  (`Views/Shared.swift`).

## Patterns

How the pieces go together on the user's three model screens: the main
Food tab (`Views/FoodView.swift`; Week and Month in
`Views/FoodRangeViews.swift`), Today (`Views/TodayView.swift`,
`Views/TodayTiles.swift`, `Views/TodayMorningViews.swift`) and the log
saved meal screen (`ComposerView` in `Views/FoodComposer.swift`, opened at
`Views/AddFoodSheet.swift:42`; parts in `Views/FoodComposerParts.swift`,
`Views/ThumbActions.swift`). A bare file name below is in `Views/`. Where
the screens differ, both are written down; nothing here picks one.

**Rows and their padding**
- A summary card's row is `.rowPadding(16)`: Food's totals, Micronutrients
  and Meals, Today's cards (`FoodView.swift:270, 401`; `DayMicrosView.swift:32`;
  `TodayView.swift:76, 131, 265, 307`).
- A row that opens a screen about a card is not that card's last row: it
  is a card of its own 8 pt under it (`.listSectionSpacing(.custom(startGap))`
  on the card's `Section`, only while the row shows), 44 pt high
  (`.rowPadding(10)`), as Food's Suggest a meal (Last night's View night
  summary, 2026-11-26; `TodayView.swift:73–85`).
- A row without its own keeps `CardList`'s 12 (`Shared.swift:18`); the meal's
  ingredient rows are 8.5 with a 44 pt label (`FoodComposer.swift:243, 270`).

**Section headers**
- Today: a `CardTitle` inside the card, top left, a value on its
  right (`TodayView.swift:118, 334`; `TodayMorningViews.swift:290`); on
  Calories and Protein beside the ring, the number under it (`TodayView.swift:239–252, 281–294`).
- Food: the row's own label is the title (`BarRow`, base medium,
  `FoodView.swift:346`); Week and Month a base semibold title with the
  days logged right, "n/7" and "n/days so far" (`FoodRangeViews.swift:33–38, 191–195`).
- A plain heading over its card: `Section`'s `CardHeader` (Micronutrients'
  classes; Insights' Food, Gym, Sleep and How the app works, each one card of
  openers, 12a: `InsightHeading`, `InsightsView.swift:221–240`; Settings'
  You, Tabs, App and Account, each one card of group rows, `SettingsForm`).
- `SectionTitle` over Today's AM/PM supplements (`TodayMorningViews.swift:130`);
  iOS's `Section(title)` over Compare (`FoodRangeViews.swift:364`); a
  `CardFooter` as the meal's ingredients header (`FoodComposer.swift:274–279`).

**Openers** (1A and 10a, 2026-11-24)
- `Chevron`: `chevron.down`, `.xs` semibold secondary, turned 180° when
  open on its own `Motion.openClose` curve, whether or not the tap
  animates, on the right; no row moves it
  (`OpenClose.swift:10–24`). Drawing only, hidden from VoiceOver;
  some openers add the selected trait when open (`InsightTitle`, Last week
  review, a nutrient, the met rows' fold), the rest don't. An opener
  only while its content fits one page ("A row that opens a new screen").
- How it's worked out (the user's pick, 2026-11-27): a grey ⓘ
  (`info.circle`, `.lg`, 0.6 pressed, a 44 pt tap area that spills into
  the margins) at the top right of every Insights card and the deload
  card there, level with its first line (`InfoLine`; in a `ChoiceGrid`'s
  title row when the grid starts the card; by the days logged line under
  Micronutrient intake's full-width period control). It opens the method
  in a sheet: `SheetScaffold` "How it's worked out" with Close, a
  `CardList`, as tall as its text when that is short (up to 240 pt of
  text), else half height and pulled up; its text is primary, not the
  grey of a footnote (`pointsStyle`, `WorkedOutInfo.swift`). Every
  state of a card has the ⓘ except Working it out. No line under the card.
- An ⓘ about a whole pushed screen (the user's pick, 2026-11-27): iOS's
  glass button at the top right of the top bar, the back button's twin,
  with a plain `info` glyph in the primary colour, never the ringed one
  (`infoBarButton`, `WorkedOutInfo.swift`). The screen's card then has no
  ⓘ of its own. Substances and sleep: on its Substance title the ⓘ read
  as help for the picker.
- A row title that opens is base medium, a value `.sm` secondary, then
  the chevron: Meals (`FoodView.swift:389–401`), `OpenCloseTitle`
  (`OpenClose.swift:36–54`), `InsightTitle` (`InsightsView.swift:292–319`),
  Body's Recent weigh-ins, Blood pressure's How to measure, Library's Deleted, Substance Library's groups.
- A label that is a header keeps the header's look: Last week review's
  `CardHeader` with dates `.xs`, open each time Today opens
  (`TodayMorningViews.swift:251, 288–294`). A `SectionTitle` never opens
  or closes (Alcohol and As needed did until 2026-12-15).
- A row among regular form or value rows keeps their weight: Muscles
  trained (`ExerciseEditView.swift:108–130`), Goal's Activity
  (`FoodGoalViews.swift:104–128`), a nutrient on Micronutrients' screen,
  the fold of met rows.
- Show by exception (16a): the rows that need attention, with no line
  counting them above (the user's rule, 2026-11-27: the rows say it); the
  rows that are fine fold into one opener closed at first ("19 targets
  met", `.sm`, a 44 pt tap, the chevron right). Micronutrient intake: the
  period control, "7 of 7 days logged" in grey `.sm`, then the rows; a
  nutrient's kind ("RI", "AI", "limit") in `.tiny`
  (`InsightsNutrientsView.swift:40–110`; `HealthCore/NutrientGapsSummary.swift`).
- An Insights subject shows only what you act on (the user's rule,
  2026-11-27, "I hate too much text"): the answer (`Headline` or the big
  number), what it is per or against in one grey line, the rows, chart and
  controls; a line only by exception (your own nights under 90 %, Sleep
  regularity's late nights). Definitions, n, what's adjusted for,
  citations and caveats go under "How it's worked out", never twice: what
  its How text says isn't repeated above it (`InsightsMaintenanceView.swift`,
  `SubstancesSleepDetails.swift`). Protein per meal keeps its own: the
  grey line on top, the number "per day (last 14 days)", the bars, one
  line under them, no opener (the user's pick, 2026-11-27).
- Grey text by its job (2026-11-27): what the number means stays beside
  it; footnotes go under the chart, the source last ("Oura", "Oura, since
  Sun 30.8.", `.xs` secondary, 8 pt above), the card's last line: Sleep regularity, Eating before bed. Substances and sleep
  names no device, only its first night when inside the period ("Since
  Sun 30.8.", the user's call). A subject with controls starts with them.
- A micronutrient class in the ingredient form: `.xs` medium capitals,
  grey with a grey chevron (the nutrients under it black), remembered on the phone
  (`MicrosEditor.swift`, `MicroGroupsList`). The meal has none.

**A row that opens a new screen**
- `ScreenChevron`: a hand-drawn `chevron.right`, `.xs` regular, tertiary,
  last on the right (`OpenClose.swift:28–32`): Food's meal row
  (`FoodView.swift:450`) and Micronutrients (`DayMicrosView.swift:20–32`),
  Substances' Supplements, and in the three Recent lists a hand-typed
  weigh-in, a blood pressure reading and a session (each opens a sheet or
  a full screen). A weigh-in from Apple Health opens nothing and has none.
- A `NavigationLink` row keeps iOS's own chevron; among openers its title
  is medium too, a value `.sm` secondary on its right (Progress photos, Your
  exercises, How the app works' areas, `InsightLink`). As a card of its own under
  the card it belongs to (`ownCard`), its title is a `.card` button's:
  `.sm` semibold in the accent, the value still `.sm` secondary. Today's
  one: "View night summary" or "View night out" under Last night, what
  the night found as its value ("Stimulant taken late", the drinks), never
  a centred line over a link (`NightNumbers`, `TodayMorningViews.swift:212–239`).
- One-screen ceiling (2026-11-25): an opener whose content is taller than
  the list's visible height (742 pt on the iPhone 13 Pro Max) becomes such
  a row, since a `List` runs a row's opening at its own length whatever
  `Motion` asks, so a tall one throws the cards below fast. Moved so far:
  Insights' Substances and sleep (`InsightsView.swift`) and all twelve
  Settings groups (`SettingsGroup`, as in iOS's Settings), under plain
  headings; each screen is the group's card with its note (`SettingsCard`).
  Substances' "View supplement schedule" (no value, a card of its own
  where the opener was, the title in black): its screen has the days picker on the page, as Food's
  Day/Week/Month, then two cards under plain headings
  (`SupplementScheduleView.swift`). Gym's Recent sessions (no value, a
  card of its own between Archived templates and Your exercises): its
  screen is one card of the sessions, a workout opening full screen from
  it (`RecentSessionsView`, `TrainTemplateViews.swift`). Substances'
  Recent nights (2026-12-15; it opened in place on the page before): a
  row in the Night out sheet that closes the sheet and pushes the screen
  on the tab, one card of the nights each opening its night summary
  (`RecentNightsView.swift`). Body's Blood
  pressure (the latest reading as its value, none without readings; a
  card of its own under Progress photos): its screen is the latest
  reading and the averages, the entry, the chart, then Recent readings
  under a plain heading, always shown, last (`BloodPressureScreen.swift`).
- Micronutrients' screen: each class a plain heading (`Section`'s
  `CardHeader`) over its own card; a nutrient's row (`.sm`, `CardList`'s
  12 pt, a 44 pt tap) opens its sources in place, their amounts ending where the nutrient's do; "Includes
  supplements." as the last card's `CardFooter` (`DayMicrosView.swift:56–123`).
- No chevron: the meal's ingredient row, with the header's hint
  (`FoodComposer.swift:227–245, 276`).
- Today's cards and tiles open no screen: the whole card switches to its
  tab (`go`), no chevron (`TodayView.swift:61–64, 100, 104, 114`; `TodayTiles.swift:65`).
  The night summary's row is a card of its own under Last night, above.

**A value on the right of a row**
- `.sm` semibold with monospaced digits in a bar's row (`FoodView.swift:348`);
  `.sm` secondary, monospaced, for a meal's time (`FoodView.swift:448`).
- On an opener or new-screen row `.sm` secondary without monospaced
  digits: "3 logged", "5/6 ingredients" (`FoodView.swift:395`; `DayMicrosView.swift:25`).
- Grouped value rows (`ValueRows`, two lines on each side, 2026-11-26:
  Last week review on Today and Insights, the night summary's cards):
  label left and value right, both `.sm` medium; under each an optional
  `.xs` secondary second line 1 pt below (left what the value is held
  against, right the difference or a detail). Every row is the same (the
  user's rule, 2026-11-26): the medium line on top, the grey line's place
  under it kept whether or not the row has one, so the labels are one
  distance apart down the whole card; never a one-line row centred, never
  a wider gap between groups. A note with nothing under the label has the
  row's whole width. A hairline in `Color(.separator)` between every row
  (not `Divider`: inside a List row iOS drew the first of three as
  nothing), 8 pt above and below it; no group headings, the groups only
  order the rows (`ValueRows.swift`). The night summary: alcohol,
  nicotine, caffeine, then the items that affect sleep; a number against
  your normal is "55 ms" over "−5 %" with "normal 58 ms" under its label;
  what the normal is made of is the card's `CardFooter`
  (`NightSummaryView.swift:120–256`).

**Charts (scale, goal line, legend)**
- The week: accent bars (the picked day full, others 55 %), a dashed
  secondary goal line (1 pt, dash 4/4), the scale left through `Format.metric`,
  no legend, a bar's tap opens its day (`FoodRangeViews.swift:97–115`).
- The month: a calendar tinted per day, its legend under it on one row:
  each tint as a 10 pt square (2 pt corners) with its word in `.tiny`
  secondary, "in ±10 % of goal", "under", "over" (11a; `MonthLegend` and
  `MonthLegendMetrics`, `FoodRangeViews.swift:198, 284–313`). Today and the meal have none.
- A line with its number (Protein per meal, 2026-11-24): hand-drawn bars
  (2 pt corners), a dashed secondary line (1 pt, dash 4/4) at the aim, its
  number `.tiny` secondary in a narrow column left of the bars with its
  centre on the line (`alignmentGuide`), no other scale numbers; the dates
  under the bars in `.tiny` secondary, starting where the bars do; no
  colour key (`InsightsProteinView.swift:28–85`).

**Bars and rings**
- `ProgressBar`: 10 pt capsule on `Theme.background`, red past 5 % over
  unless `redOver` is false, `overflow` for a week or month (`FoodView.swift:300–334`).
- `Ring` on Today, the same rules round with a second lap (`TodayTiles.swift:75–120`);
  the meal's `AfterRow`, 8 pt, the day so far at 35 %, this meal solid
  (`FoodComposerParts.swift:120–152`).

**Status colours**
- `Color.over` for over, `Color.protein` for protein and on target, the
  accent at 15 % for under in the month (`FoodView.swift:313–326, 435`;
  `TodayView.swift:254`; `FoodRangeViews.swift:272–280`).
- Protein past its target: green "past the target" on Today
  (`TodayView.swift:294–296`), "target met ✓" in the text colour on the
  meal (`FoodComposerParts.swift:111`).

**Grids and tables**
- A `Grid` (trailing, 8 pt across, 6 down): header `.xs` secondary, rows
  `.sm` monospaced, the current row semibold, a row's tap opens it
  (`FoodRangeViews.swift:137–170, 365–403`).
- Averages: a two-column `LazyVGrid` of `Stat` (`FoodRangeViews.swift:326–350`);
  Today's columns share width and height (`TodayView.swift:106–109, 340–365`;
  `TodayTiles.swift:59`).

**Number formatting**
- Amounts go through `Format` (`HealthCore/Format.swift`): no-break space
  for thousands, "−" minus, 24 h, "18.10."; a missing number "—" (`num`,
  `metric`, `kg`, `pct`, `amount`), the month calendar's too (`FoodRangeViews.swift:256`).
- Not through `Format`: counts written straight in ("3 logged", "1/4":
  `FoodView.swift:395`; `TodayView.swift:98`) and Last night's numbers
  (`jsString`, `TodayView.swift:329, 372`).
- Food's day gives grams whole (`FoodView.swift:232–237`), the meal's
  Total to one decimal (`FoodComposer.swift:305–309`); Today's Calories
  this week "x / y kcal", its unit once after both, as Food's week
  (`TodayView.swift:120`; `FoodRangeViews.swift:41`).

**Errors and empty states**
- A failed save: red text in its own card, "Couldn't save on this phone:
  …"; first on the meal, under the range control on Food, under the photo
  and fasting prompts on Today (`FoodComposer.swift:216, 524`; `FoodView.swift:63–70, 253`; `TodayView.swift:46–50, 145`).
- A value the phone can't save, in a row of boxes (2026-12-07, a
  workout's set, answer 1a): that box's number red, and under the card's
  rows, above its chips, one red `.sm` line per refused row: "Set 3 isn't
  saved: RIR must be between 0 and 5." What was typed stays; the red goes
  when the number is fixed; its ✓ greys (30 %) until then, and VoiceOver
  reads the reason as the box's hint. The screen's top red line stays for
  a save the database refused. Leaving with one asks first (answer 2a):
  iOS's alert, not the confirmation dialog (iOS 26 draws that as a popover
  without Cancel), "A set isn't saved" (after a failed save "The last
  change isn't saved") with the reason under it, "Leave without it" red
  and Cancel (`ExerciseCardView.swift`, `SessionViewSaving.swift`).
- Empty: the card is left out (`FoodView.swift:387, 465`), except
  Micronutrients, whose row is always there and whose screen says
  "Nothing with micronutrients logged yet." in its own card
  (`DayMicrosView.swift:68–70`); a readout that stopped before anything
  came, the same grey line in its own card, "Couldn't read this from the
  phone's data." (`UnreadableLine`; in place of Working it out… inside an
  Insights subject and under Micronutrient intake's period control; on a
  workout as a deleted one's; on a template with nothing read, alone, the
  name field hidden; nowhere on a screen still showing its opener's copy); no targets: a grey line saying where to set
  them (`FoodView.swift:208`; `TodayView.swift:256, 298`); a meal before
  its first ingredient shows no actions or Log (`FoodComposer.swift:318–319, 327`).
- A day marked not logged (2026-11-28, `DayMarkNotLogged`,
  `DayMarkSheet.swift`): a row with the state `.sm` over a `.xs`
  secondary line, Undo right in `.base` semibold accent with a 44 pt tap
  both ways (the Undo bar's); the words open the sheet on that day. The
  row comes and goes on `Motion.change`. On Food it
  takes the Fasting day switch's place under the totals ("Not logged");
  on Substances it is a card of its own first under the title ("Not
  logged today"). Undo takes off only that tab's flag.
- A part with a heading and nothing in it today: no card, the words on the
  heading's right in grey (`.sm`, secondary), as Nicotine's "None today";
  AM and PM's "Nothing left today" / "Nothing due today"
  (`SupplementViews.swift`, `SubstanceButtons.swift`).
- A whole screen that can't show: iOS's `ContentUnavailableView` on
  `Theme.background`, an SF Symbol with one sentence, the reason in grey
  under it, and a plain button when there is a way on (the scanner without
  the camera: Open Settings, `BarcodeScanner.swift`; a demo-only build
  whose demo couldn't be made: Try again, `DemoFailedView` in
  `DemoViews.swift`, your pick 2026-11-27; the phone's data that won't
  open, `RootView.swift`; Try again is `TryAgainButton`, a 44 pt tap
  area); none when there isn't (a database change that didn't run,
  `RootView.swift`).

**The main action**
- Food's day: "+ Add food" (`.accentFill`), "Suggest a meal" (`.card`)
  8 pt under it, in their own bare section (`FoodView.swift:276–285`).
  Gym's Start workout and Start empty workout the same, under the
  template's card; with no template Start empty workout takes the fill
  (`StartButtons`, `TrainTemplateViews.swift`).
- The meal: Log at the bottom right (`thumbAction`, 40 % until it can log),
  its time in a glass capsule left of it, other actions as `.card`s below
  (`FoodComposer.swift:327, 398–402, 429–434, 455–469`; `ThumbActions.swift`).
- Today has none: each card is its own tap, Insights a `.pill` on the
  title line (`TodayView.swift:32–33, 61–64`). The one exception: on a new
  account, "Fill in your profile" (`.accentFill`, a bare section on top,
  no explanation) until the profile is saved (`TodayView.swift:51–60`).
- A main button that is always ready (9c, 2026-11-24): Body's Log weight
  is never disabled; a pure function picks what a tap does (log, put the
  cursor in the field, or the red line), so a tap always answers
  (`WeightEntry`, `BodyView.swift`; `HealthCore/WeighIn.swift` `tap`).
  Other buttons that wait for input keep 40 % while disabled.
- A link under a main button: `.sm` medium in the accent, centred, a
  44 pt tap height, no card ("Started earlier?" in the Night out sheet,
  `NightOutSheet.swift`).
- A row of choices as pills (Gym's templates, 2026-11-25): straight on
  the background, no card, drawn as a section header (the List clips a
  row to the card's 26 pt corners even without a background). Pills of
  one width, 4 to a row; each white with normal text, the chosen one
  filled with the accent in white semibold. A 40 pt + with the grey
  dashed outline right after the last pill. A tap sinks the pill to
  92 %, ticks (`Haptic.tap`) and one fill glides over (`Motion.pillGlide`;
  none with Reduce Motion). Archived templates is a row under Hard sets
  per muscle when any are (`TemplatePills.swift`).

**Leaving a keypad on a tab**
- `KeypadExit` (`KeypadExit.swift`): a tap outside a field closes the
  keypad (a tap on another field keeps it), and so does a Done pill
  right-aligned above it: iOS's own pill (the glass button style, large,
  semibold, in the accent), only the pill, never a bar. Body
  (`BodyView.swift`).
- A screen pushed inside a tab has a top bar, so iOS shows its keyboard
  bar: Done on its right (`ToolbarItemGroup(placement: .keyboard)`), never
  the tab's pill (Body hides it while the screen is up): the meal (`FoodComposer.swift`) and
  Blood pressure (`BloodPressureScreen.swift`).

**Undo after a one-tap log**
- `UndoBar` (`UndoBar.swift`): "<what> logged" `.sm` medium left, Undo
  `.base` semibold in the accent right with a 44 pt tap, on
  `.regularMaterial` with 16 pt continuous corners,
  over the tab's bottom edge; gone after 15 s or when the app returns
  later. A failed undo keeps the bar and shows the screen's red line.
  Substances' tiles, As needed's too (`SubstancesView.swift`), Body's
  grey-number Log weight (`BodyView.swift`). Not the Supplements sheet's
  in-list Undo row (`SupplementViews.swift`) or Skipped today's Undo.

**A question before a delete** (2026-11-26)
- The system's confirmation dialog when its words and Cancel fit: the
  workout's "Delete this workout?" with "Its sets are deleted too."
  (`SessionView.swift`).
- A small sheet when each way out has words of its own (the user's
  answer 1, × on an exercise's only set: `RemoveExerciseSheet`,
  `SessionViewParts.swift`): as tall as its content (a `.height` detent
  measured from it), on `Theme.background`; iOS's glass × at the top left
  (`Button(role: .close)`, `.cancellationAction`), no Cancel; under the bar
  the title `.lg` semibold, centred, short so it fits a line: "Delete
  Bicep Curl", the name without its last brackets
  (`ExerciseCatalog.withoutBrackets`); what else goes `.sm`
  secondary 4 pt under it; then the choices, red `.card`s (`role:
  .destructive`) 8 pt apart and 20 pt under the text; 16 pt from the
  sides and the bottom.
- A small sheet with a form (2026-11-28, marking a day not logged:
  `DayMarkSheet`, `DayMarkSheet.swift`): the same frame (measured
  detent, `Theme.background`, glass ×, the `.lg` semibold title and the
  `.sm` secondary line 4 pt under it), then one card of rows 20 pt under
  the text (`cardBackground`, 16 pt at the sides, 12 above and below, a
  `Hairline` between rows): iOS's compact date pickers and switches,
  titles `.base` regular. A refused save: the red line in its own card
  16 pt under it, the sheet stays open; it goes when the pick changes. One `.accentFill` button 16 pt
  under that, its words saying what the tap does ("Mark not logged",
  "Save", "Count the day again").
- A small sheet for an occasional mode (2026-12-15, Night out:
  `NightOutSheet.swift`): the glass × in the bar and no title (the moon
  was just tapped and the button says it; VoiceOver names it "Night
  out"), as tall as its content (a `.height` detent measured from it);
  content 8 pt under the × and 16 pt from the sides and the bottom: a
  card that can be acted on first ("Night out ended 01:40" `.sm`
  secondary with `.chip` Delete, asked first, and `.chipAccent` Resume),
  16 pt above the main button (`.accentFillLarge`), its link under it,
  then a row that opens a screen (a card, medium title, `ScreenChevron`)
  8 pt lower. Start, Resume and Delete close it once saved. A refused
  save: iOS's alert over the sheet ("Couldn't save on this phone", the
  error, OK), the sheet stays open; no red card, because an open sheet
  doesn't grow on iOS 27.2.
- A question before a log (2026-11-28, a day marked not logged): the
  system confirmation dialog with a title, one grey line and two
  choices plus Cancel, as "Change past logs of this entry too?"
  (`pastLogsQuestion`, `Shared.swift`): "This day is marked not logged",
  "Count the day again", "Keep it not logged" (`.dayMarks`,
  `DayMarkSheet.swift`).
- A delete that is asked first runs at once when answered: the screen or
  row goes with `Motion.change` and the write runs off the main thread
  (`writeOffMain`); a failure brings the row back with the screen's red
  line (Recent sessions, `TrainTemplateViews.swift`; a workout's Delete on
  its opener, `TrainView.swift`).

## Motion and haptics

Source: `Theme.swift`.

- `Motion.openClose(opening:)`: `.smooth`, 0.3 s to open, 0.25 s to close;
  `Motion.toggle($open)` uses it (a binding: an `inout` @State changes
  after the animation block, so nothing moved).
- `Motion.peekFade`: ease in-out, 0.6 s, a card that only peeks over the
  tab bar switching how it shows; `Motion.peekQuiet`: 4 s of a still list
  before it is at rest again (`PeekHidden`, the bottom fade above).
- `Motion.change`: `.smooth`, 0.3 s, rows added, removed or swapped (and
  the segmented thumb sliding).
- **A tap that changes a row's height, or adds, removes or swaps rows**
  (2026-11-25, Gym's template pick): the state changes inside
  `withAnimation(Motion.change)` (an opener: `Motion.toggle`; a switch or
  our segmented control: `$flag.animation(Motion.change)`, `WebSegmented`
  does it itself). Never with no animation: the page under the row snaps
  (except content opening inside its opener's own row, the next point).
  Never inside another curve (`Motion.pillGlide`, a `timingCurve`, a
  bounce): the List moves its rows on its own spring whatever is asked, so
  the row's content and the rows around it move apart and the card jerks.
  A control with a motion of its own keeps that in a state of its own
  (`TemplateChips.shownId` glides the fill; the pick resizes the page on
  `Motion.change`). Words that change in a row that resizes get
  `.id(value).transition(.opacity)`, or the old words stretch over the
  new height (`TemplateSection`). Holding still on purpose: a row that
  keeps its height (Compare's pickers, `PhotoCompareView.still`).
- **Content that opens inside its opener's own row** (2026-11-26, your
  find: the exercise picker's name jumped as its equipment chips opened):
  the picker's chips, How to measure, "N targets met", How it's worked
  out, Affects sleep's settings, Supplement's switches. The List sizes such
  a row at once, and an animated change then starts from the old content
  centred in the new height, so the title dropped and slid back (recorded:
  37–116 px). `.pinnedToRowTop()` didn't stop it (recorded). So the state
  changes with no animation, the new content gets
  `.transition(Motion.appear)` (fades in; on closing it goes at once, as
  the row shrinks at once), and `Chevron` turns on its own. The rows
  below move at once. On Insights ("N targets met") the content shows at
  once without the fade (the transition doesn't take there); the title
  still holds still. The open state lives in the view that is the List
  row: kept in a view inside the row, the title slid up through the
  opened text. Content in rows of its own
  (Recent weigh-ins, Food's Meals) needs nothing, as long as the title's
  row keeps one height open and closed: Today's Last week review changed
  its bottom padding as it opened and its title jumped (2026-12-08); a
  clear 12 pt row closed, swapped for the rows, keeps the card's padding
  (`WeeklyReviewMetrics`, `TodayMorningViews.swift`).
- `Motion.textSwap`: a title whose words change (Food's Today, Week of,
  November): the old words fade out in 0.15 s, then the new ones in over
  0.15 s at the same place, ease in-out.
- `PressStyle`: `.smooth`, 0.15 s.
- The round checkmark (`CheckCircle`, `SupplementViews.swift`): 28 pt,
  its tick in the text colour on the accent (`\.onAccent`), a 44 pt tap
  area that keeps the 28 pt layout (`checkTapArea()`); fills on
  `Motion.checkFill` (ease out, 0.15 s) with a pop to 1.18 and back
  (`Motion.checkPop`, 0.12 s snappy, 0.22 s smooth), none emptying or with
  Reduce Motion.
- `Haptic.tap()`: iOS's selection tick, the same both ways;
  `Haptic.prepare()` before a likely tap.

## Apple Watch

The Watch app's screens (`ios/HealthWatch/Views/`, built 2026-11-25 from
drawings the user picked from, answer 6a); tokens in
`ios/HealthWatch/WatchTheme.swift`. Always dark: the phone's dark
values. No system clock on any screen (`hidesSystemClock()` at the root),
and no system navigation bar: every screen draws the app's own top row
(`Views/WatchTopBar.swift`), so nothing of the system's sits above it.
Paths below are under `ios/HealthWatch/`.

**Tokens**
- Colours: `WatchTheme.background` #000000, `.surface` #1c1c1e (a box, a
  row, a chip), `.separator` #38383a (a dashed outline); the accent is the
  phone's, sent in the snapshot (`WatchTheme.accent`, its dark default
  before one), text on it as on the phone (`\.onAccent`: white on the
  default orange, else `Accent.labelOn`); muted
  text `.secondary`, errors and Delete `Color.red`.
- Text: the phone's fixed sizes by the same names (8a: `.tiny` 11, `.xs`
  12, `.sm` 14, `.base` 16, `.lg` 18, `.xl2` 24) and the Watch's own
  `.countdown` 64 for rest's time (as large as "2:30" fits a 40 mm
  width), `.boxValue` 34 for a set's kg, reps and RIR, `.setButton` 20
  for Log set's and Un-tick's label; `.dynamicTypeSize(.large)` on the root.
  Numbers that change are `.monospacedDigit()`.
- Spacing and shape: `gap` 6 between rows and chips (a set's boxes: `boxGap`); `radius` 12
  for a box, row or chip; `rowInset` 12, a row's text from its edge (a
  text line under the rows starts there too); `textInset` 4, a set's
  text lines from the screen's edge; `tap` 44, the least height of
  anything tapped (also every list's least row height); a set's boxes
  `boxHeight` 64, one height wherever it fits, never the screen's spare
  room (`boxMinHeight` 50 on a 40 mm Watch, Log set still whole), the
  label `boxLabelGap` −4 up under the number, the number `boxValueSide` 4
  in from the box's sides; `boxGap` 10 between the boxes; `boxToButton`
  8 at least between the boxes and the button (the spare room goes above
  and below the boxes in equal parts); `setSide` 10, a set's name, boxes
  and button from the screen's sides; the top row, laid out for the
  display's rounded corners: `topRowSide` 14 from the screen's sides
  (the chevron, both titles), `topBarInset` 6 from its top, `titleRow`
  40 (a first screen's title), `topRowTuck` 6 (the screen below starts
  that far inside the row), `accessoryPull` 10 (rest over's time that
  far inside the chevron's tap area); `buttonSide` 14, a list's buttons
  (`buttonRow()`: Start workout, Start empty workout, + Add exercise,
  Finish) from the screen's sides, clear of the bottom corners; `nameLift` 6, a set's name that far
  higher, not on a 40 mm Watch (`smallestScreenHeight` 197); `setNumberWidth` 14; `lineGap` 2
  between a row's lines; `pageDots` 20, the dots' room under a set's
  button and under its last content;
  `outline` 2; `bar` 4; `dashWidth` 1, `dash` 5/4; `doneTint` 0.1;
  pressed 0.6, disabled 0.4.

**Buttons** (`WatchTheme.swift`)
- `WatchFill`: the screen's one main action (Start workout, Log set,
  Finish): `.base` semibold, accent fill, capsule, full width, `tap` high
  (Log set's label `.setButton`, the pill still `tap` high).
- `WatchChip`: `.sm` semibold on the surface, 12 pt corners, `tap` high
  (Skip, alone filling its row; `tinted` for accent text: + Set, Un-tick with
  `.setButton`). `pill`: `WatchFill`'s capsule and `.base`, its text `gap`
  in from the ends and shrinking to fit (to 60 %, on 40 mm): Start empty
  workout, tinted, `gap` under Start workout.
- `WatchLink`: `.sm` medium text, no shape; `destructive` red (Delete workout).
- `dashedLook()`: the phone's `.dashed` (+ Add exercise).

**Patterns**
- The top row: a first screen (Gym, with or without a snapshot; the workout's list) has its title
  `.xl2` semibold as the list's first row (`WatchList(title:)`), at the
  top, `topRowSide` in, scrolling away with the rows; a pushed screen (a set,
  Add exercise; `.watchTopBar`) keeps a fixed row: the back chevron
  (`.lg` semibold, no circle, its tap area `tap` square from the screen's
  left edge) at the top left, an accessory beside it (rest over's
  time on a set), its title `.base` secondary on the right. Nothing of
  ours in the row's middle, where watchOS draws its status indicator.
  The row is drawn in front of the screen below it (`zIndex`): a set's
  pages reach up over it and would take the chevron's taps. Judge any
  change here on `xcrun simctl io <watch> screenshot --mask=black`, which
  draws the display's rounded corners.
- A list (`WatchList`): rows on the surface (`surfaceRow`), a chosen one
  outlined in the accent (the start screen's template, the phone's 18a);
  buttons without a platter `buttonSide` in from the sides (`buttonRow`),
  clear of the display's bottom corners; a text-only button (Delete
  workout) and text lines without a platter (`bareRow`, `textRow`).
- A row that opens a screen: its name `.base` left, its value `.sm`
  secondary right ("1/3" logged / planned); no chevron (watchOS draws none).
  A value too long for the right (a muscle list) goes under the name, `lineGap`
  apart (+ New exercise's Muscles row).
- Text typed or dictated (2026-12-05, + New exercise): watchOS's own `TextField` alone
  in a `bareRow` (it draws its own platter, the rows' shape; never on a
  `surfaceRow` too), its placeholder the phone's wording ("Exercise name");
  the screen's main action (`WatchFill`) disabled until the text passes the
  phone's rule, a row that needs the text disabled until then, and the
  save's `SaveErrorLine` right above the action.
- Pick one of a few (the equipment): a `.sm` secondary label as a text line
  (a header to VoiceOver), then one `surfaceRow` per choice, the chosen one
  outlined in the accent and listed first, so it shows without scrolling.
- A dashed action that is a button (+ New exercise): `WatchDashed`, the
  dashed look dimmed while pressed.
- A value stepped by taps (a muscle's share, m1): one `surfaceRow` per item,
  the step `.sm` right ("1", "¾", "½", "¼", "–"; hidden from VoiceOver,
  which reads the row's value), name and step secondary when off, primary
  when on, outlined at the top step; a text line on top says what a tap does.
- A set (`Views/LoggingView.swift`), a page per exercise, swiped
  sideways. The top row (the screen's, not a page's): the chevron, rest
  over's time "+0:15" beside it when it shows, the title "Set 2 of 3".
  The first screenful, `setSide` in from the sides, from its
  bottom edge up: Log set, or Un-tick on a logged set (its numbers
  grey), on the screen's bottom edge above the dots, nothing peeking in
  under it; the kg, reps and (Show RIR) RIR boxes side by side `boxGap`
  apart, `boxHeight` high, the spare room in equal parts above and
  below them, the value `.boxValue` bold (shrinking for a long value or
  three narrow boxes) over its `.tiny` label ("kg each" for a dumbbell), the
  focused one outlined in the accent and turned by the crown (kg by
  0,5, reps and RIR by 1; the crown's free reading, a step and the app's
  own `.click` tick per `WatchGym.crownDetent`); the exercise
  `.base` semibold under the top row (right under it on 40 mm; on larger
  Watches `nameLift` higher than the page's own margin of about 18 pt). No line under the
  boxes. Scrolled to: the exercise's sets as rows ("80 kg × 5", a logged
  one tinted with a ✓ in the accent, the one shown outlined), + Set, and
  below everything Skip set (a plain `WatchChip`; only on a set not
  logged), which moves on as Log set does and saves nothing;
  a row tapped shows its set at the top again. A set taller than the
  screen (40 mm with a failed save's red line) opens scrolled so the
  button sits whole on the bottom edge; the name and the boxes' tops
  scroll out of view under the top row.
  Log set and Skip set move forward only (`WatchGym.nextAfter`): the
  exercise's next open set, then the next exercise with one; after the
  last, back to the workout's list.
- Rest (`Views/RestView.swift`): over every screen while it counts down;
  the time `.countdown` bold, the bar (its whole length the time left
  when rest starts, as the phone's), Skip as one `WatchChip` the screen's
  width (no +30 s on either device, the user's 2026-11-29); no line naming the exercise; redrawn once a second. At 0 the
  `.warning` haptic and the screen steps aside: rest over counts up in
  the accent until the next set is logged, as "+0:15" `.base` semibold
  (the title's size) in the set's top bar and as the line "Rest over: +0:15" `.sm` semibold on top of the
  workout's list.
- States (`Views/WatchStatus.swift`): a failed save the red `.sm` line on
  the screen it happened on (on a set, just above its button, scrolled
  into view with it), the set left unlogged; a refused workout
  first on Start in its own row with the reason in red and Delete
  workout; "Not on the iPhone yet" `.xs` secondary under everything; the
  recording not started an `.xs` secondary line at the top of the
  workout; no snapshot: "Open the app on your iPhone once" with one
  secondary line under it.
- The watch-face launcher (`ios/HealthWatchWidgets/GymLauncher.swift`):
  `dumbbell.fill` on the face's round backing in the circle and corner,
  the corner's curved label "Gym"; inline and rectangle the dumbbell then
  "Gym" (rectangle `.headline`, left-aligned). No colour of its own: a
  tinted face colours the dumbbell. In the face picker under the app's
  name from the bundle, described "Open the app."; a tap opens the app.
- A question before Finish and Delete: the system's confirmation
  ("Finish this workout?" with Finish; the phone's words for Delete:
  "Delete this workout?", "Its sets are deleted too.").
