import Foundation

private var debugDumpURL: URL? = {
    let fileManager = FileManager.default
    guard let base = try? fileManager.url(for: .applicationSupportDirectory,
                                          in: .userDomainMask,
                                          appropriateFor: nil,
                                          create: true) else { return nil }
    let directory = base.appendingPathComponent(AppConfiguration.appName, isDirectory: true)
    try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory.appendingPathComponent("last_response.json")
}()

func fetchQuota(baseURL: String,
                apiKey: String,
                completion: @escaping (Result<QuotaResponse, FetchError>) -> Void) {
    let trimmedBaseURL = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard let url = URL(string: trimmedBaseURL + AppConfiguration.endpoint) else {
        completion(.failure(.other("invalid URL")))
        return
    }

    var request = URLRequest(url: url, timeoutInterval: 15)
    request.httpMethod = "GET"
    if apiKey.hasPrefix("sk-bf-") {
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
    } else {
        request.setValue(apiKey, forHTTPHeaderField: "x-bf-vk")
    }
    request.setValue("application/json", forHTTPHeaderField: "Accept")

    URLSession.shared.dataTask(with: request) { data, response, error in
        if let error {
            completion(.failure(.other(error.localizedDescription)))
            return
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            completion(.failure(.other("no response")))
            return
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            var message = HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
            if let data,
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errorObject = root["error"] as? [String: Any],
               let serverMessage = errorObject["message"] as? String {
                message = serverMessage
            }
            completion(.failure(.http(httpResponse.statusCode, message)))
            return
        }
        guard let data else {
            completion(.failure(.other("empty body")))
            return
        }

        let contentType = (httpResponse.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let looksHTML = contentType.contains("html") || data.prefix(20).contains(0x3C)
        if looksHTML {
            dumpDebug(data)
            completion(.failure(.other(
                "received HTML, not JSON — the Gateway URL probably points at a web page, not the API"
            )))
            return
        }

        dumpDebug(data)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            completion(.success(try decoder.decode(QuotaResponse.self, from: data)))
        } catch {
            completion(.failure(.other("parse error: \(error.localizedDescription)")))
        }
    }.resume()
}

/// Reads per-key skill usage the same way the gateway's /check-budget/ page
/// does: the virtual key goes in `X-Api-Key` for every key format. It does not
/// write the debug dump, so `last_response.json` keeps holding the quota.
func fetchSkillUsage(baseURL: String,
                     apiKey: String,
                     completion: @escaping (Result<SkillUsageResponse, FetchError>) -> Void) {
    let trimmedBaseURL = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard let url = URL(string: trimmedBaseURL + AppConfiguration.skillUsageEndpoint) else {
        completion(.failure(.other("invalid URL")))
        return
    }

    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
    request.httpMethod = "GET"
    request.setValue(apiKey, forHTTPHeaderField: "X-Api-Key")
    request.setValue("application/json", forHTTPHeaderField: "Accept")

    URLSession.shared.dataTask(with: request) { data, response, error in
        if let error {
            completion(.failure(.other(error.localizedDescription)))
            return
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            completion(.failure(.other("no response")))
            return
        }
        switch httpResponse.statusCode {
        case 200...299:
            break
        case 401, 403:
            completion(.failure(.unavailable("Skill usage is not available for this key")))
            return
        case 404:
            completion(.failure(.unavailable("The skill tracker was not found on the gateway")))
            return
        default:
            completion(.failure(.http(httpResponse.statusCode,
                                      HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode))))
            return
        }
        guard let data, !data.isEmpty else {
            completion(.failure(.other("empty body")))
            return
        }
        let contentType = (httpResponse.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let firstByte = data.first { !Character(UnicodeScalar($0)).isWhitespace }
        if contentType.contains("html") || firstByte == 0x3C {
            completion(.failure(.other("received HTML, not JSON")))
            return
        }
        do {
            completion(.success(try JSONDecoder().decode(SkillUsageResponse.self, from: data)))
        } catch {
            completion(.failure(.other("parse error: \(error.localizedDescription)")))
        }
    }.resume()
}

private func dumpDebug(_ data: Data) {
    guard let debugDumpURL else { return }
    try? data.write(to: debugDumpURL, options: .atomic)
}
