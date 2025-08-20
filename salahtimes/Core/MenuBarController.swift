import Foundation
import Cocoa
import SwiftUI
import UserNotifications
import Dispatch

class MenuBarController: @unchecked Sendable {

    var statusItem: NSStatusItem!
    var menu: NSMenu!
    var menuDelegate: MenuDelegate! // Retain it here
    var locationFetcher: LocationFetcher?

    var dateItem: NSTextField!
    var progressBarItem: NSProgressIndicator!
    var timeLeftTextField: NSTextField!
    var times: Response?
    var timesarray: [PrayerTimes]!
    var activeTimers: [DispatchSourceTimer] = []

    var twentyFourHourTime: Bool! = true
    var enable24HourTimeItem: NSMenuItem!

    var manualLocation: Bool! = true
    var enableManualLocationItem: NSMenuItem!


    init() {
        menu = NSMenu()
        menuDelegate = MenuDelegate(menu: menu, parent: self)
        menu.delegate = menuDelegate
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        locationFetcher = LocationFetcher()
        start()
    }

    func start() {

        print("Initialization")

        Task { @MainActor () -> Void in

            times = await getTimes(locationFetcher!, checkForStoredTimes: true)
            if times == nil {
                showAlert(messageText: "Error", informativeText: "Was not able to get the prayer times. Check your internet, or check the prayer times api")
                NSApplication.shared.terminate(self)
                return
            }
            timesarray  = getTimesArray(times!)

            menu.addItem(createDateItem())
            menu.addItem(createLocationItem())
            menu.addItem(createTimeUntilNextPrayerItem())
            menu.addItem(createProgressBarItem())
            menu.addItem(createCompactPrayerTimeItem())
            menu.addItem(createTwentyFourHourTimeItem())
            menu.addItem(createReloadTimesItem())
            menu.addItem(createOpenConfigsFileItem())
            menu.addItem(createWriteDefaultConfigsFileItem())
            menu.addItem(createQuitItem())

            statusItem.menu = menu

            updateStatusBarTitle()
        }
    }

    lazy var updateStatusBarTitle: () -> Void = { [weak self] in
        guard let self = self else { return }

        let currenttime = UInt64(Date().timeIntervalSince1970)
        print("New iteration of updateStatusBarTitle closure")

        let dispatchSourceTimer = DispatchSource.makeTimerSource(queue: .main)
        self.activeTimers.append(dispatchSourceTimer)
        dispatchSourceTimer.schedule(
            deadline: .now() + .seconds(Int(Double(timesarray[8].unixepoch) - Date().timeIntervalSince1970)),
            leeway: .milliseconds(100)
        )
        dispatchSourceTimer.setEventHandler {
            Task { @MainActor in
                if Int(Date().timeIntervalSince1970 - Double(self.timesarray[8].unixepoch)) < 0 {
                    print("Not getting times")
                } else {
                    print("Getting new times, as the old times should be expired by now")
                    self.menu.removeAllItems()
                    self.dateItem = nil
                    self.progressBarItem = nil
                    self.timeLeftTextField = nil
                    self.times = nil
                    self.timesarray = nil
                    self.start()
                }
            }
        }
        dispatchSourceTimer.resume()

        for (index, prayer) in self.timesarray.enumerated() {
            if index == 0 && self.timesarray[0].unixepoch > currenttime {
                self.statusItem?.button?.title = prayer.name + " " + convert24HourTo12HourIfApplicable(prayer.time)
                print("Updated Title to \(prayer.name) at \(Date())")
            }
            if (index - 1) >= 0 && self.timesarray[index].unixepoch > currenttime && self.timesarray[index - 1].unixepoch < currenttime {
                self.statusItem?.button?.title = prayer.name + " " + convert24HourTo12HourIfApplicable(prayer.time)
                print("Updated Title to \(prayer.name) at \(Date())")
            }
            if index == 8 && self.timesarray[8].unixepoch < currenttime {
                self.statusItem?.button?.title = prayer.name + " " + convert24HourTo12HourIfApplicable(prayer.time)
                print("Updated Title to \(prayer.name) at \(Date())")
            }
            if UInt64(currenttime) < prayer.unixepoch {
                let timeToSleep = UInt64(prayer.unixepoch) - currenttime
                guard timeToSleep > 0 else {
                    print("Time has already passed for \(prayer.name)")
                    continue
                }

                let dispatchSourceTimer = DispatchSource.makeTimerSource(queue: .main)
                self.activeTimers.append(dispatchSourceTimer)
                dispatchSourceTimer.schedule(
                    deadline: .now() + .seconds(Int(timeToSleep)),
                    leeway: .milliseconds(100)
                )
                dispatchSourceTimer.setEventHandler {
                    print("Tried to update statusBar")
                    if let button = self.statusItem?.button {
                        if index + 1 <= 8 {
                            button.title = self.timesarray[index + 1].name + " " + self.convert24HourTo12HourIfApplicable(self.timesarray[index + 1].time)
                            print("Updated Title to \(prayer.name) at \(Date())")
                        }
                    }
                }
                dispatchSourceTimer.resume()
            }
        }

        let calendar = Calendar.current
        let now = Date()
        let fajrTimeSeconds = convertStringToSeconds(self.timesarray[0].time)

        for prayer in self.timesarray {
            let parts = prayer.time.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { continue }

            var components = calendar.dateComponents([.year, .month, .day], from: now)
            components.hour = parts[0]
            components.minute = parts[1]
            components.second = 0
            components.calendar = calendar
            components.timeZone = TimeZone.current

            if convertStringToSeconds(prayer.time) < fajrTimeSeconds {
                components.day = (components.day ?? 0) + 1
            }

            if Date().timeIntervalSince1970 > Double(prayer.unixepoch) {
                continue
            } else if !prayer.muted {
                print("Scheduling Notification for \(prayer.name)")
                scheduleNotification(
                    title: "\(prayer.name) has started",
                    body: "",
                    identifier: prayer.name,
                    date: components
                )
            } else {
                print("Removing Notification for \(prayer.name)")
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [prayer.name])
            }
        }

