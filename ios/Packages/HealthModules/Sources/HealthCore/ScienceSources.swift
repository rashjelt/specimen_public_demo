// What each science number shown in the app's text is based on (the user's
// request, 2026-11-24): Insights → How the app works → Sources. Values come
// from the constants themselves; a constant stated in a basis line is tied to
// it by scripts/how-numbers.test.ts, which fails until the sentence is re-checked.
// docs/how-the-app-works.md "Sources" lists exactly these entries
// (ScienceSourcesTests); scripts/how-basis.test.ts checks that every study
// the app's text names has an entry. Research notes: docs/decisions.md
// 2026-11-24 "Sources".
import Foundation

/// How a number rests on research, from the strongest to the weakest.
public enum SourceKind: String, Sendable {
  case study = "From a study"
  case guideline = "From a guideline"
  case workedOut = "Worked out from studies"
  case estimate = "An estimate (not enough study data)"
}

public struct SourceStudy: Sendable, Hashable {
  /// How far it was read when the entry was written (the docs list only).
  public enum Read: String, Sendable {
    case fullText = "full text"
    /// Open, but only the abstract and the table or passage behind the number were read.
    case passage = "the parts used"
    case paywalled = "abstract only, paywalled"
  }

  public let name: String
  public let url: String
  public let read: Read

  init(_ name: String, _ url: String, _ read: Read) {
    self.name = name
    self.url = url
    self.read = read
  }
}

public struct ScienceSource: Sendable, Identifiable {
  public let id: String
  public let title: String
  public let value: String
  public let kind: SourceKind
  /// One to three sentences: what the studies found and how the number follows.
  public let basis: String
  public let studies: [SourceStudy]
}

/// One How area's numbers, titled as on How the app works.
public struct SourceArea: Sendable, Identifiable {
  public let id: String
  public let title: String
  public let sources: [ScienceSource]
}

public enum ScienceSources {
  private typealias S = SourceStudy
  private static func n(_ x: Double) -> String { Format.kg(x) }
  /// Up to three decimals (0.085 kcal/kg a set).
  private static func n3(_ x: Double) -> String { Format.fmt(x, min: 0, max: 3) }
  /// Up to five decimals (Forrest's 0.01213 per BMI unit).
  private static func n5(_ x: Double) -> String { Format.fmt(x, min: 0, max: 5) }

