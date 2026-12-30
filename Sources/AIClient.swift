import Foundation

// ─────────────────────────────────────────────────────────────────────────────
//  AIClient.swift — asks Google Gemini or OpenAI one question and returns the
//  text of the answer. Uses only what ships with macOS.
//
//  If a model name has been retired, it asks the service which models the key
//  can use and carries on with a current one.
// ─────────────────────────────────────────────────────────────────────────────

struct AIAnswer {
    var ok: Bool
    var text: String
    var provider: AIProvider
    var model: String
    var error: String
}

enum AIClient {

    private struct Reply {
        var status: Int             // 0 = could not connect
        var body: Data
        var failure: String
    }

    private static let lock = NSLock()
    private static var worked: [AIProvider: String] = [:]      // a model that answered earlier this session

    /// The web addresses are only ever changed by the automatic tests.
    private static func base(_ provider: AIProvider) -> String {
        let env = ProcessInfo.processInfo.environment
        let name = provider == .gemini ? "KEYCANVAS_GEMINI_BASE" : "KEYCANVAS_OPENAI_BASE"
        if let custom = env[name], !custom.isEmpty {
            return custom.hasSuffix("/") ? String(custom.dropLast()) : custom
        }
        return provider == .gemini ? "https://generativelanguage.googleapis.com" : "https://api.openai.com"
    }

