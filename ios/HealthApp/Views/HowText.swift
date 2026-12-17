// How the app works: the short text of every area and topic, edited here
// by hand; the full detail is in docs/how-the-app-works.md (the user's
// request, 2026-11-21). scripts/how-text.test.ts checks the limits (an
// intro of at most 15 words; a topic or box of at most 5 bullets and 160
// words) and unique ids; scripts/doc-map.test.ts reads the ids.

struct HowTopic: Sendable, Identifiable {
  let id: String
  let title: String
  /// Plain bullets: what you log, what the app does with it, what it feeds or doesn't, then why.
  let items: [String]
}

struct HowArea: Sendable, Identifiable {
  let id: String
  let title: String
  let intro: String
  let topics: [HowTopic]
}

struct HowExplanation: Sendable {
  let title: String
  let items: [String]
}

struct HowLoop: Sendable {
  let title: String
  let text: String
}

enum HowText {
  static let loops: [HowLoop] = [
    HowLoop(title: "Eat → weigh → learn", text: "Your weight trend against what you eat measures your real maintenance. The calorie goal learns from it every week, so it fits you, not a formula."),
    HowLoop(title: "Move → burn → goal", text: "Oura's activity is added to the day's goal as it happens. Walk more and you can eat more; the meal suggestion sizes dinner to what's left."),
    HowLoop(title: "Gym → recover → adjust", text: "Sets, reps and effort give strength trends and hard sets per muscle. HRV against your own normal tells you when to push, and the deload check when to back off."),
    HowLoop(title: "Evening → night → morning", text: "Last meal, caffeine, alcohol, nicotine and supplements are timed against your sleep. Each night is compared with your own normal, so you see what actually changes your sleep and HRV."),
  ]

  static let principles: [String] = [
    "Your own baseline over population averages.",
    "One device per number, never blended.",
    "Every estimate is explained below.",
    "Everything you log and everything Oura sends is kept, for later questions.",
    "No streak guilt: nothing counts what you missed.",
  ]

  /// Insights → Substances and sleep → How it's worked out.
  static let explanations: [String: HowExplanation] = [
    "substances-sleep": HowExplanation(title: "Substances and sleep", items: [
      "Each night is compared with your own normal (your last 60 nights not left out as marked), so a slow change such as the season doesn't look like an effect.",
      "It starts on your first log on Substances; after that, a night with nothing logged counts as none, unless you marked the day not logged. Nights after a supplement that affects sleep are left out.",
      "Under 5 nights with it or 5 clean nights: each night against clean nights with a bedtime within 2 hours. From 5 and 5: a Bayesian regression of drinks, nicotine, caffeine left and bedtime, each adjusted for the others; \"Likely … to …\" is its 95 % range.",
      "Late caffeine: at or above the upper number of the level in Settings → Substances, or a big dose close to sleep.",
      "These usually come together, so it shows what happens on such nights, not which one caused it.",
    ]),
    "supplements-sleep": HowExplanation(title: "Supplements and sleep", items: [
      "Nights you took it (in the waking day before) against nights you didn't, from its first log; a night with nothing logged counts as without, unless you marked the day not logged. Nights out, and nights after alcohol, nicotine or other substance that affects sleep, are left out.",
      "The same method as Substances and sleep, with caffeine left and bedtime taken into account.",
      "You may take something because of how you feel, and that reason alone can change your sleep, so a difference may not come from the item.",
    ]),
  ]

