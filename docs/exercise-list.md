# The built-in exercise list (Specimen)

_Built 2026-11-12 (the Train templates plan, step 2; the history before
2026-11-20 is in a private repo), for you to check. The list itself is `HealthCore/ExerciseCatalog.swift`; a test
(`HealthCoreTests/ExerciseCatalogTests.swift`) fails if this table and the
code differ, and if an entry uses a muscle or equipment the app doesn't
know._

**How it works.** The exercise picker (in a workout and in the template
editor) shows these movements under "All exercises", below your own.
Tapping a movement opens its equipment chips; tapping a chip adds that
variant as an ordinary exercise of yours, named as the Strong import names
them: "Bicep Curl (Dumbbell)", "Squat (Smith Machine)", "Skullcrusher (EZ
Bar)". A bodyweight one has no suffix ("Pull Up"), and neither does a name
that already says its equipment ("Kettlebell Swing"). A variant you already
have (same name, ignoring case and extra spaces) isn't offered; a movement
you have in every variant leaves the list. Its muscles are stored with the
exercise, and its weight step is the equipment's: Dumbbell 2 kg; Machine,
Cable, Smith machine 5 kg; the rest 2.5 kg. Machine on a bodyweight
movement (Pull Up, Chin Up, Dip) is the assisted machine.

**Muscles.** "Muscle" counts 1 set per hard set; "Also works" counts the
share shown, ½ unless the evidence says more or less (decided
2026-11-24): every pulldown and pull-up grip gives the biceps ¾,
the back squat the glutes ¾, and holding the weight on pulls, every row
(upright and rear-delt rows too), the straight-arm pulldown, deadlifts
and shrugs gives the forearms ¼ (the last 12 added 2026-12-07, for
exercises added after that). Grip variants keep the same
shares. Your own changes to an exercise's shares replace these. Abs
(2026-11-26) come only from the three ab movements at the end (crunch, leg
raise, rollout): no other movement credits them, not even squats or
deadlifts.

