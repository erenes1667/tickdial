import Foundation
import Testing
@testable import Tickdial

@Test func urgencyTurnsAmberAtTenMinutesAndHotAtOne() {
    // Each change takes 0.6 s. It never rests in between: the half-way blend is muddy.
    #expect(urgency(secondsLeft: 12 * 60) == 0)
    #expect(urgency(secondsLeft: 600) == 0)
    #expect(abs(urgency(secondsLeft: 599.7) - 0.25) < 0.001)
    #expect(urgency(secondsLeft: 599.4) == 0.5)
    #expect(urgency(secondsLeft: 300) == 0.5)
    #expect(urgency(secondsLeft: 60) == 0.5)
    #expect(urgency(secondsLeft: 59.4) == 1)
    #expect(urgency(secondsLeft: 5) == 1)
}

@Test func secondsTakeOverFromSixMinutesNotFromAFiveOhOneNobodySaw() {
    let c = countdown(secondsLeft: 299.9)
    #expect(c.text == "5:00" && c.previous == "6m")
}

@Test func countdownSwitchesToSecondsInTheLastFiveMinutes() {
    #expect(countdown(secondsLeft: 79 * 60).text == "1h 19m")
    #expect(countdown(secondsLeft: 78 * 60 + 1).text == "1h 19m")
    #expect(countdown(secondsLeft: 301).text == "6m")
    #expect(countdown(secondsLeft: 300).text == "5:00")
    #expect(countdown(secondsLeft: 59.2).text == "1:00")
    #expect(countdown(secondsLeft: 0.4).text == "0:01")
}

@Test func countdownKnowsWhatItIsRollingFromAndHowLongAgo() {
    let seconds = countdown(secondsLeft: 241.8)
    #expect(seconds.text == "4:02" && seconds.previous == "4:03")
    #expect(abs(seconds.sinceChange - 0.2) < 0.001)
    let minutes = countdown(secondsLeft: 20 * 60 - 3)
    #expect(minutes.text == "20m" && minutes.previous == "21m")
    #expect(abs(minutes.sinceChange - 3) < 0.001)
}

@Test func theStartSaysNowThenCountsUpThenCountsDown() {
    let (start, end) = (t("04 19:00"), t("04 19:45"))
    func at(_ s: String) -> (String, String) {
        let r = reading(start: start, end: end, now: t(s))
        return (r.caption, r.value.text)
    }
    #expect(at("04 18:59:59") == ("Starts in", "0:01"))
    #expect(at("04 19:00:00") == ("Starting", "Now"))   // never "46m" for a 45 minute meeting
    #expect(at("04 19:00:12") == ("Started", "+0:12"))   // not to be mistaken for time to go
    #expect(at("04 19:05:01") == ("Ends in", "40m"))
}

@Test func theDialRunsClockwiseWithItsGapAtTheBottom() {
    let day = t("04 12:00")...t("04 22:00")
    #expect(dialAngle(t("04 12:00"), in: day) == 120)   // lower left
    #expect(dialAngle(t("04 17:00"), in: day) == 270)   // straight up
    #expect(dialAngle(t("04 22:00"), in: day) == 420)   // lower right
    #expect(dialAngle(t("04 23:00"), in: day) == 420)   // clamped
}

// MARK: readability, for every colour the moving background can pass through

