import Foundation
import Network
import WebKit

/// Parses and canonicalises a per-account proxy setting.
///
/// Accepted forms:
///   socks5://user:pass@host:port   (auth preserved!)
///   socks5h://host:port             (stored as socks5)
///   http://user:pass@host:port
///   host:port                       (plain, treated as HTTP proxy)
///   host:port:user:pass             (provider shorthand, HTTP proxy)
///
/// The previous version rebuilt the URL as "scheme://host:port" and
/// silently dropped the username/password, so authenticated proxies
/// (e.g. a Dante SOCKS5 with username auth) always failed both the
/// connection test and the account web view.
func normalizeAccountProxy(_ raw: String?) throws -> String? {
  let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
  guard !trimmed.isEmpty else { return nil }

  var candidate = trimmed
  if !candidate.contains("://") {
    // Provider shorthand host:port:user:pass (password may contain ':').
    let parts = candidate.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
    if parts.count == 4, Int(parts[1]) != nil {
      var comps = URLComponents()
      comps.scheme = "http"
      comps.host = String(parts[0])
      comps.port = Int(parts[1])
      comps.user = String(parts[2])
      comps.password = String(parts[3])
      guard let url = comps.url else {
        throw AppError("Invalid proxy format, e.g. socks5://user:pass@host:1080 or http://127.0.0.1:7890")
      }
      candidate = url.absoluteString
    } else {
      candidate = "http://" + candidate
    }
  }

  guard var comps = URLComponents(string: candidate),
        var scheme = comps.scheme?.lowercased(),
        ["http", "https", "socks5", "socks5h"].contains(scheme),
        let host = comps.host, !host.isEmpty,
        let port = comps.port, (1...65535).contains(port) else {
    throw AppError("Invalid proxy format, e.g. socks5://user:pass@host:1080 or http://127.0.0.1:7890")
  }
  if scheme == "socks5h" { scheme = "socks5" }
  comps.scheme = scheme
  comps.path = ""
  comps.query = nil
  comps.fragment = nil
  // URLComponents re-encodes user/password, so credentials with
  // special characters survive the round trip.
  guard let url = comps.url else {
    throw AppError("Invalid proxy format, e.g. socks5://user:pass@host:1080 or http://127.0.0.1:7890")
  }
  return url.absoluteString
}

func makeProxyConfiguration(from proxyUrl: String) -> ProxyConfiguration? {
  guard let comps = URLComponents(string: proxyUrl),
        let host = comps.host, !host.isEmpty,
        let portNum = comps.port,
        let port = NWEndpoint.Port(rawValue: UInt16(portNum)) else {
    return nil
  }
  let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: port)
  var configuration: ProxyConfiguration
  if comps.scheme?.lowercased() == "socks5" || comps.scheme?.lowercased() == "socks5h" {
    configuration = ProxyConfiguration(socksv5Proxy: endpoint)
  } else if comps.scheme?.lowercased() == "https" {
    configuration = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: NWProtocolTLS.Options())
  } else {
    configuration = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
  }
  // URLComponents.user/password are percent-decoded. Without this the
  // web view connects to the proxy anonymously and an auth-requiring
  // proxy (Dante username auth) rejects it.
  if let user = comps.user, !user.isEmpty {
    configuration.applyCredential(username: user, password: comps.password ?? "")
  }
  // Never silently fall back to the direct (real-IP) route when the
  // proxy is unreachable: a dead proxy must fail the load visibly.
  configuration.allowFailover = false
  return configuration
}

/// Proxy label safe to show anywhere: scheme://host:port, never
/// credentials (renderer maskedProxyLabel parity).
func maskedProxyLabel(_ proxyUrl: String?) -> String {
  guard let proxyUrl, !proxyUrl.isEmpty,
        let comps = URLComponents(string: proxyUrl),
        let host = comps.host, !host.isEmpty else { return "Dedicated proxy" }
  let scheme = comps.scheme?.lowercased() ?? "http"
  if let port = comps.port { return "\(scheme)://\(host):\(port)" }
  return "\(scheme)://\(host)"
}