  static let areas: [HowArea] = [
    HowArea(
      id: "today", title: "Today",
      intro: "The day at a glance: calories, protein, streaks and last night.",
      topics: [
        HowTopic(
          id: "calories-protein", title: "Calories and protein",
          items: [
            "The rings fill towards today's calorie goal and your protein target. Past either, a second lap shows how far: red for calories when more than 5 % over, green for protein.",
            "Each ring shows what you've eaten against the goal or target; beside it, what's left to eat. Past the protein target it says how far, in green, as protein is a minimum to reach.",
            "This week: Monday to Sunday's calories against the week's daily goals added up.",
            "Protein g/kg on Food is per kilo of your trend weight.",
          ]),
        HowTopic(
          id: "streaks", title: "Streaks",
          items: [
            "Gym: weeks in a row with at least 2 sessions logged in Gym (1 at a gym frequency of 1). The goal is the gym frequency in Settings → Gym, 4 a week at first, Monday to Sunday. Its pills on Today are this week's sessions against the goal. Workouts from Oura or Apple's Workout app don't count; one logged in the app's Watch app does.",
            "This week adds to the streak once it's met, and never breaks it before the week is over.",
            "Food: days in a row with a meal or a fasting day; a day marked not logged breaks it. An empty today doesn't break it before the day ends at 04:00.",
            "The food number pops when it has grown since you last looked. A green line or check means today is done.",
          ]),
      ]),
    HowArea(
      id: "activity", title: "Activity and calories",
      intro: "Where activity comes from, how the calorie goal is made, and how the gym counts.",
      topics: [
        HowTopic(
          id: "calorie-goal", title: "Calorie goal",
          items: [
            "Goal = maintenance today − your deficit (or + a surplus). Maintenance = resting, activity and the learned part, each with its digestion (about 10 % of food). In the morning the goal has no activity yet; it rises as the ring syncs.",
            "Activity is today's active calories as Oura reports them, with three exceptions:\n(1) Gym: counted from your logged sessions (Gym calories, below).\n(2) Ring off: your usual activity for each half hour it was off.\n(3) Night out: activity from 04:00 until the night ended counts for the night's day.\nNon-gym workouts count once they're in Oura: aerobic ones are best recorded on an Apple Watch or similar and imported through Apple Health; walks the ring counts well. Above all, track the same way every time, so the learned part can correct possible inaccuracies in device tracking.",
            "The learned part: each Sunday, 4 weeks of food log and weight trend correct the formula.",
          ]),
        HowTopic(
          id: "burn-oura", title: "Burn estimate and Oura sync",
          items: [
            "Resting calories come from your profile (Mifflin–St Jeor). For intersex or Prefer not to say: midway between the female and male formulas.",
            "Oura syncs when you open the app and every minute while it's open. The ring sends its data to Oura when the Oura app syncs.",
            "Activities you add in the Oura app are already in Oura's count.",
            "Ring off: each half hour gets your usual for that time of day, from the last 28 days. A finished day without Oura activity counts as off all day. A past day worn under 80 % isn't used for learning.",
            "With Apple Health connected, Watch workouts, VO2 max, breathing rate and wrist temperature are saved, but nothing counts them.",
          ]),
        HowTopic(
          id: "gym-calories", title: "Gym calories",
          items: [
            "A Watch workout reaches the app through Oura at one flat rate. One with at least half its minutes inside a Gym session is taken out of the day whole.",
            "Each set you log counts: a leg set (quads, hamstrings or glutes first) 0.17 kcal per kg of your weight, any other set 0.085, a warm-up 0.6 of a set; at most 6 MET for the session's length. With no sets logged, 3.5 MET. Correcting a workout on a later day doesn't move its time.",
            "Other Watch workouts, such as a run before the gym, stay as Oura counted them. A run inside a session, such as on a treadmill between lifts, counts as gym.",
            "See it in Gym → Recent sessions and in Food → ⋯ → Goal's Activity row.",
            "Why: in a 2026 study lifting burned 141 kcal, while the Apple Watch said 299 (Lee et al.). Heart rate stays up between sets while the body burns little.",
          ]),
      ]),
    HowArea(
      id: "food", title: "Food",
      intro: "Ingredients, meals and what the app makes of them.",
      topics: [
        HowTopic(
          id: "meal-times", title: "Meal times",
          items: [
            "A meal logged for today gets the next :00 or :30, since you usually log before eating (18:10 → 18:30). Change it with − and +.",
            "Never later than 03:30, as the food day ends at 04:00. A meal logged for a past day has no time until you give it one.",
            "Food → Meals lists meals latest first; tap one to change its time.",
          ]),
        HowTopic(
          id: "suggest-meal", title: "Suggest a meal",
          items: [
            "Fills what's left of today: calories up to your goal by bedtime, never over, and protein up to your target (up to 20 g over is fine). Carbs and fat don't matter.",
            "Goal by bedtime = today's goal + the activity you usually still do before bed, from your usual evenings of the last 60 days.",
            "It picks from your saved meals, changing as few amounts as possible (0.5–2× each). A declined meal ranks lower for 14 days.",
            "Each evening is checked against Oura's count, and the estimate corrects itself when the misses lean one way.",
          ]),
        HowTopic(
          id: "ingredient-names", title: "An ingredient's name and brand",
          items: [
            "The name is needed, the brand is optional; no two ingredients share both.",
            "A barcode or a pick from the food tables fills an empty name.",
            "Lists show the brand under the name, elsewhere in parentheses: Fat-free yoghurt (Valio). Search finds both.",
            "No analysis uses a name.",
          ]),
        HowTopic(
          id: "ingredient-micronutrients", title: "An ingredient's micronutrients",
          items: [
            "Fill an ingredient by scanning its barcode (Open Food Facts), picking a food from the food tables (Fineli, Matvaretabellen, USDA), or typing or pasting the label's lines under + Micronutrients.",
            "Only empty values are filled, never what you typed: Fineli first, then Matvaretabellen, then USDA. Mix of several foods works out each table food's grams from the label.",
            "Each value shows its source in grey. Fields show 2 decimals; one left as it is keeps its saved value. Differs from the label, Energy doesn't add up and Check only inform.",
            "With 4 or more vitamins, minerals or other nutrients, an ingredient counts as having micronutrients. Vitamin K2 has its own line, as the reference value is for K1 only.",
            "Table values are estimates (minerals often 10–30 % off, branded products more), so the label wins. Insights calls a gap only under 80 % of the target, when foods covering 80 % of your calories list the nutrient.",
          ]),
        HowTopic(
          id: "fasting-days", title: "Fasting days",
          items: [
            "The morning after a day with 50 kcal or less and no meal, Today asks: Fasted or Not logged. After Not logged it asks about substances: Not logged either marks them too. Food → that day has a Fasting day switch too.",
            "A fasting day counts as logged, with its real calories, in the streak and the learned maintenance.",
            "Not logged, or no answer, leaves the day unknown, so a forgotten log never reads as 0 kcal. A meal logged later counts the day again.",
            "Mark a day not logged (⋯ on Food or Substances): from your first log to 30 days ahead, for food, substances or both. Its logs stay but aren't counted; the night after a day without substances logged is unknown.",
            "Undo on the day's Not logged row counts it again. Logging on a marked day asks first.",
          ]),
      ]),
    HowArea(
      id: "training", title: "Gym",
      intro: "Sessions, sets and how much work each muscle gets.",
      topics: [
        HowTopic(
          id: "training", title: "Hard sets per muscle",
          items: [
            "A working set counts 1 for each muscle it trains fully and a share for each it works indirectly: ½ unless studies point elsewhere, so a bench press is 1 for chest, ½ for triceps and front delts. A lat pulldown is ¾ for biceps (studies) and ¼ for forearms, which only grip the bar (an estimate).",
            "Week: the last 7 food days; Month: the last 30, as a weekly average.",
            "Muscles and shares come from the exercise name. Change a share that doesn't fit you in Gym → Your exercises or a template.",
            "Aim for at least 10 sets per muscle a week; over 20 still helps, less per set. Too much shows as falling strength or HRV (the Deload check).",
            "Grey numbers: last time's set, else the set above. Strength estimates use reps + RIR (reps in reserve); a working set without RIR counts as 2. Saved as typed, shown to 2 decimals; out-of-range numbers show red, unsaved.",
          ]),
        HowTopic(
          id: "watch", title: "The Apple Watch app",
          items: [
            "Add the app to a watch face. Start a template or an empty workout, turn the crown for kg and reps, tap Log set. Skip set moves on; the Watch never jumps back.",
            "+ Add exercise → + New exercise makes one on the Watch; the phone adds it to your exercises when the workout arrives.",
            "Changes wait on the Watch until the iPhone is near, so the phone can stay home. Edit on either: the later change to a set wins. Finish or Delete ends it on both, and Delete all my data clears the Watch too.",
            "If the iPhone can't save a workout (a value, or its app older than the Watch's), the Watch says why and keeps it.",
            "The Watch records the workout in Apple Health, so it can tap your wrist when rest ends; if Apple Health doesn't save it, the Watch says so. One left 2 h untouched ends at its last change.",
          ]),
      ]),
    HowArea(
      id: "body", title: "Body",
      intro: "Weigh-ins and the trend behind them, and blood pressure.",
      topics: [
        HowTopic(
          id: "trend-weight", title: "Trend weight",
          items: [
            "Log weight saves the weight as typed, for today or an earlier day. With nothing typed it logs the grey number, your last weigh-in, as today's; Undo takes it back for 15 seconds.",
            "A smoothed average of your daily weigh-ins (10 % smoothing), so water and food swings don't hide the real direction.",
            "The 7-day change is the trend now minus the trend a week ago.",
            "A progress photo day's weight (Photos and Compare) is the plain average of that day's weigh-in and as many from each side as the side with fewer has within 3 days, nearest first. Today's photo shows only today's weigh-in until later days arrive.",
          ]),
        HowTopic(
          id: "blood-pressure", title: "Blood pressure",
          items: [
            "Switch on Track blood pressure in Settings → Body; the Blood pressure row at the bottom of Body opens its screen, where you log. Readings are saved as typed; a decimal or an impossible value is refused.",
            "The screen shows the latest reading, the 30-day, 90-day and year averages (morning and evening apart), a chart and the last ten readings.",
            "Nothing else uses it: no category, no diagnosis. With Apple Health connected, readings go there too.",
            "How to measure: sit for 5 minutes first, cuff on a bare upper arm at heart level, 2 readings 1 minute apart, morning and evening, 7 days in a row (Sharman 2016).",
          ]),
      ]),
    HowArea(
      id: "sleep", title: "Sleep and recovery",
      intro: "Sleep, HRV and readiness from Oura.",
      topics: [
        HowTopic(
          id: "sleep-recovery", title: "Sources and HRV",
          items: [
            "Sleep, HRV, readiness and daily activity come from Oura.",
            "HRV is compared with your own 14-day average from the same device, without marked nights or nights after a day marked not logged for substances (Night summary).",
            "Sleep regularity (Insights): how much the time you fall asleep and your wake time vary over the last 14 nights, in minutes; nights more than 3 h off are left out while they're 1 in 4 or fewer.",
          ]),
        HowTopic(
          id: "last-meal-sleep", title: "Last meal and sleep",
          items: [
            "Nothing extra to log: the time from the day's last timed meal to bed. Drinks and supplements aren't meals.",
            "Under 3 hours is a late last meal. Nights out, nights after alcohol, nicotine or other substance that affects sleep, and days marked not logged are left out.",
            "Each night's sleep is compared with your normal. From 5 late and 5 early nights, a regression gives the effect per hour, with bedtime and caffeine taken into account; before that, late nights are compared with early ones with a bedtime within 2 hours.",
            "Shown only, on Insights and Today's Last night card: it changes no goal or other number.",
            "Why 3 hours: eating within 3 hours of bed went with more night awakenings (Chung 2020). It shows what goes with late meals, not that they cause it.",
          ]),
      ]),
    HowArea(
      id: "substances", title: "Substances",
      intro: "What happens to each thing you log on the Substances tab.",
      topics: [
        HowTopic(
          id: "caffeine", title: "Caffeine",
          items: [
            "Each tap on a caffeine item, such as Coffee (115 mg), logs one serving; an item set to type the mg asks for it. It counts 30 minutes later, because you drink after tapping. An item with calories, such as an energy drink, counts in your food too.",
            "What's left in your body halves every 4 hours, or by your own half-life once your nights show it (Settings → Substances).",
            "Substances shows today's total and when it's mostly cleared (below the caffeine-free level, Normal: 50 mg).",
            "Substances and sleep weighs the caffeine left at sleep onset. Your late-caffeine level or more left (Settings → Substances), or a big dose, marks the night as a stimulant taken late (Night summary). After a day marked not logged for substances, the night is unknown and left out.",
            "A big dose: at least 217.5 mg within 13.2 h of sleep or 107 mg within 8.8 h (Gardiner 2023); caffeine logged together is one dose.",
          ]),
        HowTopic(
          id: "nicotine", title: "Nicotine",
          items: [
            "Each tap on a nicotine item (a cigarette, pouch, vape or tablet) logs one, now. A vape session is 12 puffs, about what one cigarette takes.",
            "The strength (mg) is optional and kept for the export. Analyses count doses: each cigarette, pouch, tablet or vape session is one.",
            "Any nicotine in the 6 hours before you fell asleep marks the night (Night summary). Late within, on a product's edit card in Library, sets its own hours. After a day marked not logged for substances, the night is unknown and left out.",
            "Why: nicotine makes it take longer to fall asleep and makes sleep lighter (Jaehne 2009).",
          ]),
        HowTopic(
          id: "alcohol", title: "Alcohol",
          items: [
            "Drinks are foods with an ABV: they count in your calories, but not as meals. During a night out, log them on Substances; at other times there too with Show Alcohol on (Settings → Substances), else in Food.",
            "Grams of alcohol = ml × ABV × 0.789; a Finnish standard drink is 12 g. Drinks = the amount ÷ the drink's serving size.",
            "10 g or more in the 12 hours before you fell asleep marks the night (Night summary). After a day marked not logged for substances, the night is unknown and left out.",
            "The estimated blood alcohol (BAC) and the alcohol during sleep (‰ × hours) are rough, only for comparing your own nights: people clear 0.10–0.35 ‰ an hour, the app uses 0.15.",
            "Why: alcohol lowered sleep HRV even at low intake (Pietilä 2018) and cuts REM sleep from a low dose, about 3 drinks at 70 kg (Gardiner 2025).",
          ]),
        HowTopic(
          id: "nights-out", title: "Nights out",
          items: [
            "Tap the moon on Substances, then Start a night out: the tab becomes Night Out, with big buttons. Tap End night when you're home; the next morning Today asks you to confirm the end.",
            "Everything you log, and Oura's activity from 04:00 until the night ended, counts for the day it started.",
            "It ended when you fell asleep (from Oura), else when you tapped End night, else 3 hours after your last log.",
            "Started one by mistake: tap Delete night out, under End night. Ended too soon: Resume it from the moon.",
          ]),
        HowTopic(
          id: "supplements", title: "Supplements and medicines",
          items: [
            "Add one in Substances → Library: a name and one dose's strength. Tick it on AM or PM, or tap it under As needed: each logs one dose now.",
            "Its edit card sets the list and how often (daily, every other day, every X days). Swipe left to skip it today.",
            "The strength counts in your micronutrients if named as a nutrient (Vitamin D, methylfolate); for a multivitamin, switch on Several ingredients and paste the label. Insights names EFSA's upper level only when your average is above it.",
            "Affects sleep (on its edit card), negatively for a stimulant or positively for a sleep aid: a dose within the hours you set before sleep marks the night. With a half-life, doses add up. Its As needed tile shows when a dose counts as late.",
            "Supplements and sleep (Insights) compares nights with it and without, not nights after a day marked not logged. Switch off Show in Insights for an occasional one.",
          ]),
        HowTopic(
          id: "night-summary", title: "Night summary",
          items: [
            "What you had before the night's sleep, back to the previous sleep (at most 24 hours), night out or not; supplements only with Affects sleep on. Open it from Recent nights or Today's card.",
            "Your sleep against your normal: your last 60 nights not left out, same device. Then the next day: steps, food (if logged) and your next gym session.",
            "Marked nights: 10 g or more of alcohol in the 12 hours before you fell asleep, any nicotine in the 6 hours before, late caffeine, or an item set to affect sleep, within its hours. They're left out of your normals, so a night out isn't read as training fatigue. A substance late on more than 1 in 4 of your nights is your normal: its nights stay in.",
            "Substances not logged: it says so, and the night is left out.",
            "Why: alcohol before bed raised heart rate and lowered HRV in sleep, more with more (Sagawa 2011).",
          ]),
      ]),
    // Shown only in the demo (HowTheAppWorksSection), last.
    HowArea(
      id: "demo", title: "What's not in the demo",
      intro: "What the demo leaves out, and which of its data is made up.",
      topics: [
        HowTopic(
          id: "left-out", title: "What's left out",
          items: [
            "No account and no server: what you log stays on this phone. The demo is made again each time the app opens, so nothing you log in it lasts.",
            "No Oura ring: the nights, sleep scores and activity are made up. Settings shows Oura as connected, without Sync now and Disconnect.",
            "Apple Health isn't used, so made-up data never reaches it.",
            "Insights finds the patterns the made-up year was built with, so its results show how the analyses work, not findings about anyone.",
          ]),
      ]),
  ]
}
