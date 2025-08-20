//
//  PrayerTimes.swift
//  salahtimes
//
//  Created by ykp on 4/7/25.
//

import Foundation

class Response: Codable, ObservableObject {
    struct Data: Codable {
        struct Timings: Codable {
            let Fajr: String
            let Sunrise: String
            let Dhuhr: String
            let Asr: String
            let Maghrib: String
            let Isha: String
            let Midnight: String
            let Firstthird: String
            let Lastthird: String
        }
        struct Date: Codable {
            struct Hijri: Codable {
                let day: String
                let month: Month
                let year: String
                let method: String
            }
            struct Month: Codable {
                let number: Int
                let en: String
            }
            struct Gregorian: Codable {
                let date: String
            }
            let readable: String
            let timestamp: String
            let hijri: Hijri
            let gregorian: Gregorian
        }
// "meta": {
//       "latitude": 51.5194682,
//       "longitude": -0.1360365,
//       "timezone": "UTC",
//       "method": {
//         "id": 3,
//         "name": "Muslim World League",
//         "params": {
//           "Fajr": 18,
//           "Isha": 17
//         },
//         "location": {
//           "latitude": 51.5194682,
//           "longitude": -0.1360365
//         }
//       },
//       "latitudeAdjustmentMethod": "ANGLE_BASED",
//       "midnightMode": "STANDARD",
//       "school": "STANDARD",
//       "offset": {
//         "Imsak": "5",
//         "Fajr": "3",
//         "Sunrise": "5",
//         "Dhuhr": "7",
//         "Asr": "9",
//         "Maghrib": "-1",
//         "Sunset": 0,
//         "Isha": "8",
//         "Midnight": "-6"
        struct Meta: Codable {
            let latitude: Double
            let longitude: Double
            let timezone: String
            struct Method: Codable {
                let id: Int
                let name: String
            }
            let method: Method
            let midnightMode: String
        }
        let timings: Timings
        let date: Date
        let meta: Meta
    }
    let data: Data
}

struct CalculationMethod: Codable {
    let id: Int
    let name: String
}

struct Configs: Codable {
    let city: String
    let state: String
    let country: String
    let latitude: Double
    let longitude: Double
    let calculationMethod: CalculationMethod
    let shafaq: String
    let midnightMode: Int
    let calendarMethod: String
}

struct PrayerTimes {
    let name: String
    let abbr: String
    let time: String
    var unixepoch: Int
    let icon: String
    var muted: Bool
}

struct Location: Codable {
    let city: String?
    let state: String?
    let country: String?
}

func getTimesRequest(configsJson: Configs) async -> Data? {
    do {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "dd-MM-yyyy"
        let date = Date()
        var url: URL
        if configsJson.city == "" && configsJson.country == "" && configsJson.state == "" {
            url = URL(string: "https://api.aladhan.com/v1/timings/\(dateFormatter.string(from: date))?latitude=\(configsJson.latitude)&longitude=\(configsJson.longitude)&method=\(configsJson.calculationMethod.id)&shafaq=\(configsJson.shafaq)&midnightMode=\(configsJson.midnightMode)&calendarMethod=\(configsJson.calendarMethod)")!
        } else if configsJson.city != "" && configsJson.country != "" && configsJson.state == "" {
            url = URL(string: "https://api.aladhan.com/v1/timingsByCity/\(dateFormatter.string(from: date))?city=\(configsJson.city)&country=\(configsJson.country)&method=\(configsJson.calculationMethod.id)&shafaq=\(configsJson.shafaq)&midnightMode=\(configsJson.midnightMode)&calendarMethod=\(configsJson.calendarMethod)")!
        } else {
            url = URL(string: "https://api.aladhan.com/v1/timingsByCity/\(dateFormatter.string(from: date))?city=\(configsJson.city)&country=\(configsJson.country)&state=\(configsJson.state)&method=\(configsJson.calculationMethod.id)&shafaq=\(configsJson.shafaq)&midnightMode=\(configsJson.midnightMode)&calendarMethod=\(configsJson.calendarMethod)")!
        }

        let (data, response) = try await URLSession.shared.data(from: url)

        print(String(data: data, encoding: .utf8)!)

        if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 {
            print("statuscode 200")
            return data
        } else {
            print("Failed to fetch data: \(response)")
        }
    } catch {
        print("Error fetching data: \(error)")
    }
    return nil
}