/// Applies an account's proxy to its data store. Returns false when a
/// proxy is set but cannot be represented: the store is then pointed
/// at a dead local endpoint (fail closed) instead of being left with
/// `proxyConfigurations = []`, which WebKit treats as "system/direct"
/// and would leak the real IP behind a reassuring badge. An empty
/// proxyUrl is the only way to get the direct/system route.
@discardableResult
func applyProxyConfiguration(to store: WKWebsiteDataStore, proxyUrl: String?) -> Bool {
  guard let proxyUrl, !proxyUrl.isEmpty else {
    store.proxyConfigurations = []
    return true
  }
  guard let cfg = makeProxyConfiguration(from: proxyUrl) else {
    var dead = ProxyConfiguration(
      socksv5Proxy: NWEndpoint.hostPort(host: NWEndpoint.Host("127.0.0.1"), port: NWEndpoint.Port(rawValue: 9)!))
    dead.allowFailover = false
    store.proxyConfigurations = [dead]
    return false
  }
  store.proxyConfigurations = [cfg]
  return true
}

/// Exit IP through the given proxy (nil = direct), measured natively
/// with the exact ProxyConfiguration the web view uses. This is the
/// "expected" side of the in-account exit-IP check; it contacts
/// api.ipify.org, so it only runs on a proxy Save or an explicit
/// Check IP tap, never on ordinary page loads.
func fetchExitIp(proxyUrl: String?) async -> String? {
  let cfg = URLSessionConfiguration.ephemeral
  cfg.timeoutIntervalForRequest = 8
  cfg.timeoutIntervalForResource = 10
  if let proxyUrl, !proxyUrl.isEmpty {
    guard let proxyCfg = makeProxyConfiguration(from: proxyUrl) else { return nil }
    cfg.proxyConfigurations = [proxyCfg]
  }
  let session = URLSession(configuration: cfg)
  defer { session.invalidateAndCancel() }
  guard let url = URL(string: "https://api.ipify.org?format=json"),
        let (data, _) = try? await session.data(from: url),
        let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let ip = obj["ip"] as? String, !ip.isEmpty else { return nil }
  return ip
}

func testAccountProxy(_ rawProxy: String?) async throws -> ProxyTestResult {
  let proxyUrl = try normalizeAccountProxy(rawProxy)
  let targetHost = "muse.ai"
  let start = Date()

  let cfg = URLSessionConfiguration.ephemeral
  cfg.timeoutIntervalForRequest = 8
  cfg.timeoutIntervalForResource = 10
  if let p = proxyUrl {
    // Test through the exact ProxyConfiguration (including credentials)
    // the account web view will use. The old connectionProxyDictionary
    // path carried no username/password at all. Fail closed if the
    // proxy cannot be represented: never test direct and call it the
    // proxy's result.
    guard let proxyCfg = makeProxyConfiguration(from: p) else {
      return ProxyTestResult(ok: false, latencyMs: 0, statusCode: nil, targetHost: targetHost, usedProxy: true, message: "Proxy unavailable (the host or port is not usable)")
    }
    cfg.proxyConfigurations = [proxyCfg]
  }

  let session = URLSession(configuration: cfg)
  defer { session.invalidateAndCancel() }
  var req = URLRequest(url: URL(string: "https://muse.ai/")!)
  req.httpMethod = "HEAD"
  var result: ProxyTestResult
  do {
    let (_, resp) = try await session.data(for: req)
    let ms = Int(Date().timeIntervalSince(start) * 1000)
    let code = (resp as? HTTPURLResponse)?.statusCode
    if proxyUrl == nil {
      result = ProxyTestResult(ok: true, latencyMs: ms, statusCode: code, targetHost: targetHost, usedProxy: false, message: "Direct connection OK · \(ms) ms (HTTP \(code ?? 200))")
    } else {
      result = ProxyTestResult(ok: true, latencyMs: ms, statusCode: code, targetHost: targetHost, usedProxy: true, message: "Proxy reachable · \(ms) ms (HTTP \(code ?? 200))")
    }
  } catch {
    let ms = Int(Date().timeIntervalSince(start) * 1000)
    if proxyUrl == nil {
      result = ProxyTestResult(ok: false, latencyMs: ms, statusCode: nil, targetHost: targetHost, usedProxy: false, message: "Connection failed (\(error.localizedDescription), took \(ms) ms)")
    } else {
      result = ProxyTestResult(ok: false, latencyMs: ms, statusCode: nil, targetHost: targetHost, usedProxy: true, message: "Proxy unavailable (\(error.localizedDescription), took \(ms) ms)")
    }
  }
  // Same session, so the same proxy (credentials included, via the exact
  // ProxyConfiguration the account web view uses) — see lookupExitIp.
  // Runs after the latency above was captured and even when muse.ai
  // failed, since "proxy works, muse.ai doesn't" needs a different fix
  // than "proxy is down". Only when a proxy is configured: without one
  // there is no proxy exit to report and asking would send the real IP
  // to a third party the user never asked to involve.
  if proxyUrl != nil {
    let exit = await lookupExitIp(session: session)
    result.exitIp = exit.ip
    result.exitCountry = exit.country
    result.exitIpError = exit.error
  }
  return result
}

