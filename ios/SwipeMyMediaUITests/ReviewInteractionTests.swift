import XCTest

// Debug-only fixture uses an in-memory database and never modifies a real photo library.
final class ReviewInteractionTests:XCTestCase {
    private func launch()->XCUIApplication{
        let app=XCUIApplication()
        app.launchEnvironment["SWIPE_UI_FIXTURE"]="1"
        app.launch()
        return app
    }
    private func setMode(_ mode:String,app:XCUIApplication){
        app.buttons["review.mode"].tap()
        let choice=app.buttons[mode]
        XCTAssertTrue(choice.waitForExistence(timeout:4))
        choice.tap()
    }
    func testAdjacentQueueControlsAndNativeOptOutInList() {
        let app=launch()
        setMode("List",app:app)
        let first=app.buttons["review.select.fixture-9"]
        XCTAssertTrue(first.waitForExistence(timeout:5))
        first.tap()
        XCTAssertFalse(app.staticTexts["preview.asset.fixture-9"].exists)
        let adjacent=app.buttons["review.preview.fixture-8"]
        XCTAssertTrue(adjacent.waitForExistence(timeout:4));adjacent.tap()
        XCTAssertTrue(app.staticTexts["preview.asset.fixture-8"].waitForExistence(timeout:4))
        app.buttons["Back"].tap()
        let reset=app.buttons["review.return.fixture-9"]
        XCTAssertTrue(reset.waitForExistence(timeout:4));reset.tap()
        let alert=app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout:4))
        XCTAssertTrue(alert.buttons["Mark as unsorted"].exists)
        XCTAssertTrue(alert.buttons["Mark as unsorted and don’t ask again for individual files"].exists)
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(reset.exists)
        reset.tap()
        alert.buttons["Mark as unsorted and don’t ask again for individual files"].tap()
        let gone=NSPredicate(format:"exists == false")
        expectation(for:gone,evaluatedWith:reset);waitForExpectations(timeout:5)
        let second=app.buttons["review.return.fixture-8"]
        XCTAssertTrue(second.waitForExistence(timeout:4));second.tap()
        expectation(for:gone,evaluatedWith:second);waitForExpectations(timeout:5)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
    func testGridPreviewAndSelectRouteToDistinctIDs(){
        let app=launch()
        setMode("Grid",app:app)
        let select=app.buttons["review.select.fixture-9"]
        XCTAssertTrue(select.waitForExistence(timeout:5))
        select.tap()
        XCTAssertFalse(app.staticTexts["preview.asset.fixture-9"].exists)
        let preview=app.buttons["review.preview.fixture-8"]
        XCTAssertTrue(preview.waitForExistence(timeout:4));preview.tap()
        XCTAssertTrue(app.staticTexts["preview.asset.fixture-8"].waitForExistence(timeout:4))
        app.buttons["Back"].tap()
        XCTAssertTrue(select.exists)
    }
    func testDetailedReviewKeepsSelectionOnPreviewReturnAndModeChange(){
        let app=launch()
        // The isolated fixture starts in Detailed mode. Small scroll steps avoid
        // skipping a tall card on a smaller simulator.
        XCTAssertTrue(app.buttons["review.mode"].waitForExistence(timeout:5))
        let scroll=app.scrollViews.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout:5))
        func reveal(_ element:XCUIElement){
            for _ in 0..<8 where !element.isHittable{
                scroll.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.75))
                    .press(forDuration:0.05,thenDragTo:scroll.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.35)))
            }
        }
        let select=app.buttons["review.select.fixture-9"]
        reveal(select)
        XCTAssertTrue(select.waitForExistence(timeout:5))
        XCTAssertTrue(select.isHittable);select.tap()
        XCTAssertFalse(app.staticTexts["preview.asset.fixture-9"].exists)
        let summary=app.staticTexts["review.selection.summary"]
        let oneSelected=NSPredicate(format:"label BEGINSWITH %@", "1 selected /")
        expectation(for:oneSelected,evaluatedWith:summary);waitForExpectations(timeout:5)
        let preview=app.buttons["review.preview.fixture-8"]
        reveal(preview)
        XCTAssertTrue(preview.waitForExistence(timeout:5))
        XCTAssertTrue(preview.isHittable);preview.tap()
        XCTAssertTrue(app.staticTexts["preview.asset.fixture-8"].waitForExistence(timeout:5))
        XCTAssertFalse(app.staticTexts["preview.asset.fixture-9"].exists)
        app.buttons["Back"].tap()
        expectation(for:oneSelected,evaluatedWith:summary);waitForExpectations(timeout:5)
        setMode("List",app:app)
        expectation(for:oneSelected,evaluatedWith:summary);waitForExpectations(timeout:5)
    }
    func testGuideContextReturnsToGuide(){
        let app=launch()
        app.buttons["Guide"].tap()
        let settings=app.descendants(matching:.any).matching(identifier:"guide.settings-link").firstMatch
        for _ in 0..<4 where !settings.isHittable{app.swipeUp()}
        XCTAssertTrue(settings.waitForExistence(timeout:5));settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout:5))
        app.navigationBars["Settings"].buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["How it works"].waitForExistence(timeout:5))
    }
    func testSortedHistoryAndSelectedReset(){
        let app=launch()
        app.buttons["Home"].tap()
        let history=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@", "catalog.history.")).firstMatch
        for _ in 0..<5 where !history.isHittable{app.swipeUp()}
        XCTAssertTrue(history.waitForExistence(timeout:5));history.tap()
        setMode("List",app:app)
        for id in 0..<4{
            let button=app.buttons["review.select.fixture-\(id)"]
            for _ in 0..<4 where !button.isHittable{app.swipeUp()}
            XCTAssertTrue(button.exists);button.tap()
        }
        let reset=app.buttons["Reset selected sorting status"]
        XCTAssertTrue(reset.exists);reset.tap()
        let alert=app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout:4));alert.buttons["Reset"].tap()
        let first=app.buttons["review.select.fixture-0"]
        expectation(for:NSPredicate(format:"exists == false"),evaluatedWith:first);waitForExpectations(timeout:5)
        for id in 0..<4{XCTAssertFalse(app.buttons["review.select.fixture-\(id)"].exists)}
        XCTAssertTrue(app.buttons["review.select.fixture-4"].waitForExistence(timeout:5))
    }

    func testViewerSmallDragThenTwoDecisionsAndUndo(){
        let app=launch()
        app.buttons["Home"].tap()
        let main=app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@", "catalog.open.")).firstMatch
        for _ in 0..<5 where !main.isHittable{app.swipeUp()}
        XCTAssertTrue(main.waitForExistence(timeout:5));main.tap()
        let a=app.descendants(matching:.any).matching(identifier:"sorting.asset.fixture-10").firstMatch
        let b=app.descendants(matching:.any).matching(identifier:"sorting.asset.fixture-11").firstMatch
        XCTAssertTrue(a.waitForExistence(timeout:5))
        a.coordinate(withNormalizedOffset:CGVector(dx:0.45,dy:0.5)).press(forDuration:0.05,thenDragTo:a.coordinate(withNormalizedOffset:CGVector(dx:0.50,dy:0.5)))
        XCTAssertTrue(a.exists);XCTAssertFalse(b.exists)
        a.coordinate(withNormalizedOffset:CGVector(dx:0.20,dy:0.5)).press(forDuration:0.05,thenDragTo:a.coordinate(withNormalizedOffset:CGVector(dx:0.80,dy:0.5)))
        XCTAssertTrue(b.waitForExistence(timeout:5))
        b.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.20)).press(forDuration:0.05,thenDragTo:b.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.80)))
        expectation(for:NSPredicate(format:"exists == false"),evaluatedWith:b);waitForExpectations(timeout:5)
        let undo=app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout:5));undo.tap()
        XCTAssertTrue(b.waitForExistence(timeout:5))
    }
}
