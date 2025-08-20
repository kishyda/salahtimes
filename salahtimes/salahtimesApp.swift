//
//  salahtimesApp.swift
//  salahtimes
//
//  Created by ykp on 4/6/25.
//

import SwiftUI
import UserNotifications

@main
struct salahtimesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    var body: some Scene {
        Settings {}
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var menuBarController: MenuBarController?
    var activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.latencyCritical],
            reason: "Keep app active for scheduling"
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        Task { @MainActor in
            menuBarController = MenuBarController()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        print("App is about to quit")
        ProcessInfo.processInfo.endActivity(self.activity!)
    }

    @objc func handleWake() {
        if let activeTimers = menuBarController?.activeTimers {
            for timer in activeTimers {
                print("Cancelled timer \(timer)")
                timer.cancel()
            }
            menuBarController?.activeTimers.removeAll()
        }
        menuBarController?.updateStatusBarTitle()
    }
}