/// Cloudflare's trace endpoint echoes back the address it saw the request
/// come from (`ip=`) plus that address's country (`loc=`), as plain
/// `key=value` lines. One HTTPS request, no API key, no new dependency.
/// `colo=` is ignored on purpose: it's the Cloudflare data centre that
/// answered, not where the exit is.
private let exitIpTraceUrl = URL(string: "https://www.cloudflare.com/cdn-cgi/trace")!

private func parseCloudflareTrace(_ body: String) -> (ip: String, country: String?)? {
  var ip: String?
  var country: String?
  for line in body.split(separator: "\n") {
    guard let eq = line.firstIndex(of: "=") else { continue }
    let key = line[line.startIndex..<eq].trimmingCharacters(in: .whitespacesAndNewlines)
    let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespacesAndNewlines)
    switch key {
    case "ip":
      // Validate it as an address rather than trusting the text, so a
      // captive portal or a hijacked response can't put its own text in
      // the UI as if it were an IP.
      var v4 = in_addr()
      var v6 = in6_addr()
      if inet_pton(AF_INET, value, &v4) == 1 || inet_pton(AF_INET6, value, &v6) == 1 {
        ip = value
      }
    case "loc":
      // loc is a country code, but Cloudflare also sends XX (unknown) and
      // T1 (Tor). Only surface a real two-letter code.
      if value.count == 2, value.allSatisfy({ $0.isASCII && $0.isLetter }) {
        let code = value.uppercased()
        if code != "XX" { country = code }
      }
    default:
      break
    }
  }
  guard let ip else { return nil }
  return (ip, country)
}

/// Look up the exit IP through the session the caller configured for the
/// proxy. Taking that session is the whole point: there is no second
/// session and no retry without the proxy, because a direct fallback would
/// both expose the machine's real IP and report it as if it were the
/// proxy's. The no-proxy case never calls this at all.
private func lookupExitIp(session: URLSession) async -> (ip: String?, country: String?, error: String?) {
  var req = URLRequest(url: exitIpTraceUrl)
  req.httpMethod = "GET"
  req.timeoutInterval = 10
  do {
    let (data, resp) = try await session.data(for: req)
    let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
    guard code == 200 else { return (nil, nil, "Lookup endpoint returned HTTP \(code)") }
    guard data.count <= 8 * 1024 else { return (nil, nil, "Lookup endpoint response too large; not parsed") }
    guard let parsed = parseCloudflareTrace(String(decoding: data, as: UTF8.self)) else {
      return (nil, nil, "No valid exit IP in the response")
    }
    return (parsed.ip, parsed.country, nil)
  } catch {
    // The session may hold proxy credentials (ProxyConfiguration), but
    // URLSession errors do not echo them; only the localized description
    // is surfaced.
    return (nil, nil, error.localizedDescription)
  }
}

func renderMacroTemplate(_ template: String, input: String, account: String, url: String) -> String {
  let formatter = DateFormatter()
  formatter.dateFormat = "yyyy-MM-dd"
  let dateStr = formatter.string(from: Date())
  return template
    .replacingOccurrences(of: "{{input}}", with: input)
    .replacingOccurrences(of: "{{selection}}", with: "")
    .replacingOccurrences(of: "{{account}}", with: account)
    .replacingOccurrences(of: "{{url}}", with: url)
    .replacingOccurrences(of: "{{date}}", with: dateStr)
}

