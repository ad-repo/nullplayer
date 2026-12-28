import XCTest
@testable import NullPlayer

/// The pet's life: hunger, sleep, sickness, death and growth (`PetLife.swift`).
final class PetLifeTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private let hour: TimeInterval = 3600
    private let day = PetRules.day
    private let rules = PetRules()
    /// 07:00, as it wakes.
    private lazy var morning = calendar.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 7))!

    /// Hatched and full at `morning`.
    private func fullPet() -> PetLife {
        var life = PetLife(name: "Riff", born: morning)
        for _ in 0..<5 { life.eat(seconds: 1200, at: morning, calendar: calendar) }
        XCTAssertEqual(life.food, 1)
        return life
    }

    private func lived(_ life: PetLife, _ span: TimeInterval) -> PetLife {
        var life = life
        life.advance(to: life.clock + span, calendar: calendar)
        return life
    }

    func testAnEggWaitsForItsFirstMeal() {
        var egg = lived(PetLife(name: "Riff", born: morning), 100 * day)
        XCTAssertEqual(egg.stage(), .egg)
        XCTAssertEqual(egg.food, 0.5)
        egg.eat(seconds: 240, at: egg.clock, calendar: calendar)
        XCTAssertEqual(egg.stage(), .baby)
        XCTAssertEqual(egg.age, 0)
    }

    func testItEmptiesOverADayAndNotAsleep() {
        let evening = lived(fullPet(), 8 * hour)
        XCTAssertEqual(evening.food, 0.5, accuracy: 0.001)
        let bedtime = lived(fullPet(), 15 * hour)
        XCTAssertEqual(lived(bedtime, 9 * hour).food, bedtime.food - 1.0 / 16, accuracy: 0.001, "only 22:00 to 23:00 counts")
    }

    func testStepsMakeNoDifference() {
        var stepped = fullPet()
        for _ in 0..<(6 * 24 * 4) { stepped = lived(stepped, hour / 4) }
        let once = lived(fullPet(), 6 * day)
        XCTAssertEqual(stepped.starved, once.starved, accuracy: 0.01)
        XCTAssertEqual(stepped.age, once.age, accuracy: 0.01)
        XCTAssertEqual(once.age, 6 * day, accuracy: 0.01)
    }

    func testAnEmptyDayInStepsStarvesAllNightAsAnAdvance() {
        var stepped = fullPet()
        for _ in 0..<(16 * 240) { stepped = lived(stepped, 15) }   // 07:00 to 23:00 in 15 s steps
        for _ in 0..<(8 * 240) { stepped = lived(stepped, 15) }    // and the night
        let once = lived(fullPet(), 24 * hour)
        XCTAssertEqual(stepped.food, 0)
        XCTAssertEqual(stepped.starved, once.starved, accuracy: 0.01)
        XCTAssertEqual(once.starved, 8 * hour, accuracy: 0.01)
    }

    func testNeglectMakesItSickThenKillsIt() {
        let empty = 16 * hour  // from full at 07:00
        XCTAssertFalse(lived(fullPet(), empty + 4 * day - 1).isSick())
        XCTAssertTrue(lived(fullPet(), empty + 4 * day + 1).isSick())
        XCTAssertEqual(lived(fullPet(), empty + 7 * day - 1).stage(), .adult)
        let dead = lived(fullPet(), empty + 30 * day)
        XCTAssertEqual(dead.stage(), .dead)
        XCTAssertEqual(dead.age, empty + 7 * day, accuracy: 0.01, "it stops ageing when it dies")
    }

    func testAMealCuresASickPetButNotADeadOne() {
        var sick = lived(fullPet(), 6 * day)
        XCTAssertTrue(sick.isSick())
        sick.eat(seconds: 200, at: sick.clock, calendar: calendar)
        XCTAssertFalse(sick.isSick())
        XCTAssertEqual(sick.starved, 0)
        var dead = lived(fullPet(), 20 * day)
        dead.eat(seconds: 200, at: dead.clock, calendar: calendar)
        XCTAssertEqual(dead.stage(), .dead)
        XCTAssertEqual(dead.meals, 5)
    }

    func testTheSitterStopsTime() {
        var life = fullPet()
        life.hasSitter = true
        life = lived(life, 60 * day)
        XCTAssertEqual(life.food, 1)
        XCTAssertEqual(life.age, 0)
        life.hasSitter = false
        XCTAssertEqual(lived(life, 8 * hour).food, 0.5, accuracy: 0.001, "the time away is not caught up on")
    }

    func testAClockSetBackCostsNothing() {
        var life = lived(fullPet(), 4 * hour)
        let food = life.food
        life.advance(to: morning - 30 * day, calendar: calendar)
        XCTAssertEqual(life.food, food)
        XCTAssertLessThan(lived(life, 10 * hour).food, food, "it lives on from there")
    }

    func testALatePlayDoesNotTurnTheClockBack() {
        var life = lived(fullPet(), 10 * hour)
        let now = life.clock
        life.eat(seconds: 60, at: morning, calendar: calendar)
        XCTAssertEqual(life.clock, now)
    }

    func testMealsAreByLengthUpToALimit() {
        var life = lived(fullPet(), 12 * hour)
        let food = life.food
        life.eat(seconds: 120, at: life.clock, calendar: calendar)
        XCTAssertEqual(life.food, food + 2 * rules.foodPerMinute, accuracy: 0.001)
        life.eat(seconds: 7200, at: life.clock, calendar: calendar)
        XCTAssertEqual(life.food, food + 2 * rules.foodPerMinute + rules.mostFoodPerMeal, accuracy: 0.001)
    }

    func testListeningHatchesAnEggThenFeedsIt() {
        var life = PetLife(name: "Riff", born: morning)
        for second in 1...29 { life.listen(seconds: 1, at: morning + Double(second), calendar: calendar) }
        XCTAssertEqual(life.stage(), .egg)
        XCTAssertEqual(life.warmth(), 29.0 / 30, accuracy: 0.001)
        XCTAssertEqual(life.food, 0.5)
        life.listen(seconds: 1, at: morning + 30, calendar: calendar)
        XCTAssertEqual(life.stage(), .baby)
        let food = life.food
        for second in 31...330 { life.listen(seconds: 1, at: morning + Double(second), calendar: calendar) }
        XCTAssertEqual(life.food, food + 5 * rules.foodPerMinute - 300 / rules.fullToEmpty, accuracy: 0.001)
        XCTAssertEqual(life.meals, 0, "a meal is a finished track")
    }

    func testAFinishedTrackAlreadyHeardIsNotEatenTwice() {
        var life = lived(fullPet(), 8 * hour)
        let before = life
        life.finishMeal()
        XCTAssertEqual(life.food, before.food)
        XCTAssertEqual(life.secondsHeard, before.secondsHeard)
        XCTAssertEqual(life.meals, before.meals + 1)
        XCTAssertGreaterThan(life.mood, before.mood)
    }

    func testListeningCuresIt() {
        var sick = lived(fullPet(), 6 * day)
        sick.listen(seconds: 1, at: sick.clock, calendar: calendar)
        XCTAssertFalse(sick.isSick())
    }

    func testItGrowsUp() {
        XCTAssertEqual(lived(fullPet(), 2 * day - 1).stage(), .baby)
        XCTAssertEqual(lived(fullPet(), 2 * day).stage(), .teen)
        XCTAssertEqual(lived(fullPet(), 5 * day).stage(), .adult)
    }

    func testTheEggIsKeptWhollyOnAScreen() {
        let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 1000, y: 0, width: 500, height: 400)]
        let egg = CGRect(x: 1450, y: 10, width: 100, height: 120)
        XCTAssertEqual(TamagotchiMode.place(CGRect(x: 1390, y: 10, width: 100, height: 120), on: screens, fallback: screens[0]).minX, 1390)
        XCTAssertEqual(TamagotchiMode.place(egg.offsetBy(dx: -10, dy: 0), on: screens, fallback: screens[0]).minX, 1400)
        XCTAssertEqual(TamagotchiMode.place(egg.offsetBy(dx: 9000, dy: 0), on: screens, fallback: screens[0]), CGRect(x: 900, y: 10, width: 100, height: 120))
        XCTAssertEqual(PetEggSize.allCases.map(\.size.width), [116, 174, 232])
    }

    func testALifeSurvivesItsFile() throws {
        let life = lived(fullPet(), 3 * day)
        XCTAssertEqual(try JSONDecoder().decode(PetLife.self, from: JSONEncoder().encode(life)), life)
    }
}