func getTimes(_ locationFetcher: LocationFetcher, checkForStoredTimes: Bool) async -> Response? {

    var configsJson: Configs!
    var location: Data!
    var locationJson: Location!

    // read from file, check if times are valid. If yes, return the times. If not, make a request and return that value
    let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    let configsURL = documentsURL.appendingPathComponent("configs.json")
    if !FileManager.default.fileExists(atPath: configsURL.path) {
        do {
            let location = try await locationFetcher.getLocation()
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
            print(e)
        }

    }

    let prayertimesURL = documentsURL.appendingPathComponent("prayertimes.json")
    if !FileManager.default.fileExists(atPath: prayertimesURL.path) {
        let result = await getTimesRequest(configsJson: configsJson)
        if let result = result {
            do {
                try result.write(to: prayertimesURL)
            } catch let e as Error  {
                print(e)
            }
            do {
                return try JSONDecoder().decode(Response.self, from: result)
            } catch let e as Error {
                print(e)
            }
        } else {
            return nil
        }
    }

    do {
        let prayerData = try Data(contentsOf: prayertimesURL)
        let prayerJson = try JSONDecoder().decode(Response.self, from: prayerData)

        let configsData = try Data(contentsOf: configsURL)
        do {
            configsJson = configsJson == nil ? try JSONDecoder().decode(Configs.self, from: configsData) : configsJson
        } catch let e as Error {
            print("We got an error, that's why \(e)")
            let location = try await locationFetcher.getLocation()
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
            configsJson = Configs(city: "", state: "", country: "", latitude: location.latitude, longitude: location.longitude, calculationMethod: CalculationMethod(id: 3, name: "Muslim World League"), shafaq: "General", midnightMode: 1, calendarMethod: "UAQ")
        }

        if !checkForStoredTimes {
            let result = await getTimesRequest(configsJson: configsJson)
            if let result = result {
                do {
                    try result.write(to: prayertimesURL)
                } catch let e as Error  {
                    print(e)
                }
                do {
                    return try JSONDecoder().decode(Response.self, from: result)
                } catch let e as Error {
                    print(e)
                }
            } else {
                return nil
            }
        }

        print("check if checkForStoredTimes is true")
        let locationURL = documentsURL.appendingPathComponent("location.json")
        if !FileManager.default.fileExists(atPath: locationURL.path) {
            do {
                let data = Data()
                try data.write(to: locationURL)
            } catch let e as Error {
                print("Error writing the location.json file")
            }
        }

        location = try Data(contentsOf: locationURL)
        locationJson = try JSONDecoder().decode(Location.self, from: location)

        if ((locationJson.city == configsJson.city && locationJson.country == configsJson.country && locationJson.state == locationJson.state) || (locationJson.city == configsJson.city && locationJson.state == "" && locationJson.country == locationJson.country))
            && configsJson.longitude == prayerJson.data.meta.longitude
            && configsJson.latitude == prayerJson.data.meta.latitude
            && configsJson.calculationMethod.id == prayerJson.data.meta.method.id
            && configsJson.midnightMode == (prayerJson.data.meta.midnightMode == "STANDARD" ? 0 : 1)
        {
            var lastThird = convertStringToSeconds(prayerJson.data.timings.Lastthird)
            lastThird = convertStringToSeconds(prayerJson.data.timings.Fajr) > lastThird ? lastThird + 60 * 60 * 24 : lastThird
            lastThird += Int(Calendar.current.date(bySettingHour: 0, minute: 0, second: 0, of: Date())!.timeIntervalSince1970)
            if lastThird > Int(Date().timeIntervalSince1970) {
                let dateFormatter = DateFormatter()
                dateFormatter.dateFormat = "dd-MM-yyyy"
                if dateFormatter.string(from: Date()) == prayerJson.data.date.gregorian.date {
                    print("The configs in configs.json and the stored data in prayertimes.json match")
                    return prayerJson
                }
            }
        }
    } catch let e as Error {
        print("Error in getTimes(), \(e)")
    }

    do {
        let result = await getTimesRequest(configsJson: configsJson)
        if let result = result {
            try result.write(to: prayertimesURL)
        }
        let locationURL = documentsURL.appendingPathComponent("location.json")
        try JSONEncoder().encode(Location(city: configsJson.city, state: configsJson.state, country: configsJson.country)).write(to: locationURL)

        return try JSONDecoder().decode(Response.self, from: result!)
    } catch let e as Error{
        print(e)
    }

    return nil
}

func convertStringToSeconds(_ time: String) -> Int {
    let hoursandminutes = time.split(separator: ":").map { Int(String($0))! }
    return hoursandminutes[0] * 3600 + hoursandminutes[1] * 60
}

func getTimesArray(_ response: Response) -> [PrayerTimes] {
    let time = Int(Calendar.current.date(bySettingHour: 0, minute: 0, second: 0, of: Date())!.timeIntervalSince1970)
    var arr = [
        PrayerTimes(name: "Fajr", abbr: "FJR", time: response.data.timings.Fajr, unixepoch: convertStringToSeconds(response.data.timings.Fajr) + time, icon: "moon.stars", muted: false),
        PrayerTimes(name: "Sunrise", abbr: "SNR", time: response.data.timings.Sunrise, unixepoch: convertStringToSeconds(response.data.timings.Sunrise) + time, icon: "sunrise", muted: true),
        PrayerTimes(name: "Dhuhr", abbr: "DHR", time: response.data.timings.Dhuhr, unixepoch: convertStringToSeconds(response.data.timings.Dhuhr) + time, icon: "sun.max", muted: false),
        PrayerTimes(name: "Asr", abbr: "ASR", time: response.data.timings.Asr, unixepoch: convertStringToSeconds(response.data.timings.Asr) + time, icon: "cloud.sun", muted: false),
        PrayerTimes(name: "Maghrib", abbr: "MGB", time: response.data.timings.Maghrib, unixepoch: convertStringToSeconds(response.data.timings.Maghrib) + time, icon: "sunset", muted: false),
        PrayerTimes(name: "Isha", abbr: "ISH", time: response.data.timings.Isha, unixepoch: convertStringToSeconds(response.data.timings.Isha) + time, icon: "sparkles", muted: false),
        PrayerTimes(name: "FirstThird", abbr: "FTH", time: response.data.timings.Firstthird, unixepoch: convertStringToSeconds(response.data.timings.Firstthird) + time, icon: "moonrise", muted: true),
        PrayerTimes(name: "Midnight", abbr: "MID", time: response.data.timings.Midnight, unixepoch: convertStringToSeconds(response.data.timings.Midnight) + time, icon: "moon", muted: true),
        PrayerTimes(name: "LastThird", abbr: "LTH", time: response.data.timings.Lastthird, unixepoch: convertStringToSeconds(response.data.timings.Lastthird) + time, icon: "moonset", muted: true)
    ]
    for val in 0..<arr.count {
        let fajrtime = convertStringToSeconds(arr[0].time)
        if fajrtime > convertStringToSeconds(arr[val].time) {
            arr[val].unixepoch += 24 * 60 * 60
        }
    }
    return arr
}