func isValidGroupImageDataUrl(_ raw: String) -> Bool {
  let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
  guard s.count >= 32, s.count <= 6_000_000 else { return false }
  let lower = s.lowercased()
  return lower.hasPrefix("data:image/png;base64,")
    || lower.hasPrefix("data:image/jpeg;base64,")
    || lower.hasPrefix("data:image/jpg;base64,")
    || lower.hasPrefix("data:image/webp;base64,")
    || lower.hasPrefix("data:image/gif;base64,")
}

func executeOpenAiApiTurn(
  agent: ExternalAgentRecord,
  systemPrompt: String,
  userPrompt: String,
  attachments: [GroupChatAttachment] = [],
  onProgress: @escaping @Sendable (String) -> Void
) async throws -> String {
  let cleanBase = agent.baseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
  let endpointStr = cleanBase.hasSuffix("/chat/completions") ? cleanBase : "\(cleanBase)/chat/completions"
  guard let endpoint = URL(string: endpointStr) else { throw AppError("Invalid API Base URL") }

  var messages: [[String: Any]] = []
  if !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
    messages.append(["role": "system", "content": systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)])
  }
  let validAttachments = attachments.filter { isValidGroupImageDataUrl($0.dataUrl) }
  if validAttachments.isEmpty {
    messages.append(["role": "user", "content": userPrompt])
  } else {
    var parts: [[String: Any]] = [["type": "text", "text": userPrompt]]
    for att in validAttachments {
      parts.append(["type": "image_url", "image_url": ["url": att.dataUrl]])
    }
    messages.append(["role": "user", "content": parts])
  }

  let bodyObj: [String: Any] = ["model": agent.model, "stream": true, "messages": messages]
  var req = URLRequest(url: endpoint)
  req.httpMethod = "POST"
  req.timeoutInterval = 120
  req.setValue("application/json", forHTTPHeaderField: "Content-Type")
  if !agent.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
    req.setValue("Bearer \(agent.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
  }
  req.httpBody = try JSONSerialization.data(withJSONObject: bodyObj)

  let (bytes, response) = try await URLSession.shared.bytes(for: req)
  let httpResp = response as? HTTPURLResponse
  let status = httpResp?.statusCode ?? 0
  guard (200...299).contains(status) else {
    var errBuf = ""
    for try await line in bytes.lines {
      errBuf += line
      if errBuf.count > 400 { break }
    }
    throw AppError("HTTP \(status): \(errBuf.prefix(240))")
  }

  let ct = (httpResp?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
  if !ct.contains("event-stream") && ct.contains("json") {
    var full = ""
    for try await line in bytes.lines { full += line }
    if let data = full.data(using: .utf8),
       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let choices = json["choices"] as? [[String: Any]],
       let msg = choices.first?["message"] as? [String: Any],
       let content = msg["content"] as? String {
      let clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
      onProgress(clean)
      return clean
    }
    throw AppError("API JSON response has no valid reply")
  }

  var acc = ""
  var lastEmit = Date.distantPast
  for try await rawLine in bytes.lines {
    if Task.isCancelled { throw CancellationError() }
    let line = rawLine.trimmingCharacters(in: .whitespaces)
    guard line.hasPrefix("data:") else { continue }
    let payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
    if payload.isEmpty || payload == "[DONE]" { continue }
    if let data = payload.data(using: .utf8),
       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let choices = json["choices"] as? [[String: Any]],
       let c0 = choices.first {
      let piece = ((c0["delta"] as? [String: Any])?["content"] as? String)
        ?? ((c0["message"] as? [String: Any])?["content"] as? String)
        ?? (c0["text"] as? String)
      if let p = piece, !p.isEmpty {
        acc += p
        if Date().timeIntervalSince(lastEmit) >= 0.16 {
          lastEmit = Date()
          onProgress(acc.trimmingCharacters(in: .whitespacesAndNewlines))
        }
      }
    }
  }
  let finalOut = acc.trimmingCharacters(in: .whitespacesAndNewlines)
  guard !finalOut.isEmpty else { throw AppError("Model API returned no valid reply") }
  onProgress(finalOut)
  return finalOut
}

