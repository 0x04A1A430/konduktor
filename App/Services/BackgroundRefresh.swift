//
//  BackgroundRefresh.swift
//  Konduktor — opportunistic background refresh for the Live Activity.
//
//  BGAppRefreshTask wakes the app for a few seconds when the system decides the
//  user is likely to look at it. That is exactly the moment the running Live
//  Activity must catch up with the current station without the app being opened.
//
//  No state is cached here: every run re-reads the persisted trip and delay from
//  `TripPersistenceStore` (the same files the widgets read) and re-evaluates the
//  trip with `TripEngine`. Failures are logged and swallowed — a background
//  wake-up must never take the app down.
//

import BackgroundTasks
import Foundation
import os
import Core

@MainActor
enum BackgroundRefresh {

    /// Must match `BGTaskSchedulerPermittedIdentifiers` in `project.yml`.
    static let taskIdentifier = "ru.journey.app.refresh"

    /// BGAppRefreshTask is one-shot: every run submits the next request.
    static let interval: TimeInterval = 15 * 60

    private static let logger = Logger(subsystem: "ru.journey.app", category: "BackgroundRefresh")

    // MARK: - Registration

    /// Call from `AppDelegate.application(_:didFinishLaunchingWithOptions:)`:
    /// registration must happen before that method returns, including launches
    /// the system starts in the background for this task.
    static func register() {
        let registered = BGTaskScheduler.shared.register(
            forTaskWithIdentifier: taskIdentifier,
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(refreshTask)
        }

        if !registered {
            logger.error("BGTaskScheduler registration failed for \(taskIdentifier, privacy: .public)")
        }
    }

    // MARK: - Scheduling

    /// Submits the next refresh request. Does nothing when no trip is active —
    /// there is no Live Activity to catch up with.
    static func schedule() {
        guard hasActiveTrip() else { return }

        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = SystemClock().now.addingTimeInterval(interval)

        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            logger.error("BGAppRefreshTask submit failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Drops the pending request when the trip ends.
    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
    }

    // MARK: - Task

    /// The launch handler runs off the main thread; the actual work (disk read,
    /// engine evaluation, Live Activity update) is `@MainActor` like the store.
    nonisolated private static func handle(_ task: BGAppRefreshTask) {
        let work = Task { @MainActor in
            // Re-submit first: the chain must survive a failed refresh.
            schedule()
            let success = refresh()
            task.setTaskCompleted(success: success)
        }
        task.expirationHandler = {
            work.cancel()
        }
    }

    /// Re-evaluates the persisted trip and syncs the Live Activity.
    @MainActor
    private static func refresh() -> Bool {
        let store = TripPersistenceStore()

        guard let trip = store.loadCurrentTrip() else {
            logger.debug("No persisted trip — nothing to refresh")
            return true
        }

        let delay = store.loadDelay()
        let now = SystemClock().now

        guard !TripReversal.isFinished(trip, now: now, delay: delay) else {
            logger.debug("Persisted trip already finished — cancelling refresh")
            cancel()
            return true
        }

        let runtime = TripEngine.evaluate(trip: trip, now: now, delay: delay)
        LiveActivityService.shared.startOrUpdate(runtime: runtime, delayMinutes: delay?.minutes ?? 0)
        return true
    }

    // MARK: - State

    /// A trip that has not finished yet, read straight from the shared files.
    private static func hasActiveTrip() -> Bool {
        let store = TripPersistenceStore()
        guard let trip = store.loadCurrentTrip() else { return false }
        return !TripReversal.isFinished(trip, now: SystemClock().now, delay: store.loadDelay())
    }
}
