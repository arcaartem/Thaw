//
//  MenuBarCommandDragPause.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3
//

import AppKit
import ThawConcurrency

/// On macOS 27.2.1, a capture breaks mouse routing in the menu bar, so a ⌘-drag there can't start (#1964).
@MainActor
final class MenuBarCommandDragPause {
    struct Input {
        var isCommandDown = false
        var isButtonDown = false
        var isPointerInMenuBar = false

        @MainActor static var current: Input {
            Input(
                isCommandDown: NSEvent.modifierFlags.contains(.command),
                isButtonDown: MouseHelpers.isButtonPressed(),
                isPointerInMenuBar: MouseHelpers.locationAppKit.map(isInMenuBar) ?? false
            )
        }

        private static func isInMenuBar(_ location: CGPoint) -> Bool {
            NSScreen.screens.contains { screen in
                let height = screen.getMenuBarHeight() ?? screen.menuBarHeightFallback
                return location.x >= screen.frame.minX && location.x <= screen.frame.maxX
                    && location.y <= screen.frame.maxY && location.y >= screen.frame.maxY - height
            }
        }
    }

    private let input: @MainActor () -> Input
    private let sleep: @MainActor (Duration) async throws -> Void
    private let press = TaskSlot()
    private var pressedInMenuBar = false

    init(input: @escaping @MainActor () -> Input, sleep: @escaping @MainActor (Duration) async throws -> Void) {
        self.input = input
        self.sleep = sleep
    }

    private var isActive: Bool {
        let input = input()
        return press.isRunning
            ? input.isCommandDown || input.isButtonDown
            : input.isCommandDown && input.isPointerInMenuBar
    }

    func waitUntilReleased() async {
        while isActive, !Task.isCancelled {
            guard (try? await sleep(.milliseconds(50))) != nil else { return }
        }
    }

    func followClick(inMenuBar: Bool, withCommand: Bool, follow: @escaping @MainActor (_ inMenuBar: Bool) -> Void) {
        guard (withCommand && inMenuBar) || isActive else { return follow(inMenuBar) }
        pressedInMenuBar = pressedInMenuBar || inMenuBar
        guard !press.isRunning else { return }
        press.replace { [weak self] ticket in
            await self?.waitUntilReleased()
            guard let self, press.isCurrent(ticket) else { return }
            let inMenuBar = pressedInMenuBar
            pressedInMenuBar = false
            follow(inMenuBar)
        }
    }

    func cancel() {
        press.cancel()
        pressedInMenuBar = false
    }
}
