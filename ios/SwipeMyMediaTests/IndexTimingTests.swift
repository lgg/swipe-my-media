import XCTest
@testable import SwipeMyMedia
final class IndexTimingTests:XCTestCase{
    func testExactDeadlines(){
        XCTAssertEqual(IndexTiming.expiresAt(1,full:true),31)
        XCTAssertEqual(IndexTiming.expiresAt(1,full:false),11)
        XCTAssertTrue(IndexTiming.visible(10.999,deadline:11))
        XCTAssertFalse(IndexTiming.visible(11,deadline:11))
        XCTAssertFalse(IndexTiming.visible(1,deadline:nil))
    }
}
