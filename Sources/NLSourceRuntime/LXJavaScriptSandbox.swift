import CommonCrypto
import CryptoKit
import Foundation
import JavaScriptCore
import Security

struct LXInitResult: Sendable {
    var sources: [String: [String]]
    var actions: [String: [String]]

    var orderedChannels: [String] { Array(sources.keys) }
}

/// Native JavaScriptCore sandbox implementing LX Music UserApi v2 protocol without WebView overhead.
final class LXJavaScriptSandbox: @unchecked Sendable {
    let scriptID: String
    let scriptName: String
    let scriptVersion: String
    private let scriptCode: String
    private let queue = DispatchQueue(label: "com.personal.nlmusic.jsc.\(UUID().uuidString)")
    private var vm: JSVirtualMachine?
    private var context: JSContext?
    private var activeTasks: [String: URLSessionDataTask] = [:]
    private var pendingResolveCallbacks: [String: CheckedContinuation<URL, Error>] = [:]

    init(scriptID: String, scriptName: String, scriptVersion: String = "2.0.0", scriptCode: String) {
        self.scriptID = scriptID
        self.scriptName = scriptName
        self.scriptVersion = scriptVersion
        self.scriptCode = scriptCode
    }

    func initializeAndReadSources() throws -> LXInitResult {
        var result = LXInitResult(sources: [:], actions: [:])
        var initError: Error?

        queue.sync {
            let machine = JSVirtualMachine()
            let ctx = JSContext(virtualMachine: machine)!
            self.vm = machine
            self.context = ctx

            ctx.exceptionHandler = { _, exc in
                let msg = exc?.toString() ?? "Unknown JS Exception"
                RuntimeLog.shared.error("LX JS 异常 (\(self.scriptName)): \(msg)")
            }

            let resolveDone: @convention(block) (String, String, String) -> Void = { [weak self] cid, urlStr, errMsg in
                guard let self else { return }
                self.queue.async {
                    guard let continuation = self.pendingResolveCallbacks.removeValue(forKey: cid) else { return }
                    if !errMsg.isEmpty {
                        continuation.resume(throwing: NSError(domain: "LXSandbox", code: -3, userInfo: [NSLocalizedDescriptionKey: errMsg]))
                        return
                    }
                    if let u = URL(string: urlStr.trimmingCharacters(in: .whitespacesAndNewlines)),
                       let scheme = u.scheme?.lowercased(),
                       scheme == "https" || scheme == "http" {
                        continuation.resume(returning: u)
                    } else {
                        continuation.resume(throwing: NSError(domain: "LXSandbox", code: -4, userInfo: [NSLocalizedDescriptionKey: "音源未返回有效音频地址"]))
                    }
                }
            }
            ctx.setObject(resolveDone, forKeyedSubscript: "__nlResolveDone" as NSString)

            let postHandler: @convention(block) (String, String) -> Void = { [weak self] event, jsonStr in
                guard let self else { return }
                if event == "inited" {
                    if let data = jsonStr.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let sources = obj["sources"] as? [String: [String: Any]] {
                        var qualMap: [String: [String]] = [:]
                        var actMap: [String: [String]] = [:]
                        for (channel, meta) in sources {
                            let ch = channel.lowercased()
                            qualMap[ch] = meta["qualitys"] as? [String] ?? []
                            actMap[ch] = meta["actions"] as? [String] ?? ["musicUrl"]
                        }
                        result = LXInitResult(sources: qualMap, actions: actMap)
                    }
                } else if event == "http" {
                    self.handleBridgeHTTP(jsonStr)
                } else if event == "cancel" {
                    self.activeTasks[jsonStr]?.cancel()
                    self.activeTasks.removeValue(forKey: jsonStr)
                } else if event == "scriptError" {
                    initError = NSError(domain: "LXSandbox", code: -1, userInfo: [NSLocalizedDescriptionKey: jsonStr])
                }
            }

            let md5Handler: @convention(block) (String) -> String = { b64Input in
                let data = Data(base64Encoded: b64Input) ?? Data(b64Input.utf8)
                let digest = Insecure.MD5.hash(data: data)
                return digest.map { String(format: "%02x", $0) }.joined()
            }

            let aesHandler: @convention(block) (String, String, String, String) -> String = { b64Buf, mode, b64Key, b64IV in
                guard let inData = Data(base64Encoded: b64Buf),
                      let keyData = Data(base64Encoded: b64Key) else { return "" }
                let ivData = Data(base64Encoded: b64IV) ?? Data()
                let isECB = mode.lowercased().contains("ecb")
                var outLength = inData.count + kCCBlockSizeAES128
                var outData = Data(count: outLength)
                let options = CCOptions(kCCOptionPKCS7Padding | (isECB ? kCCOptionECBMode : 0))
                let status = outData.withUnsafeMutableBytes { outPtr in
                    inData.withUnsafeBytes { inPtr in
                        keyData.withUnsafeBytes { keyPtr in
                            ivData.withUnsafeBytes { ivPtr in
                                CCCrypt(
                                    CCOperation(kCCEncrypt),
                                    CCAlgorithm(kCCAlgorithmAES),
                                    options,
                                    keyPtr.baseAddress, keyData.count,
                                    ivData.isEmpty ? nil : ivPtr.baseAddress,
                                    inPtr.baseAddress, inData.count,
                                    outPtr.baseAddress, outLength,
                                    &outLength
                                )
                            }
                        }
                    }
                }
                guard status == kCCSuccess else { return "" }
                outData.count = outLength
                return outData.base64EncodedString()
            }

            let rsaHandler: @convention(block) (String, String) -> String = { b64Buf, pubKeyRaw in
                guard let inData = Data(base64Encoded: b64Buf),
                      let encrypted = Self.rsaEncryptNoPadding(inData, publicKeyString: pubKeyRaw) else {
                    return ""
                }
                return encrypted.base64EncodedString()
            }

            let randomBytesHandler: @convention(block) (Int) -> String = { count in
                let bounded = max(0, min(4096, count))
                var bytes = [UInt8](repeating: 0, count: bounded)
                if bounded > 0 {
                    _ = SecRandomCopyBytes(kSecRandomDefault, bounded, &bytes)
                }
                return Data(bytes).base64EncodedString()
            }

            ctx.setObject(postHandler, forKeyedSubscript: "__nlPost" as NSString)
            ctx.setObject(md5Handler, forKeyedSubscript: "__nlMD5" as NSString)
            ctx.setObject(aesHandler, forKeyedSubscript: "__nlAES" as NSString)
            ctx.setObject(rsaHandler, forKeyedSubscript: "__nlRSA" as NSString)
            ctx.setObject(randomBytesHandler, forKeyedSubscript: "__nlRandomBytes" as NSString)

            let bootstrap = Self.userApiBootstrapJS(
                scriptName: scriptName,
                scriptVersion: scriptVersion,
                rawScript: scriptCode
            )
            ctx.evaluateScript(bootstrap)
            ctx.evaluateScript("if (typeof globalThis.__nlRunScript === 'function') globalThis.__nlRunScript();")
        }

        if let initError { throw initError }
        return result
    }

