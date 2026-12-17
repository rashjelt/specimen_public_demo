# How the app works (the full reference)

The app's Insights → How the app works holds a short version of each
topic: at most 5 bullets and 160 words, checked by `scripts/how-text.test.ts`
(the user's request, 2026-11-21). This file is the whole detail behind
it, area by area, in the same order as the app.

## Rules

- **Every input has its topic.** A change to something you log updates
  its short topic in `ios/HealthApp/Views/HowText.swift` and its full
  entry here, in the same change.
- **Short in the app:** an area's intro is one sentence of at most 15
  words; a topic has at most 5 bullets and 160 words, in a fixed order:
  what you log, what the app does with it, what it feeds or doesn't, then
  why. A "Why:" line names one or two studies; the rest is here.
- **One place per explanation.** Not on daily cards, not repeated in two
  topics (link instead).
- **Say what is not used.** If an input is stored or shown but no
  analysis uses it, the topic says so.
- **Plain words, the app's own labels.** Name buttons and lines exactly as
  the screen does.
- The full entries below keep the five parts they were written in (You
  log, The app works out, Where you see it, What it feeds, Good to know)
  or their notes.

## Decided while writing the chains

- **The analyses count doses, not strength** (your call, 2026-11-01): a
  cigarette, pouch, tablet or vape session is one. The strength you type
  is kept for the export.
- **A vape session = 12 puffs**, about what one cigarette takes (your
  rule and number, 2026-12-15): the Vape button and the nicotine edit card
  say so. Vape taps logged before the change (at 30 puffs) still count
  one each.

## How it all fits together

- **Eat → weigh → learn:** Your weight trend against what you eat measures your real maintenance. The calorie goal learns from it every week, so it fits you, not a formula.
- **Move → burn → goal:** Oura's activity is added to the day's goal as it happens. Walk more and you can eat more; the meal suggestion sizes dinner to what's left.
- **Gym → recover → adjust:** Sets, reps and effort give strength trends and hard sets per muscle. HRV against your own normal tells you when to push, and the deload check when to back off.
- **Evening → night → morning:** Last meal, caffeine, alcohol, nicotine and supplements are timed against your sleep. Each night is compared with your own normal, so you see what actually changes your sleep and HRV.

How it thinks:

- Your own baseline over population averages.
- One device per number, never blended.
- Every estimate is explained (in each card and below) and sourced (README).
- Everything you log and everything Oura sends is kept, for later questions.
- No streak guilt: nothing counts what you missed.

## Today

The day at a glance: calories, protein, streaks and last night. How the calorie goal is made: Activity and calories.

### Calories and protein

- The rings fill towards today's goal and your protein target. Past either, a second lap shows how far: red for calories when more than 5 % over, green for protein (a floor to reach, not a limit). Inside each ring: eaten against the goal or target; beside it, what's left to eat, or for protein how far past the target (in green).
- This week Calories: the Monday–Sunday total against the sum of each day's goal (future days without activity).
- Protein g/kg (on Food) uses your trend weight.
- Fibre on Food's week is against NNR 2023's aim for your sex; with intersex, Prefer not to say or no sex set, it shows the women's and the men's aim together. The month shows no aim.
- Food's Micronutrients: an ingredient counts as having them with 4 or more vitamins, minerals or other nutrients on its label (fats and sugars don't count); a supplement always counts, since its label is all it contains.
- Vitamin K2 (menaquinones, e.g. MK-7) is its own line, apart from Vitamin K. EFSA's reference value, which NNR 2023 follows, is for K1 (phylloquinone) only: there wasn't enough evidence on K2 to say how much of it counts. K2 does the same job in the body and stays in the blood longer, but 1 µg of it can't be counted as 1 µg of K1.
- A label line like Methionine + Cysteine is summed over the day from every food: a food whose label has only the parts adds its methionine and cysteine to it, so the line is never smaller than its parts.

### Streaks

- Gym: the goal is the gym frequency in Settings → Gym, 4 sessions a week at first (Monday–Sunday), from 1 to 14. It's kept on this phone, not in backups. The streak counts weeks in a row with at least 2 sessions, so a 2-session week keeps it alive (at a frequency of 1, one session).
- The current week only adds to a streak once it's met, and never breaks it while the week is still going.
- Only sessions logged in Gym count. Workouts from Oura or Apple's Workout app don't count; one logged in the app's Watch app does.
- Food logging: days in a row with at least one meal, or a fasting day (Food → Fasting days); a day marked not logged breaks it. An empty today doesn't break it until the day is over. The food day rolls over at 04:00, so a snack after midnight still counts for the evening before.
- The food-log number pops when it has grown since you last looked; a green line says today is logged. Gym shows a green check once you've trained today, and its pills are this week's sessions against the goal, with the count after them ("1/4").

## Activity and calories

Where the day's activity comes from, how the calorie goal is made, and how gym sessions are counted.

### Calorie goal

- Goal = maintenance today − what your deficit takes off (or + a surplus). Maintenance today = resting, the part learned from your data and today's activity, each with its digestion. Example: 2 000 kcal without activity and a 300 kcal deficit: 2 000 − 333 = 1 670 before you move (goals are rounded to 10); with 1 000 kcal of activity on Oura it's 2 000 + 1 111 − 333 = 2 780.
- Digestion is about 10 % of what you eat, so it's counted on the goal itself. Eating back 1 000 kcal of activity takes about 111 more to digest, so activity counts with its digestion (÷ 0,9). A deficit works the same way: eating less also digests less, so a 300 kcal deficit means eating 333 less than maintenance (a surplus: 333 more for 300). Food → ⋯ → Goal and Insights show digestion inside Resting, with digestion and Activity, with its digestion, as most calorie calculators do; tap Activity on Food → ⋯ → Goal to see its parts, digestion among them.
- Activity is today's active calories as Oura reports them, with three exceptions:
  (1) Gym: counted from your logged sessions (Gym calories, below).
  (2) Ring off: your usual activity for each half hour it was off.
  (3) Night out: activity from 04:00 until the night ended counts for the night's day.
  Non-gym workouts count once they're in Oura: aerobic ones are best recorded on an Apple Watch or similar and imported through Apple Health; walks the ring counts well. Above all, track the same way every time, so the learned part can correct possible inaccuracies in device tracking.
  The goal starts at maintenance without activity, less the deficit, in the morning and rises through the day as the ring syncs.
- Ring and watch calorie estimates can be off by 20 % or more. The learned part corrects a steady over- or under-count over a few weeks, from your weight trend and what you ate.
- How it learns (a Kalman filter): every Sunday it checks the formula against the 4 weeks before, your food log and weight trend, weighing each by how sure it is. A check counts when food is logged on 20 of the 28 days and the weigh-ins are at least 10 days apart; it uses every such check in the last 180 days, older ones counting less. A clean 4 weeks (logged every day, regular weigh-ins) moves it more than a patchy one; once it's sure, only a little; never more than 200 kcal in a week, before its digestion. Once you have a ring, 4 weeks without its data are skipped, since they can't tell activity from the learned part; a day reading 0 activity counts as not worn, and so does a past day the ring was worn under 80 % of (Food → ⋯ → Goal says so on that day). Until the first check counts, Insights and Food → ⋯ → Goal say about how many more weeks of logging it needs. Insights shows how sure it is as ± kcal on the number shown: about a 2 in 3 chance the true value is within it.
- Digestion follows what you eat: a fasting day has almost none, so the learning counts 10 % of what you actually ate each day. Counting 10 % of the burn instead would make every fast look like the formula guessed too high and pull the learned part down on every other day too. A past day in Food → ⋯ → Goal says what it burned with what you ate.
- Insights → Maintenance calories: maintenance with no activity at all (resting and the learned part, each with its digestion), and each day's activity, with its digestion, on top. Its rows and Food → ⋯ → Goal's show the learned part with its digestion: resting 1 800 and +90 learned make 2 100, shown as Resting 2 000 and Learned +100. Calculators multiply resting by an activity factor whose lowest step (sedentary, ×1.2) already counts everyday moving; here the ring counts all of it, so the number without activity is lower than a calculator's sedentary one.
- Set a deficit or surplus in Food → ⋯ → Goal (up to 1 000 kcal either way, 0 = maintain). Until maintenance can be estimated (profile or a device needed), the fixed daily calories are the goal.
- Activity counts for the food day, which runs 04:00–04:00 like Oura's activity day, so a walk after midnight raises the evening's goal.

### Burn estimate and Oura sync

- Maintenance today (Food → ⋯ → Goal) = resting calories for the whole day with their digestion + the part learned from your data + today's activity so far with its digestion, i.e. the goal before the deficit or surplus.
- Resting calories come from your profile (Mifflin–St Jeor). The formula has a female and a male version; for intersex or Prefer not to say it uses the value midway between them, an estimate, since no validated sex-neutral equation exists. Digesting food uses about 10 % of what you eat (5–15 % depending on the diet), which neither the formula nor the ring counts. The learned part is updated weekly from your weight trend and what you ate.
- Oura syncs when you open the app, when you come back to it and every minute while it's open; the numbers update in place when something new arrives. The ring itself sends new data to Oura when the Oura app syncs.
- Activities you add by hand in the Oura app count in Oura's activity calories, so they're not added a second time.
- While the ring is off, Oura counts no activity. Each half hour it was off gets your usual activity for that half hour of the day: the average of that half hour over the last 28 days, from days it was worn the whole half hour, outside Gym sessions (with fewer than 3 such days, the average of all half hours). A finished day Oura sent no activity for (only sleep, or nothing) counts as the ring off the whole day. A Gym session logged while it was off is counted from your log, so its half hours aren't filled. Today counts up to the ring's last sync. A past day worn under 80 % of the 24 h shows the filled activity, but isn't used for learning: its gaps hold only your usual.
- Apple Watch, once Connect Apple Health is tapped in Settings: the workouts it records (any Watch app) and its VO2 max, breathing rate and wrist temperature are saved when the app opens and syncs, the first time from the last 180 days. Nothing counts them: activity comes from Oura and the gym from Gym. Only the Watch's own data is read (Oura and the iPhone write to Apple Health too); a change or deletion there follows here. A Watch workout next to a Gym session shows its time and heart rate, not its calories, which for lifting run about twice the measured.
- Wearable calories and food logs are both rough. The weight trend over weeks is the real answer.

### Gym calories


**You log**

- Log the session in Gym as usual: Start and the last ✓ give the time you lifted (the first ✓ when Start is more than 15 minutes before it), and the sets you log give its calories.
- A workout from an earlier food day opened to correct it keeps its time: Done keeps its end, a new ✓ gets no time and no rest timer runs. ✓ and Done times on a later food day than the workout's start are left out, which also fixes workouts corrected before 24 November 2026.
- A workout of today that has already ended (Done, Finish on the Watch, or added without ✓ times) keeps its end when it's opened again and left with Done; before 8 December 2026 it took the time of that Done.

**The app works out**

- A Watch workout reaches the app through Oura as one flat stretch of minutes at the same rate. The app doesn't see what kind of workout it was, only when it ran.
- A stretch with at least half its minutes inside a logged Gym session is taken as the gym workout and taken out of the day whole; it is never counted at the Watch's rate. The session runs to Done or the last ✓, whichever is later, and from where the time you lifted starts; a workout started on the app's Watch app runs from Start, since the Watch records from Start, so a warm-up of more than 15 minutes is inside too. A stretch mostly outside your sessions (a run before or after the gym, a run on another day) stays as Oura counted it.
- The session is counted from your body weight and your sets instead. Each set you log counts: a leg set (quads, hamstrings or glutes first) 0.17 kcal per kg of your weight, any other set 0.085, a warm-up 0.6 of a set; at most 6 MET for the session's length. With no sets logged, 3.5 MET. A set's muscle is its exercise's first muscle; an older exercise saved as Legs counts by its name (a squat is quads, a calf raise calves). The weight is your trend on that day; before your first weigh-in, your first one, as for resting calories; with no weigh-in at all the session isn't counted.
- Minutes of the stretch outside the time you lifted (a walk there or back, a long warm-up, the minutes after the last set) count like your usual minutes that day. Without a Watch workout, the estimate replaces what the ring counted in the session, if it's more.

**Where you see it**

- Gym → Recent sessions: each session's minutes (the time you lifted) and the kcal counted for it, or the minutes alone when it isn't counted, as for a session under 5 minutes.
- Food → ⋯ → Goal: open the Activity row to see what the day's activity is made of, from Oura's count to the gym sessions counted from your sets. Tap Calories on a past day in Food for that day's. Nothing extra on Today.

**What it feeds**

- The day's activity everywhere: the calorie goal, the burn estimate, the learned maintenance, Insights and the export. Oura's own numbers stay saved unchanged.
- Watch workouts you don't log in Gym (runs, other sports) stay as Oura has them.

**Good to know**

- Why: a 2026 study measured lifting from breathing gas at 141 kcal while the Apple Watch said 299 (Lee et al.). The Watch counts calories from heart rate, which stays up between sets while the body burns little.
- Limit: a run recorded inside a logged session (a treadmill run between lifts) would be taken as gym. Oura's workout permission names each workout's type; once it's granted the app can tell runs apart for sure.
- A workout added by hand in the Oura app looks the same as an imported one.
- Days before 2.11.2026, when this was added, keep Oura's numbers.
- Your weight trend keeps it honest: if sessions cost more than estimated, the learned part moves maintenance up.

## Food

