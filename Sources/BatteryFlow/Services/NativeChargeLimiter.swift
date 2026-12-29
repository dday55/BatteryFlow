import Foundation

struct NativeChargeLimitStatus: Decodable, Equatable {
    let supported: Bool
    let enabled: Bool
    let limit: Int
    let available: [Int]
}

/// macOS 27+ built-in charge limit (System Settings > Battery > Charge Limit).
///
/// Firmware on newer Macs no longer exposes the SMC `bfF0`/`bfD0`/`bfE0` charge keys that
/// BatteryFlow's privileged helper writes to. Instead macOS manages a manual charge limit
/// through PowerUIAgent, exposed by the private `PowerUISmartChargeClient` class.
/// It needs no administrator rights, is enforced by the firmware (also during sleep and
/// across reboots), and offers limits of 80-100% (100% means no limit).
enum NativeChargeLimiter {
    /// One JXA script drives `PowerUISmartChargeClient`. Using the stock JXA runtime keeps the
    /// app independent of the private framework's binary layout across OS updates.
    private static let script = """
    ObjC.import("Foundation");
    function run(argv) {
        var action = argv[0];
        var bundle = $.NSBundle.bundleWithPath("/System/Library/PrivateFrameworks/PowerUI.framework");
        var loaded = bundle ? bundle.load : false;
        var cls = loaded ? $.NSClassFromString("PowerUISmartChargeClient") : null;
        if (!cls || cls.isNil()) {
            if (action === "status") {
                return JSON.stringify({supported:false, enabled:false, limit:100, available:[]});
            }
            return "error: PowerUI charge limit client unavailable";
        }
        var client = cls.alloc.initWithClientName($("BatteryFlow"));

        function errorText(e) {
            return (e[0] && !e[0].isNil()) ? e[0].localizedDescription.js : "";
        }

        if (action === "status") {
            var out = {supported:false, enabled:false, limit:100, available:[]};
            // JXA may hand back ObjC numbers rather than JS booleans; always coerce.
            out.supported = Number(client.isMCLSupported) !== 0;
            if (out.supported) {
                var e1 = Ref();
                var enabled = client.isMCLCurrentlyEnabled(e1);
                if (!(e1[0] && !e1[0].isNil())) out.enabled = Number(enabled) !== 0;
                var e2 = Ref();
                var limit = client.getMCLLimitWithError(e2);
                if (!(e2[0] && !e2[0].isNil())) out.limit = Number(limit);
                var e3 = Ref();
                var arr = client.availableChargeLimitsWithError(e3);
                if (!(e3[0] && !e3[0].isNil()) && arr && !arr.isNil()) {
                    out.available = ObjC.deepUnwrap(arr).map(Number);
                }
            }
            return JSON.stringify(out);
        }

        if (Number(client.isMCLSupported) === 0) {
            return "error: this Mac does not support the system charge limit";
        }

        if (action === "apply") {
            var want = parseInt(argv[1], 10);
            var e0 = Ref();
            var limits = client.availableChargeLimitsWithError(e0);
            if (limits && !limits.isNil()) {
                var allowed = ObjC.deepUnwrap(limits).map(Number);
                if (allowed.length && allowed.indexOf(want) < 0) {
                    return "error: limit " + want + "% is not available (supported: " + allowed.join(", ") + ")";
                }
            }
            var e1 = Ref();
            var enabled = client.isMCLCurrentlyEnabled(e1);
            if (!(e1[0] && !e1[0].isNil()) && Number(enabled) !== 0) {
                var e2 = Ref();
                var current = client.getMCLLimitWithError(e2);
                if (!(e2[0] && !e2[0].isNil()) && Number(current) == want) return "ok";
            } else {
                var e3 = Ref();
                if (!client.enableMCL(e3)) return "error: " + errorText(e3);
            }
            var e4 = Ref();
            if (!client.setMCLLimitError(want, e4)) return "error: " + errorText(e4);
            var e5 = Ref();
            var nowEnabled = client.isMCLCurrentlyEnabled(e5);
            var e6 = Ref();
            var nowLimit = client.getMCLLimitWithError(e6);
            return (Number(nowEnabled) !== 0 && Number(nowLimit) == want) ? "ok" : "error: limit verification failed";
        }

        if (action === "disable") {
            var e0 = Ref();
            var enabled = client.isMCLCurrentlyEnabled(e0);
            if (e0[0] && !e0[0].isNil()) return "error: " + errorText(e0);
            if (Number(enabled) === 0) return "ok";
            var e1 = Ref();
            return client.disableMCL(e1) ? "ok" : "error: " + errorText(e1);
        }

        return "error: unknown action";
    }
    """

    /// Queries support, current state and the limits offered by this Mac.
    /// Returns nil only when the helper process itself cannot be run or returns malformed output.
    static func status() -> NativeChargeLimitStatus? {
        let result = runScript(arguments: ["status"])
        guard result.ok,
              let data = result.output.data(using: .utf8),
              let status = try? JSONDecoder().decode(NativeChargeLimitStatus.self, from: data) else {
            return nil
        }
        return status
    }

    /// Sets the system manual charge limit. The caller must pass a value from `status().available`.
    static func apply(limit: Int) -> (ok: Bool, message: String) {
        let result = runScript(arguments: ["apply", String(limit)])
        return classify(result)
    }

    /// Clears the system manual charge limit so the Mac charges normally again.
    static func disable() -> (ok: Bool, message: String) {
        let result = runScript(arguments: ["disable"])
        return classify(result)
    }

    private static func classify(_ result: (ok: Bool, output: String)) -> (ok: Bool, message: String) {
        if result.ok && result.output == "ok" { return (true, "") }
        let message = result.output.hasPrefix("error: ")
            ? String(result.output.dropFirst("error: ".count))
            : result.output
        return (false, message.isEmpty ? L10n.t("error.unknown") : message)
    }

    private static func runScript(arguments: [String]) -> (ok: Bool, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script] + arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
        } catch {
            return (false, error.localizedDescription)
        }
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if process.terminationStatus != 0 {
            return (false, text.isEmpty ? L10n.f("error.helperExitCode", process.terminationStatus) : text)
        }
        return (true, text)
    }
}