    private static func send(_ method: String, _ address: String, headers: [String: String],
                             body: Data?, timeout: TimeInterval) async -> Reply {
        guard let url = URL(string: address) else { return Reply(status: 0, body: Data(), failure: "bad address") }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = body
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return Reply(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data, failure: "")
        } catch {
            return Reply(status: 0, body: Data(), failure: error.localizedDescription)
        }
    }

    private static func json(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func keyRefused(_ reply: Reply) -> Bool {
        if reply.status == 401 || reply.status == 403 { return true }
        let text = String(data: reply.body, encoding: .utf8) ?? ""
        return reply.status == 400 && text.range(of: "api key", options: .caseInsensitive) != nil
    }

    /// A plain-English reason for a failed call. Never includes the key.
    private static func problem(_ provider: AIProvider, _ reply: Reply) -> String {
        let who = provider.label
        if reply.status == 0 {
            return "Could not reach \(who) (\(reply.failure.isEmpty ? "no answer" : reply.failure))."
        }
        var said = ((json(reply.body)?["error"] as? [String: Any])?["message"] as? String ?? "")
            .replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        if said.count > 200 { said = String(said.prefix(197)) + "..." }
        let what: String
        if keyRefused(reply) {
            what = "\(who) did not accept the key. Check it in Settings; a brand-new key can need a minute before it works."
        } else if reply.status == 429 {
            what = "\(who) says this key has reached its limit or has no credit left."
        } else if reply.status == 404 {
            what = "\(who) does not know that model name."
        } else if reply.status >= 500 {
            what = "\(who) is having problems at its end."
        } else if reply.status == 200 {
            what = "\(who) answered, but with nothing usable."
        } else {
            what = "\(who) refused the request."
        }
        return what + " (code \(reply.status)" + (said.isEmpty ? ")" : ": \(said))")
    }

    private static func validModel(_ name: String) -> Bool {
        name.range(of: "^[A-Za-z0-9][A-Za-z0-9._:-]{1,80}$", options: .regularExpression) != nil
    }

    /// The answer text in a Gemini reply, leaving out the model's private reasoning.
    private static func geminiText(_ data: Data) -> String {
        guard let candidates = json(data)?["candidates"] as? [[String: Any]],
              let parts = (candidates.first?["content"] as? [String: Any])?["parts"] as? [[String: Any]]
        else { return "" }
        var text = ""
        for part in parts where (part["thought"] as? Bool) != true {
            text += part["text"] as? String ?? ""
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The answer text in an OpenAI reply, from either of its two request styles.
    private static func openAIText(_ data: Data) -> String {
        guard let root = json(data) else { return "" }
        var text = ""
        for item in root["output"] as? [[String: Any]] ?? [] where item["type"] as? String == "message" {
            for piece in item["content"] as? [[String: Any]] ?? [] where piece["type"] as? String == "output_text" {
                text += piece["text"] as? String ?? ""
            }
        }
        if text.isEmpty { text = root["output_text"] as? String ?? "" }
        if text.isEmpty,
           let message = (root["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any] {
            text = message["content"] as? String ?? ""
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Asks the service which models this key can use, most suitable first.
    private static func listModels(_ provider: AIProvider, key: String) async -> [String] {
        switch provider {
        case .gemini:
            let reply = await send("GET", base(.gemini) + "/v1beta/models?pageSize=1000",
                                   headers: ["x-goog-api-key": key], body: nil, timeout: 20)
            guard reply.status == 200, let models = json(reply.body)?["models"] as? [[String: Any]] else { return [] }
            var found: [String] = []
            for model in models {
                let name = (model["name"] as? String ?? "").replacingOccurrences(of: "models/", with: "")
                let can = model["supportedGenerationMethods"] as? [String] ?? ["generateContent"]
                let lower = name.lowercased()
                guard validModel(name), can.contains("generateContent"), lower.hasPrefix("gemini"), lower.contains("flash"),
                      lower.range(of: "image|tts|live|audio|embed|native|robot|computer|omni|exp|preview|lite",
                                  options: .regularExpression) == nil
                else { continue }
                found.append(name)
            }
            found.sort { a, b in
                let la = a.lowercased().contains("latest")
                let lb = b.lowercased().contains("latest")
                if la != lb { return la }
                return a.compare(b, options: [.numeric, .caseInsensitive]) == .orderedDescending
            }
            return Array(found.prefix(3))
        case .openai:
            let reply = await send("GET", base(.openai) + "/v1/models",
                                   headers: ["Authorization": "Bearer \(key)"], body: nil, timeout: 20)
            guard reply.status == 200, let models = json(reply.body)?["data"] as? [[String: Any]] else { return [] }
            var found: [(String, Double)] = []
            for model in models {
                let id = model["id"] as? String ?? ""
                let lower = id.lowercased()
                guard validModel(id), lower.hasPrefix("gpt-"),
                      lower.range(of: "audio|realtime|image|tts|transcribe|search|codex|embed|moderation|instruct|chat-latest|pro|nano|\\d{4}-\\d{2}-\\d{2}$",
                                  options: .regularExpression) == nil
                else { continue }
                found.append((id, (model["created"] as? NSNumber)?.doubleValue ?? 0))
            }
            found.sort { $0.1 > $1.1 }
            return found.prefix(3).map { $0.0 }
        }
    }

    /// One request to one model. `jpeg` is an optional picture for the AI to look at.
    private static func request(_ provider: AIProvider, key: String, model: String, system: String,
                                user: String, jpeg: Data?) async -> (text: String, reply: Reply) {
        let picture = jpeg?.base64EncodedString()
        switch provider {
        case .gemini:
            let headers = ["x-goog-api-key": key, "Content-Type": "application/json"]
            var parts: [[String: Any]] = [["text": user]]
            if let picture = picture {
                parts.append(["inlineData": ["mimeType": "image/jpeg", "data": picture]])
            }
            var body: [String: Any] = [
                "systemInstruction": ["parts": [["text": system]]],
                "contents": [["role": "user", "parts": parts]],
                "generationConfig": ["responseMimeType": "application/json"],
            ]
            let address = base(.gemini) + "/v1beta/models/\(model):generateContent"
            var reply = await send("POST", address, headers: headers,
                                   body: try? JSONSerialization.data(withJSONObject: body), timeout: 75)
            if reply.status == 400, !keyRefused(reply) {
                body["generationConfig"] = nil          // in case a future model no longer takes that option
                reply = await send("POST", address, headers: headers,
                                   body: try? JSONSerialization.data(withJSONObject: body), timeout: 75)
            }
            return (reply.status == 200 ? geminiText(reply.body) : "", reply)

        case .openai:
            let headers = ["Authorization": "Bearer \(key)", "Content-Type": "application/json"]
            var content: [[String: Any]] = [["type": "input_text", "text": user]]
            if let picture = picture {
                content.append(["type": "input_image", "image_url": "data:image/jpeg;base64,\(picture)"])
            }
            let body: [String: Any] = ["model": model, "instructions": system,
                                       "input": [["role": "user", "content": content]]]
            let reply = await send("POST", base(.openai) + "/v1/responses", headers: headers,
                                   body: try? JSONSerialization.data(withJSONObject: body), timeout: 75)
            var text = reply.status == 200 ? openAIText(reply.body) : ""
            if text.isEmpty, !keyRefused(reply), reply.status != 429, reply.status != 0 {
                // The older request style, in case the newer one is not offered for this model.
                var old: [[String: Any]] = [["type": "text", "text": user]]
                if let picture = picture {
                    old.append(["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(picture)"]])
                }
                let chat: [String: Any] = ["model": model, "messages": [
                    ["role": "system", "content": system], ["role": "user", "content": old]]]
                let second = await send("POST", base(.openai) + "/v1/chat/completions", headers: headers,
                                        body: try? JSONSerialization.data(withJSONObject: chat), timeout: 75)
                if second.status == 200 { text = openAIText(second.body) }
            }
            return (text, reply)
        }
    }

    private static func rememberedModel(_ provider: AIProvider) -> String {
        lock.lock()
        defer { lock.unlock() }
        return worked[provider] ?? ""
    }

    private static func remember(_ model: String, for provider: AIProvider) {
        lock.lock()
        defer { lock.unlock() }
        worked[provider] = model
    }

    /// Asks one AI. Tries the model from Settings, then one that worked earlier,
    /// then asks the service which models the key can use.
    static func ask(_ provider: AIProvider, key: String, model: String, system: String,
                    user: String, jpeg: Data?) async -> AIAnswer {
        let remembered = rememberedModel(provider)
        var candidates = [model, remembered, provider.defaultModel]
        var tried: [String] = []
        var listed = false
        var last = Reply(status: 0, body: Data(), failure: "no model name to try")
        var index = 0
        while index < candidates.count, tried.count < 4 {
            let name = candidates[index]
            index += 1
            guard validModel(name), !tried.contains(name) else { continue }
            tried.append(name)
            let result = await request(provider, key: key, model: name, system: system, user: user, jpeg: jpeg)
            if !result.text.isEmpty {
                remember(name, for: provider)
                return AIAnswer(ok: true, text: result.text, provider: provider, model: name, error: "")
            }
            last = result.reply
            if last.status == 0 || last.status == 429 || keyRefused(last) { break }   // a different model would not help
            if !listed, last.status == 400 || last.status == 404 {
                listed = true
                candidates.append(contentsOf: await listModels(provider, key: key))
            }
        }
        return AIAnswer(ok: false, text: "", provider: provider, model: "", error: problem(provider, last))
    }
}
