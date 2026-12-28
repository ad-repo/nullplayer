import Foundation

/// Every number the pet lives by.
struct PetRules {
    static let day: TimeInterval = 86400

    /// Waking hours from full to empty: one day, its quiet hours aside.
    var fullToEmpty: TimeInterval = 16 * 3600
    var moodToEmpty: TimeInterval = 32 * 3600
    /// It sleeps between these hours and does not get hungrier.
    var sleepsAt = 23, wakesAt = 7
    var sickAfter = 4 * day
    var diesAfter = 7 * day
    /// Music an egg hears before it hatches.
    var hatchesAfter: TimeInterval = 30
    var foodPerMinute = 0.04
    /// The most one play feeds it when it is eaten whole (`eat`), not as it is heard.
    var mostFoodPerMeal = 0.35
    /// A track of unknown length counts as this long.
    var unknownMeal: TimeInterval = 180
    var moodPerMeal = 0.15
    var hungryBelow = 0.25
    var teenAt = 2 * day
    var adultAt = 5 * day
}

/// A pet's life: what it has eaten and how long it has gone without. Time only moves by `advance(to:)`.
struct PetLife: Codable, Equatable {
    enum Stage: String, Codable { case egg, baby, teen, adult, dead }

    var name: String
    /// How far this life has been lived.
    private(set) var clock: Date
    private(set) var hatched = false
    /// Lived time since hatching; the pet sitter's time is not in it.
    private(set) var age: TimeInterval = 0
    /// 0 empty, 1 full.
    private(set) var food = 0.5
    private(set) var mood = 0.5
    /// How long it has been empty.
    private(set) var starved: TimeInterval = 0
    private(set) var died = false
    private(set) var meals = 0
    private(set) var secondsHeard: TimeInterval = 0
    /// With a sitter, time passes it by.
    var hasSitter = false

    init(name: String, born: Date) {
        self.name = name
        clock = born
    }

    func stage(_ rules: PetRules = PetRules()) -> Stage {
        if died { return .dead }
        if !hatched { return .egg }
        return age >= rules.adultAt ? .adult : age >= rules.teenAt ? .teen : .baby
    }

    func isSick(_ rules: PetRules = PetRules()) -> Bool { !died && starved >= rules.sickAfter }
    func isHungry(_ rules: PetRules = PetRules()) -> Bool { hatched && !died && food < rules.hungryBelow }

    /// Lives up to `now`. A clock set back costs nothing: the life goes on from there.
    mutating func advance(to now: Date, rules: PetRules = PetRules(), calendar: Calendar = .current) {
        defer { clock = now }
        guard now > clock, hatched, !died, !hasSitter else { return }
        var at = clock
        while at < now, !died {
            let asleep = Self.isAsleep(at, rules, calendar)
            let turn = calendar.nextDate(after: at, matching: DateComponents(hour: asleep ? rules.wakesAt : rules.sleepsAt, minute: 0, second: 0),
                                         matchingPolicy: .nextTime) ?? now
            let end = min(turn, now)
            live(end.timeIntervalSince(at), asleep: asleep, rules)
            at = end
        }
    }

    private mutating func live(_ span: TimeInterval, asleep: Bool, _ rules: PetRules) {
        // Awake, it runs down until it is empty; from there on it starves, asleep or not.
        let untilEmpty = food <= 0 ? 0 : asleep ? span : min(span, food * rules.fullToEmpty)
        let starving = min(span - untilEmpty, rules.diesAfter - starved)
        if !asleep {
            food = untilEmpty < span ? 0 : max(0, food - span / rules.fullToEmpty)
            // Short steps leave float dust here, which would read as food all night: starvation would stop.
            if food < 1e-9 { food = 0 }
            mood = max(0, mood - span / rules.moodToEmpty)
        }
        starved += starving
        age += untilEmpty + starving
        if starved >= rules.diesAfter { died = true }
    }

    /// It hears `seconds` of music as they play. Enough of it hatches the egg.
    mutating func listen(seconds: TimeInterval, at date: Date, rules: PetRules = PetRules(), calendar: Calendar = .current) {
        feed(heard: seconds, food: seconds / 60 * rules.foodPerMinute, at: date, rules, calendar)
    }

    /// A whole play it did not hear as it went, ending at `date`.
    mutating func eat(seconds: TimeInterval, at date: Date, rules: PetRules = PetRules(), calendar: Calendar = .current) {
        let heard = seconds > 0 ? seconds : rules.unknownMeal
        feed(heard: heard, food: min(rules.mostFoodPerMeal, heard / 60 * rules.foodPerMinute), at: date, rules, calendar)
        finishMeal(rules: rules)
    }

    /// A track played to its end, whose food it already had by listening.
    mutating func finishMeal(rules: PetRules = PetRules()) {
        guard !died else { return }
        meals += 1
        mood = min(1, mood + rules.moodPerMeal)
    }

    private mutating func feed(heard: TimeInterval, food more: Double, at date: Date, _ rules: PetRules, _ calendar: Calendar) {
        // A play written down late does not turn the clock back.
        if date > clock { advance(to: date, rules: rules, calendar: calendar) }
        guard !died else { return }
        secondsHeard += heard
        hatched = hatched || secondsHeard >= rules.hatchesAfter
        guard hatched else { return }
        food = min(1, food + more)
        starved = 0
    }

    /// How near an egg is to hatching, 0 to 1.
    func warmth(_ rules: PetRules = PetRules()) -> Double { hatched ? 1 : min(1, secondsHeard / rules.hatchesAfter) }

    static func isAsleep(_ date: Date, _ rules: PetRules = PetRules(), _ calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= rules.sleepsAt || hour < rules.wakesAt
    }
}
