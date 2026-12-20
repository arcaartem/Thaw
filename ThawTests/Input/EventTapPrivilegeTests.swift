//
//  EventTapPrivilegeTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3
//

import Foundation
import notify
import Testing
@testable import Thaw

@Suite("Event tap privilege")
struct EventTapPrivilegeTests {
    @Test("Without Accessibility nothing is asked of the window server")
    func untrusted() {
        var asked = false
        let refuses = EventTapPrivilege.refuses(isTrusted: false) {
            asked = true
            return false
        }
        #expect(!refuses)
        #expect(!asked)
    }

    @Test("A trusted process is refused only when the window server turns a new tap down", arguments: [true, false])
    func trusted(opensTap: Bool) {
        #expect(EventTapPrivilege.refuses(isTrusted: true) { opensTap } == !opensTap)
    }

    @Test("A change notice runs the handler once per delay, and not after cancelling", .timeLimit(.minutes(1)))
    @MainActor
    func changeNotice() async {
        let notice = "com.stonerl.Thaw.tests.\(UUID().uuidString)"
        var cancelledCalls = 0
        let cancelled = EventTapPrivilege.onChange(of: notice, delays: [.zero]) { cancelledCalls += 1 }
        cancelled.cancel()

        var calls = 0
        let (finished, continuation) = AsyncStream.makeStream(of: Void.self)
        let subscription = EventTapPrivilege.onChange(of: notice, delays: [.zero, .zero, .zero]) {
            calls += 1
            if calls == 3 {
                continuation.finish()
            }
        }
        notify_post(notice)
        for await _ in finished {}
        await Task.yield()
        subscription.cancel()

        #expect(calls == 3)
        #expect(cancelledCalls == 0)
    }
}
