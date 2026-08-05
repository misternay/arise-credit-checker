import Foundation

final class SettingsStore {
    static let shared = SettingsStore()

    private let url: URL = {
        let fileManager = FileManager.default
        let base = try! fileManager.url(for: .applicationSupportDirectory,
                                        in: .userDomainMask,
                                        appropriateFor: nil,
                                        create: true)
        let directory = base.appendingPathComponent(AppConfiguration.appName, isDirectory: true)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("settings.json")
    }()

    private let queue = DispatchQueue(label: "settings.io")

    func load() -> Settings {
        guard let data = try? Data(contentsOf: url) else { return Settings() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(Settings.self, from: data)) ?? Settings()
    }

    func save(_ settings: Settings) {
        queue.async { [url] in
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(settings) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}