  public static let areas: [SourceArea] = [
    SourceArea(id: "activity", title: "Activity and calories", sources: [
      ScienceSource(
        id: "resting", title: "Resting calories", value: "Mifflin–St Jeor", kind: .study,
        basis: "Worked out from your weight, height, age and sex with a formula made from the resting energy of 498 healthy adults aged 19 to 78, of normal weight and obese.",
        studies: [S("Mifflin 1990", "https://doi.org/10.1093/ajcn/51.2.241", .paywalled)]),
      ScienceSource(
        id: "digestion", title: "Digestion", value: "\(n(Energy.tefShare * 100)) % of food", kind: .study,
        basis: "On a mixed diet, digesting food uses about 10 % of the energy eaten. More protein or alcohol raises it and more fat lowers it; the app uses the average.",
        studies: [S("Westerterp 2004", "https://pmc.ncbi.nlm.nih.gov/articles/PMC524030/", .fullText)]),
      ScienceSource(
        id: "gym-kcal", title: "Gym session calories",
        value: "\(n3(ActivityMinutes.gymKcalPerKgSet.leg)) kcal/kg a leg set, \(n3(ActivityMinutes.gymKcalPerKgSet.upper)) other sets",
        kind: .workedOut,
        basis: "Leg sets cost about twice upper-body sets in breathing studies; the total follows the number of sets, not the rest between them. A warm-up counts \(n(ActivityMinutes.gymWarmupShare)) of a set.",
        studies: [
          S("João 2021", "https://doi.org/10.3389/fspor.2021.797604", .passage),
          S("Farinatti 2016", "https://pmc.ncbi.nlm.nih.gov/articles/PMC4882463/", .passage),
          S("Mazzetti 2011", "https://pmc.ncbi.nlm.nih.gov/articles/PMC4738920/", .passage),
          S("Reis 2017", "https://doi.org/10.1371/journal.pone.0181311", .passage),
          S("Scott 2014", "https://wnus.usz.edu.pl/public_files/6/articles/1/175/1/337.pdf", .passage),
        ]),
      ScienceSource(
        id: "gym-met", title: "Gym session limit and fallback",
        value: "at most \(n(ActivityMinutes.gymMaxMet)) MET; \(n(ActivityMinutes.gymMinMet)) MET with no sets", kind: .workedOut,
        basis: "At most the hardest weight training in the Compendium of Physical Activities (\(n(ActivityMinutes.gymMaxMet)) MET, vigorous lifting); a session logged without sets counts as several exercises of 8 to 15 reps (\(n(ActivityMinutes.gymMinMet)) MET). One MET is the energy used at rest.",
        studies: [S("Herrmann 2024", "https://pmc.ncbi.nlm.nih.gov/articles/PMC10818145/", .fullText)]),
      ScienceSource(
        id: "watch-gym", title: "The Watch on lifting", value: "141 vs 299 kcal", kind: .study,
        basis: "In 62 men lifting for 34 minutes, measured breathing gave 141 kcal while the Apple Watch said 299. That's why a session logged in Gym replaces the Watch's count.",
        studies: [S("Lee 2026", "https://pmc.ncbi.nlm.nih.gov/articles/PMC13120158/", .fullText)]),
    ]),
    SourceArea(id: "food", title: "Food", sources: [
      ScienceSource(
        id: "nnr", title: "Micronutrient targets", value: "NNR 2023", kind: .guideline,
        basis: "Recommended and adequate intakes for your age and sex, from the Nordic Nutrition Recommendations 2023.",
        studies: [S("NNR 2023", "https://doi.org/10.6027/nord2023-003", .passage)]),
      ScienceSource(
        id: "upper", title: "Upper levels", value: "EFSA", kind: .guideline,
        basis: "The most a day that is unlikely to harm an adult, from the European Food Safety Authority's overview. For magnesium and folic acid (methylfolate too), its levels cover only supplements and added forms, so only supplements count. Vitamin A's covers retinol from food too, but food data gives vitamin A as one number with carotenes, so only supplements count there as well.",
        studies: [S("EFSA 2025", "https://www.efsa.europa.eu/sites/default/files/2024-05/ul-summary-report.pdf", .fullText)]),
      ScienceSource(
        id: "biotin", title: "Biotin estimates", value: "4 foods", kind: .study,
        basis: "The food tables have no biotin for egg, broccoli, strawberry and tomato, so these use a study that measured it. They show under Estimates from studies on an ingredient.",
        studies: [S("Staggs 2004", "https://pmc.ncbi.nlm.nih.gov/articles/PMC1450323/", .passage)]),
      ScienceSource(
        id: "protein-day", title: "Protein a day",
        value: "\(n(Nutrition.proteinDayGPerKg.low))–\(n(Nutrition.proteinDayGPerKg.high)) g/kg", kind: .study,
        basis: "Muscle gains from training level off at about \(n(Nutrition.proteinDayGPerKg.low)) g per kg a day in a review of 49 trials (Morton 2018); \(n(Nutrition.proteinDayGPerKg.high)) is the top of its range. Spread over \(Nutrition.proteinMealsPerDay.low)–\(Nutrition.proteinMealsPerDay.high) meals of about \(n(Nutrition.proteinPerMealGPerKg)) g/kg (Schoenfeld & Aragon 2018).",
        studies: [
          S("Morton 2018", "https://pmc.ncbi.nlm.nih.gov/articles/PMC5867436/", .fullText),
          S("Schoenfeld & Aragon 2018", "https://pmc.ncbi.nlm.nih.gov/articles/PMC5828430/", .fullText),
        ]),
    ]),
    SourceArea(id: "training", title: "Gym", sources: [
      ScienceSource(
        id: "indirect", title: "Muscles worked indirectly", value: Muscles.fraction(Muscles.indirectShare), kind: .study,
        basis: "Studies were pooled to compare counting a set as 1, ½ or 0 for a muscle it works indirectly. ½ predicted muscle growth and strength best. Other shares weren't tested.",
        studies: [S("Pelland 2026", "https://doi.org/10.1007/s40279-025-02344-w", .fullText)]),
      ScienceSource(
        id: "pull-biceps", title: "Biceps in pulls", value: Muscles.fraction(ExerciseCatalog.pullBiceps), kind: .workedOut,
        basis: "In untrained men, lat pulldowns alone grew the biceps as much as curls (Gentil 2015), while rows grew them about half as much (Mannarino 2021). The grip didn't change how much the biceps worked in a pulldown (Lusk 2010). ¾ lies between.",
        studies: [
          S("Gentil 2015", "https://pmc.ncbi.nlm.nih.gov/articles/PMC4592763/", .fullText),
          S("Mannarino 2021", "https://doi.org/10.1519/JSC.0000000000003234", .fullText),
          S("Lusk 2010", "https://doi.org/10.1519/JSC.0b013e3181ddb0ab", .paywalled),
        ]),
      ScienceSource(
        id: "squat-glutes", title: "Glutes in squats", value: Muscles.fraction(ExerciseCatalog.squatGlutes), kind: .workedOut,
        basis: "Squats grew the glutes about as much as hip thrusts did (Plotkin 2023). Deep squats grew them more than the front of the thighs, half squats much less (Kubo 2019), so the share is more than ½ but not 1.",
        studies: [
          S("Plotkin 2023", "https://pmc.ncbi.nlm.nih.gov/articles/PMC10593473/", .fullText),
          S("Kubo 2019", "https://doi.org/10.1007/s00421-019-04181-y", .fullText),
        ]),
      ScienceSource(
        id: "grip-forearms", title: "Forearms when gripping", value: Muscles.fraction(ExerciseCatalog.gripForearms), kind: .estimate,
        basis: "In pulls, rows and deadlifts the forearms only hold the bar, so they count less than a muscle that moves the weight. No study has measured how much they grow from that.",
        studies: []),
      ScienceSource(
        id: "hard-sets", title: "Hard sets per muscle",
        value: "\(n(Muscles.hardSetBand.low))–\(n(Muscles.hardSetBand.high)) a week", kind: .workedOut,
        basis: "More sets a week grew muscles more; 10 or more did better than fewer, though that comparison was only a trend (Schoenfeld 2017). Over 20, muscles still grew more but by less per set, and strength levelled off sooner (Pelland 2026).",
        studies: [
          S("Schoenfeld 2017", "https://doi.org/10.1080/02640414.2016.1210197", .paywalled),
          S("Pelland 2026", "https://doi.org/10.1007/s40279-025-02344-w", .fullText),
        ]),
      ScienceSource(
        id: "rir", title: "Reps in reserve if not logged", value: n(Strength.assumedRir), kind: .estimate,
        basis: "Strength estimates assume a working set stopped 2 reps short of failure when no reps in reserve are logged. No study gives one value for everyone; switch on Show RIR to log your own.",
        studies: []),
      ScienceSource(
        id: "deload", title: "How often to deload", value: "every 4–\(Deload.longBlockWeeks) weeks", kind: .study,
        basis: "Deloads usually come every 4 to 6 weeks and last about a week (Bell 2023). In a survey of 246 strength and physique athletes they came every 5.6 weeks on average and lasted 6.4 days (Rogerson 2024). The app's \(Deload.recentWeeks)-week, \(n(Deload.highShare * 100)) % volume rule and the \(Deload.longBlockWeeks)-week reminder are its own method, set from these.",
        studies: [
          S("Bell 2023", "https://pmc.ncbi.nlm.nih.gov/articles/PMC10511399/", .fullText),
          S("Rogerson 2024", "https://pmc.ncbi.nlm.nih.gov/articles/PMC10948666/", .passage),
        ]),
      ScienceSource(
        id: "stall", title: "Not progressing", value: "under \(n(Deload.stallPctPerWeek)) % a week", kind: .estimate,
        basis: "Strength rising by less than 0.5 % a week counts as not progressing, so a slow creep or a zig-zag counts too, not only a drop. No study gives a cut-off.",
        studies: []),
    ]),
    SourceArea(id: "body", title: "Body", sources: [
      ScienceSource(
        id: "blood-pressure", title: "Blood pressure at home", value: "7 days", kind: .guideline,
        basis: "The Australian experts' protocol: 5 minutes seated first, the cuff on a bare upper arm at heart level, 2 readings 1 minute apart, morning and evening, for 7 days.",
        studies: [S("Sharman 2016", "https://www.racgp.org.au/afp/2016/january-february/how-to-measure-home-blood-pressure-recommendations", .fullText)]),
    ]),
    SourceArea(id: "sleep", title: "Sleep and recovery", sources: [
      ScienceSource(
        id: "hrv-average", title: "HRV against your normal", value: "\(Today.hrvAverageDays) days", kind: .workedOut,
        basis: "HRV (heart rate variability) swings from night to night, so studies of athletes judge it against an average of many days, not one night. The length, 14 days, is the app's choice. A weekly average is valid from 3 nights a week (Plews 2014), so the app needs \(Today.hrvAverageMin) nights of the \(Today.hrvAverageDays).",
        studies: [
          S("Plews 2013", "https://doi.org/10.1007/s40279-013-0071-8", .paywalled),
          S("Plews 2014", "https://journals.humankinetics.com/view/journals/ijspp/9/5/article-p783.xml", .paywalled),
        ]),
      ScienceSource(
        id: "regularity", title: "Sleep regularity bands",
        value: "\(n(SleepRegularity.sdBandsMin.0)), \(n(SleepRegularity.sdBandsMin.1)), \(n(SleepRegularity.sdBandsMin.2)) min",
        kind: .study,
        basis: "In 1,992 adults followed for about 5 years, a time of falling asleep that varied by over 90 minutes (standard deviation over 7 days) went with about twice the risk of heart disease and stroke of one varying by 30 minutes or less. The app counts 14 nights and leaves occasional late nights out, which the study didn't, so its bands are a guide.",
        studies: [S("Huang 2020", "https://pmc.ncbi.nlm.nih.gov/articles/PMC7237955/", .fullText)]),
      ScienceSource(
        id: "late-meal", title: "Late last meal", value: "under \(n(MealTiming.splitMin / 60)) h", kind: .study,
        basis: "In 793 students, eating within 3 hours of bed went with more night awakenings (1.4 times the odds, adjusted). A survey shows a link, not a cause.",
        studies: [S("Chung 2020", "https://pmc.ncbi.nlm.nih.gov/articles/PMC7215804/", .fullText)]),
    ]),
    SourceArea(id: "substances", title: "Substances", sources: [
      ScienceSource(
        id: "caffeine-half-life", title: "Caffeine half-life", value: "\(n(CaffeineClearance.halfLifeHours)) h", kind: .guideline,
        basis: "In healthy adults caffeine's half-life averages about 4 hours, from 2 to 8. Once your nights show your own, the app uses that.",
        studies: [S("EFSA 2015", "https://doi.org/10.2903/j.efsa.2015.4102", .passage)]),
      ScienceSource(
        id: "caffeine-levels", title: "Caffeine at sleep (Normal)",
        value: "\(n(CaffeineLevel.normalMg.free)), \(n(CaffeineLevel.normalMg.night)) mg", kind: .workedOut,
        basis: "Caffeine left at sleep onset: under 50 mg is a caffeine-free night, 75 mg or more late caffeine. About 50 mg left (100 mg 4 hours before bed) didn't change sleep (Gardiner 2025), about 140 mg (400 mg 6 hours before) did (Drake 2013). Studies disagree on less than that (Landolt 1995, Weibel 2021), so the levels are a working hypothesis.",
        studies: [
          S("Gardiner 2025", "https://pmc.ncbi.nlm.nih.gov/articles/PMC11985402/", .fullText),
          S("Drake 2013", "https://pmc.ncbi.nlm.nih.gov/articles/PMC3805807/", .passage),
          S("Landolt 1995", "https://doi.org/10.1016/0006-8993(95)00040-W", .paywalled),
          S("Weibel 2021", "https://pmc.ncbi.nlm.nih.gov/articles/PMC7907384/", .passage),
        ]),
      ScienceSource(
        id: "coffee-bed", title: "A big caffeine dose before bed",
        value:
          "\(n(CaffeineBigDose.large.mg)) mg within \(n(CaffeineBigDose.large.withinH)) h, \(n(CaffeineBigDose.medium.mg)) mg within \(n(CaffeineBigDose.medium.withinH)) h",
        kind: .study,
        basis: "Pooling 24 studies, to keep total sleep a coffee (107 mg) should be had at least 8.8 hours before bed and a pre-workout serving (217.5 mg) at least 13.2 hours; caffeine cut sleep by 45 minutes on average. A dose that big, closer to sleep, makes the night late whatever is left at sleep onset.",
        studies: [S("Gardiner 2023", "https://doi.org/10.1016/j.smrv.2023.101764", .paywalled)]),
      ScienceSource(
        id: "nicotine", title: "Nicotine before sleep", value: "\(n(Marks.nicotineHours)) h by default", kind: .workedOut,
        basis: "Nicotine's half-life is about 2 hours, and clear levels last 6 to 8 hours after the last cigarette (Benowitz 2009). Nicotine makes falling asleep slower and sleep lighter (Jaehne 2009).",
        studies: [
          S("Benowitz 2009", "https://pmc.ncbi.nlm.nih.gov/articles/PMC2953858/", .fullText),
          S("Jaehne 2009", "https://doi.org/10.1016/j.smrv.2008.12.003", .paywalled),
        ]),
      ScienceSource(
        id: "vape", title: "A vape session", value: "\(Intake.vapeSessionPuffs) puffs", kind: .workedOut,
        basis: "Smokers take 11 to 15 puffs per cigarette in a lab study (Higgins 2016), so a session is 12 puffs. In experienced vapers, 10 puffs gave about a quarter to a third of a cigarette's blood nicotine (Farsalinos 2014), so a session has less nicotine than a cigarette. Nicotine per puff depends on the liquid and the device.",
        studies: [
          S("Farsalinos 2014", "https://pmc.ncbi.nlm.nih.gov/articles/PMC3935206/", .fullText),
          S("Higgins 2016", "https://pmc.ncbi.nlm.nih.gov/articles/PMC5203959/", .passage),
        ]),
      ScienceSource(
        id: "standard-drink", title: "A standard drink", value: "\(n(Alcohol.standardDrinkG)) g", kind: .guideline,
        basis: "Finland's standard drink is 12 g of alcohol: about a small beer, a glass of wine or a shot of spirits.",
        studies: [S("Käypä hoito", "https://www.kaypahoito.fi/hoi50028", .fullText)]),
      ScienceSource(
        id: "alcohol-mark", title: "Alcohol before sleep",
        value: "\(n(Marks.alcoholG)) g in \(n(Marks.alcoholHours)) h", kind: .workedOut,
        basis: "In 4,098 Finnish employees, one or two drinks already raised heart rate and lowered HRV (heart rate variability) in the first 3 hours of sleep, more with more alcohol (Pietilä 2018). In a lab, effects grew with the dose (Sagawa 2011). 12 hours covers an evening's drinks; its length is the app's choice.",
        studies: [
          S("Pietilä 2018", "https://pmc.ncbi.nlm.nih.gov/articles/PMC5878366/", .fullText),
          S("Sagawa 2011", "https://doi.org/10.1111/j.1530-0277.2011.01558.x", .paywalled),
        ]),
      ScienceSource(
        id: "rem", title: "REM sleep and alcohol", value: "up to 0.5 g per kg", kind: .study,
        basis: "Pooling 27 studies, a low dose (up to 0.5 g per kg, about 3 Finnish standard drinks at 70 kg) already cut REM (rapid eye movement) sleep, and more alcohol cut it more.",
        studies: [S("Gardiner 2025", "https://doi.org/10.1016/j.smrv.2024.102030", .paywalled)]),
      ScienceSource(
        id: "elimination", title: "Alcohol cleared an hour", value: "\(n(Bac.eliminationPerHour)) ‰", kind: .study,
        basis: "People clear 0.10 to 0.35 ‰ an hour; 0.15 is a good average for moderate drinkers.",
        studies: [S("Jones 2010", "https://doi.org/10.1016/j.forsciint.2010.02.021", .paywalled)]),
      ScienceSource(
        id: "absorption", title: "Alcohol taken up over", value: "\(n(Bac.absorbMin)) min", kind: .workedOut,
        basis: "On an empty stomach blood alcohol peaked 36 minutes after spirits, 54 after wine and 62 after beer (Mitchell 2014), and within 45 minutes for 77 % of people (Jones 1991). A model of 72 people gives about 33 minutes fasted and 83 after food (Büsker 2023). 45 minutes fits drinks without food.",
        studies: [
          S("Mitchell 2014", "https://pmc.ncbi.nlm.nih.gov/articles/PMC4112772/", .fullText),
          S("Jones 1991", "https://doi.org/10.1520/JFS13040J", .paywalled),
          S("Büsker 2023", "https://doi.org/10.1002/jcph.2205", .fullText),
        ]),
      ScienceSource(
        id: "widmark", title: "Share of weight alcohol spreads into",
        value: "from your BMI; \(n(Bac.rMale)) men, \(n(Bac.rFemale)) women without a height", kind: .study,
        basis: "With your height, Forrest's formula: \(n5(Bac.forrestMale.intercept)) − \(n5(Bac.forrestMale.perBmi)) × BMI for men, \(n5(Bac.forrestFemale.intercept)) − \(n5(Bac.forrestFemale.perBmi)) × BMI for women (Searle 2015). In 173 men and 63 women it fit the women best and Watson's formula the men (Maskell 2019). Without a height, Widmark's factors from 1932, the basis of blood alcohol estimates (Posey 2007); newer measurements found higher factors (Sadler 2015), so that estimate may run a little high.",
        studies: [
          S("Searle 2015", "https://pmc.ncbi.nlm.nih.gov/articles/PMC4361698/", .passage),
          S("Maskell 2019", "https://europepmc.org/article/MED/30553124", .paywalled),
          S("Posey 2007", "https://doi.org/10.1385/FSMP:3:1:33", .paywalled),
          S("Sadler 2015", "https://doi.org/10.1016/j.jflm.2015.05.020", .paywalled),
        ]),
      ScienceSource(
        id: "alcohol-sleep-window", title: "Alcohol during sleep", value: "first \(n(AlcoholSleep.windowHours)) h", kind: .study,
        basis: "The estimate covers the first 6 hours of sleep, the stretch a lab study of 26 adults measured hour by hour: alcohol raised heart rate and lowered HRV (heart rate variability), most after the higher dose.",
        studies: [S("de Zambotti 2021", "https://pmc.ncbi.nlm.nih.gov/articles/PMC7819834/", .fullText)]),
    ]),
  ]

  /// The areas with only the numbers matching `query` (title, value, kind,
  /// basis or a study's name), case- and accent-insensitive; empty areas left out.
  public static func matching(_ query: String) -> [SourceArea] {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { return areas }
    func has(_ s: String) -> Bool { s.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    return areas.compactMap { a in
      let hits = a.sources.filter { s in
        has(a.title) || has(s.title) || has(s.value) || has(s.kind.rawValue) || has(s.basis)
          || s.studies.contains { has($0.name) }
      }
      return hits.isEmpty ? nil : SourceArea(id: a.id, title: a.title, sources: hits)
    }
  }

  /// The list in docs/how-the-app-works.md "Sources".
  public static var markdown: String {
    areas.map { a in
      let rows = a.sources.map { s in
        let refs = s.studies.map { "[\($0.name)](\($0.url)) (\($0.read.rawValue))" }
        return "- **\(s.title): \(s.value).** \(s.kind.rawValue). \(s.basis)"
          + (refs.isEmpty ? "" : " Sources: \(refs.joined(separator: ", ")).")
      }
      return (["### \(a.title)", ""] + rows).joined(separator: "\n")
    }.joined(separator: "\n\n")
  }
}