Ingredients, meals and what you ate, and what the app makes of them. Amounts are saved as typed, every decimal kept (12.34 g, a supplement's 1.436 g). An edit shows them to two decimals, trailing zeros dropped (1.436 shows 1.44; a value under 0.005 shows two significant digits, 0.00125 as 0.0013); a field left as it shows keeps the saved number, one you change saves what you typed.

### Meal times

- A meal logged for today gets the next :00 or :30 (you usually log before eating): 18:10 → 18:30. Change it before saving with − and +.
- Never later than 03:30: the food day runs until 04:00, so a meal at midnight still counts for today. Meals logged for a past day have no time.
- Meals under Food → Meals are listed by when they were eaten, latest first, with the time on the right. Tap one to change its time (− and + in 30 min steps, within its food day) or to give a past day's meal a time.

### Suggest a meal

- Fills what's left of today: calories up to your goal by bedtime, never over, and protein up to your target (up to 20 g over is fine). Carbs and fat don't matter.
- Goal by bedtime = today's goal + the activity you usually still do from where Oura's data ends until your usual bedtime, with its digestion. It's the average of your usual evenings over the last 60 days, from Oura's minute-by-minute data; late in the evening there's little left.
- Party nights don't count: an evening with unusually high activity or a late bedtime (above the usual range of your last 60 evenings) is left out of the average, your usual bedtime and the accuracy.
- Suggestions are your saved meals with as few amounts changed as possible (each ingredient 0.5–2× its recipe amount), sometimes with a protein-rich ingredient you use added, or a single ingredient for a small gap. Accept logs it; Decline offers a new one or Cancel. A declined meal ranks lower for 14 days.
- Accuracy: every past evening is predicted from the days before it and compared with what Oura recorded until you went to bed, and each accepted suggestion is checked against Oura's final count the next day. If the misses lean one way, the estimate corrects itself, slowly while few evenings are checked.
- The check compares with Oura, not your true burn; the part learned from your weight trend handles Oura's own error.

### An ingredient's name and brand


**You log**

- Food → an ingredient (+ New ingredient, or Edit): Name and Brand. The name is needed, the brand is optional. Names are in English by default; any name can be typed in any language.
- A barcode fills the empty fields from Open Food Facts: the product's English name, else its name as the product has it (in its own language), and the first of its brands. A pick from the food tables fills an empty name with the food's English name.

**The app works out**

- No two ingredients with the same name and the same brand (or both without one); case and extra spaces don't count.

**Where you see it**

- The add list, the search when building a meal and Library's ingredients: the name, with the brand under it in small grey text.
- A meal being built, a logged meal, the Delete question, a mix and Suggest a meal: the name with the brand in parentheses, Fat-free yoghurt (Valio). So do the micronutrients' sources.
- Search finds the name and the brand.
- The food tables show their English names; a Finnish name still finds a Fineli food.
- Food → ⋯ → Export → Raw data (JSON): each logged ingredient's name, and its brand when it has one.

**What it feeds**

- No analysis uses a name.

**Good to know**

- A logged ingredient keeps the name and brand it was logged with; an edit renames past logs only when it updates them, as with the other values.
- Finnish names entered as a second name on 2026-11-16 were replaced by the English name when names became English only; a name with no English one stayed as it was.

### An ingredient's micronutrients


**You log**

- Food → an ingredient (+ New ingredient, or Edit): Add missing micronutrients from a database, scan the barcode, or open Paste a label to add one nutrient at a time or paste the label's lines. That part opens only when tapped, or when a review fill puts lines in the paste box.
- Scan a barcode: the button beside Search ingredients in a meal, or the Barcode row in the ingredient's form. Your own ingredient with that barcode is found first, on the phone, also offline: in a meal it is added, in the form a pop-up says Already in your ingredients (or on Substances) and its name, and the code isn't kept. A deleted ingredient's code asks Already in Deleted ingredients, with Restore (in a meal, Restore also adds it). Otherwise the product is fetched once from Open Food Facts (its name, values per 100 g or 100 ml, ingredient list and categories), starting the moment the code is read, and the form opens filled in. A tick when a code is read. The barcode is saved with the ingredient, also when Open Food Facts has nothing, so the next scan finds it.
- A fetched product's label values (kcal, fat, saturated fat, carbs, sugars, fibre, protein, salt as sodium) go into the form's empty fields, and its vitamins and minerals into the list, each with Open Food Facts as its source; a product given per 100 ml sets a new ingredient to ml unless you set g or ml yourself. A grey line under the Barcode row says what went in (From Open Food Facts: kcal, fat, …) and which of kcal, protein and carbs are still missing. With Settings → Food, Review barcode values before adding on (off at first), all of them go to the paste box instead, one line each with Open Food Facts after it, to keep or delete.
- Another scan, or the cross on the Barcode row, takes back what the last scan put in the form (the name and brand, values, ml, the paste box's lines) where it is still as the scan left it; what you typed or changed stays. On an ingredient saved before, the cross removes only the number.
- Add missing micronutrients from a database (the food tables): only values the form lacks are added, nothing is replaced (the line at the top of the sheet says so). Search by Finnish or English name. Profiles come first: foods prepared for the app, each a Fineli food with its linked Matvaretabellen and USDA foods. Then one list from Fineli, Matvaretabellen and USDA, each row ending with its table: the foods with more of the typed words first, then those whose kcal, fat, carbs and protein agree with the form's (within 10 % or 2 g, 20 kcal, as the label warning; their row ends with close to the label), then the better name match, then Fineli, Matvaretabellen, USDA, then the closest values. A Finnish name finds only Fineli foods. A Fineli pick with links picks them too, shown in Fill gaps from Matvaretabellen and Fill gaps from USDA, where you can change them; a Matvaretabellen or USDA food picked from the list shows there too.
- Each pick fills the list at once. With Settings → Food, Review food table values before adding on (off at first), the values go to the paste box instead, one line each with its source (Iron 4.1 mg, Fineli). Add pasted lines adds them: a line left as it was keeps its source, an edited one is entered.
- Mix of several foods (at the top of the food tables search): the product's ingredients in the label's order, each a food from Fineli, Matvaretabellen or USDA (+ Add ingredient searches all three in one list, by name only; hold a row and drag it into order; the cross removes one). Each row's g per 100 g is worked out from the form's label values; a typed number is kept and the rest worked out again. Use fills the list like a pick. After a scan, the mix starts from the product's ingredient list (From the barcode: and the count, under Mix of several foods), a printed percentage as a typed number, and Not matched: names the ingredients no table food stands for. A product of one food has it first in the search, under Suggested, not picked.
- A mix is saved with the ingredient: each food, its table and its grams as confirmed, so Edit reopens it with its ingredients.
- Each value is saved as typed, pasted or published by its table, with where it came from. A field shows each value to two decimals (0.6452 shows 0.65), a fill's or a fetch's too; left as it shows, saving keeps the number (0.6452) and where it came from.

**The app works out**

- Only nutrients the form has no value for are filled: Fineli first, Matvaretabellen for what Fineli lacks, USDA for what both lack. Never selenium, iodine or vitamin D from USDA when Fineli has a value.
- A profile can take one nutrient from another linked table first, with its reason (the four-grain flakes' iodine from Matvaretabellen). Its estimates from studies come last, only for a nutrient none of its tables has.
- Linked foods are the same food in the same state (raw, cooked, dry, as sold), with kcal, fat, carbs and protein within 10 % or 2 g (20 kcal) of Fineli's. A pair outside that isn't linked.
- A pick fills the empty kcal, fat, carbs, fibre and protein fields from Fineli, never a typed one.
- Left out of the list: zeros; kcal, fat, carbs, fibre and protein; the Of which fields; and lines such as water, salt, niacin equivalents, alcohol, sugar alcohols and DPA. Niacin (B3) is preformed niacin. USDA's enriched flour, bread, pasta and cereals aren't in the search.
- Another pick in a table replaces that table's values, never a value typed or pasted.
- Differs from the label: under a picked food whose kcal, fat, carbs or protein differs from the form's by more than 10 % and by more than 2 g (20 kcal). It only informs: the form's values stay.
- Check: when two picked tables differ by more than 2× on a nutrient above about 5 % of the daily need in 100 g (NNR for your sex and age in Settings → Profile; thiamin and niacin by your calorie target), Fineli against Matvaretabellen first. Selenium, iodine and vitamin D aren't compared between Fineli and USDA (Finnish fertiliser and fortification). A nutrient without an NNR value isn't checked.
- A fetched product's values are read by the same reader as pasted lines: salt is sodium (1 g salt is 400 mg), kJ is kcal when kcal is missing, grams turn into mg or µg. Each value is kept to 4 significant digits without changing its whole number (8.19999980926514 is 8.2, 0.645161290322581 is 0.6452): those digits come from Open Food Facts' own division and number storage, not from the pack. A field or nutrient with a value of its own is never replaced; a value Open Food Facts gives as 0 is left out.
- Energy doesn't add up (orange, under the Barcode row, while the form holds a scan): the form's kcal differs from 9 × fat + 4 × carbs + 4 × protein + 2 × fibre (polyols 2.4 within the carbs, the EU's factors) by more than 10 % and more than 20 kcal. Not for a product with alcohol. It only informs and goes once the numbers agree.
- A UPC-E code (8 digits on small packs) is turned into the 13 digits of the full code it stands for, as the scanner reads a full UPC-A, so Open Food Facts finds it.
- An ingredient on the product's list stands for one table food from a list prepared for the app (Fineli first, then Matvaretabellen, then USDA), never by a guess from its name. Additives, flavourings, vitamins and water are left out; salt is iodised only when the list says jodioitu suola.
- A mix's grams: the weights that fit the form's kcal, fat, carbs and protein best, and its saturated fat, sugars, fibre and salt where the form has them, each within the EU label tolerance's scale. Each ingredient weighs no more than the one before it on the label and none less than zero; the sum may pass 100 g (water lost in baking). With fewer label values than ingredients, many weights fit equally well and the order narrows them.
- A mix fills each ingredient by the same rules as one pick (its linked foods, its profile), scaled by its grams and added up. A nutrient is filled only when the ingredients with a value for it make up at least 90 % of the mix's weight; its source names the tables (Fineli and USDA). Empty kcal, fat, carbs, fibre and protein fields take the mix's sums from Fineli, under the same 90 % rule.
- Sum: the grams of ingredients in 100 g of product. Differs from the label: the mix's kcal, fat, carbs or protein against the form's, by the rule above.

**Where you see it**

- The ingredient's form: each value with its source in grey (Iron 4.1 mg, Fineli; Fineli and USDA for a mix's value from both; entered for one typed or pasted; estimate for one from a study, in its own group Estimates from studies at the end; Open Food Facts for one kept from a barcode; nothing on values saved before 13 November 2026; Settings → Food, Show each value's source off hides it), the Check: line under the list, the warning under the picked food.
- Food → ⋯ → Export → Raw data (JSON): each logged ingredient's values with their source.
- Apple Health, once Connect Apple Health is tapped in Settings: each logged meal at its meal time (else when it was logged, or 12:00 of its day when logged on a later day) with its kcal, protein, carbs, fat, fibre and every nutrient Apple Health has a type for, added up from the amounts as logged, never rounded. Not written, having no type there: trans fat, starch, salt (its sodium is), fluoride, omega-3 and nutrients outside the app's list. Substances' caffeine and supplements go too. A change or a deletion follows there; logs from before connecting are sent once. Nothing is read back.

**What it feeds**

- Every total the ingredient is in: Food's Micronutrients and Insights' Micronutrient intake. With 4 or more vitamins, minerals or other nutrients it counts as having its micronutrients.
- No analysis uses the source; it says where a number came from.

**Good to know**

- A table food is a generic food. A rough estimate, not measured: about 10 to 30 % off for minerals on a basic food, often 1.5 to 2× off for a branded or mixed product. The label's own lines win.
- An estimate from a study is rougher still: measured on other samples, often in another country. Each profile file names its study.
- A mix's grams are an estimate too: label values are rounded, and ingredients with alike values (flour and oats) can trade grams with little change on the label. A percentage printed on the pack, typed in, pins that ingredient.
- Open Food Facts is typed in by its users, so a product's values may differ from its pack; some vitamins and minerals there were never on the label, which is why each shows Open Food Facts as its source. The fetch needs the network. Product data: Open Food Facts (Open Database License).
- The tables are in the app, so the search works offline. Nutrient data: THL Fineli (CC BY 4.0), Matvaretabellen (Mattilsynet, CC BY 4.0), USDA FoodData Central.
- Insights' Micronutrient intake against NNR (2023): a clear gap is under 80 % of the target, when at least 80 % of the calories eaten came from foods whose values list the nutrient; 80–99 % shows in grey. With less, the row says not enough data and its amount is a lower bound: a missing value is unknown, not zero, since EU labels needn't list vitamins and minerals. The food tables list a real 0, so filling foods from them gives a row enough data.
- Sodium has a limit, not a target, and the limit is WHO's and EFSA's, lower than NNR's.
- Fluoride isn't compared on Insights: most of it comes from drinking water and tea, which the app doesn't log, and labels rarely list it. Toothpaste works on the teeth; it isn't intake.

### Fasting days


**You log**

- The morning after a food day with 50 kcal or less and no meal, Today asks: Fasted or Not logged. Black coffee, a supplement or nothing at all can be a fast.
- Food → that day: the Fasting day switch under the totals, for any day with 50 kcal or less and no meal, to set or change the answer.
- After Not logged, Today asks: Substances too? Not logged either marks the day not logged for substances (the night after is unknown); They're complete saves nothing more. The food answer stays the soft one: a meal logged later counts the day again.
- Mark a day not logged, from Food's or Substances' ⋯: one day or from–to, any day from your first log to 30 days ahead, for food, substances or both. A food mark replaces the day's Fasted answer and the Fasting day switch gives way to a Not logged row with Undo; Substances shows Not logged today with Undo. Logging on a marked day asks first: Count the day again or Keep it not logged; the log is saved as entered either way.

**The app works out**

- A fasting day is a logged day with the calories it has, 0 included.
- Not logged, or no answer: the day stays unknown, like any day without a meal, so a forgotten log never reads as a 0 kcal day.
- A day marked not logged for food counts nowhere, meals on it or not: not in Food's week and month, the streak, Monday's review, maintenance, Micronutrient intake, protein per meal, last meal → bed, the night summary's next-day food or the export's averages. Its entries stay and show on Food.
- A day marked not logged for substances: the night after is unknown, never a clean night. It gets no late mark and no low-HRV flag, leaves your normals like a marked night, and is left out of Substances and sleep, Supplements and sleep, the caffeine half-life and Last meal → bed. Substances' own numbers (caffeine left, today's lines) and the supplement lists are unchanged.

**Where you see it**

- Today: the question, once per day; the food-log streak counts a fasting day.
- Food: the day's switch, and the week and month averages, which include the day's calories. Food → ⋯ → Goal for that day: what it burned with what you ate.
- Export: food_day_marks lists each answer.

**What it feeds**

- The learned maintenance and Insights' measured maintenance: a fasting day counts with its real calories and almost no digestion (10 % of what was eaten), so fasts don't pull the learned part down.
- Week and month averages, logged-day counts and the last week review.
- Meal times, protein per meal and meal suggestions don't change: a fasting day has no meals.

**Good to know**

- Log something with a meal later and the day is logged as usual; the answer no longer matters.
- Saved on the phone at once, online or not.

## Gym

Sessions, sets and how much work each muscle gets.

### Hard sets per muscle

- Hard sets per muscle: a working set counts 1 for each muscle it trains fully and a share (¼, ½ or ¾) for each it works indirectly, ½ unless growth studies point elsewhere. A bench press is 1 for chest and ½ for triceps and front delts; every lat pulldown and pull-up grip ¾ for biceps (a wide overhand pulldown grew the arm flexors about as much as curls, Gentil 2015); a back squat ¾ for glutes (Kubo 2019, Plotkin 2023); holding the bar on pulls, rows, deadlifts and shrugs ¼ for forearms (a judgement, no study); curls ½ for forearms. Abs come from crunches, leg raises and rollouts; no other exercise counts for them. Shares are counted exactly and shown to one decimal (11.75 sets shows as 11.8).
- Week counts today's food day and the 6 before it (a food day runs from 04:00 to 04:00), so the numbers change only when the day turns or you log a workout, not hour by hour. Month is the last 30 food days as a weekly average: the sets × 7/30. The grey number before a muscle's sets is how many of them trained it directly.
- The muscles and their shares come from the exercise name; change them per exercise on the exercise's page (Gym → Your exercises, then the exercise) or in a template's editor: tap the exercise's muscles (Muscles trained at 1 set each, the first picked being the main one, and Muscles partly trained at ¾, ½ or ¼ set each). The shares are estimates: if it works a muscle more or less for you, use your own judgement and change its share (1, ¾, ½ or ¼). A share you change is kept with the exercise; untouched ones follow the built-in list.
- Aim for at least 10 sets per muscle a week; above 20 still helps, with diminishing returns.
- Insights → Gym → Training volume sorts the muscles by the last 30 days' weekly average: under 10, 10–20 and over 20 hard sets a week. Over 20 isn't called overtrained: in the studies muscles still grew more there, by less per set, and no set count is known to overtrain a muscle; too much shows as falling strength or HRV, which the Deload check (under the same Gym title) watches.
- During a workout, the chart button at the top shows Hard sets per muscle with this workout's sets in it.
- In a workout, each set shows grey numbers: last time's kg and reps for that set; a set last time didn't have (the exercise's first time, or past last time's count) shows the set above in this workout, its numbers as typed, else its own grey ones. ✓ fills an empty set from them, with last time's RIR for that set (reps in reserve; 2 when last time had none); type over any of them. Warm-ups get no grey numbers and no RIR. A weight is saved as typed: 22.555 kg stays 22.555 through every later save, while its box shows it to two decimals (22.56), as its grey number does; a box left as it shows keeps the saved weight, and ✓ fills last time's weight in full behind its two decimals. The Watch does the same.
- Each change in a workout is saved at once. A number the phone can't save (a weight over 2 000 kg, more than 1 000 reps, RIR above 5) shows red, with a line under the exercise's sets such as "Set 3 isn't saved: RIR must be between 0 and 5."; that set keeps what was saved before (a new set isn't saved) and the rest of the workout saves. Done or ‹ Gym then asks first, "A set isn't saved": Leave without it (the set goes, with what was saved of it) or Cancel. After a save that failed they ask the same, "The last change isn't saved".
- × on a set removes it. On an exercise's only set it asks first, "Delete Bicep Curl" (the name without its brackets), with "1 logged set is deleted too." under it when that set was logged: Delete from workout, or Delete from template too when the exercise is on the workout's template. The × at the top closes the question and keeps the exercise. Changing an exercise (tap its name) has the same words: Delete from workout, and Delete from template too whenever the workout has a template.
- Strength estimates use reps + RIR; a working set without RIR counts as 2 in reserve. With Show RIR off (Settings, Gym) the RIR column is hidden and every working set counts as 2.
- Templates: tap a name at the top of Gym to choose one (Gym opens on the one used last); the + after the names makes one. A workout follows the template it started from, so "and update template" changes that one. Start empty workout has none; Done on it offers to save it as a template. Deleting a template keeps the exercises and sets of the workouts done from it.
- Templates: tap a name at the top of Gym to choose one (Gym opens on the one used last); the + after the names makes one. A workout follows the template it started from, so "and update template" changes that one. Start empty workout has none; Done on it offers to save it as a template. Deleting a template keeps the exercises and sets of the workouts done from it. Archive template (in its editor) takes it off the names at the top and Gym never opens on it; Archived templates, under Hard sets per muscle, lists them with Restore. Its workouts keep its name.
- In a template's editor every change saves at once: the sets (− +), the muscles and Remove. Reorder at the top shows only the exercises: hold one and drag it, and each move saves; Done brings the rest back. Each exercise on a template also keeps a rep range (8–12 when added in Specimen); the editor no longer shows it, and it stays as it was.
- Reorder at the top of a workout: drag the exercises into a new order; Done keeps it for this workout. When the workout follows a template whose order would change, it asks: Change template, or Only this workout.
- An exercise from the built-in list becomes one of your own, named with its equipment (Bicep Curl (Dumbbell)), with its muscles set. An exercise's page, under its history, changes its equipment and Muscles trained, each saved at once (new equipment renames it, e.g. (Dumbbell) to (Cable)), and has Delete exercise while it has no logged sets.

## Body

Weigh-ins and the trend behind them, and blood pressure.

### Trend weight

- Log weight saves the weight as typed (comma or dot, every decimal kept: 80.456 stays 80.456; its edit sheet shows 80.46 and keeps 80.456 unless you change it), for today or an earlier day picked under it. The button is always ready. With nothing typed it logs the grey number in the field, your last weigh-in as shown (80.64 shows and logs as 80.6), as today's weigh-in, when today is picked, also when today already has one; the bar at the bottom offers Undo for 15 seconds, which deletes it again. With nothing typed otherwise (an earlier day picked, no weigh-in yet), the tap puts the cursor in the field. A tap outside the field, or Done above the keypad, closes the keypad; on the Blood pressure screen, Done in the bar above the keypad. Anything typed that isn't a weight from 0 to 500 kg shows "Weight must be between 0 and 500 kg", keeps what you typed and logs nothing.
- A smoothed average of your daily weigh-ins (10 % smoothing), so water and food swings don't hide the real direction.
- The 7-day change is the trend now minus the trend a week ago.

### Blood pressure


**You log**

- Switch on Track blood pressure in Settings → Body; the Blood pressure row at the bottom of Body opens its screen, where you log. Systolic and diastolic in whole mmHg, a pulse if you like, when you measured (now unless you change it) and a note on the situation, e.g. fasted, no stimulants. Your last notes are there to tap, so the same situation is written the same way.
- Saved exactly as typed. A decimal, a systolic outside 50–300, a diastolic outside 30–200, a pulse outside 20–250 bpm or a systolic not above the diastolic is refused, not changed.

**The app works out**

- The average of every reading in the last 30 days, 90 days and year (a longer one only when it holds more readings), with the morning (04–12) and evening (from 17) readings apart. Home readings come in series, not every day, so the averages span weeks.

**Where you see it**

- Body: the latest reading as the Blood pressure row's value. Its screen: the latest reading with its pulse, time and note, the averages, a chart of systolic, diastolic and pulse (1M, 3M, 1Y, All) and the last ten readings (tap to change, swipe to delete).
- Food → ⋯ → Export → Raw data (JSON): every reading with its note.
- Apple Health, once Connect Apple Health is tapped in Settings: each reading as blood pressure at its time, the pulse as heart rate at the same moment. A change or a deletion follows there; readings from before connecting are sent once. Nothing is read back.

**What it feeds**

- Nothing else yet: no category or diagnosis, and no analysis uses it.

**Good to know**

- How to measure (on Body), from a home protocol based on the European Society of Hypertension's (Sharman 2016): sit for 5 minutes first, back supported, feet flat, the cuff on a bare upper arm at heart level; before food and medication, at least 30 minutes after caffeine or smoking, bladder empty, no talking. 2 readings 1 minute apart, morning and evening; for a check, 7 days in a row (at least 5), the first day left out.
- Switched off, it's hidden; the readings stay saved.

## Sleep and recovery

Sleep, HRV and readiness from Oura.

### Sources and HRV

- Sleep, HRV, readiness and daily activity come from Oura.
- HRV is compared with your normal: your own 14-day average from the same device, not population norms. Nights after alcohol, nicotine or other substance that affects sleep are left out of that average (see Night summary).
- Sleep regularity on Insights: how much the time you fall asleep (Oura's bedtime start plus the time it took to fall asleep) and your wake time vary from night to night (the standard deviation over the last 14 nights), in minutes. Nights falling asleep or waking more than 3 h off your usual time are late nights: while they're 1 in 4 or fewer they're left out and listed, otherwise they count. The chart shows each night's time in bed. The Sleep Regularity Index used in studies (Windred 2024) needs sleep and wake through the whole night, so the app doesn't show a rough version of it.

### Last meal and sleep


**You log**

- Nothing extra: the meals you log on Food with their time, and the night's sleep from Oura. Drinks, energy drinks and supplements aren't meals, so they don't move the last meal.

**The app works out**

- For each night, the time from the food day's last timed meal to going to bed. Under 3 hours is a late last meal, 3 hours or more an early one.
- Each night's sleep against your own normal, as in Substances and sleep: HRV in %, heart rate, deep and REM sleep, the time to fall asleep and efficiency.
- Nights out and nights with alcohol (10 g or more) or nicotine are left out, because late meals often come with them; How it's worked out says how many.
- Fewer than 5 late or 5 early nights: each late night against the early nights in the period on which you went to bed within 2 hours of the same time. You see the average difference, the range and how many nights.
- From 5 and 5 on: the same Bayesian regression as Substances and sleep, sleep number = hours from the last meal to bed + caffeine left (per 100 mg) + bedtime, starting from 'no effect'. The answer is per hour between the last meal and bed, with its 95 % range.
- Protein target met: of the logged days with a timed last meal and a night after it, how many reached your daily protein target, for days with the last meal 3 h or more before bed and for days with it later. Not shown without a protein target.

**Where you see it**

- Insights: Eating before bed, with the result, the chart and the protein line. It uses the same period as Substances and sleep.
- Today: Last meal → bed on the Last night card.

**What it feeds**

- Nothing else: it's shown only. The 3 h line doesn't change your goals, the meal suggestion or any other number.

**Good to know**

- Why 3 hours: eating within 3 hours of bed went with more night awakenings in 793 students (Chung 2020); within 1 hour, about twice the odds of a long time awake in a US time-use survey (Iao 2021); a 22:00 dinner against an 18:00 one gave higher night glucose and cortisol and less fat burned, with sleep stages unchanged, in 20 people (Gu 2020); and stopping 3 hours before bed for 7.5 weeks lowered night heart rate by about 5 % in 39 adults (Northwestern 2026). Not every study agrees: rugby players slept better after a late dinner.
- It shows what tends to happen on your nights with a late last meal, not that the meal caused it: late meals also come with late nights, stress and travel. Bedtime and caffeine are taken into account, nothing else.
- What studies don't show: that stopping eating before bed raises the growth hormone pulse in deep sleep, or that it helps your skin. No study found that a normal evening meal blunts growth hormone, and the fasting and skin studies are small and mixed, so the app says nothing about either.

## Substances

What happens to each thing you log on the Substances tab.

### Caffeine


**You log**

- Tap Coffee, or another calorie-free caffeine, on the Substances tab: each tap logs one serving (Coffee is one AeroPress, 115 mg). For Caffeine (mg) you type the mg instead. A tap counts 30 minutes later, because you tap first and drink after. To fix a time, tap the log in the Taken today list.
- Caffeine with calories (an energy drink, a cola) is a food with its own button in the Caffeine section, like every caffeine item: it counts in your food too, and its caffeine comes from the label.
- You set how many mg one serving has in its edit card (Substances → Library → Edit).
- Label values pasted into an edit card are kept as pasted (Sugars 4.125 g, not 4.13). The card shows each value to two decimals (4.13), its label lines too; a field or line left as it shows keeps the saved value: caffeine with calories' fields and a calorie-free drink's vitamins alike.

**The app works out**

- How much you've had today (tonight, during a night out).
- How much is still in your body: each dose halves every half-life. That is 4 hours (the average) until your nights show your own, or what you pick in Settings → Substances → Caffeine half-life (from your nights, always 4 hours, or your own number).
- When it's mostly cleared: the time when less is left than the caffeine-free limit (Settings → Substances → What counts as a caffeine-free night?; Normal estimate: under 50 mg).

**Where you see it**

- Substances: the Caffeine line, e.g. "Today 115 mg, mostly cleared by 23:18"; under 10 mg it says "None today". Settings → Substances → Show Caffeine hides the section (past logs stay saved).
- Night summary: how much you had that day and night, how much was left when you fell asleep, and a big dose close to sleep (e.g. "Late: 400 mg 12 h before sleep, a big dose").
- Last week review: mg a day, counting only the days you had any.
- Export: every log with its mg, and each night's caffeine.

**What it feeds**

- Substances and sleep (Insights): the caffeine left when you fell asleep (per 100 mg) is one of the things the analysis weighs. Settings → Substances → What counts as a caffeine-free night? sets which nights count as late caffeine and which as clean (Normal estimate: 75 mg or more left at sleep onset is late, under 50 mg is clean). A night with a big dose close to sleep (below) is a late-caffeine night too, never a clean one.
- Your caffeine half-life (Insights) is fitted from your nights, and the app then uses it everywhere: the Substances line, the night summary, the analyses and the export. Settings → Substances → Caffeine half-life can use the 4-hour average or your own number instead.
- Supplements and sleep (Insights): caffeine still in your body is taken into account.
- With your late-caffeine level or more left at sleep onset (the same setting, What counts as a caffeine-free night?), or with a big dose close to sleep, at least 217.5 mg within 13.2 hours of falling asleep or 107 mg within 8.8 hours (all the caffeine logged at the same time is one dose), the night is marked as a stimulant taken late: Today's card says so the next morning and the night leaves your normals (see Night summary), unless late caffeine is your pattern. Substances and sleep and Supplements and sleep never leave a night out for caffeine.

**Good to know**

- Why the big doses: a meta-analysis found that to keep total sleep, a coffee (107 mg) should be had at least 8.8 hours before bed and a pre-workout serving (217.5 mg) at least 13.2 hours (Gardiner 2023). Such a dose leaves little at sleep onset (107 mg 8.8 hours before leaves about 23 mg at a 4-hour half-life), so the mg left alone would miss it; the big-dose rule marks it at every level. The hours count to falling asleep, as every caffeine sum does; the study counted them to bedtime.
- Half-lives differ between people (2–8 hours): smokers clear caffeine faster, and some medicines and the pill slow it down. The fit needs 40 nights with caffeine at different times of day; until then it uses 4 hours.
- A sugar-free energy drink (under 4 kcal per 100 ml) is calorie-free caffeine, not a food. Paste the vitamins from its label into its edit card and they count in Food's micronutrients.

### Nicotine


**You log**

- Tap Cigarette, Pouch, Vape or Tablet on the Substances tab: each tap logs one, at that moment. To fix a time, tap the log in the Taken today list.
- A vape session is 12 puffs, about what one cigarette takes, so tap Vape once per 12 puffs.
- Strength is optional, in the product's edit card (Substances → Library → Edit): mg per pouch, cigarette or tablet, or mg/ml or % for a vape liquid.

**The app works out**

- How many of each you had: "9 cigarettes + 8 vape sessions".
- When you had the last one, and how long before you fell asleep.
- A total in mg, but only when every product you logged has its mg per unit. A vape's mg/ml or % doesn't tell how much nicotine a puff gives, so a night with vaping has no mg total.

**Where you see it**

- Substances: the Nicotine line, e.g. "9 cigarettes + 8 vape sessions, last 06:49". Settings → Substances → Show Nicotine hides the section (past logs stay saved).
- Night summary: how many, mg when known, the last one and how long before sleep. The card under Today's Last night links to it.
- Last week review: how many of each (e.g. 12 pouches + 8 cigarettes), and on how many days.
- Export: each log with its strength and mg (empty when unknown), and each night's count and mg.

**What it feeds**

- Every analysis counts doses, not strength: one cigarette, one pouch, one tablet or one vape session is one.
- Any nicotine in the 6 hours before you fell asleep marks the night (so does alcohol, late caffeine, or an item set to affect sleep). Each nicotine product's edit card in Library has Late within: its own hours, saved as typed (more than 0, at most 24); empty keeps 6, which also holds for a log whose product was deleted. A marked night is left out of your HRV normal, the readiness note, the deload check, Today's HRV comparison and the usual evenings behind the meal suggestion. If nicotine was late on more than 1 in 4 of your last 60 recorded nights, that's your normal and those nights stay in.
- Substances and sleep (Insights): the count is the nicotine input; one or more makes a night with nicotine.
- Supplements and sleep (Insights): nights with nicotine are left out.
- The strength you type isn't used in any analysis for now: it's kept for the export, and shown as mg where it adds up.

**Good to know**

- Why 12 puffs: smokers take 11–15 puffs per cigarette (a lab study, Higgins 2016), so a session is about the puffs of one cigarette. By nicotine it is less: in experienced vapers, 10 puffs gave about a quarter to a third of a cigarette's blood nicotine (Farsalinos 2014). How much nicotine a puff gives depends on the liquid and the device. Vape taps logged before the change, at 30 puffs a session, still count one each.
- Why track it: nicotine makes it take longer to fall asleep and makes sleep lighter (Jaehne 2009).
- Logged one by mistake? Undo right after, or delete it in the Taken today list.

### Alcohol


**You log**

- Drinks are foods with an ABV. During a night out, each tap on Substances logs one serving at that moment.
- At other times, Settings → Substances → Show Alcohol decides: on, an Alcohol section on the Substances tab (each tap logs one serving now, and drinks leave Food's add list); off, log a drink in Food like any food. Either way a drink counts in Food's calories.
- You set a drink's serving size (ml), ABV and kcal in its edit card (Substances → Library), each saved as typed (333.33 ml stays 333.33). Leave kcal empty and the app works it out (to 0.1 kcal).

**The app works out**

- Grams of alcohol = ml × ABV × 0.789 (the density of alcohol). A drink logged in grams counts 1 g as 1 ml (beer and wine within 1–2 %, spirits about 5 % low). A Finnish standard drink is 12 g.
- Drinks = the amount ÷ the drink's serving size when you logged it: 300 ml of a 150 ml wine is 2 drinks, 200 ml is 1.3. A drink without a serving size counts 1 per log; a mixer (0 %) counts none. Changing a serving size later doesn't recount past logs.
- Calories from the label, or 7 kcal per gram of alcohol plus the carbs.
- For each night: drinks, grams, standard drinks, average strength, how much was spirits, first to last drink, pace, a rough blood alcohol (BAC) when you fell asleep, and the alcohol during sleep: the estimated blood alcohol's area over the first 6 hours of sleep (‰ × hours; 1 ‰ for an hour, or 0.5 ‰ for two) and the hours at 0.05 ‰ or more. Both need your biological sex assigned at birth and a weigh-in, and use your height when it's set; before your first weigh-in they use your first one.

**Where you see it**

- Substances, during a night out: the Alcohol line and how long ago your last drink was.
- Food: drinks count in the day's calories, with the alcohol part on its own line.
- Night summary. The card under Today's Last night the next morning: how many drinks, and how long before sleep the last one was to the nearest half hour, with View night out for the rest (View night summary when the night had no night out).
- Last week review: standard drinks. Export: every drink and each night's numbers.

**What it feeds**

- Your calories and goal: drinks count. They aren't meals, so they don't change meal times, meal → bed, protein per meal or suggestions, and a day with only drinks counts as not logged.
- 10 g or more in the 12 hours before you fell asleep marks the night: it's left out of your HRV normal, the readiness note, the deload check and the meal suggestion's usual evenings.
- Substances and sleep (Insights): standard drinks and the alcohol during sleep are the two alcohol inputs; 10 g or more makes a night with alcohol.
- Supplements and sleep (Insights): nights with 10 g or more are left out.

**Good to know**

- Why: in 4 098 Finnish employees, alcohol lowered HRV and raised heart rate in the first hours of sleep, more with more alcohol, even at low intake (Pietilä 2018). Alcohol cuts REM sleep from a low dose, up to 0.5 g per kg: about 3 drinks at 70 kg (Gardiner 2025).
- The BAC and the alcohol during sleep are rough on purpose and only for comparing your own nights: people clear 0.10–0.35 ‰ an hour (Jones 2010), the app uses 0.15. They're never shown live, and never as a time until sober.
- Why the first 6 hours: in a lab study heart rate stayed faster and HRV lower for up to 4 hours after a low dose and through all 6 measured hours after a high one (de Zambotti 2021); nothing measured hour by hour after that. Standard drinks still count the whole night, since some effects outlast the alcohol (REM sleep and waking in the second half, Gardiner 2025, Ebrahim 2013).

### Nights out


**You log**

- Tap the moon on the Substances tab's title line, then Start a night out (or Started earlier? to pick when). While it's on, the tab is called Night Out and shows big buttons for alcohol, nicotine and caffeine.
- Tap End when you're home. Ended too soon and still out: the moon shows "Night out ended 01:40" with Resume. The next morning, Today asks you to confirm the end: OK, Change time or Didn't sleep.

**The app works out**

- Which day the night belongs to: everything you log, and Oura's activity after 04:00, stays on the day it started.
- When it ended: when you fell asleep (from Oura, even if you tapped End earlier); without a sleep, when you tapped End; otherwise 3 hours after your last log.

**Where you see it**

- Substances: the Night Out screen, and the moon's sheet with Recent nights. Today: when the night ended, the next morning. Settings → Substances → Show Night out hides the moon (with Start a night out and Recent nights) and the drinks in Library (nights already logged stay).
- Night summary: everything from the start to the sleep that ended it.

**What it feeds**

- The calorie goal and food of the night's day.
- The night summary and Substances and sleep: what you had during the night counts for the sleep that ended it.
- Supplements and sleep (Insights): nights out are left out.
- Didn't sleep: the night is left out of sleep and HRV comparisons.

**Good to know**

- Started one by mistake? Tap "Started by mistake? Delete night out" under End night, Delete next to Resume in the moon's sheet, or Delete night out on its summary. Past logs stay saved; food after 04:00 moves back to the next day.
- Saved on the phone at once, online or not.

### Supplements and medicines


**You log**

- Add one in Substances → Library: a name, and the strength of one dose in mg, µg or g. For a multivitamin, paste the lines from its label; its edit card shows each amount rounded (Omega-3 0,0013 g), and a line left as it is keeps its saved amount (0,00125 g).
- Tick it on the AM or PM list, or tap its tile under As needed: each tick or tap logs one dose at that moment. In its edit card you choose the list and how often (daily, every other day, every X days).
- Settings → Substances → One Daily list puts everything from AM and PM on one Daily list (it asks first). Changing back to AM and PM leaves everything on AM, to move items to PM again. What you already logged keeps its list: AM, PM or Daily.
- One with calories (fish oil, a gummy) is a food: enter one dose's weight, kcal and nutrients from the label. Pasted energy, fat, protein and carbs lines fill their fields, shown to 2 decimals and saved as pasted; its edit card shows the dose rounded, and a field left as it is keeps its saved value. An ingredient such as creatine can be switched to Supplement in Food.

**The app works out**

- Micronutrients: the strength counts when the name is a nutrient (Vitamin D, magnesium citrate, sinkki; L-methylfolate or 5-MTHF counts as folate, 1 : 1), and pasted label lines count each nutrient. Anything else (ibuprofen 400 mg) is kept as a strength only.
- What's due today, from its schedule, and how many doses the coming days need (Schedule).

**Where you see it**

- Substances: the AM, PM (or Daily) and As needed lists, and Schedule. Today: the AM list until 14:00, the PM list from 18:00 until you sleep; the Daily list all day until everything is taken (AM and PM times, or neither, in Settings → Today).
- Food: the day's Micronutrients. Insights: Micronutrient intake, which names EFSA's upper level when the average over the period picked is above it.
- Night summary: only the ones with Affects sleep on. Export: every dose.

**What it feeds**

- Supplements and sleep (Insights): each item from its first log on, nights with it against nights without.
- A supplement never keeps a night out going and never counts as a meal. With Affects sleep on (its edit card: Effect, Negative or Positive, Late within, starting at 9 hours, and an optional Half-life), a late dose marks the night: it leaves your HRV normals, the readiness note, the deload check, Today's HRV comparison, the meal suggestion's usual evenings and the night summary's normal, unless it was late on more than 1 in 4 of your last 60 recorded nights (then it is your normal and its nights stay in), and it leaves the nights of the other analyses (Substances and sleep, Last meal and sleep, other supplements' comparisons) either way. Today's morning card says "Stimulant taken late" or, for a positive item late on under half of those nights, "Sleep aid taken"; the names are in the night summary. Show in Insights off keeps it out of Insights → Substances and sleep (its own comparison, and the names taken together on other items'). Its logs, micronutrients and the export keep it; the night summary lists it while Affects sleep is on.

**Good to know**

- Supplements and medicines are one kind of item: a name and a strength per dose in mg, µg or g, added in Library (top right of Substances; groups open on tap, the search looks through all of them). Each item there has Edit and Delete. A supplement's Edit is the same card as on Substances. Delete takes it off every list and moves it to Deleted at the bottom of the library: Restore brings it back within 90 days, then it's gone for good; past logs stay saved. Deleting is only in Library.
- AM and PM show only what's still to take today: a ticked item leaves after a moment, and with nothing left the heading says Nothing left today (no card); what you took and when is in the Taken today list below (it closes on its title) (a tick by mistake: delete it there). Swipe an item left and tap Skip today, or swipe all the way: it leaves the list and counts as not taken that day; Undo is on the Skipped today line.
- How often (in the item's edit card, for AM, PM and Both): Daily, Every other day, or Every X days, from 1.5 to 60, decimals kept as typed (1.46 is refused, not rounded): 3.5 is twice a week (the start day, +3, +7, +10 …), 3.25 the start day, +3, +6, +9, +13 …. It counts from the day you save it, and Both follows the same days. On other days the item isn't on the list at all, and those days count as not taken. Schedule, at the bottom of Substances, shows what AM and PM hold for the next 3, 7 or 14 days, with how many doses are to be taken (for a trip).
- As needed: anything on neither list, each a tile as Caffeine's. Each tap logs one more dose now and the tile counts today's doses (1, 2 …), their times in the Taken today list; Undo right after, or delete a dose in the Taken today list. On a night out As needed is on the Night Out screen itself, and AM and PM are behind its Supplements row. Its Edit lists what's on it and adds a new supplement; tap a name to edit it, and switch it between AM, PM, Both, As needed and No list at the bottom, above Save (applied on Save; today's ticks stay where they were made). No list takes it off every list, As needed included: it stays only in Library. Took something earlier? Log it, then tap it in the Taken today list to change its time.
- EFSA's upper level (the most you can take daily, long term, from all sources without an expected risk) is named only when the average over the period picked is above it. For magnesium and folate, EFSA's level is for supplements and added forms only (for folate: folic acid and methylfolate), so only supplements are compared; a fortified food's added folic acid or magnesium can't be told apart on a label. Vitamin A's level covers retinol from food too, but food data gives vitamin A as one number with carotenes, so only supplements are compared there as well (a lot of liver can pass the level unseen). Iron and manganese have only safe levels and niacin's depends on its form, so they aren't shown.
- No reminders, no streaks, nothing about missed days.

### Night summary


**You log**

- Nothing extra: it's built from what you logged and the night's sleep. Open it from Recent nights (the moon on Substances), or View night out (View night summary without a night out) on Today's card the next morning.

**The app works out**

- What you had before the sleep: everything from the previous sleep (at most 24 hours back) until you fell asleep, night out or not. A night out's logs belong to the sleep that ended it.
- How much caffeine was left when you fell asleep, the BAC estimate, and how long before sleep your last drink, nicotine and doses were. If a night out ended when you fell asleep but the sleep itself is missing, the end time counts as when you fell asleep.
- Your sleep against your normal: your last 60 nights from the same device that aren't left out as marked (alcohol or a late substance, unless it is your pattern: see Marked nights), within the 120 days before (7 are needed). HRV in % and in SDs, and how many nights until it was back within 0.5 SD.
- The next day: steps and food against your last 28 usual days, and your next gym session within 72 hours against each exercise's 6-week trend.
- After a day marked not logged for substances: "Substances weren't logged this day." in place of the usual line, and whatever was logged is still listed; the night is unknown (no mark, out of your normals and the analyses). Such a night is on Today's card and in Recent nights only when it had a night out; the card then says the same line.

**Where you see it**

- The night's page, the card under Today's Last night the next morning, and the export (night_after).

**What it feeds**

- Nothing extra: it shows the same inputs the Substances and sleep analysis uses. Nothing on it is put down to a supplement.

**Good to know**

- Marked nights: at least 10 g of alcohol (about one drink) in the 12 h before you fell asleep, any nicotine in the 6 h before (about three of its ~2 h half-lives; a product's Late within sets its own), late caffeine (your late-caffeine level or more left at sleep onset, or a big dose close to sleep), or a late dose of an item with Affects sleep on. They're left out of the HRV baseline and the 7-night average behind the readiness note and the deload check, of Today's HRV comparison and of the meal suggestion's usual evenings, so a night out isn't read as training fatigue. Per substance: one that was late on more than 1 in 4 of the 60 recorded nights before is your pattern, and its nights count.
- Today's card the next morning says one line: "Stimulant taken late" (nicotine, caffeine or a negative item; "Stimulants" for several), "Sleep aid taken" (a positive item late on under half of the 60 nights before), or "Sleep may be affected" (both). The names are on the night's page. What you took during a night out is listed with the night out there, not counted into the card's line. The card shows only with a line, drinks or a night out. After a day marked not logged for substances the night is unknown (no mark, out of the normals and every analysis) and shows only with a night out; the card and the night's page then say "Substances weren't logged this day.", and what was logged still lists.
- The readiness note only warns when your HRV trends low on unmarked nights. Your strength trend is left as it is.
- Why: in a lab study, 0.5 and 1.0 g of alcohol per kg before bed raised heart rate and lowered HRV during sleep, more with the larger dose (Sagawa 2011); in daily life even the lowest intake lowered sleep HRV (Pietilä 2018).

## What's not in the demo

Shown only in the demo (a build with no server settings opens straight
into it and can't leave it; otherwise "Try out a demo of the app" on the
first screen or in Settings → Developer), last, with its one topic open. The demo itself:
`ios/Packages/HealthModules/Sources/HealthData/Demo/`.

### What's left out

- No account and no server: what you log is saved on the phone. The demo is made again, up to today, each time the app starts, so nothing logged in it lasts. (From Settings → Developer, the next start opens your own data instead.)
- No Oura ring: the nights, sleep scores and activity are made-up rows in Oura's shape. Settings shows Oura as connected, without Sync now and Disconnect.
- Apple Health isn't used, so made-up data never reaches it.
- Insights finds the patterns the made-up year was built with, so its results show how the analyses work, not findings about a real person.

## Sources

What each science number in the app's text rests on, as Insights → How
the app works → Sources shows it (the user's request, 2026-11-24). Kinds,
strongest first: From a study, From a guideline, Worked out from studies,
An estimate (not enough study data). After each source: how far it was
read when the entry was written. Held equal to
`HealthCore/ScienceSources.swift` by `ScienceSourcesTests`; the links are
checked by `npm run links:check`.

<!-- sources:start -->
### Activity and calories

- **Resting calories: Mifflin–St Jeor.** From a study. Worked out from your weight, height, age and sex with a formula made from the resting energy of 498 healthy adults aged 19 to 78, of normal weight and obese. Sources: [Mifflin 1990](https://doi.org/10.1093/ajcn/51.2.241) (abstract only, paywalled).
- **Digestion: 10 % of food.** From a study. On a mixed diet, digesting food uses about 10 % of the energy eaten. More protein or alcohol raises it and more fat lowers it; the app uses the average. Sources: [Westerterp 2004](https://pmc.ncbi.nlm.nih.gov/articles/PMC524030/) (full text).
- **Gym session calories: 0.17 kcal/kg a leg set, 0.085 other sets.** Worked out from studies. Leg sets cost about twice upper-body sets in breathing studies; the total follows the number of sets, not the rest between them. A warm-up counts 0.6 of a set. Sources: [João 2021](https://doi.org/10.3389/fspor.2021.797604) (the parts used), [Farinatti 2016](https://pmc.ncbi.nlm.nih.gov/articles/PMC4882463/) (the parts used), [Mazzetti 2011](https://pmc.ncbi.nlm.nih.gov/articles/PMC4738920/) (the parts used), [Reis 2017](https://doi.org/10.1371/journal.pone.0181311) (the parts used), [Scott 2014](https://wnus.usz.edu.pl/public_files/6/articles/1/175/1/337.pdf) (the parts used).
- **Gym session limit and fallback: at most 6 MET; 3.5 MET with no sets.** Worked out from studies. At most the hardest weight training in the Compendium of Physical Activities (6 MET, vigorous lifting); a session logged without sets counts as several exercises of 8 to 15 reps (3.5 MET). One MET is the energy used at rest. Sources: [Herrmann 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC10818145/) (full text).
- **The Watch on lifting: 141 vs 299 kcal.** From a study. In 62 men lifting for 34 minutes, measured breathing gave 141 kcal while the Apple Watch said 299. That's why a session logged in Gym replaces the Watch's count. Sources: [Lee 2026](https://pmc.ncbi.nlm.nih.gov/articles/PMC13120158/) (full text).

### Food

- **Micronutrient targets: NNR 2023.** From a guideline. Recommended and adequate intakes for your age and sex, from the Nordic Nutrition Recommendations 2023. Sources: [NNR 2023](https://doi.org/10.6027/nord2023-003) (the parts used).
- **Upper levels: EFSA.** From a guideline. The most a day that is unlikely to harm an adult, from the European Food Safety Authority's overview. For magnesium and folic acid (methylfolate too), its levels cover only supplements and added forms, so only supplements count. Vitamin A's covers retinol from food too, but food data gives vitamin A as one number with carotenes, so only supplements count there as well. Sources: [EFSA 2025](https://www.efsa.europa.eu/sites/default/files/2024-05/ul-summary-report.pdf) (full text).
- **Biotin estimates: 4 foods.** From a study. The food tables have no biotin for egg, broccoli, strawberry and tomato, so these use a study that measured it. They show under Estimates from studies on an ingredient. Sources: [Staggs 2004](https://pmc.ncbi.nlm.nih.gov/articles/PMC1450323/) (the parts used).
- **Protein a day: 1.6–2.2 g/kg.** From a study. Muscle gains from training level off at about 1.6 g per kg a day in a review of 49 trials (Morton 2018); 2.2 is the top of its range. Spread over 3–4 meals of about 0.4 g/kg (Schoenfeld & Aragon 2018). Sources: [Morton 2018](https://pmc.ncbi.nlm.nih.gov/articles/PMC5867436/) (full text), [Schoenfeld & Aragon 2018](https://pmc.ncbi.nlm.nih.gov/articles/PMC5828430/) (full text).

### Gym

- **Muscles worked indirectly: ½.** From a study. Studies were pooled to compare counting a set as 1, ½ or 0 for a muscle it works indirectly. ½ predicted muscle growth and strength best. Other shares weren't tested. Sources: [Pelland 2026](https://doi.org/10.1007/s40279-025-02344-w) (full text).
- **Biceps in pulls: ¾.** Worked out from studies. In untrained men, lat pulldowns alone grew the biceps as much as curls (Gentil 2015), while rows grew them about half as much (Mannarino 2021). The grip didn't change how much the biceps worked in a pulldown (Lusk 2010). ¾ lies between. Sources: [Gentil 2015](https://pmc.ncbi.nlm.nih.gov/articles/PMC4592763/) (full text), [Mannarino 2021](https://doi.org/10.1519/JSC.0000000000003234) (full text), [Lusk 2010](https://doi.org/10.1519/JSC.0b013e3181ddb0ab) (abstract only, paywalled).
- **Glutes in squats: ¾.** Worked out from studies. Squats grew the glutes about as much as hip thrusts did (Plotkin 2023). Deep squats grew them more than the front of the thighs, half squats much less (Kubo 2019), so the share is more than ½ but not 1. Sources: [Plotkin 2023](https://pmc.ncbi.nlm.nih.gov/articles/PMC10593473/) (full text), [Kubo 2019](https://doi.org/10.1007/s00421-019-04181-y) (full text).
- **Forearms when gripping: ¼.** An estimate (not enough study data). In pulls, rows and deadlifts the forearms only hold the bar, so they count less than a muscle that moves the weight. No study has measured how much they grow from that.
- **Hard sets per muscle: 10–20 a week.** Worked out from studies. More sets a week grew muscles more; 10 or more did better than fewer, though that comparison was only a trend (Schoenfeld 2017). Over 20, muscles still grew more but by less per set, and strength levelled off sooner (Pelland 2026). Sources: [Schoenfeld 2017](https://doi.org/10.1080/02640414.2016.1210197) (abstract only, paywalled), [Pelland 2026](https://doi.org/10.1007/s40279-025-02344-w) (full text).
- **Reps in reserve if not logged: 2.** An estimate (not enough study data). Strength estimates assume a working set stopped 2 reps short of failure when no reps in reserve are logged. No study gives one value for everyone; switch on Show RIR to log your own.
- **How often to deload: every 4–6 weeks.** From a study. Deloads usually come every 4 to 6 weeks and last about a week (Bell 2023). In a survey of 246 strength and physique athletes they came every 5.6 weeks on average and lasted 6.4 days (Rogerson 2024). The app's 3-week, 90 % volume rule and the 6-week reminder are its own method, set from these. Sources: [Bell 2023](https://pmc.ncbi.nlm.nih.gov/articles/PMC10511399/) (full text), [Rogerson 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC10948666/) (the parts used).
- **Not progressing: under 0.5 % a week.** An estimate (not enough study data). Strength rising by less than 0.5 % a week counts as not progressing, so a slow creep or a zig-zag counts too, not only a drop. No study gives a cut-off.

### Body

- **Blood pressure at home: 7 days.** From a guideline. The Australian experts' protocol: 5 minutes seated first, the cuff on a bare upper arm at heart level, 2 readings 1 minute apart, morning and evening, for 7 days. Sources: [Sharman 2016](https://www.racgp.org.au/afp/2016/january-february/how-to-measure-home-blood-pressure-recommendations) (full text).

### Sleep and recovery

- **HRV against your normal: 14 days.** Worked out from studies. HRV (heart rate variability) swings from night to night, so studies of athletes judge it against an average of many days, not one night. The length, 14 days, is the app's choice. A weekly average is valid from 3 nights a week (Plews 2014), so the app needs 6 nights of the 14. Sources: [Plews 2013](https://doi.org/10.1007/s40279-013-0071-8) (abstract only, paywalled), [Plews 2014](https://journals.humankinetics.com/view/journals/ijspp/9/5/article-p783.xml) (abstract only, paywalled).
- **Sleep regularity bands: 30, 60, 90 min.** From a study. In 1,992 adults followed for about 5 years, a time of falling asleep that varied by over 90 minutes (standard deviation over 7 days) went with about twice the risk of heart disease and stroke of one varying by 30 minutes or less. The app counts 14 nights and leaves occasional late nights out, which the study didn't, so its bands are a guide. Sources: [Huang 2020](https://pmc.ncbi.nlm.nih.gov/articles/PMC7237955/) (full text).
- **Late last meal: under 3 h.** From a study. In 793 students, eating within 3 hours of bed went with more night awakenings (1.4 times the odds, adjusted). A survey shows a link, not a cause. Sources: [Chung 2020](https://pmc.ncbi.nlm.nih.gov/articles/PMC7215804/) (full text).

### Substances

- **Caffeine half-life: 4 h.** From a guideline. In healthy adults caffeine's half-life averages about 4 hours, from 2 to 8. Once your nights show your own, the app uses that. Sources: [EFSA 2015](https://doi.org/10.2903/j.efsa.2015.4102) (the parts used).
- **Caffeine at sleep (Normal): 50, 75 mg.** Worked out from studies. Caffeine left at sleep onset: under 50 mg is a caffeine-free night, 75 mg or more late caffeine. About 50 mg left (100 mg 4 hours before bed) didn't change sleep (Gardiner 2025), about 140 mg (400 mg 6 hours before) did (Drake 2013). Studies disagree on less than that (Landolt 1995, Weibel 2021), so the levels are a working hypothesis. Sources: [Gardiner 2025](https://pmc.ncbi.nlm.nih.gov/articles/PMC11985402/) (full text), [Drake 2013](https://pmc.ncbi.nlm.nih.gov/articles/PMC3805807/) (the parts used), [Landolt 1995](https://doi.org/10.1016/0006-8993(95)00040-W) (abstract only, paywalled), [Weibel 2021](https://pmc.ncbi.nlm.nih.gov/articles/PMC7907384/) (the parts used).
- **A big caffeine dose before bed: 217.5 mg within 13.2 h, 107 mg within 8.8 h.** From a study. Pooling 24 studies, to keep total sleep a coffee (107 mg) should be had at least 8.8 hours before bed and a pre-workout serving (217.5 mg) at least 13.2 hours; caffeine cut sleep by 45 minutes on average. A dose that big, closer to sleep, makes the night late whatever is left at sleep onset. Sources: [Gardiner 2023](https://doi.org/10.1016/j.smrv.2023.101764) (abstract only, paywalled).
- **Nicotine before sleep: 6 h by default.** Worked out from studies. Nicotine's half-life is about 2 hours, and clear levels last 6 to 8 hours after the last cigarette (Benowitz 2009). Nicotine makes falling asleep slower and sleep lighter (Jaehne 2009). Sources: [Benowitz 2009](https://pmc.ncbi.nlm.nih.gov/articles/PMC2953858/) (full text), [Jaehne 2009](https://doi.org/10.1016/j.smrv.2008.12.003) (abstract only, paywalled).
- **A vape session: 12 puffs.** Worked out from studies. Smokers take 11 to 15 puffs per cigarette in a lab study (Higgins 2016), so a session is 12 puffs. In experienced vapers, 10 puffs gave about a quarter to a third of a cigarette's blood nicotine (Farsalinos 2014), so a session has less nicotine than a cigarette. Nicotine per puff depends on the liquid and the device. Sources: [Farsalinos 2014](https://pmc.ncbi.nlm.nih.gov/articles/PMC3935206/) (full text), [Higgins 2016](https://pmc.ncbi.nlm.nih.gov/articles/PMC5203959/) (the parts used).
- **A standard drink: 12 g.** From a guideline. Finland's standard drink is 12 g of alcohol: about a small beer, a glass of wine or a shot of spirits. Sources: [Käypä hoito](https://www.kaypahoito.fi/hoi50028) (full text).
- **Alcohol before sleep: 10 g in 12 h.** Worked out from studies. In 4,098 Finnish employees, one or two drinks already raised heart rate and lowered HRV (heart rate variability) in the first 3 hours of sleep, more with more alcohol (Pietilä 2018). In a lab, effects grew with the dose (Sagawa 2011). 12 hours covers an evening's drinks; its length is the app's choice. Sources: [Pietilä 2018](https://pmc.ncbi.nlm.nih.gov/articles/PMC5878366/) (full text), [Sagawa 2011](https://doi.org/10.1111/j.1530-0277.2011.01558.x) (abstract only, paywalled).
- **REM sleep and alcohol: up to 0.5 g per kg.** From a study. Pooling 27 studies, a low dose (up to 0.5 g per kg, about 3 Finnish standard drinks at 70 kg) already cut REM (rapid eye movement) sleep, and more alcohol cut it more. Sources: [Gardiner 2025](https://doi.org/10.1016/j.smrv.2024.102030) (abstract only, paywalled).
- **Alcohol cleared an hour: 0.15 ‰.** From a study. People clear 0.10 to 0.35 ‰ an hour; 0.15 is a good average for moderate drinkers. Sources: [Jones 2010](https://doi.org/10.1016/j.forsciint.2010.02.021) (abstract only, paywalled).
- **Alcohol taken up over: 45 min.** Worked out from studies. On an empty stomach blood alcohol peaked 36 minutes after spirits, 54 after wine and 62 after beer (Mitchell 2014), and within 45 minutes for 77 % of people (Jones 1991). A model of 72 people gives about 33 minutes fasted and 83 after food (Büsker 2023). 45 minutes fits drinks without food. Sources: [Mitchell 2014](https://pmc.ncbi.nlm.nih.gov/articles/PMC4112772/) (full text), [Jones 1991](https://doi.org/10.1520/JFS13040J) (abstract only, paywalled), [Büsker 2023](https://doi.org/10.1002/jcph.2205) (full text).
- **Share of weight alcohol spreads into: from your BMI; 0.68 men, 0.55 women without a height.** From a study. With your height, Forrest's formula: 1.0181 − 0.01213 × BMI for men, 0.9367 − 0.0124 × BMI for women (Searle 2015). In 173 men and 63 women it fit the women best and Watson's formula the men (Maskell 2019). Without a height, Widmark's factors from 1932, the basis of blood alcohol estimates (Posey 2007); newer measurements found higher factors (Sadler 2015), so that estimate may run a little high. Sources: [Searle 2015](https://pmc.ncbi.nlm.nih.gov/articles/PMC4361698/) (the parts used), [Maskell 2019](https://europepmc.org/article/MED/30553124) (abstract only, paywalled), [Posey 2007](https://doi.org/10.1385/FSMP:3:1:33) (abstract only, paywalled), [Sadler 2015](https://doi.org/10.1016/j.jflm.2015.05.020) (abstract only, paywalled).
- **Alcohol during sleep: first 6 h.** From a study. The estimate covers the first 6 hours of sleep, the stretch a lab study of 26 adults measured hour by hour: alcohol raised heart rate and lowered HRV (heart rate variability), most after the higher dose. Sources: [de Zambotti 2021](https://pmc.ncbi.nlm.nih.gov/articles/PMC7819834/) (full text).
<!-- sources:end -->

## Longer explanations

These were written for Insights' cards and kept here when the app's text
was shortened (2026-11-21). Only Substances and sleep, and Supplements and
sleep, still show in the app, in
Insights → Substances and sleep → How it's worked out, in short.

### Streaks

- Gym: the goal is the gym frequency in Settings → Gym, 4 sessions a week at first (Monday–Sunday), from 1 to 14. It's kept on this phone, not in backups. The streak counts weeks in a row with at least 2 sessions, so a 2-session week keeps it alive (at a frequency of 1, one session).
- The current week only adds to a streak once it's met, and never breaks it while the week is still going.
- Only sessions logged in Gym count. Workouts from Oura or Apple's Workout app don't count; one logged in the app's Watch app does.
- Food logging: days in a row with at least one meal, or a fasting day (Food → Fasting days); a day marked not logged breaks it. An empty today doesn't break it until the day is over. The food day rolls over at 04:00, so a snack after midnight still counts for the evening before.
- The food-log number pops when it has grown since you last looked; a green line says today is logged. Gym shows a green check once you've trained today, and its pills are this week's sessions against the goal, with the count after them ("1/4").

### Calorie goal

- Goal = maintenance today − what your deficit takes off (or + a surplus). Maintenance today = resting, the part learned from your data and today's activity, each with its digestion. Example: 2 000 kcal without activity and a 300 kcal deficit: 2 000 − 333 = 1 670 before you move (goals are rounded to 10); with 1 000 kcal of activity on Oura it's 2 000 + 1 111 − 333 = 2 780.
- Digestion is about 10 % of what you eat, so it's counted on the goal itself. Eating back 1 000 kcal of activity takes about 111 more to digest, so activity counts with its digestion (÷ 0,9). A deficit works the same way: eating less also digests less, so a 300 kcal deficit means eating 333 less than maintenance (a surplus: 333 more for 300). Food → ⋯ → Goal and Insights show digestion inside Resting, with digestion and Activity, with its digestion, as most calorie calculators do; tap Activity on Food → ⋯ → Goal to see its parts, digestion among them.
- Activity is today's active calories as Oura reports them, with three exceptions:
  (1) Gym: counted from your logged sessions (Gym calories, below).
  (2) Ring off: your usual activity for each half hour it was off.
  (3) Night out: activity from 04:00 until the night ended counts for the night's day.
  Non-gym workouts count once they're in Oura: aerobic ones are best recorded on an Apple Watch or similar and imported through Apple Health; walks the ring counts well. Above all, track the same way every time, so the learned part can correct possible inaccuracies in device tracking.
  The goal starts at maintenance without activity, less the deficit, in the morning and rises through the day as the ring syncs.
- Ring and watch calorie estimates can be off by 20 % or more. The learned part corrects a steady over- or under-count over a few weeks, from your weight trend and what you ate.
- How it learns (a Kalman filter): every Sunday it checks the formula against the 4 weeks before, your food log and weight trend, weighing each by how sure it is. A check counts when food is logged on 20 of the 28 days and the weigh-ins are at least 10 days apart; it uses every such check in the last 180 days, older ones counting less. A clean 4 weeks (logged every day, regular weigh-ins) moves it more than a patchy one; once it's sure, only a little; never more than 200 kcal in a week, before its digestion. Once you have a ring, 4 weeks without its data are skipped, since they can't tell activity from the learned part; a day reading 0 activity counts as not worn, and so does a past day the ring was worn under 80 % of (Food → ⋯ → Goal says so on that day). Until the first check counts, Insights and Food → ⋯ → Goal say about how many more weeks of logging it needs. Insights shows how sure it is as ± kcal on the number shown: about a 2 in 3 chance the true value is within it.
- Digestion follows what you eat: a fasting day has almost none, so the learning counts 10 % of what you actually ate each day. Counting 10 % of the burn instead would make every fast look like the formula guessed too high and pull the learned part down on every other day too. A past day in Food → ⋯ → Goal says what it burned with what you ate.
- Insights → Maintenance calories: maintenance with no activity at all (resting and the learned part, each with its digestion), and each day's activity, with its digestion, on top. Its rows and Food → ⋯ → Goal's show the learned part with its digestion: resting 1 800 and +90 learned make 2 100, shown as Resting 2 000 and Learned +100. Calculators multiply resting by an activity factor whose lowest step (sedentary, ×1.2) already counts everyday moving; here the ring counts all of it, so the number without activity is lower than a calculator's sedentary one.
- Set a deficit or surplus in Food → ⋯ → Goal (up to 1 000 kcal either way, 0 = maintain). Until maintenance can be estimated (profile or a device needed), the fixed daily calories are the goal.
- Activity counts for the food day, which runs 04:00–04:00 like Oura's activity day, so a walk after midnight raises the evening's goal.

### Calories and protein

- The rings fill towards today's goal and your protein target. Past either, a second lap shows how far: red for calories when more than 5 % over, green for protein (a floor to reach, not a limit). Inside each ring: eaten against the goal or target; beside it, what's left to eat, or for protein how far past the target (in green).
- This week Calories: the Monday–Sunday total against the sum of each day's goal (future days without activity).
- Protein g/kg (on Food) uses your trend weight.
- Fibre on Food's week is against NNR 2023's aim for your sex; with intersex, Prefer not to say or no sex set, it shows the women's and the men's aim together. The month shows no aim.
- Food's Micronutrients: an ingredient counts as having them with 4 or more vitamins, minerals or other nutrients on its label (fats and sugars don't count); a supplement always counts, since its label is all it contains.
- Vitamin K2 (menaquinones, e.g. MK-7) is its own line, apart from Vitamin K. EFSA's reference value, which NNR 2023 follows, is for K1 (phylloquinone) only: there wasn't enough evidence on K2 to say how much of it counts. K2 does the same job in the body and stays in the blood longer, but 1 µg of it can't be counted as 1 µg of K1.
- A label line like Methionine + Cysteine is summed over the day from every food: a food whose label has only the parts adds its methionine and cysteine to it, so the line is never smaller than its parts.

### Suggest a meal

- Fills what's left of today: calories up to your goal by bedtime, never over, and protein up to your target (up to 20 g over is fine). Carbs and fat don't matter.
- Goal by bedtime = today's goal + the activity you usually still do from where Oura's data ends until your usual bedtime, with its digestion. It's the average of your usual evenings over the last 60 days, from Oura's minute-by-minute data; late in the evening there's little left.
- Party nights don't count: an evening with unusually high activity or a late bedtime (above the usual range of your last 60 evenings) is left out of the average, your usual bedtime and the accuracy.
- Suggestions are your saved meals with as few amounts changed as possible (each ingredient 0.5–2× its recipe amount), sometimes with a protein-rich ingredient you use added, or a single ingredient for a small gap. Accept logs it; Decline offers a new one or Cancel. A declined meal ranks lower for 14 days.
- Accuracy: every past evening is predicted from the days before it and compared with what Oura recorded until you went to bed, and each accepted suggestion is checked against Oura's final count the next day. If the misses lean one way, the estimate corrects itself, slowly while few evenings are checked.
- The check compares with Oura, not your true burn; the part learned from your weight trend handles Oura's own error.

### Meal times

- A meal logged for today gets the next :00 or :30 (you usually log before eating): 18:10 → 18:30. Change it before saving with − and +.
- Never later than 03:30: the food day runs until 04:00, so a meal at midnight still counts for today. Meals logged for a past day have no time.
- Meals under Food → Meals are listed by when they were eaten, latest first, with the time on the right. Tap one to change its time (− and + in 30 min steps, within its food day) or to give a past day's meal a time.

### Burn estimate and Oura sync

- Maintenance today (Food → ⋯ → Goal) = resting calories for the whole day with their digestion + the part learned from your data + today's activity so far with its digestion, i.e. the goal before the deficit or surplus.
- Resting calories come from your profile (Mifflin–St Jeor). The formula has a female and a male version; for intersex or Prefer not to say it uses the value midway between them, an estimate, since no validated sex-neutral equation exists. Digesting food uses about 10 % of what you eat (5–15 % depending on the diet), which neither the formula nor the ring counts. The learned part is updated weekly from your weight trend and what you ate.
- Oura syncs when you open the app, when you come back to it and every minute while it's open; the numbers update in place when something new arrives. The ring itself sends new data to Oura when the Oura app syncs.
- Activities you add by hand in the Oura app count in Oura's activity calories, so they're not added a second time.
- While the ring is off, Oura counts no activity. Each half hour it was off gets your usual activity for that half hour of the day: the average of that half hour over the last 28 days, from days it was worn the whole half hour, outside Gym sessions (with fewer than 3 such days, the average of all half hours). A finished day Oura sent no activity for (only sleep, or nothing) counts as the ring off the whole day. A Gym session logged while it was off is counted from your log, so its half hours aren't filled. Today counts up to the ring's last sync. A past day worn under 80 % of the 24 h shows the filled activity, but isn't used for learning: its gaps hold only your usual.
- Apple Watch, once Connect Apple Health is tapped in Settings: the workouts it records (any Watch app) and its VO2 max, breathing rate and wrist temperature are saved when the app opens and syncs, the first time from the last 180 days. Nothing counts them: activity comes from Oura and the gym from Gym. Only the Watch's own data is read (Oura and the iPhone write to Apple Health too); a change or deletion there follows here. A Watch workout next to a Gym session shows its time and heart rate, not its calories, which for lifting run about twice the measured.
- Wearable calories and food logs are both rough. The weight trend over weeks is the real answer.

### Training

- Hard sets per muscle: a working set counts 1 for each muscle it trains fully and a share (¼, ½ or ¾) for each it works indirectly, ½ unless growth studies point elsewhere. A bench press is 1 for chest and ½ for triceps and front delts; every lat pulldown and pull-up grip ¾ for biceps (a wide overhand pulldown grew the arm flexors about as much as curls, Gentil 2015); a back squat ¾ for glutes (Kubo 2019, Plotkin 2023); holding the bar on pulls, rows, deadlifts and shrugs ¼ for forearms (a judgement, no study); curls ½ for forearms. Abs come from crunches, leg raises and rollouts; no other exercise counts for them. Shares are counted exactly and shown to one decimal (11.75 sets shows as 11.8).
- Week counts today's food day and the 6 before it (a food day runs from 04:00 to 04:00), so the numbers change only when the day turns or you log a workout, not hour by hour. Month is the last 30 food days as a weekly average: the sets × 7/30. The grey number before a muscle's sets is how many of them trained it directly.
- The muscles and their shares come from the exercise name; change them per exercise on the exercise's page (Gym → Your exercises, then the exercise) or in a template's editor: tap the exercise's muscles (Muscles trained at 1 set each, the first picked being the main one, and Muscles partly trained at ¾, ½ or ¼ set each). The shares are estimates: if it works a muscle more or less for you, use your own judgement and change its share (1, ¾, ½ or ¼). A share you change is kept with the exercise; untouched ones follow the built-in list.
- Aim for at least 10 sets per muscle a week; above 20 still helps, with diminishing returns.
- Insights → Gym → Training volume sorts the muscles by the last 30 days' weekly average: under 10, 10–20 and over 20 hard sets a week. Over 20 isn't called overtrained: in the studies muscles still grew more there, by less per set, and no set count is known to overtrain a muscle; too much shows as falling strength or HRV, which the Deload check (under the same Gym title) watches.
- During a workout, the chart button at the top shows Hard sets per muscle with this workout's sets in it.
- In a workout, each set shows grey numbers: last time's kg and reps for that set; a set last time didn't have (the exercise's first time, or past last time's count) shows the set above in this workout, its numbers as typed, else its own grey ones. ✓ fills an empty set from them, with last time's RIR for that set (reps in reserve; 2 when last time had none); type over any of them. Warm-ups get no grey numbers and no RIR. A weight is saved as typed: 22.555 kg stays 22.555 through every later save, while its box shows it to two decimals (22.56), as its grey number does; a box left as it shows keeps the saved weight, and ✓ fills last time's weight in full behind its two decimals. The Watch does the same.
- Each change in a workout is saved at once. A number the phone can't save (a weight over 2 000 kg, more than 1 000 reps, RIR above 5) shows red, with a line under the exercise's sets such as "Set 3 isn't saved: RIR must be between 0 and 5."; that set keeps what was saved before (a new set isn't saved) and the rest of the workout saves. Done or ‹ Gym then asks first, "A set isn't saved": Leave without it (the set goes, with what was saved of it) or Cancel. After a save that failed they ask the same, "The last change isn't saved".
- × on a set removes it. On an exercise's only set it asks first, "Delete Bicep Curl" (the name without its brackets), with "1 logged set is deleted too." under it when that set was logged: Delete from workout, or Delete from template too when the exercise is on the workout's template. The × at the top closes the question and keeps the exercise. Changing an exercise (tap its name) has the same words: Delete from workout, and Delete from template too whenever the workout has a template.
- Strength estimates use reps + RIR; a working set without RIR counts as 2 in reserve. With Show RIR off (Settings, Gym) the RIR column is hidden and every working set counts as 2.
- Templates: tap a name at the top of Gym to choose one (Gym opens on the one used last); the + after the names makes one. A workout follows the template it started from, so "and update template" changes that one. Start empty workout has none; Done on it offers to save it as a template. Deleting a template keeps the exercises and sets of the workouts done from it.
- Templates: tap a name at the top of Gym to choose one (Gym opens on the one used last); the + after the names makes one. A workout follows the template it started from, so "and update template" changes that one. Start empty workout has none; Done on it offers to save it as a template. Deleting a template keeps the exercises and sets of the workouts done from it. Archive template (in its editor) takes it off the names at the top and Gym never opens on it; Archived templates, under Hard sets per muscle, lists them with Restore. Its workouts keep its name.
- In a template's editor every change saves at once: the sets (− +), the muscles and Remove. Reorder at the top shows only the exercises: hold one and drag it, and each move saves; Done brings the rest back. Each exercise on a template also keeps a rep range (8–12 when added in Specimen); the editor no longer shows it, and it stays as it was.
- Reorder at the top of a workout: drag the exercises into a new order; Done keeps it for this workout. When the workout follows a template whose order would change, it asks: Change template, or Only this workout.
- An exercise from the built-in list becomes one of your own, named with its equipment (Bicep Curl (Dumbbell)), with its muscles set. An exercise's page, under its history, changes its equipment and Muscles trained, each saved at once (new equipment renames it, e.g. (Dumbbell) to (Cable)), and has Delete exercise while it has no logged sets.

### The Apple Watch app

- You log: on the Watch (add the app to a watch face, a dumbbell or Gym beside it: a tap there opens it), Start workout (the template chosen at the top, the one used last first) or Start empty workout; + Add exercise from your exercises, or + New exercise there to make one: its name typed or dictated, its muscles (guessed from the name; tap a muscle to step its share of each set through 1, ¾, ½, ¼ and none) and its equipment. The phone adds it to your exercises when the workout arrives, and until then the Watch offers it again in your next workout. On a set, turn the crown to set kg and reps; each starts from the phone's grey numbers for that set (last time's, else the set above's). Log set ticks it, and Un-tick takes it back with its numbers. Log set stays off until kg or reps is above 0.
- Skip set: scroll down on a set, below its set rows. It moves on without logging and saves nothing: the set stays open and isn't counted, and you go back to it by its row or its exercise's page.
- The order: after Log set or Skip set the Watch moves forward only: the next open set of the exercise, then the next exercise down the list that has an open set. It never jumps back to a set left open earlier.
- Rest: after Log set the rest screen counts down your rest time, with Skip to end it, as on the phone; the last set of an exercise (no open set after it) rests only with the phone's setting for it. When it runs out the wrist taps once; after that "Rest over" counts up on the set and the list until the next log.
- After the last set of the last exercise the Watch goes back to the workout's list (behind the rest, if one runs), where each exercise shows its logged and planned sets, the open ones too. Finish there asks to end the workout; Delete workout throws it away on both.
- The app works out: every change is written on the Watch before it shows, then sent to the iPhone. With the phone away (at home, off, out of reach) the Watch keeps logging and sends everything when the phone is back, at the app's next start or when you raise your wrist.
- The iPhone saves it as an ordinary Gym workout in its own database: it shows on Gym and in Recent sessions while still running, counts in Hard sets per muscle, streaks and Gym calories, and gives the next workout its "last time". The phone's own values are checked the same way (a set's numbers in range, RIR 0–5, its exercise still there; a new exercise as the phone's New exercise form checks it). A new exercise is made once: if you delete it on the phone, a later copy of that workout from the Watch is refused rather than bringing it back.
- Both can change the same workout, the phone in its open workout screen: for each set the later change wins, a set removed on one goes on the other (except, for now, an empty Watch row removed on the phone, which comes back), and a number typed on the phone fills the Watch's own row. Finish on the Watch, Done on the phone, or Delete on either ends it on both, and leaving an empty Watch workout on the phone doesn't delete it while it runs.
- Delete all my data on the phone clears the Watch too: its templates and exercises go, and so does every workout begun on it before the Delete, finished or not yet on the iPhone; one still running ends and is thrown away (its Apple Health recording too), and the Watch goes back to "Open the app on your iPhone once". If the Watch is away then, this happens when it next hears from the phone, and a workout it sends from before the Delete is dropped rather than saved into your new data. One the phone already holds again, from a backup file restored after the Delete, still syncs.
- If the iPhone can't save a value, the Watch's Gym screen shows "The iPhone couldn't save this workout:" and the reason, and keeps it until you tap Delete workout. If the iPhone app is older than the Watch app and can't read the workout, the reason says to update it, and the Watch sends it again until the phone takes it. One the phone hasn't got yet shows as Not on the iPhone yet.
- If the Watch can't read a workout from its own file (one a newer Watch app wrote, say), Gym shows "A workout on the Watch couldn't be read. Its file is kept." in grey: the other workouts are kept, and before the Watch next writes its file (often at once, when the phone's latest arrives) the whole file is copied beside them as `workouts-unreadable-<time>.json`, never over another. If the file can't be read at all, the Watch saves nothing until the app starts again, so it never writes over it; each change shows "Couldn't save on the Watch: try again."
- Apple Health: from Start to Finish the Watch records a traditional strength training workout. Finish (or the phone's Done) with a logged set saves it, ending at the time of Finish or Done even when the Watch hears of the phone's Done later; with none, or Delete, it's thrown away. While it records, watchOS shows its own card in the Smart Stack with the time and a pause button; the app can't hide it, and the pause does nothing. It's also what keeps the app awake with your wrist down, so the rest's tap comes on time. If Apple Health is refused, the Watch says so and logging goes on. If Apple Health doesn't save the recording at Finish, Gym shows "Apple Health didn't save the last workout. Its sets are saved." in grey until the next workout starts. A workout left 2 h untouched (no set logged, changed or removed and no exercise added, on the Watch or the phone) ends by itself as if Finish had been tapped just after its last change: its recording stops there (saved with a logged set, else thrown away; thrown away too if it only began after that change, as after the app restarted), the phone gets it as done, and Gym shows "The last workout ended by itself after 2 h untouched. Its sets are saved." in grey until the next workout starts. The recorded workout reaches the app like any other Watch workout (Burn estimate and Oura sync), and its calories aren't counted: the Gym session is.

### Trend weight

- A smoothed average of your daily weigh-ins (10 % smoothing), so water and food swings don't hide the real direction.
- The 7-day change is the trend now minus the trend a week ago.
- A progress photo day's weight, shown on the right of its date in Photos and on each day in Compare: the weigh-in on the photo day, plus the same number from each side within 3 days, as many as the side with fewer has, nearest the day first; their plain average, not the trend. One weigh-in in the 3 days before and two after uses one of each. No weigh-in on the day and none on one side gives no weight (Photos shows the date alone, Compare "—"). Today's photo has no days after it yet, so it shows only today's weigh-in until they arrive. Compare's change is the after day's weight minus the before day's.

### Sleep and recovery

- Sleep, HRV, readiness and daily activity come from Oura.
- HRV is compared with your normal: your own 14-day average from the same device, not population norms. Nights after alcohol, nicotine or other substance that affects sleep are left out of that average (see Night summary).
- Sleep regularity on Insights: how much the time you fall asleep (Oura's bedtime start plus the time it took to fall asleep) and your wake time vary from night to night (the standard deviation over the last 14 nights), in minutes. Nights falling asleep or waking more than 3 h off your usual time are late nights: while they're 1 in 4 or fewer they're left out and listed, otherwise they count. The chart shows each night's time in bed. The Sleep Regularity Index used in studies (Windred 2024) needs sleep and wake through the whole night, so the app doesn't show a rough version of it.

### Last week review

- Shown at the bottom of Today on Mondays, and always on Insights. Settings → Today turns Today's card off; it's kept on this phone, not in backups, and the demo keeps its own.
- Alcohol (standard drinks), nicotine (how many of each, e.g. 12 pouches + 8 cigarettes) and caffeine (mg a day, on the days you had any) are in it too, each with the number of days you had any.
- The totals are of what was logged; a day marked not logged for substances shows as "1 day not logged" (Substances) under them, and a day marked for food is left out of the calories and protein.

### Supplements and medications

- Supplements and medicines are one kind of item: a name and a strength per dose in mg, µg or g, added in Library (top right of Substances; groups open on tap, the search looks through all of them). Each item there has Edit and Delete. A supplement's Edit is the same card as on Substances. Delete takes it off every list and moves it to Deleted at the bottom of the library: Restore brings it back within 90 days, then it's gone for good; past logs stay saved. Deleting is only in Library.
- AM and PM lists: tap a circle and one dose is logged at that moment; tap it again and that log is removed. The circles start empty every food day (from 04:00, or a night out's day). Edit adds and removes items; tap a name to edit it, e.g. to type its strength. Vitamin D and Magnesium are there to start with, without a strength until you type it from your package.
- AM and PM show only what's still to take today: a ticked item leaves after a moment, and with nothing left the heading says Nothing left today (no card); what you took and when is in the Taken today list below (it closes on its title) (a tick by mistake: delete it there). Swipe an item left and tap Skip today, or swipe all the way: it leaves the list and counts as not taken that day; Undo is on the Skipped today line.
- How often (in the item's edit card, for AM, PM and Both): Daily, Every other day, or Every X days, from 1.5 to 60, decimals kept as typed (1.46 is refused, not rounded): 3.5 is twice a week (the start day, +3, +7, +10 …), 3.25 the start day, +3, +6, +9, +13 …. It counts from the day you save it, and Both follows the same days. On other days the item isn't on the list at all, and those days count as not taken. Schedule, at the bottom of Substances, shows what AM and PM hold for the next 3, 7 or 14 days, with how many doses are to be taken (for a trip).
- Today shows the AM list until 14:00 and the PM list from 18:00 until you sleep (the food day ends at 04:00, or with a night out), with the same circles. Settings → Today changes these times or keeps either list off Today. A ticked item leaves the card, items not due today aren't on it, and a swipe left skips one for today; undo and edit on Substances.
- As needed: anything on neither list, each a tile as Caffeine's. Each tap logs one more dose now and the tile counts today's doses (1, 2 …), their times in the Taken today list; Undo right after, or delete a dose in the Taken today list. On a night out As needed is on the Night Out screen itself, and AM and PM are behind its Supplements row. Its Edit lists what's on it and adds a new supplement; tap a name to edit it, and switch it between AM, PM, Both, As needed and No list at the bottom, above Save (applied on Save; today's ticks stay where they were made). No list takes it off every list, As needed included: it stays only in Library. Took something earlier? Log it, then tap it in the Taken today list to change its time.
- The strength counts toward your micronutrients when the name is a nutrient (Vitamin D, magnesium citrate, sinkki; L-methylfolate or 5-MTHF counts as folate, 1 : 1). Anything else, such as ibuprofen 400 mg, is kept as a strength only. For a product with several nutrients (a multivitamin, a B-complex), switch on Several ingredients on its edit card and paste its label lines: every one counts, in place of the strength (which stays saved, hidden while the switch is on). EU supplement labels give amounts per daily dose, so type them as printed.
- Something you add to meals, such as creatine, can stay an ingredient: switch on Supplement when you edit it in Food. It's still logged by weight in a meal, counts as having its micronutrients, shows in Library and on the Insights card, and starts on No list.
- Supplements with calories (fish oil, a gummy) are foods: type one dose's weight, kcal and nutrients from the label (pasted values are saved as pasted; Edit shows them to 2 decimals and keeps the saved value of a field left as it is). Like drinks and energy drinks, they aren't meals: their calories and nutrients count, but not as a meal (meal times, protein per meal, meal suggestions, the food streak and logged days).
- Food's Micronutrients and Insights' Micronutrient intake add your supplements into each nutrient, with a line at the bottom saying so. Micronutrient intake averages over the food-logged days (at least one meal) of the period you pick (7 days, 30 days, 6 months or a year): fasting days and days with nothing logged are left out, and so are supplements on them, so the figure stays an average per food-logged day, though a day you only partly logged still lowers it; the label coverage still comes from meals, so a supplement can show a nutrient as met, never as missed.
- EFSA's upper level (the most you can take daily, long term, from all sources without an expected risk) is named only when the average over the period picked is above it. For magnesium and folate, EFSA's level is for supplements and added forms only (for folate: folic acid and methylfolate), so only supplements are compared; a fortified food's added folic acid or magnesium can't be told apart on a label. Vitamin A's level covers retinol from food too, but food data gives vitamin A as one number with carotenes, so only supplements are compared there as well (a lot of liver can pass the level unseen). Iron and manganese have only safe levels and niacin's depends on its form, so they aren't shown.
- Supplements don't keep a night out on and don't start the alcohol, nicotine and caffeine insights; each one starts its own (Substances and sleep, below).
- No reminders, no streaks and nothing about missed days: an empty circle is just empty.
- Saved on the phone at once, online or not.

### Night summary

- Every night gets what you had before it: from the sleep before (at most 24 h back) until you fell asleep, night out or not, so wine at dinner counts too. A night out's logs go to the sleep that ended it; after Didn't sleep, to none.
- Of that waking day's supplements and medicines, only those with Affects sleep on are listed, in What you had and in Logged (2026-11-25: one that doesn't affect sleep, like creatine, says nothing about the night): doses, strength and the time from the last dose to sleep, with "during the night out" when the last dose was taken during one. Nothing on the summary is put down to them. The export and the analyses keep every dose.
- Caffeine shows two numbers: the total you had that day and night, and the estimate left at sleep onset (each dose halved every 4 h, or by your own half-life once Settings → Substances uses one; the note under it names the half-life used). Nicotine is counted per product in the units you logged ('9 cigarettes + 8 vape sessions'), plus mg when every product says its strength.
- Open one from Recent nights (the moon on the Substances tab), or View night out (View night summary without a night out) on Today's card the morning after a night out, a night with alcohol or a night with a late substance. It shows what you had, how you slept against your normal and the next day, as plain numbers: no score.
- Average strength is weighted by volume, over the alcoholic drinks only. Spirits are drinks over 22 % (the Finnish Alcohol Act's line for strong drinks). Pace is grams an hour from the start of the night (or the first drink, if earlier) to the last drink, at least an hour.
- Est. BAC at sleep onset is a rough Widmark estimate, only for comparing your own nights: each drink taken up evenly over 45 minutes, spread through your weight × a share, leaving the blood at 0.15 ‰ an hour, the average for moderate drinkers. With your height (Profile) the share comes from your BMI by Forrest's formula (an 80 kg, 180 cm man 0.72; a 63 kg, 165 cm woman 0.65); without it, your weight × 0.68 (male), 0.55 (female). Intersex and Prefer not to say use the midpoint of the two. Real values vary a lot. It needs your biological sex assigned at birth (Profile) and a weigh-in (before your first weigh-in, your first one), and is on the night's summary and in the export.
- Est. alcohol during sleep: the same curve's area from when you fell asleep to the end of the first 6 hours of sleep, or to waking if sooner (Oura's bedtime end, else when you fell asleep plus the time asleep), in ‰ × hours, and the hours at 0.05 ‰ or more. "none" when the alcohol was gone by the time you fell asleep. Rough, for comparing your own nights; on the night's summary, in the export and in Substances and sleep.
- Caffeine left at sleep onset: everything you had in the 24 h before, halved every 4 h (EFSA's average for healthy adults; 2–8 h, faster in smokers), or by your own half-life once Settings → Substances uses one. A marker for comparing nights, not a blood level.
- Your normal = your last 60 nights from the same device without alcohol (10 g or more in the 12 h before you fell asleep) or a late substance, unless it is your pattern (see Marked nights), and none after a day you marked not logged for substances, looked for in the 120 days before; 7 are needed. 60 nights even out the night-to-night swing, and 120 days keep last season out. HRV is compared on the log scale, in % and in SDs. It's back when it's within 0.5 SD of your normal (the readiness note's smallest worthwhile change); counting stops at the next night that doesn't count toward your normal (something that affects sleep, or a night after a day marked not logged), and after 7 nights.
- Next day: steps and food (drinks left out) against the median of your last 28 usual days, leaving out the evening and the day after nights out and marked nights. The next gym session within 72 h: each exercise's e1RM against its own 6-week trend, the median over at least 2 exercises. Shown only; Gym doesn't change.
- Marked nights: at least 10 g of alcohol (about one drink) in the 12 h before you fell asleep, any nicotine in the 6 h before (about three of its ~2 h half-lives; a product's Late within sets its own), late caffeine (your late-caffeine level or more left at sleep onset, or a big dose close to sleep), or a late dose of an item with Affects sleep on. They're left out of the HRV baseline and the 7-night average behind the readiness note and the deload check, of Today's HRV comparison and of the meal suggestion's usual evenings, so a night out isn't read as training fatigue. Per substance: one that was late on more than 1 in 4 of the 60 recorded nights before is your pattern, and its nights count.
- Today's card the next morning says one line: "Stimulant taken late" (nicotine, caffeine or a negative item; "Stimulants" for several), "Sleep aid taken" (a positive item late on under half of the 60 nights before), or "Sleep may be affected" (both). The names are on the night's page. What you took during a night out is listed with the night out there, not counted into the card's line. The card shows only with a line, drinks or a night out.
- The readiness note only warns when your HRV trends low on unmarked nights. Your strength trend is left as it is.
- Why: in a lab study, 0.5 and 1.0 g of alcohol per kg before bed raised heart rate and lowered HRV during sleep, more with the larger dose (Sagawa 2011); in daily life even the lowest intake lowered sleep HRV (Pietilä 2018).

### Substances and sleep

- Pick a substance and a sleep metric. Each night is compared with your own normal (your last 60 nights from the same device that aren't left out as marked (alcohol or a late substance, unless it is your pattern: see Marked nights), within the 120 days before), so a slow change such as getting fitter or the season doesn't look like an effect. HRV is in %, heart rate is your lowest in sleep, deep and REM sleep and the time to fall asleep in minutes.
- It starts on the day of your first log on the Substances tab (a coffee, nicotine, a drink or a night out): nights before that are unknown, not "no alcohol". After that, a night with nothing logged counts as none, unless you marked the day not logged for substances: that night is left out before nights with and without are counted, and the card says how many ("3 nights left out: substances not logged"). Nights with no sleep recorded are left out. It looks back over the period you pick: 90 days, 180 days or a year.
- A night with alcohol has at least 10 g (about one drink) logged before it; with nicotine, at least one; with late caffeine, caffeine still in your body at sleep onset (halved every 4 h, or by your own half-life once Settings → Substances uses one) at or above the caffeine-free night level's upper number, or a big dose close to sleep (see Caffeine). A clean night has no alcohol, no nicotine, caffeine at sleep onset under its lower number and no big dose. The level is in Settings → Substances: Conservative (under 25 mg; 50 mg or more), Normal (under 50 mg; 75 mg or more) or Liberal (under 75 mg; 100 mg or more). Nights in between count for neither.
- With fewer than 5 nights with it, or fewer than 5 clean nights: each night with it is compared with the clean nights in the same period on which you went to bed within 2 hours of the same time. You see the average difference, the range and how many nights. No p-values: with this few nights a yes-or-no "significant" would mislead, and the range shows how much the nights differ.
- From 5 and 5 on: one Bayesian regression over all the nights, sleep number = standard drinks + nicotine + caffeine left (per 100 mg) + bedtime, so each effect is adjusted for the others. Each effect starts at 'no effect', with effects up to about one usual night-to-night swing per drink (or 100 mg, or unit) counted as plausible; your nights pull it from there. 'Likely … to …' is the 95 % range it probably lies in; when it includes 0, your nights can't tell the direction yet. When under 90 % of the answer is your nights, a line below says how much. Anything you never had is left out of the model, and How it's worked out says so.
- Alcohol has a second input, the alcohol during sleep (‰ × hours over the first 6 hours of sleep, Night summary), in the same regression next to standard drinks, once every night analysed has it (it needs your biological sex assigned at birth and a weigh-in). Its result shows under standard drinks: per ‰ × hour, each adjusted for the other. Before 5 and 5 nights it isn't compared. It's then worked out again at 0.10 and 0.20 ‰ an hour; when the direction differs, or the 95 % range includes 0 at one rate and not another, the card says it depends on how fast you clear alcohol. What else differs counts the nights with alcohol with none left by sleep and with some left: fewer than 5 of either is too few to separate the two. It tests a hypothesis: no study has used this area as an input.
- On the chart each dot is a night with the other inputs moved to your averages, the line is the fitted effect and the band its 95 % range. Before 5 and 5 nights the dots are each night's difference from its matched nights. Tap a dot to see which night it is.
- Alcohol, nicotine, late caffeine, a long night and a late bedtime usually come together, so the numbers show what tends to happen on such nights, not which one caused it. The table counts nights per combination: to tell two apart you need nights with one but not the other, and fewer than 5 is too few. The correlations show how closely alcohol, bedtime and the night's length (start or first drink to last drink) go together.
- The estimated BAC at sleep onset isn't used here; the alcohol inputs are what you logged and the alcohol during sleep worked out from it.

### Supplements and sleep

- Every supplement or medicine you've logged in the last year is in the same picker, compared the same way: nights you took it (in the waking day before the sleep) against nights you didn't. The same name is the same item, as a tablet or a food.
- Each item starts on the day of its own first log: earlier nights are unknown. After that, a day without a log is a night without it, AM and PM items too, so the nights without a daily item are the days you forgot or stopped. A day marked not logged for substances leaves its night out; the card counts it with the others left out that way. Days you forget may not be ordinary days (travel, a rush), so they aren't a clean comparison either.
- Nights out are left out, and so are nights with alcohol (10 g or more) or nicotine without one, so they don't drive the difference; How it's worked out says how many. Caffeine left at sleep onset and bedtime are taken into account in the regression.
- Fewer than 5 nights with it or 5 without: each night with it against the nights without it in the same period and within 2 hours of the same bedtime, as for alcohol: the average difference, the range and how many nights. From 5 and 5: the same Bayesian regression, sleep number = taken + caffeine left (per 100 mg) + bedtime, starting from 'no effect', with a 95 % range.
- Last dose usually … before sleep is the median on the nights with it: a description, not a suggestion.
- You take some things because of how you feel: pain, a cold, a bad night coming. That reason can change your sleep by itself (confounding by indication), so a difference may come from the reason, not the item. Items taken together can't be told apart without nights with one but not the other; under 5 is too few.
- What research would lead you to expect, directions only: melatonin shortened the time to fall asleep by about 7 minutes and lengthened sleep by about 8 minutes across 19 trials (Ferracioli-Oda 2013); for magnesium the evidence is of low quality, three small trials in older adults (Mah & Pitre 2021). Nothing per medicine: medicines vary too much.
- A supplement with Affects sleep on marks the nights after a late dose, and they leave the other supplements' comparisons (and, unless it is your pattern, the HRV baselines and the readiness note); other supplements never mark a night. Show in Insights off keeps it out of Insights → Substances and sleep (its own comparison, and the names taken together on other items'). Its logs, micronutrients and the export keep it; the night summary lists it while Affects sleep is on.

### A supplement's two switches (2026-11-21)

- Affects sleep (2026-11-25) has Effect, Negative (a stimulant) or Positive (a sleep aid); Late within, in hours before sleep, starting at 9; and an optional Half-life. Without a half-life a dose within the hours is late. With one, the doses add up: what is left at sleep onset, in usual doses (each dose × 0.5^(hours before sleep ÷ half-life), looking back 5 half-lives or the hours, whichever is longer), is late at or above what one dose leaves at the typed hours. One dose alone is late exactly within the hours either way. With a strength, the card says the level: 100 mg, 9 hours and an 8-hour half-life give "Late: 45.9 mg or more still in your body when you fall asleep." With Several ingredients on there is no one strength, so the card leaves that line out.
- A late night leaves your HRV normals, the readiness note, the deload check, Today's HRV comparison, the meal suggestion's usual evenings and the night summary's normal, unless the item was late on more than 1 in 4 of the 60 recorded nights before: then it is your normal and its nights stay in (the card's last line says which, "Late on 2 of your last 60 nights: …"). The other analyses (Substances and sleep, Last meal and sleep, other supplements' comparisons) leave a late night out either way. Recent nights lists it.
- Such an item's As needed tile shows from when a dose counts as late tonight, against your usual bedtime, after its dose and rounded down to the half hour ("5 mg, late from 13:00" for 13:14). Once what you took already makes tonight late, the words stay the same, with the time one dose would count from if nothing were taken (your bedtime minus the item's hours). Library lists these items under Affects sleep.
- Show in Insights off keeps it out of Insights → Substances and sleep (its own comparison, and the names taken together on other items'). Its logs, micronutrients and the export keep it; the night summary lists it while Affects sleep is on.
- Both are on the item's edit card (Substances → Library, or an ingredient with Supplement on in Food). The hours are saved as typed, more than 0 and at most 24, with at most 2 decimals (the half-life: more than 0, at most 100); a wrong value is refused. Items with the same name share their logs, so the longest hours count, and the name is hidden only when every item of it is off.
- Why hours per item (your choice, 2026-11-21): a long-acting stimulant taken in the morning is still active at bedtime, so alcohol's 12 hours would miss it; a short-acting one needs fewer.