        let date = Date().timeIntervalSince1970
        let difference = timesarray[4].unixepoch - Int(date)
        let timeLeftUntilMaghrib = UInt64(difference >= 0 ? difference : 0)
        if difference < 0 {
            dateItem.stringValue = "\(times!.data.date.hijri.month.en) \(Int(times!.data.date.hijri.day)! + 1) \(times!.data.date.hijri.year)"
        } else if timeLeftUntilMaghrib > 0 {
            let dispatchSourceTimer = DispatchSource.makeTimerSource(queue: .main)
            self.activeTimers.append(dispatchSourceTimer)
            dispatchSourceTimer.schedule(
                deadline: .now() + .seconds(Int(timeLeftUntilMaghrib)),
                leeway: .milliseconds(100)
            )
            dispatchSourceTimer.setEventHandler {
                self.dateItem.stringValue = "\(self.times!.data.date.hijri.month.en) \(Int(self.times!.data.date.hijri.day)! + 1) \(self.times!.data.date.hijri.year)"
            }
            dispatchSourceTimer.resume()
        }
    }

    func createDateItem() -> NSMenuItem {
        let menuitem = NSMenuItem()
        dateItem = NSTextField(labelWithString: "\(times!.data.date.hijri.month.en) \(times!.data.date.hijri.day) \(times!.data.date.hijri.year)")
        dateItem.isSelectable = false
        dateItem.font = .systemFont(ofSize: 24, weight: .bold)
        dateItem.sizeToFit()

        let stackview = NSStackView()
        stackview.orientation = .horizontal
        stackview.alignment = .centerX
        stackview.translatesAutoresizingMaskIntoConstraints = false
        stackview.edgeInsets = .init(top: 8, left: 0, bottom: 0, right: 0)
        stackview.addArrangedSubview(dateItem)
        menuitem.view = stackview
        return menuitem
    }

    func createLocationItem() -> NSMenuItem {
        let menuitem = NSMenuItem()
        let locationitem = NSTextField(labelWithString: "")
        // FIX THIS. ONLY DO THIS IF LOCATION IS NOT MANUALLY SET
        Task { @MainActor in
            let location = await locationFetcher!.getCityAndCountry()
            locationitem.stringValue = location
        }

        locationitem.isSelectable = false
        locationitem.font = .systemFont(ofSize: 13, weight: .regular)
        locationitem.sizeToFit()

        let stackview = NSStackView()
        stackview.orientation = .horizontal
        stackview.alignment = .centerX
        stackview.translatesAutoresizingMaskIntoConstraints = false
        stackview.edgeInsets = .init(top: 8, left: 0, bottom: 0, right: 0)
        stackview.addArrangedSubview(locationitem)
        menuitem.view = stackview
        return menuitem
    }

    func createTimeUntilNextPrayerItem() -> NSMenuItem {
        let menuitem = NSMenuItem()

        var timeLeftInt: Int = 0
        for prayer in timesarray {
            let currenttime = Date().timeIntervalSince1970
            if UInt64(currenttime) < prayer.unixepoch {
                timeLeftInt = Int(prayer.unixepoch - Int(currenttime))
                let textView: NSTextField
                if timeLeftInt > 60 * 60 {
                    print("createTimeUntilNextPrayerItem: timeLeftInit is \(timeLeftInt)")
                    textView = NSTextField(labelWithString: String("Time left until \(prayer.name): \(String(format: "%d:%02d", timeLeftInt / 3600, timeLeftInt / 60 % 60 ))"))
                } else {
                    print("createTimeUntilNextPrayerItem: timeLeftInit is \(timeLeftInt)")
                    textView = NSTextField(labelWithString: String("Time left until \(prayer.name): \(String(format: "%dm", timeLeftInt / 60 ))"))
                }
                timeLeftTextField = textView

                textView.font = .systemFont(ofSize: 13, weight: .regular)

                let stackview = NSStackView()
                stackview.orientation = .horizontal
                stackview.alignment = .centerX
                stackview.translatesAutoresizingMaskIntoConstraints = false
                stackview.edgeInsets = .init(top: 8, left: 4, bottom: 8, right: 4)
                stackview.addArrangedSubview(textView)

                // textView.sizeToFit()

                menuitem.view = stackview
                return menuitem
            }
        }
        return menuitem
    }

    func createProgressBarItem() -> NSMenuItem {
        let menuitem = NSMenuItem()

        // Create the progress bar
        progressBarItem = NSProgressIndicator()
        progressBarItem.style = .bar
        progressBarItem.controlSize = .large
        progressBarItem.minValue = 0
        progressBarItem.maxValue = 1
        progressBarItem.doubleValue = 0
        progressBarItem.isIndeterminate = false

        // Set the height of the progress bar, but we'll constrain its width explicitly
        // progressBarItem.frame = NSRect(x: 0, y: 0, width: 100, height: 20)

        // Create an NSStackView to center the progress bar
        let stackView = NSStackView()
        stackView.orientation = .horizontal
        stackView.alignment = .centerX // Center the progress bar horizontally
        stackView.edgeInsets = NSEdgeInsets(top: 0, left: 30, bottom: 0, right: 30)
        stackView.spacing = 0
        stackView.translatesAutoresizingMaskIntoConstraints = false

        // Add the progress bar to the stack view
        stackView.addArrangedSubview(progressBarItem)

        // Set constraints on the stack view if necessary (optional)
        // stackView.widthAnchor.constraint(equalToConstant: 100).isActive = true

        // Set the stack view as the view for the menu item
        menuitem.view = stackView

        // Add the item to the menu
        return menuitem
    }

    func createPrayerTimeItem() -> NSMenuItem {
        let vStack = NSStackView()
        vStack.orientation = .vertical
        vStack.spacing = 0
        vStack.translatesAutoresizingMaskIntoConstraints = false
        for times in timesarray {
            let hStack = NSStackView()
            hStack.orientation = .horizontal
            hStack.edgeInsets = .init(top: 0, left: 8, bottom: 0, right: 8)
            hStack.layer?.borderWidth = 1

            let prayerTitle = NSTextField(labelWithString: times.name)
            prayerTitle.font = .systemFont(ofSize: 13, weight: .regular)
            hStack.addArrangedSubview(prayerTitle)

            let spacer = NSView()
            spacer.setContentHuggingPriority(.defaultHigh, for: .horizontal) // Make sure it takes available space
            spacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) // Allow it to shrink if needed
            hStack.addArrangedSubview(spacer)

            let prayerTime = NSTextField(labelWithString: times.time)
            prayerTime.font = .systemFont(ofSize: 13, weight: .regular)
            hStack.addArrangedSubview(prayerTime)

            vStack.addArrangedSubview(hStack)
        }
        let menuitem = NSMenuItem()
        menuitem.view = vStack
        return menuitem
    }

    func createCompactPrayerTimeItem() -> NSMenuItem {
        let hStack = NSStackView()
        hStack.orientation = .horizontal
        hStack.spacing = 8
        hStack.edgeInsets = .init(top: 8, left: 16, bottom: 8, right: 16)
        hStack.translatesAutoresizingMaskIntoConstraints = false

        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: 24).isActive = true

        hStack.addArrangedSubview(line)
        for times in timesarray {
            let vStack = NSStackView()
            vStack.orientation = .vertical
            vStack.edgeInsets = .init(top: 8, left: 24, bottom: 8, right: 24)

            let icon = NSImage(systemSymbolName: times.icon, accessibilityDescription: nil)
            vStack.addArrangedSubview(NSImageView(image: icon!))

            let prayerTitle = NSTextField(labelWithString: times.abbr)
            prayerTitle.font = .systemFont(ofSize: 13, weight: .regular)
            vStack.addArrangedSubview(prayerTitle)

            let prayerTime = NSTextField(labelWithString: convert24HourTo12HourIfApplicable(times.time))
            prayerTime.font = .systemFont(ofSize: 13, weight: .regular)
            vStack.addArrangedSubview(prayerTime)

            let notificationiconstring = times.muted ? "speaker.slash" :"speaker"

            let notificationbutton = NSButton(image: NSImage(systemSymbolName: notificationiconstring, accessibilityDescription: nil)!, target: self, action: #selector(toggleNotificationButton(_:)))
            notificationbutton.setAccessibilityLabel(times.name)
            notificationbutton.bezelStyle = .regularSquare
            notificationbutton.state = times.muted ? .on : .off
            notificationbutton.isBordered = false
            notificationbutton.isEnabled = true
            vStack.addArrangedSubview(notificationbutton)

            hStack.addArrangedSubview(vStack)

            let line = NSBox()
            line.boxType = .separator
            line.translatesAutoresizingMaskIntoConstraints = false
            line.heightAnchor.constraint(equalToConstant: 24).isActive = true

            hStack.addArrangedSubview(line)

        }

        let menuitem = NSMenuItem()
        menuitem.view = hStack
        return menuitem
    }

    func createTwentyFourHourTimeItem() -> NSMenuItem {
        enable24HourTimeItem = NSMenuItem(title: "Enable 24 Hour Time", action: #selector(enable24HourTime), keyEquivalent: "t")
        enable24HourTimeItem.image = NSImage(systemSymbolName: "clock", accessibilityDescription: nil)
        enable24HourTimeItem.state = twentyFourHourTime ? .on : .off
        enable24HourTimeItem.target = self
        return enable24HourTimeItem
    }

    // func createToggleManualLocationItem() -> NSMenuItem {
    //     enableManualLocationItem = NSMenuItem(title: "Enable Manual Location", action: #selector(toggleManualLocation), keyEquivalent: "m")
    //     enableManualLocationItem.image = NSImage(systemSymbolName: "map", accessibilityDescription: nil)
    //     return enableManualLocationItem
    // }

    func createReloadTimesItem() -> NSMenuItem {
        let menuitem = NSMenuItem(title: "Reload times", action: #selector(reloadTimes), keyEquivalent: "r")
        menuitem.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        menuitem.target = self
        return menuitem
    }

    func createOpenConfigsFileItem() -> NSMenuItem {
        let menuitem = NSMenuItem(title: "Open configs file", action: #selector(openWithTextEdit), keyEquivalent: "c")
        menuitem.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
        menuitem.target = self
        return menuitem
    }

    func createWriteDefaultConfigsFileItem() -> NSMenuItem {
        let menuitem = NSMenuItem(title: "Reset configs to default", action: #selector(writeDefaultConfigs), keyEquivalent: "d")
        menuitem.image = NSImage(systemSymbolName: "arrowshape.turn.up.backward", accessibilityDescription: nil)
        menuitem.target = self
        return menuitem
    }

    func createQuitItem() -> NSMenuItem {
        let menuitem = NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q")
        menuitem.image = NSImage(systemSymbolName: "xmark.circle", accessibilityDescription: nil)
        menuitem.target = self
        return menuitem
    }

    func convert24HourTo12HourIfApplicable(_ val: String) -> String {
        print("twentyFourHourTime is \(twentyFourHourTime!) inside convert24HourTo12HourIfApplicable")
        if twentyFourHourTime! {
            return val
        }
        let hour = Int(val.split(separator: ":")[0])!
        if hour > 12 {
            return String(hour - 12) + ":" + String(val.split(separator: ":")[1])
        } else {
            return val
        }
    }

    @objc func enable24HourTime() {
        print("enable24HourTime has been clicked")
        twentyFourHourTime = !twentyFourHourTime
        print("twentyFourHourTime bool is \(twentyFourHourTime!)")
        enable24HourTimeItem.state = twentyFourHourTime ? .on : .off
        self.menu.removeAllItems()
        self.dateItem = nil
        self.progressBarItem = nil
        self.timeLeftTextField = nil
        self.times = nil
        self.timesarray = nil
        self.start()
    }

    @objc func openWithTextEdit() {
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let configsURL = documentsURL.appendingPathComponent("configs.json")
        NSWorkspace.shared.open(configsURL)
    }

    @objc func writeDefaultConfigs() {
        print("Starting writing the file")
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let configsURL = documentsURL.appendingPathComponent("configs.json")
        Task {
            do {
                let location = try await locationFetcher!.getLocation()
                let jsonString = """
                {
                  "city": "",
                  "country": "",
                  "state": "",
                  "latitude": \(location.latitude),
                  "longitude": \(location.longitude),
                  "calculationMethod": {
                    "id": 3,
                    "name": "Muslim World League"
                  },
                  "shafaq": "General",
                  "midnightMode": 1,
                  "calendarMethod": "UAQ"
                }
                """
                try jsonString.write(to: configsURL, atomically: true, encoding: .utf8)
            } catch let e as Error {
                print("\(e)")
            }
            print("Finished writing the file")
        }
    }

    @objc func reloadTimes() {
        Task { @MainActor in
            times = await getTimes(locationFetcher!, checkForStoredTimes: false)
            timesarray = getTimesArray(times!)
        }
    }

    func close() {
        print("Sending tasks cancel message")
    }

    @objc func quit() {
        NSApplication.shared.terminate(self)
    }

    @objc func setLocation() {
        print("pressed Location Menu Item")
    }

    @objc func optionSelected(_ sender: NSButton) {
        sender.state = sender.state == .on ? .off : .on
        print("Selected: \(sender.title)")
    }

    @objc func preferences() {
    }

    @objc func toggleNotificationButton(_ sender: Any) {
        print("Button clicked")
        if let button = sender as? NSButton {
            button.image = button.state == .on ? NSImage(systemSymbolName: "speaker.slash", accessibilityDescription: nil) : NSImage(systemSymbolName: "speaker", accessibilityDescription: nil)
            print("Button clicked: \(button)")
            for i in timesarray.indices {
                if timesarray[i].name == button.accessibilityLabel()! {
                    timesarray[i].muted.toggle()
                    print("\(timesarray[i].name) is muted: \(timesarray[i].muted)")
                    if timesarray[i].muted {
                        print("Removed notification for \(timesarray[i].name)")
                        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["\(timesarray[i].name)"])
                    } else if !timesarray[i].muted {
                        let calendar = Calendar.current
                        let now = Date()
                        let fajrTimeSeconds = convertStringToSeconds(timesarray[0].time)
                        let hoursAndMinutes = timesarray[i].time.split(separator: ":").map { Int($0)! }
                        var components = calendar.dateComponents([.year, .month, .day], from: now)
                        components.hour = hoursAndMinutes[0]
                        components.minute = hoursAndMinutes[1]
                        components.second = 0
                        components.calendar = calendar
                        components.timeZone = TimeZone.current
                        if convertStringToSeconds(timesarray[i].time) < fajrTimeSeconds {
                            if let day = components.day {
                                components.day = day + 1
                            }
                        }
                        if Date().timeIntervalSince1970 > Double(timesarray[i].unixepoch) {
                            return
                        } else {
                            print("Scheduling Notification for \(timesarray[i].name) at \(components)")
                            scheduleNotification(title: "\(timesarray[i].name) has started", body: "", identifier: "\(timesarray[i].name)", date: components)
                            return
                        }
                    }
                }
            }
        }
    }
    @objc func debugNotifications() {
        print("debugNotifications button pressed")
        UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
            for request in requests {
                print("🔔 Notification ID: \(request.identifier)")
                print("📅 Trigger: \(String(describing: request.trigger))")
                print("📄 Content title: \(request.content.title)")
                print("📄 Content body: \(request.content.body)")
                print("-----")
            }
        }
    }

    class MenuDelegate: NSObject, NSMenuDelegate {
        var isMenuOpen = false
        unowned let parent: MenuBarController
        var countDownTask: Task<Void, Never>!
        var progressBarTask: Task<Void, Never>!

        init(menu: NSMenu, parent: MenuBarController) {
            self.parent = parent
            super.init()
            menu.delegate = self
        }

        deinit {
            countDownTask.cancel()
            progressBarTask.cancel()
            parent.close()
        }

        func menuWillOpen(_ menu: NSMenu) {
            isMenuOpen = true
            print("Menu opened")
            countDownTask = Task { @MainActor in
                do {
                    let currenttime = Date().timeIntervalSince1970
                    for prayer in parent.timesarray {
                        if UInt64(currenttime) < prayer.unixepoch {
                            let prayertimecomponents = prayer.time.split(separator: ":").map { Int(String($0))! }
                            let prayertime = Date(timeIntervalSince1970: TimeInterval(prayer.unixepoch))
                            let timeleftfloating = Date().distance(to: prayertime)
                            try await Task.sleep(for: .milliseconds(timeleftfloating.truncatingRemainder(dividingBy: 1)))
                            while isMenuOpen {
                                try Task.checkCancellation()
                                let timeLeft: String
                                let timeleft = Int(Date().distance(to: prayertime))
                                if timeleft > 60 * 60 {
                                    timeLeft = "\(String(format: "%d:%02d", timeleft / 3600, timeleft / 60 % 60))"
                                } else {
                                    timeLeft = "\(String(format: "%dm", timeleft / 60))"
                                }
                                parent.timeLeftTextField.stringValue = String("Time left until \(prayer.name): \(timeLeft)")
                                try await Task.sleep(for: .seconds(1))
                            }
                        }
                    }
                } catch {

                }
            }
            progressBarTask = Task { @MainActor in
                do {
                    let currenttime = Date().timeIntervalSince1970
                    for (index, prayer) in parent.timesarray.enumerated() {
                        if UInt64(currenttime) < prayer.unixepoch {
                            while isMenuOpen {
                                try Task.checkCancellation()
                                let currenttime = Date().timeIntervalSince1970
                                if index == 0 {
                                    let timeleft = prayer.unixepoch - Int(currenttime)
                                    // You gotta fix this later on. When you store the previous times on file, you won't need to offset Last Third time any more
                                    let totaltime = prayer.unixepoch - parent.timesarray[8].unixepoch + 60 * 60 * 24
                                    parent.progressBarItem.doubleValue = Double(totaltime - timeleft) / Double(totaltime)
                                    try await Task.sleep(nanoseconds: 1_000_000_000)
                                    continue
                                }
                                let timeleft = prayer.unixepoch - Int(currenttime)
                                let totaltime = prayer.unixepoch - parent.timesarray[index - 1].unixepoch
                                print(timeleft, totaltime, Double(totaltime - timeleft) / Double(totaltime))
                                parent.progressBarItem.doubleValue = Double(totaltime - timeleft) / Double(totaltime)
                                try await Task.sleep(nanoseconds: 1_000_000_000)
                            }
                            break
                        }
                    }

                } catch {

                }
            }
        }

        func menuDidClose(_ menu: NSMenu) {
            isMenuOpen = false
            countDownTask.cancel()
            progressBarTask.cancel()
            print("Menu closed")
        }
    }
}