    func resolveURL(source: String, track: Track, quality: String) async throws -> URL {
        var musicInfo: [String: Any] = [
            "id": track.id,
            "songmid": track.extraMeta["songmid"] ?? track.id,
            "name": track.title,
            "singer": track.artist,
            "albumName": track.album,
            "interval": Self.formatInterval(track.durationMs)
        ]
        for (k, v) in track.extraMeta where !v.isEmpty {
            musicInfo[k] = v
        }
        return try await resolveURL(source: source, musicInfo: musicInfo, quality: quality)
    }

    func resolveURL(source: String, songID: String, quality: String) async throws -> URL {
        let musicInfo: [String: Any] = [
            "songmid": songID,
            "id": songID
        ]
        return try await resolveURL(source: source, musicInfo: musicInfo, quality: quality)
    }

    func resolveURL(source: String, musicInfo: [String: Any], quality: String) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            queue.async { [weak self] in
                guard let self, let ctx = self.context else {
                    cont.resume(throwing: NSError(domain: "LXSandbox", code: -2, userInfo: [NSLocalizedDescriptionKey: "音源运行时未就绪"]))
                    return
                }
                let callID = UUID().uuidString
                self.pendingResolveCallbacks[callID] = cont

                self.queue.asyncAfter(deadline: .now() + 15) { [weak self] in
                    guard let self, let timedOut = self.pendingResolveCallbacks.removeValue(forKey: callID) else { return }
                    timedOut.resume(throwing: NSError(domain: "LXSandbox", code: -6, userInfo: [NSLocalizedDescriptionKey: "音源脚本解析超时 (15s)"]))
                }

                let payload: [String: Any] = [
                    "source": source,
                    "action": "musicUrl",
                    "info": ["musicInfo": musicInfo, "type": quality]
                ]
                guard let data = try? JSONSerialization.data(withJSONObject: payload),
                      let json = String(data: data, encoding: .utf8) else {
                    if let c = self.pendingResolveCallbacks.removeValue(forKey: callID) {
                        c.resume(throwing: NSError(domain: "LXSandbox", code: -5, userInfo: [NSLocalizedDescriptionKey: "请求编码失败"]))
                    }
                    return
                }
                let escaped = json.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
                ctx.evaluateScript("globalThis.__nlInvokeRequest('\(callID)', '\(escaped)');")
            }
        }
    }

    private func handleBridgeHTTP(_ rawJSON: String) {
        guard rawJSON.utf8.count <= 2_000_000,
              let data = rawJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let key = obj["requestKey"] as? String,
              let urlStr = obj["url"] as? String else { return }

        let options = obj["options"] as? [String: Any] ?? [:]
        do {
            let strict = Self.readStrictHTTPSFlag()
            let validatedURL = try SSRFGuard.validateExternalScriptURL(urlStr, strictHTTPS: strict)
            var req = URLRequest(url: validatedURL, timeoutInterval: 12)
            req.httpMethod = (options["method"] as? String)?.uppercased() ?? "GET"
            if let headers = options["headers"] as? [String: Any] {
                for (k, v) in headers { req.setValue("\(v)", forHTTPHeaderField: k) }
            }
            if let bodyStr = options["body"] as? String {
                req.httpBody = bodyStr.data(using: .utf8)
            } else if let form = options["form"] as? [String: Any] {
                let encoded = form.map { k, v in
                    let ek = k.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? k
                    let ev = "\(v)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "\(v)"
                    return "\(ek)=\(ev)"
                }.joined(separator: "&")
                req.httpBody = encoded.data(using: .utf8)
                if req.value(forHTTPHeaderField: "Content-Type") == nil {
                    req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
                }
            } else if let formData = options["body"] as? [String: Any],
                      let jsonBody = try? JSONSerialization.data(withJSONObject: formData) {
                req.httpBody = jsonBody
            }

            let task = URLSession.shared.dataTask(with: req) { [weak self] respData, resp, err in
                guard let self else { return }
                self.queue.async {
                    self.activeTasks.removeValue(forKey: key)
                    if let err {
                        self.dispatchHTTPResult(key: key, payload: ["error": err.localizedDescription])
                        return
                    }
                    if let respData, respData.count > 2_000_000 {
                        self.dispatchHTTPResult(key: key, payload: ["error": "响应体超过 2 MiB 安全限制"])
                        return
                    }
                    let httpResp = resp as? HTTPURLResponse
                    let status = httpResp?.statusCode ?? 200
                    var respHeaders: [String: String] = [:]
                    httpResp?.allHeaderFields.forEach { k, v in
                        respHeaders["\(k)".lowercased()] = "\(v)"
                    }
                    let bodyStr = respData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    let parsedBody = (respData.flatMap { try? JSONSerialization.jsonObject(with: $0) }) ?? bodyStr
                    self.dispatchHTTPResult(key: key, payload: [
                        "statusCode": status,
                        "headers": respHeaders,
                        "body": parsedBody
                    ])
                }
            }
            activeTasks[key] = task
            task.resume()
        } catch {
            dispatchHTTPResult(key: key, payload: ["error": error.localizedDescription])
        }
    }

    private static func readStrictHTTPSFlag() -> Bool {
        let groupDefaults = UserDefaults(suiteName: "group.com.personal.nlmusic") ?? .standard
        return groupDefaults.object(forKey: "pref.thirdPartyNetworkGuard") as? Bool ?? true
    }

    private func dispatchHTTPResult(key: String, payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        let escapedKey = key.replacingOccurrences(of: "'", with: "\\'")
        context?.evaluateScript("if (typeof globalThis.__nlHttpResponse === 'function') globalThis.__nlHttpResponse('\(escapedKey)', \(json));")
    }

    private static func formatInterval(_ ms: Int) -> String {
        let total = max(0, ms / 1000)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    // MARK: - RSA Public Key (SPKI -> PKCS#1) & Raw NoPadding Encryption
    private static func rsaEncryptNoPadding(_ input: Data, publicKeyString: String) -> Data? {
        let stripped = publicKeyString
            .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----BEGIN RSA PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END RSA PUBLIC KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
        guard let derData = Data(base64Encoded: stripped) else { return nil }
        let pkcs1Data = unwrapSPKIHeaderIfNeeded(derData)

        let attrs: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic
        ]
        var cfError: Unmanaged<CFError>?
        guard let secKey = SecKeyCreateWithData(pkcs1Data as CFData, attrs as CFDictionary, &cfError) else {
            return nil
        }
        let blockSize = SecKeyGetBlockSize(secKey)
        guard input.count <= blockSize else { return nil }
        var padded = Data(count: blockSize - input.count)
        padded.append(input)
        return SecKeyCreateEncryptedData(secKey, .rsaEncryptionRaw, padded as CFData, &cfError) as Data?
    }

    private static func unwrapSPKIHeaderIfNeeded(_ der: Data) -> Data {
        // ASN.1 RSA encryption OID: 1.2.840.113549.1.1.1
        let rsaOID: [UInt8] = [0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01]
        let bytes = [UInt8](der)
        guard let oidEnd = findOIDEnd(in: bytes, needle: rsaOID) else { return der }
        var idx = oidEnd
        // Skip optional NULL (05 00)
        if idx + 1 < bytes.count, bytes[idx] == 0x05, bytes[idx + 1] == 0x00 {
            idx += 2
        }
        // Expect BIT STRING (0x03)
        guard idx < bytes.count, bytes[idx] == 0x03 else { return der }
        idx += 1
        guard idx < bytes.count else { return der }
        let lenByte = bytes[idx]
        idx += 1
        if (lenByte & 0x80) != 0 {
            let lenBytesCount = Int(lenByte & 0x7F)
            idx += lenBytesCount
        }
        // Skip unused-bits octet (0x00)
        guard idx < bytes.count, bytes[idx] == 0x00 else { return der }
        idx += 1
        guard idx < bytes.count else { return der }
        return Data(bytes[idx...])
    }

    private static func findOIDEnd(in haystack: [UInt8], needle: [UInt8]) -> Int? {
        guard !needle.isEmpty, haystack.count >= needle.count else { return nil }
        for i in 0...(haystack.count - needle.count) {
            if Array(haystack[i..<(i + needle.count)]) == needle {
                return i + needle.count
            }
        }
        return nil
    }

    // MARK: - Pure-JS LX UserApi v2 Bootstrap (Zero btoa/atob dependency)
    static func userApiBootstrapJS(scriptName: String, scriptVersion: String = "2.0.0", rawScript: String) -> String {
        let escapedName = (try? JSONSerialization.data(withJSONObject: [scriptName])).flatMap { String(data: $0, encoding: .utf8) } ?? "[\"LX Script\"]"
        let escapedVer = (try? JSONSerialization.data(withJSONObject: [scriptVersion])).flatMap { String(data: $0, encoding: .utf8) } ?? "[\"2.0.0\"]"
        let escapedCode = (try? JSONSerialization.data(withJSONObject: [rawScript])).flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"

        return """
        (() => {
          'use strict';
          const pending = new Map();
          const events = { request: null };
          let initialized = false;
          const EVENT_NAMES = Object.freeze({ request: 'request', inited: 'inited', updateAlert: 'updateAlert' });
          const rawScript = (\(escapedCode))[0];
          const scriptName = (\(escapedName))[0];
          const scriptVer = (\(escapedVer))[0];

          const B64_CHARS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
          const B64_LOOKUP = (() => {
            const m = new Int16Array(256).fill(-1);
            for (let i = 0; i < B64_CHARS.length; i++) m[B64_CHARS.charCodeAt(i)] = i;
            return m;
          })();

          const __b64Encode = (u8) => {
            const bytes = u8 instanceof Uint8Array ? u8 : new Uint8Array(u8 || []);
            let out = '';
            for (let i = 0; i < bytes.length; i += 3) {
              const b0 = bytes[i];
              const has1 = i + 1 < bytes.length;
              const has2 = i + 2 < bytes.length;
              const b1 = has1 ? bytes[i + 1] : 0;
              const b2 = has2 ? bytes[i + 2] : 0;
              const trip = (b0 << 16) | (b1 << 8) | b2;
              out += B64_CHARS[(trip >> 18) & 63];
              out += B64_CHARS[(trip >> 12) & 63];
              out += has1 ? B64_CHARS[(trip >> 6) & 63] : '=';
              out += has2 ? B64_CHARS[trip & 63] : '=';
            }
            return out;
          };

          const __b64Decode = (str) => {
            const clean = String(str || '').replace(/[^A-Za-z0-9+/=]/g, '');
            if (!clean) return new Uint8Array(0);
            let pad = 0;
            if (clean.endsWith('==')) pad = 2;
            else if (clean.endsWith('=')) pad = 1;
            const outLen = Math.max(0, (clean.length >> 2) * 3 - pad);
            const out = new Uint8Array(outLen);
            let p = 0;
            for (let i = 0; i < clean.length; i += 4) {
              const c0 = B64_LOOKUP[clean.charCodeAt(i)] & 63;
              const c1 = B64_LOOKUP[clean.charCodeAt(i + 1)] & 63;
              const c2 = clean[i + 2] === '=' ? 0 : (B64_LOOKUP[clean.charCodeAt(i + 2)] & 63);
              const c3 = clean[i + 3] === '=' ? 0 : (B64_LOOKUP[clean.charCodeAt(i + 3)] & 63);
              const trip = (c0 << 18) | (c1 << 12) | (c2 << 6) | c3;
              if (p < outLen) out[p++] = (trip >> 16) & 255;
              if (p < outLen) out[p++] = (trip >> 8) & 255;
              if (p < outLen) out[p++] = trip & 255;
            }
            return out;
          };

          const utf8ToBytes = (str) => {
            const s = String(str);
            try {
              const enc = unescape(encodeURIComponent(s));
              const out = new Uint8Array(enc.length);
              for (let i = 0; i < enc.length; i++) out[i] = enc.charCodeAt(i) & 255;
              return out;
            } catch (_) {
              const arr = [];
              for (let i = 0; i < s.length; i++) {
                const c = s.charCodeAt(i);
                if (c < 0x80) arr.push(c);
                else if (c < 0x800) { arr.push(0xc0 | (c >> 6), 0x80 | (c & 0x3f)); }
                else { arr.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 0x3f), 0x80 | (c & 0x3f)); }
              }
              return new Uint8Array(arr);
            }
          };

          const bytesToUtf8 = (u8) => {
            const bytes = u8 instanceof Uint8Array ? u8 : new Uint8Array(u8 || []);
            let latin = '';
            for (let i = 0; i < bytes.length; i++) latin += String.fromCharCode(bytes[i]);
            try { return decodeURIComponent(escape(latin)); }
            catch (_) { return latin; }
          };

          const toBytes = (input, enc) => {
            if (input == null) return new Uint8Array(0);
            if (input instanceof Uint8Array) return input;
            if (ArrayBuffer.isView(input)) return new Uint8Array(input.buffer, input.byteOffset, input.byteLength);
            if (input instanceof ArrayBuffer) return new Uint8Array(input);
            if (Array.isArray(input)) return new Uint8Array(input);
            if (typeof input === 'string') {
              const e = String(enc || 'utf8').toLowerCase();
              if (e === 'hex') {
                const clean = input.replace(/[^0-9a-fA-F]/g, '');
                const out = new Uint8Array(Math.floor(clean.length / 2));
                for (let i = 0; i < out.length; i++) out[i] = parseInt(clean.substr(i * 2, 2), 16) & 255;
                return out;
              }
              if (e === 'base64') return __b64Decode(input);
              if (e === 'latin1' || e === 'binary') {
                const out = new Uint8Array(input.length);
                for (let i = 0; i < input.length; i++) out[i] = input.charCodeAt(i) & 255;
                return out;
              }
              return utf8ToBytes(input);
            }
            return utf8ToBytes(String(input));
          };

          const from = (input, enc) => toBytes(input, enc);

          const bufToString = (buf, fmt) => {
            const arr = toBytes(buf);
            const f = String(fmt || 'utf8').toLowerCase();
            if (f === 'hex') {
              let h = '';
              for (let i = 0; i < arr.length; i++) h += arr[i].toString(16).padStart(2, '0');
              return h;
            }
            if (f === 'base64') return __b64Encode(arr);
            if (f === 'latin1' || f === 'binary') {
              let s = '';
              for (let i = 0; i < arr.length; i++) s += String.fromCharCode(arr[i]);
              return s;
            }
            return bytesToUtf8(arr);
          };

          const utils = Object.freeze({
            buffer: Object.freeze({ from, bufToString }),
            crypto: Object.freeze({
              randomBytes(n) { return __b64Decode(__nlRandomBytes(Number(n) || 0)); },
              md5(s) { return __nlMD5(__b64Encode(toBytes(s, 'utf8'))); },
              aesEncrypt(buf, mode, key, iv) {
                return __b64Decode(__nlAES(
                  __b64Encode(toBytes(buf)),
                  String(mode || 'aes-128-ecb'),
                  __b64Encode(toBytes(key)),
                  iv == null ? '' : __b64Encode(toBytes(iv))
                ));
              },
              rsaEncrypt(buf, key) {
                return __b64Decode(__nlRSA(__b64Encode(toBytes(buf)), String(key || '')));
              }
            })
          });

          const send = (event, data) => {
            if (event === EVENT_NAMES.inited) {
              if (initialized) return Promise.reject(new Error('Script already inited'));
              initialized = true;
              __nlPost('inited', JSON.stringify(data || {}));
              return Promise.resolve();
            }
            if (event === EVENT_NAMES.updateAlert) {
              __nlPost('updateAlert', JSON.stringify(data || {}));
              return Promise.resolve();
            }
            return Promise.resolve();
          };

          const on = (event, handler) => {
            if (event !== EVENT_NAMES.request || typeof handler !== 'function') return Promise.reject(new Error('Unsupported handler'));
            events.request = handler;
            return Promise.resolve();
          };

          const request = (url, options, callback) => {
            if (typeof options === 'function') { callback = options; options = {}; }
            const key = String(Math.random()) + String(Date.now());
            pending.set(key, callback);
            __nlPost('http', JSON.stringify({ requestKey: key, url: String(url), options: options || {} }));
            return () => { if (pending.delete(key)) __nlPost('cancel', key); };
          };

          Object.defineProperty(globalThis, 'lx', {
            value: Object.freeze({
              EVENT_NAMES, request, send, on, utils, version: '2.0.0', env: 'mobile',
              currentScriptInfo: Object.freeze({ name: scriptName, version: scriptVer, rawScript })
            }),
            configurable: false, writable: false
          });

          globalThis.__nlHttpResponse = (key, payload) => {
            const cb = pending.get(key); if (!cb) return;
            pending.delete(key);
            if (payload && payload.error) { cb(new Error(payload.error), null, null); return; }
            cb(null, payload, payload ? payload.body : null);
          };

          globalThis.__nlInvokeRequest = (callId, jsonPayload) => {
            if (!events.request) { __nlResolveDone(callId, '', '脚本未注册 request 处理器'); return; }
            try {
              const req = JSON.parse(jsonPayload);
              Promise.resolve(events.request(req)).then(
                res => __nlResolveDone(callId, typeof res === 'string' ? res : (res && res.url ? String(res.url) : ''), ''),
                err => __nlResolveDone(callId, '', String(err && err.message ? err.message : err))
              );
            } catch (e) { __nlResolveDone(callId, '', String(e && e.message ? e.message : e)); }
          };

          globalThis.__nlRunScript = () => {
            try { (0, eval)(rawScript); }
            catch (e) { __nlPost('scriptError', String(e && e.message ? e.message : e)); }
          };
        })();
        """
    }
}
