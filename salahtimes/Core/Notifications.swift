//
//  Notificatioins.swift
//  salahtimes
//
//  Created by ykp on 4/10/25.
//

import Foundation
import AppKit
import UserNotifications

func showAlert(messageText: String, informativeText: String) {
    let alert = NSAlert()
    alert.messageText = messageText
    alert.informativeText = informativeText
    alert.alertStyle = .warning
    alert.addButton(withTitle: "OK")
    alert.runModal() // Show the alert
}

func scheduleNotification(title: String = "Hello!", body: String = "THis is the message body of the notification", identifier: String, date: DateComponents) {
    // Configure the notification's payload.
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = UNNotificationSound.default

    // Deliver the notification in five seconds.
    let trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: false)
    let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger) // Schedule the notification.
    
    let center = UNUserNotificationCenter.current()
    
    // Request permission to send notifications
    center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
        DispatchQueue.main.async {
            if granted {
                // Add the notification request to the notification center
                center.add(request) { error in
                    if let error = error {
                        print("Error adding notification request: \(error.localizedDescription)")
                    }
                }
            } else if let error = error {
                print("Notification permission error: \(error.localizedDescription)")
            }
        }
    }
}