func executeLocalCliTurn(
  agent: ExternalAgentRecord,
  fullPrompt: String,
  onProgress: @escaping @Sendable (String) -> Void
) async throws -> String {
  final class ProcBox: @unchecked Sendable {
    private let lock = NSLock()
    private var proc: Process?
    private var cancelled = false

    func attach(_ p: Process) -> Bool {
      lock.lock()
      defer { lock.unlock() }
      if cancelled { return false }
      proc = p
      return true
    }

    func cancel() {
      lock.lock()
      cancelled = true
      let p = proc
      lock.unlock()
      if let p, p.isRunning { p.terminate() }
    }

    var isCancelled: Bool {
      lock.lock()
      defer { lock.unlock() }
      return cancelled
    }
  }
  let box = ProcBox()
  return try await withTaskCancellationHandler {
    try await withCheckedThrowingContinuation { cont in
      DispatchQueue.global(qos: .userInitiated).async {
        let proc = Process()
        let usesPlaceholder = agent.args.contains(where: { $0.contains("{prompt}") })
        let finalArgs = usesPlaceholder ? agent.args.map { $0.replacingOccurrences(of: "{prompt}", with: fullPrompt) } : agent.args
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        proc.arguments = ["--", agent.command] + finalArgs
        if let wd = agent.workdir, !wd.isEmpty {
          proc.currentDirectoryURL = URL(fileURLWithPath: wd)
        }
        var env = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let extras = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "\(home)/.local/bin", "\(home)/.npm-global/bin", "\(home)/.cargo/bin"]
        env["PATH"] = ([env["PATH"] ?? ""] + extras).filter { !$0.isEmpty }.joined(separator: ":")
        proc.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        let inPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        if !usesPlaceholder { proc.standardInput = inPipe }

        var stdoutData = Data()
        var stderrData = Data()
        let lock = NSLock()

        let maxCliStdoutBytes = 4 * 1024 * 1024
        outPipe.fileHandleForReading.readabilityHandler = { fh in
          let chunk = fh.availableData
          guard !chunk.isEmpty else { return }
          lock.lock()
          if stdoutData.count < maxCliStdoutBytes {
            let remaining = maxCliStdoutBytes - stdoutData.count
            stdoutData.append(chunk.prefix(remaining))
          }
          let str = String(data: stdoutData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
          lock.unlock()
          if !str.isEmpty { onProgress(str) }
        }
        errPipe.fileHandleForReading.readabilityHandler = { fh in
          let chunk = fh.availableData
          guard !chunk.isEmpty else { return }
          lock.lock()
          if stderrData.count < 4096 { stderrData.append(chunk) }
          lock.unlock()
        }

        if box.isCancelled {
          outPipe.fileHandleForReading.readabilityHandler = nil
          errPipe.fileHandleForReading.readabilityHandler = nil
          cont.resume(throwing: CancellationError())
          return
        }

        do {
          try proc.run()
        } catch {
          outPipe.fileHandleForReading.readabilityHandler = nil
          errPipe.fileHandleForReading.readabilityHandler = nil
          cont.resume(throwing: AppError("Failed to start local CLI \"\(agent.command)\": \(error.localizedDescription)"))
          return
        }

        if !box.attach(proc) {
          if proc.isRunning { proc.terminate() }
          outPipe.fileHandleForReading.readabilityHandler = nil
          errPipe.fileHandleForReading.readabilityHandler = nil
          cont.resume(throwing: CancellationError())
          return
        }

        if !usesPlaceholder {
          if let d = fullPrompt.data(using: .utf8) { try? inPipe.fileHandleForWriting.write(contentsOf: d) }
          try? inPipe.fileHandleForWriting.close()
        }

        let deadline = DispatchTime.now() + .seconds(120)
        let waitGroup = DispatchGroup()
        waitGroup.enter()
        DispatchQueue.global().async { proc.waitUntilExit(); waitGroup.leave() }
        if waitGroup.wait(timeout: deadline) == .timedOut {
          outPipe.fileHandleForReading.readabilityHandler = nil
          errPipe.fileHandleForReading.readabilityHandler = nil
          proc.terminate()
          cont.resume(throwing: AppError("Local CLI timed out (120 seconds)"))
          return
        }
        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil

        if box.isCancelled {
          cont.resume(throwing: CancellationError())
          return
        }

        lock.lock()
        let outText = (String(data: stdoutData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let errText = (String(data: stderrData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        lock.unlock()

        if !outText.isEmpty {
          onProgress(outText)
          cont.resume(returning: outText)
        } else {
          let msg = errText.isEmpty ? "Local CLI exited with code \(proc.terminationStatus) and produced no valid output" : String(errText.prefix(240))
          cont.resume(throwing: AppError(msg))
        }
      }
    }
  } onCancel: {
    box.cancel()
  }
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

private func escapeJsonStringInner(_ s: String) -> String {
  if let data = try? JSONSerialization.data(withJSONObject: [s]),
     let arr = String(data: data, encoding: .utf8),
     arr.count >= 4 {
    return String(arr.dropFirst(2).dropLast(2))
  }
  return s
    .replacingOccurrences(of: "\\", with: "\\\\")
    .replacingOccurrences(of: "\"", with: "\\\"")
    .replacingOccurrences(of: "\n", with: "\\n")
    .replacingOccurrences(of: "\r", with: "\\r")
}

private func isForbiddenIPv4Bytes(_ o: (UInt8, UInt8, UInt8, UInt8)) -> Bool {
  let (a, b, c, _) = o
  if a == 0 || a == 10 || a == 127 { return true }
  if a == 169 && b == 254 { return true }
  if a == 172 && (16...31).contains(b) { return true }
  if a == 192 && b == 168 { return true }
  if a == 100 && (64...127).contains(b) { return true }
  if a == 198 && (b == 18 || b == 19) { return true }
  if a == 192 && b == 0 && c == 0 { return true }
  if a == 192 && b == 0 && c == 2 { return true }
  if a == 198 && b == 51 && c == 100 { return true }
  if a == 203 && b == 0 && c == 113 { return true }
  if a >= 224 { return true }
  return false
}

private func isForbiddenSockaddr(_ sa: UnsafePointer<sockaddr>) -> Bool {
  let family = Int32(sa.pointee.sa_family)
  if family == AF_INET {
    return sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { sin in
      let ip = UInt32(bigEndian: sin.pointee.sin_addr.s_addr)
      let bytes = (
        UInt8((ip >> 24) & 0xff),
        UInt8((ip >> 16) & 0xff),
        UInt8((ip >> 8) & 0xff),
        UInt8(ip & 0xff)
      )
      return isForbiddenIPv4Bytes(bytes)
    }
  }
  if family == AF_INET6 {
    return sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { sin6 in
      var addr = sin6.pointee.sin6_addr
      let bytes = withUnsafeBytes(of: &addr) { Array($0) }
      guard bytes.count == 16 else { return true }
      // Unspecified :: or loopback ::1
      let allZeroPrefix15 = bytes[0..<15].allSatisfy { $0 == 0 }
      if allZeroPrefix15 && (bytes[15] == 0 || bytes[15] == 1) { return true }
      // IPv4-mapped ::ffff:a.b.c.d
      if bytes[0..<10].allSatisfy({ $0 == 0 }) && bytes[10] == 0xff && bytes[11] == 0xff {
        return isForbiddenIPv4Bytes((bytes[12], bytes[13], bytes[14], bytes[15]))
      }
      // NAT64 well-known prefix 64:ff9b::/96
      if bytes[0] == 0x00 && bytes[1] == 0x64 && bytes[2] == 0xff && bytes[3] == 0x9b && bytes[4..<12].allSatisfy({ $0 == 0 }) {
        return isForbiddenIPv4Bytes((bytes[12], bytes[13], bytes[14], bytes[15]))
      }
      // ULA fc00::/7, link-local fe80::/10, multicast ff00::/8
      if (bytes[0] & 0xfe) == 0xfc { return true }
      if bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80 { return true }
      if bytes[0] == 0xff { return true }
      return false
    }
  }
  return true
}

private func isForbiddenWebhookHost(_ host: String) -> Bool {
  let h = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
  if h.isEmpty || h == "localhost" || h.hasSuffix(".localhost") || h.hasSuffix(".local") || h.hasSuffix(".internal") {
    return true
  }
  // Check numeric IP literals via inet_pton first
  var v4 = in_addr()
  if inet_pton(AF_INET, h, &v4) == 1 {
    let ip = UInt32(bigEndian: v4.s_addr)
    return isForbiddenIPv4Bytes((UInt8((ip >> 24) & 0xff), UInt8((ip >> 16) & 0xff), UInt8((ip >> 8) & 0xff), UInt8(ip & 0xff)))
  }
  var v6 = in6_addr()
  if inet_pton(AF_INET6, h, &v6) == 1 {
    var sin6 = sockaddr_in6()
    sin6.sin6_family = sa_family_t(AF_INET6)
    sin6.sin6_addr = v6
    return withUnsafePointer(to: &sin6) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { isForbiddenSockaddr($0) }
    }
  }
  return false
}

private func validateResolvedWebhookHost(_ host: String, port: Int) throws {
  let cleanHost = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
  if isForbiddenWebhookHost(cleanHost) {
    throw AppError("For SSRF safety, webhooks only allow public HTTPS URLs")
  }
  var hints = addrinfo()
  hints.ai_socktype = SOCK_STREAM
  hints.ai_family = AF_UNSPEC
  var res: UnsafeMutablePointer<addrinfo>?
  let rc = getaddrinfo(cleanHost, String(port), &hints, &res)
  guard rc == 0, let head = res else {
    throw AppError("Webhook host name resolution failed; request rejected")
  }
  defer { freeaddrinfo(head) }
  var resolvedCount = 0
  var cursor: UnsafeMutablePointer<addrinfo>? = head
  while let info = cursor {
    if let sa = info.pointee.ai_addr {
      resolvedCount += 1
      if isForbiddenSockaddr(sa) {
        throw AppError("For SSRF safety, the webhook resolves to a private or reserved address; request rejected")
      }
    }
    cursor = info.pointee.ai_next
  }
  if resolvedCount == 0 {
    throw AppError("Webhook did not resolve to any public address")
  }
}

func executePluginWebhook(action: PluginWebhookAction, input: String, account: String, url: String) async throws -> String {
  // Reject template placeholders inside the scheme/authority portion of action.url
  guard let templateBase = URL(string: action.url.replacingOccurrences(of: "{{", with: "x").replacingOccurrences(of: "}}", with: "x")),
        templateBase.scheme?.lowercased() == "https",
        let templateHost = templateBase.host,
        !action.url.prefix(while: { $0 != "/" && $0 != "?" && $0 != "#" }).contains("{{") else {
    throw AppError("For SSRF safety, webhooks only allow a fixed public HTTPS host")
  }
  let encodedInput = input.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
  let encodedAccount = account.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
  let encodedUrl = url.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
  let renderedUrlStr = renderMacroTemplate(action.url, input: encodedInput, account: encodedAccount, url: encodedUrl)
  guard let endpoint = URL(string: renderedUrlStr),
        endpoint.scheme?.lowercased() == "https",
        let host = endpoint.host,
        host.lowercased() == templateHost.lowercased() else {
    throw AppError("For SSRF safety, webhooks only allow public HTTPS URLs")
  }
  let port = endpoint.port ?? 443
  try await Task.detached(priority: .userInitiated) {
    try validateResolvedWebhookHost(host, port: port)
  }.value
  var req = URLRequest(url: endpoint)
  req.httpMethod = action.method
  req.timeoutInterval = 30
  for (k, v) in action.headers { req.setValue(v, forHTTPHeaderField: k) }
  if action.method.uppercased() == "POST" {
    if req.value(forHTTPHeaderField: "Content-Type") == nil {
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let bodyStr = renderMacroTemplate(
      action.bodyTemplate,
      input: escapeJsonStringInner(input),
      account: escapeJsonStringInner(account),
      url: escapeJsonStringInner(url)
    )
    req.httpBody = Data(bodyStr.utf8)
  }
  let noRedirect = NoRedirectDelegate()
  let session = URLSession(configuration: .ephemeral, delegate: noRedirect, delegateQueue: nil)
  defer { session.finishTasksAndInvalidate() }
  let (data, resp) = try await session.data(for: req)
  let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
  if (300...399).contains(code) {
    throw AppError("Webhook returned a redirect (HTTP \(code)); not followed for safety")
  }
  let text = String(data: data, encoding: .utf8) ?? ""
  guard (200...299).contains(code) else { throw AppError("Webhook HTTP \(code): \(text.prefix(200))") }
  if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
    for k in ["result", "output", "text", "message"] {
      if let s = obj[k] as? String { return s }
    }
  }
  return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Webhook executed successfully" : text.trimmingCharacters(in: .whitespacesAndNewlines)
}