@Test(arguments: [Skin.dark, Skin.light])
func textStaysReadableOnEveryBackgroundColour(_ s: Skin) {
    for mesh in s.meshes {
        for stop in mesh {
            #expect(contrast(s.text.over(s.track.over(stop)), s.track.over(stop)) >= 7, "answer on \(stop)")
            for face in [stop, s.glass.over(stop)] {
                #expect(contrast(s.text.over(face), face) >= 7, "\(face)")
                #expect(contrast(s.secondary.over(face), face) >= 4.5, "\(face)")
                #expect(contrast(s.tertiary.over(face), face) >= 4.5, "\(face)")
            }
        }
    }
    for ((accent, fill), mesh) in zip(zip(s.accents, s.fills), s.meshes) {
        #expect(contrast(s.onFill, fill) >= 4.5, "label on \(fill)")
        for stop in mesh { #expect(contrast(accent, stop) >= 3, "\(accent) on \(stop)") }
    }
    // Join before it is due (calm mood only, see below): accent words on a faint wash of the accent.
    for stop in s.meshes[0] {
        let wash = s.accents[0].opacity(0.14).over(stop)
        #expect(contrast(s.accents[0], wash) >= 4.5, "quiet Join on \(stop)")
    }
    #expect(contrast(s.onThumb, s.thumb) >= 4.5)
    // The Next / Now row: small words in the mood colour on a wash of it, plain or hovered.
    for (mood, mesh) in zip([0, 0.5, 1], s.meshes) {
        for stop in mesh {
            for face in [stop, s.glass.over(stop)] {
                let wash = s.accent(urgency: mood).opacity(0.14).over(face)
                #expect(contrast(s.ink(urgency: mood), wash) >= 4.5, "mark on \(face)")
            }
        }
    }
    for mesh in s.meshes {
        for stop in mesh { #expect(contrast(s.error, stop) >= 4.5, "error on \(stop)") }
    }
}

@Test func meshColoursBlendBetweenTheThreeMoods() {
    let s = Skin.dark
    #expect(s.mesh(urgency: 0) == s.meshes[0])
    #expect(s.mesh(urgency: 0.5) == s.meshes[1])
    #expect(s.mesh(urgency: 1) == s.meshes[2])
    #expect(s.accent(urgency: 0.25).r > s.accents[0].r && s.accent(urgency: 0.25).r < s.accents[1].r)
    #expect(s.fill(urgency: 1) == s.fills[2])
}

// MARK: layout

@Test func overlappingMeetingsShareTheBandInTwoLanes() {
    let day = [meeting("Plan", "04 18:00", "04 19:00"), meeting("Call", "04 18:30", "04 19:00"),
               meeting("Next", "04 19:00", "04 19:30"), meeting("Late", "04 21:00", "04 21:30")]
    let lanes = lanes(day)
    #expect(lanes[day[0].id] == 0 && lanes[day[1].id] == 1)
    #expect(lanes[day[2].id] == nil)   // back to back is not an overlap
    #expect(lanes[day[3].id] == nil)
}

@Test func aShortListShowsEverythingAndALongOneEndsHalfWayThroughARow() {
    #expect(listHeight(today: 2, tomorrow: 2) == nil)
    #expect(listHeight(today: 3, tomorrow: 2) == nil)
    // Section headers are 27, rows 32. The cut is always inside a row, never after a header.
    #expect(listHeight(today: 5, tomorrow: 4) == 238)   // header, five rows, header, most of a row
    #expect(listHeight(today: 6, tomorrow: 4) == 211)       // header, five rows, most of the sixth
    #expect(listHeight(today: 0, tomorrow: 9) == 243)
}

@Test func joinIsOnlyQuietWhileTheMoodIsCalm() {
    #expect(joinPresence(secondsLeft: 3600) == (0, 0))
    #expect(joinPresence(secondsLeft: 600) == (0, 0))
    #expect(joinPresence(secondsLeft: 599) == (1, 0))
    #expect(joinPresence(secondsLeft: 299) == (1, 1))
    #expect(joinPresence(secondsLeft: -900) == (1, 1))   // late: still the loudest thing there
    for s in [599.0, 300, 61, 59, 1] {
        #expect(urgency(secondsLeft: s) > 0 && joinPresence(secondsLeft: s).solid == 1)
    }
}

@Test func theCountdownRingRefillsForTheLastMinute() {
    // Otherwise it is an almost empty circle just when it matters most.
    #expect(ringFraction(secondsLeft: 300) == 1)
    #expect(ringFraction(secondsLeft: 150) == 0.5)
    #expect(ringFraction(secondsLeft: 60) == 0.2)
    #expect(abs(ringFraction(secondsLeft: 59.6) - 59.6 / 60) < 0.001)
    #expect(ringFraction(secondsLeft: 30) == 0.5)
    #expect(ringFraction(secondsLeft: 3) == 0.05)
}
