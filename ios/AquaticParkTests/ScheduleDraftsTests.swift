import XCTest
@testable import AquaticPark

/// Unsaved edits in the schedule editor.
final class ScheduleDraftsTests: XCTestCase {
    private let a = Schedule(label: "A", start: Date(timeIntervalSince1970: 1_767_283_200), weekdays: [2, 4])
    private let b = Schedule(label: "B", start: Date(timeIntervalSince1970: 1_767_290_400))

    private func edit(_ drafts: inout ScheduleDrafts, _ label: String) {
        var draft = drafts.open!
        draft.schedule.label = label
        drafts.update(draft)
    }

    func testOpeningAnotherSwimKeepsAnUnsavedEdit() {
        var drafts = ScheduleDrafts()
        drafts.open(a); edit(&drafts, "Edited"); drafts.open(b)
        XCTAssertEqual(drafts.open?.schedule, b)
        XCTAssertTrue(drafts.isEdited(a.id))
        XCTAssertFalse(drafts.isEdited(b.id))
        drafts.open(a)
        XCTAssertEqual(drafts.open?.schedule.label, "Edited")
    }

    func testANewSwimLeftUnsavedOpensAgainWithAdd() {
        var drafts = ScheduleDrafts()
        let first = Schedule(start: a.start)
        drafts.add(first, listed: [a.id]); edit(&drafts, "New"); drafts.open(a)
        drafts.add(Schedule(start: b.start), listed: [a.id])
        XCTAssertEqual(drafts.open?.id, first.id)
        XCTAssertEqual(drafts.open?.schedule.label, "New")
        drafts.close(first.id)
        let second = Schedule(start: b.start)
        drafts.add(second, listed: [a.id])
        XCTAssertEqual(drafts.open?.schedule, second)
    }

    func testAnUnsavedEditOfASwimDeletedElsewhereOpensWithAdd() {
        var drafts = ScheduleDrafts()
        drafts.open(a); edit(&drafts, "Edited"); drafts.open(b)
        drafts.refresh([b])
        drafts.add(Schedule(start: b.start), listed: [b.id])
        XCTAssertEqual(drafts.open?.id, a.id)
        XCTAssertEqual(drafts.open?.schedule.label, "Edited")
    }

    func testAChangeFromAnotherDeviceOnlyReachesAnEditorWithoutEdits() {
        var drafts = ScheduleDrafts(), changed = a
        changed.label = "Changed elsewhere"
        drafts.open(a)
        drafts.refresh([changed, b])
        XCTAssertEqual(drafts.open?.schedule, changed)
        XCTAssertFalse(drafts.isEdited(a.id))
        edit(&drafts, "Mine")
        changed.label = "Changed again"
        drafts.refresh([changed, b])
        XCTAssertEqual(drafts.open?.schedule.label, "Mine")
    }

    func testCancelForgetsTheEditsOfOnlyThatSwim() {
        var drafts = ScheduleDrafts()
        drafts.open(a); edit(&drafts, "Edited A"); drafts.open(b); edit(&drafts, "Edited B")
        drafts.close(b.id)
        XCTAssertNil(drafts.open)
        XCTAssertFalse(drafts.isEdited(b.id))
        XCTAssertTrue(drafts.isEdited(a.id))
    }

    func testPuttingAValueBackIsNoLongerAnEdit() {
        var drafts = ScheduleDrafts()
        drafts.open(a); edit(&drafts, "Edited"); edit(&drafts, "A")
        XCTAssertFalse(drafts.isEdited(a.id))
    }

    func testTurningRepeatsOffAndOnKeepsTheDays() {
        var draft = ScheduleDraft(a)
        draft.setRepeats(false, now: a.start)
        XCTAssertFalse(draft.schedule.repeats)
        draft.setRepeats(true, now: a.start)
        XCTAssertEqual(draft.schedule.weekdays, [2, 4])
    }

    @MainActor func testSavingAnOpenSwimThatAnotherDeviceDeletedAddsItAsANewOne() {
        let suite = "ScheduleDraftsTests.\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ScheduleStore(cloud: nil, defaults: defaults, now: { self.a.start })
        store.save(a)
        var drafts = ScheduleDrafts()
        drafts.open(a); edit(&drafts, "Edited")
        store.delete(a.id)
        drafts.refresh(store.sessions)
        XCTAssertEqual(store.sessions, [])
        XCTAssertEqual(drafts.open?.schedule.label, "Edited")
        store.save(drafts.open!.schedule)
        XCTAssertEqual(store.sessions.map(\.label), ["Edited"])
        XCTAssertNotEqual(store.sessions.first?.id, a.id)
    }
}
