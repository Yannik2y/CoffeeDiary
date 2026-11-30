import Foundation

/// Snapshot of an in-progress espresso/filter guided flow.
struct BrewFlowDraft: Codable, Equatable, Sendable {
    var flow: BrewFlowType
    var stepIndex: Int
    var shotTypeRaw: Int
    var grinderSetting: Double
    var doseGrams: Double
    var yieldGrams: Double
    var brewTimeSeconds: Int
    var grinderTimerSeconds: Double
    var notes: String
    var rating: Int
    var beanId: UUID?
    var grinderId: UUID?
    var machineId: UUID?
    var brewerId: UUID?
    var bloomWaterGrams: Double
    var bloomTimeSeconds: Int
    var totalWaterGrams: Double
    var waterTemperatureCelsius: Double
    var preInfusionTimeSeconds: Int
    var brewPressureBar: Double
    var weatherLocationName: String?
    var weatherTemperatureCelsius: Double?
    var weatherHumidityPercent: Double?
    var weatherCaptureDate: Date?
    var updatedAt: Date

    var weatherSnapshot: WeatherSnapshot? {
        guard let temperature = weatherTemperatureCelsius,
              let humidity = weatherHumidityPercent else { return nil }
        return WeatherSnapshot(
            locationName: weatherLocationName ?? "",
            temperatureCelsius: temperature,
            humidityPercent: humidity,
            timestamp: weatherCaptureDate ?? updatedAt
        )
    }
}

enum BrewFlowDraftStore {
    private static func storageKey(for flow: BrewFlowType) -> String {
        "brewFlowDraft.\(flow.rawValue)"
    }

    static func load(_ flow: BrewFlowType) -> BrewFlowDraft? {
        let key = storageKey(for: flow)
        guard let data = UserDefaults.standard.data(forKey: key),
              let draft = try? JSONDecoder().decode(BrewFlowDraft.self, from: data),
              draft.flow == flow else {
            return nil
        }
        return draft
    }

    static func save(_ draft: BrewFlowDraft) {
        guard let data = try? JSONEncoder().encode(draft) else { return }
        UserDefaults.standard.set(data, forKey: storageKey(for: draft.flow))
    }

    static func clear(_ flow: BrewFlowType) {
        UserDefaults.standard.removeObject(forKey: storageKey(for: flow))
    }

    static func hasDraft(_ flow: BrewFlowType) -> Bool {
        load(flow) != nil
    }
}
