//
//  EventTapPrivilege.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import ApplicationServices
import Combine
import CoreGraphics
import Foundation
import MenuBarModel
import notify
import os.lock
import Synchronization

nonisolated enum EventTapPrivilege {
    static let changeNotice = "com.apple.tcc.access.changed"
    static let recheckDelays: [Duration] = [.zero, .milliseconds(250), .seconds(1)]

    private static let refused = Atomic<Bool>(false)
    private static let diagLog = DiagLog(category: "EventTap")

    static var allowsFiltering: Bool {
        !refused.load(ordering: .relaxed) && AXIsProcessTrusted()
    }

    static func confirmsFiltering() -> Bool {
        if refused.load(ordering: .relaxed) {
            probe()
        }
        return allowsFiltering
    }

    static func probe() {
        let isRefused = refuses(isTrusted: AXIsProcessTrusted(), opensTap: opensEmptyTap)
        if isRefused {
            diagLog.error("The window server refuses new event taps although AXIsProcessTrusted() is true")
        }
        refused.store(isRefused, ordering: .relaxed)
    }

    static func refuses(isTrusted: Bool, opensTap: () -> Bool) -> Bool {
        isTrusted && !opensTap()
    }

    private static func opensEmptyTap() -> Bool {
        let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .defaultTap,
            eventsOfInterest: 0,
            callback: { _, _, event, _ in Unmanaged.passUnretained(event) },
            userInfo: nil
        )
        guard let port else { return false }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        return true
    }

    static func onChange(
        of notice: String = changeNotice,
        delays: [Duration] = recheckDelays,
        _ handler: @escaping @MainActor () -> Void
    ) -> AnyCancellable {
        let rechecks = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)
        var token = NOTIFY_TOKEN_INVALID
        let status = notify_register_dispatch(notice, &token, .main) { _ in
            let task = Task { @MainActor in
                for delay in delays {
                    guard await (try? Task.sleep(for: delay)) != nil else { return }
                    handler()
                }
            }
            rechecks.withLock { pending in
                pending?.cancel()
                pending = task
            }
        }
        if status != NOTIFY_STATUS_OK {
            diagLog.error("Could not watch \(notice) (status \(status)); permission changes are only seen by the periodic check")
        }
        let registered = token
        return AnyCancellable {
            notify_cancel(registered)
            rechecks.withLock { pending in
                pending?.cancel()
                pending = nil
            }
        }
    }
}