<!-- list:start -->
| Movement | Muscle (1 set) | Also works (share of a set) | Equipment |
|---|---|---|---|
| Bench Press | Chest | Triceps ½, Front delts ½ | Barbell, Dumbbell, Smith machine, Machine |
| Incline Bench Press | Chest | Front delts ½, Triceps ½ | Barbell, Dumbbell, Smith machine, Machine |
| Decline Bench Press | Chest | Triceps ½ | Barbell, Dumbbell, Smith machine |
| Chest Press | Chest | Triceps ½, Front delts ½ | Machine |
| Floor Press | Chest | Triceps ½ | Barbell, Dumbbell |
| Chest Fly | Chest | Front delts ½ | Dumbbell, Cable, Machine |
| Incline Chest Fly | Chest | Front delts ½ | Dumbbell, Cable |
| Cable Crossover | Chest | Front delts ½ | Cable |
| Push Up | Chest | Triceps ½, Front delts ½ | Bodyweight |
| Chest Dip | Chest | Triceps ½, Front delts ½ | Bodyweight, Machine |
| Pullover | Back | Chest ½ | Dumbbell, Cable |
| Pull Up | Back | Biceps ¾, Forearms ¼ | Bodyweight, Machine |
| Wide Grip Pull Up | Back | Biceps ¾, Forearms ¼ | Bodyweight, Machine |
| Neutral Grip Pull Up | Back | Biceps ¾, Forearms ¼ | Bodyweight, Machine |
| Chin Up | Back | Biceps ¾, Forearms ¼ | Bodyweight, Machine |
| Lat Pulldown | Back | Biceps ¾, Forearms ¼ | Cable, Machine |
| Wide Grip Lat Pulldown | Back | Biceps ¾, Forearms ¼ | Cable, Machine |
| Close Grip Lat Pulldown | Back | Biceps ¾, Forearms ¼ | Cable |
| Neutral Grip Lat Pulldown | Back | Biceps ¾, Forearms ¼ | Cable, Machine |
| Underhand Lat Pulldown | Back | Biceps ¾, Forearms ¼ | Cable, Machine |
| Single Arm Lat Pulldown | Back | Biceps ¾, Forearms ¼ | Cable |
| Straight Arm Pulldown | Back | Forearms ¼ | Cable |
| Bent Over Row | Back | Biceps ½, Rear delts ½, Forearms ¼ | Barbell, Dumbbell |
| Underhand Bent Over Row | Back | Biceps ½, Rear delts ½, Forearms ¼ | Barbell |
| Pendlay Row | Back | Biceps ½, Rear delts ½, Forearms ¼ | Barbell |
| One Arm Row | Back | Biceps ½, Rear delts ½, Forearms ¼ | Dumbbell, Cable, Kettlebell |
| Seated Row | Back | Biceps ½, Rear delts ½, Forearms ¼ | Cable, Machine |
| Wide Grip Seated Row | Back | Biceps ½, Rear delts ½, Forearms ¼ | Cable, Machine |
| T Bar Row | Back | Biceps ½, Rear delts ½, Forearms ¼ | Barbell, Machine |
| Chest Supported Row | Back | Biceps ½, Rear delts ½, Forearms ¼ | Dumbbell, Machine |
| Inverted Row | Back | Biceps ½, Rear delts ½, Forearms ¼ | Bodyweight, Smith machine |
| Shrug | Back | Forearms ¼ | Barbell, Dumbbell, Smith machine, Machine |
| Rack Pull | Back | Glutes ½, Hamstrings ½, Forearms ¼ | Barbell |
| Overhead Press | Front delts | Triceps ½, Side delts ½ | Barbell, Dumbbell, Smith machine, Kettlebell |
| Seated Shoulder Press | Front delts | Triceps ½, Side delts ½ | Dumbbell, Machine |
| Arnold Press | Front delts | Side delts ½, Triceps ½ | Dumbbell |
| Push Press | Front delts | Triceps ½, Quads ½ | Barbell, Dumbbell |
| Landmine Press | Front delts | Chest ½, Triceps ½ | Barbell |
| Front Raise | Front delts | – | Dumbbell, Cable, Barbell |
| Lateral Raise | Side delts | – | Dumbbell, Cable, Machine |
| Upright Row | Side delts | Back ½, Forearms ¼ | Barbell, Dumbbell, Cable, EZ bar |
| Reverse Fly | Rear delts | Back ½ | Dumbbell, Cable, Machine |
| Face Pull | Rear delts | Back ½ | Cable |
| Rear Delt Row | Rear delts | Back ½, Biceps ½, Forearms ¼ | Dumbbell, Cable |
| Bicep Curl | Biceps | Forearms ½ | Dumbbell, Barbell, EZ bar, Cable, Machine |
| Hammer Curl | Biceps | Forearms ½ | Dumbbell, Cable |
| Preacher Curl | Biceps | – | Dumbbell, Barbell, EZ bar, Machine |
| Incline Curl | Biceps | – | Dumbbell |
| Concentration Curl | Biceps | – | Dumbbell |
| Spider Curl | Biceps | – | Dumbbell, EZ bar |
| Bayesian Curl | Biceps | – | Cable |
| Triceps Pushdown | Triceps | – | Cable |
| Rope Triceps Pushdown | Triceps | – | Cable |
| Reverse Grip Triceps Pushdown | Triceps | – | Cable |
| Overhead Triceps Extension | Triceps | – | Dumbbell, Cable, EZ bar |
| Skullcrusher | Triceps | – | EZ bar, Barbell, Dumbbell |
| Close Grip Bench Press | Triceps | Chest ½, Front delts ½ | Barbell, Smith machine |
| Triceps Dip | Triceps | Chest ½, Front delts ½ | Bodyweight, Machine |
| Diamond Push Up | Triceps | Chest ½, Front delts ½ | Bodyweight |
| Triceps Kickback | Triceps | – | Dumbbell, Cable |
| Reverse Curl | Forearms | Biceps ½ | Barbell, EZ bar, Dumbbell, Cable |
| Wrist Curl | Forearms | – | Barbell, Dumbbell, Cable |
| Reverse Wrist Curl | Forearms | – | Barbell, Dumbbell |
| Farmer's Carry | Forearms | Back ½ | Dumbbell, Kettlebell |
| Dead Hang | Forearms | Back ½ | Bodyweight |
| Squat | Quads | Glutes ¾ | Barbell, Smith machine, Dumbbell |
| Front Squat | Quads | Glutes ½ | Barbell, Smith machine |
| Goblet Squat | Quads | Glutes ½ | Dumbbell, Kettlebell |
| Hack Squat | Quads | Glutes ½ | Machine, Barbell |
| Pendulum Squat | Quads | Glutes ½ | Machine |
| Leg Press | Quads | Glutes ½ | Machine |
| Seated Leg Press | Quads | Glutes ½ | Machine |
| Leg Extension | Quads | – | Machine |
| Bulgarian Split Squat | Quads | Glutes ½ | Dumbbell, Barbell, Smith machine, Bodyweight |
| Lunge | Quads | Glutes ½ | Dumbbell, Barbell, Bodyweight |
| Reverse Lunge | Quads | Glutes ½ | Dumbbell, Barbell, Bodyweight |
| Walking Lunge | Quads | Glutes ½ | Dumbbell, Bodyweight |
| Step Up | Quads | Glutes ½ | Dumbbell, Bodyweight |
| Thruster | Quads | Front delts ½, Glutes ½, Triceps ½ | Barbell, Dumbbell, Kettlebell |
| Romanian Deadlift | Hamstrings | Glutes ½, Forearms ¼ | Barbell, Dumbbell, Smith machine |
| Single Leg Romanian Deadlift | Hamstrings | Glutes ½, Forearms ¼ | Dumbbell, Kettlebell |
| Stiff Leg Deadlift | Hamstrings | Glutes ½, Forearms ¼ | Barbell, Dumbbell |
| Good Morning | Hamstrings | Glutes ½, Back ½ | Barbell, Smith machine |
| Lying Leg Curl | Hamstrings | – | Machine |
| Seated Leg Curl | Hamstrings | – | Machine |
| Standing Leg Curl | Hamstrings | – | Machine, Cable |
| Nordic Curl | Hamstrings | – | Bodyweight |
| Glute Ham Raise | Hamstrings | Glutes ½ | Bodyweight |
| Deadlift | Glutes | Hamstrings ½, Quads ½, Back ½, Forearms ¼ | Barbell, Dumbbell, Kettlebell |
| Sumo Deadlift | Glutes | Quads ½, Hamstrings ½, Back ½, Forearms ¼ | Barbell |
| Hip Thrust | Glutes | Hamstrings ½ | Barbell, Machine, Smith machine, Bodyweight |
| Glute Bridge | Glutes | Hamstrings ½ | Barbell, Bodyweight |
| Kettlebell Swing | Glutes | Hamstrings ½ | Kettlebell |
| Back Extension | Glutes | Hamstrings ½ | Bodyweight, Machine |
| Glute Kickback | Glutes | Hamstrings ½ | Cable, Machine |
| Hip Abduction | Glutes | – | Machine, Cable |
| Standing Calf Raise | Calves | – | Machine, Smith machine, Dumbbell, Bodyweight |
| Seated Calf Raise | Calves | – | Machine |
| Single Leg Calf Raise | Calves | – | Dumbbell, Bodyweight |
| Calf Press | Calves | – | Machine |
| Crunch | Abs | – | Bodyweight, Cable, Machine |
| Hanging Leg Raise | Abs | – | Bodyweight |
| Ab Wheel Rollout | Abs | – | Bodyweight |
<!-- list:end -->
