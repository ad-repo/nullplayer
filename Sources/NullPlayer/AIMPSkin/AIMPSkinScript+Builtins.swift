import Foundation

/// The Delphi run-time functions skins call that read nothing of the skin or the player: strings,
/// numbers, colours, dates and times, and the calls for things NullPlayer has nowhere to show.
/// Found by auditing every script in the corpus for names the interpreter did not handle
/// (`skills/aimp-skin-guide/reference/harness.md`). Each is resolved by name as the script
/// compiles; what reads the skin or the player is a `HostCall` (`AIMPSkinScript+HostBridge.swift`).
extension AIMPSkinScript {
    enum Builtin: Sendable {
        // `var` parameters: the first argument is the variable, read by name.
        case inc, dec, delete
        // Strings, 1-based as Pascal's.
        case toText, toNumber, toInteger, copy, pos, chr, ord, insert, compareText, compareStr, trim, length, uppercase, lowercase, format
        // Numbers.
        case round, trunc, frac, abs, sqr, sqrt, ln, exp, sin, cos, arctan, log10, pi, power, min, max, random
        case strToBool, boolToStr, validInt, validFloat, formatFloat, null
        // Colours: a `TColor` is $00BBGGRR, an ARGB number $AARRGGBB.
        case hsvToColor, hsvToColorAlpha, hslToColor, colorToHSV, colorToString, stringToColor, argbToColor, colorToARGB
        // Dates and times, as Delphi's `TDateTime`: days since 30 December 1899, the time its fraction.
        case now, date, time, encodeDate, encodeTime, decodeTime, decodeDate, dayOfWeek, formatDateTime
        case dateTimeToStr, timeToStr, dateToStr
        /// `TASEBindings(V.Get('Bindings'))`, `TComponent(…)`: a cast is the value as it is; the
        /// bare class is what `TASEBindings.Create` is called on.
        case cast
        case findResource
        /// AIMP's colour dialog; NullPlayer has none to show, so it reads as cancelled and the
        /// colour stays (A4's custom background colour).
        case executeColorPicker
        /// AIMP's "smooth animation" option; NullPlayer has none, so skins take their instant path.
        case isFadingEnabled
        /// Messages, debugging, the clipboard, update batching, seeding `Random` (which is fixed),
        /// and switching to another installed skin by name (Red Bias's "back to the old skin"
        /// button, NullPlayer's own skin menu's job): nothing to do.
        case nothing

        /// The one table of names: what each built-in is called in a script, lowercased.
        private static let table: [String: Builtin] = [
            "inttostr": .toText, "floattostr": .toText, "vartostr": .toText,
            "strtoint": .toInteger, "strtofloat": .toNumber, "strtointdef": .toInteger, "strtoint64": .toInteger, "strtoint64def": .toInteger,
            "copy": .copy, "pos": .pos, "chr": .chr, "ord": .ord, "insert": .insert,
            "comparetext": .compareText, "comparestr": .compareStr, "trim": .trim, "length": .length,
            "uppercase": .uppercase, "lowercase": .lowercase, "format": .format,
            "round": .round, "trunc": .trunc, "int": .trunc, "frac": .frac, "abs": .abs, "sqr": .sqr, "sqrt": .sqrt,
            "ln": .ln, "exp": .exp, "sin": .sin, "cos": .cos, "arctan": .arctan, "log10": .log10, "pi": .pi,
            "power": .power, "min": .min, "max": .max, "random": .random,
            "strtobool": .strToBool, "booltostr": .boolToStr, "validint": .validInt, "validfloat": .validFloat,
            "formatfloat": .formatFloat, "null": .null,
            "hsvtocolor": .hsvToColor, "hsvtocolora": .hsvToColorAlpha, "hsltocolor": .hslToColor,
            "colortohsv": .colorToHSV, "colortohsva": .colorToHSV, "colortostring": .colorToString,
            "stringtocolor": .stringToColor, "argbtocolor": .argbToColor, "colortoargb": .colorToARGB,
            "now": .now, "date": .date, "time": .time, "encodedate": .encodeDate, "encodetime": .encodeTime,
            "decodetime": .decodeTime, "decodedate": .decodeDate, "dayofweek": .dayOfWeek, "formatdatetime": .formatDateTime,
            "datetimetostr": .dateTimeToStr, "timetostr": .timeToStr, "datetostr": .dateToStr,
            "tasebindings": .cast, "tcomponent": .cast, "findresource": .findResource,
            "executecolorpicker": .executeColorPicker, "isfadingenabled": .isFadingEnabled,
            "showmessage": .nothing, "outputdebugstring": .nothing, "copytoclipboard": .nothing, "applyskin": .nothing,
            "randomize": .nothing, "beginupdateresources": .nothing, "endupdateresources": .nothing,
            "beginupdate": .nothing, "endupdate": .nothing,
        ]

        /// The built-in `key` names, other than those that write a variable (`writingVariable`).
        init?(_ key: String) {
            guard let builtin = Self.table[key] else { return nil }
            self = builtin
        }

        /// `Inc(X[, n])`, `Dec(X[, n])` and `Delete(S, Index, Count)` when their first argument is a
        /// variable: these come before the program's own routines of the name.
        static func writingVariable(_ key: String, _ arguments: [Argument]) -> Builtin? {
            guard arguments.first?.variable != nil else { return nil }
            switch key {
            case "inc": return .inc
            case "dec": return .dec
            case "delete" where arguments.count == 3: return .delete
            default: return nil
            }
        }

        /// Whether the first argument is the variable's value as it stands (`Inc`, `Dec`, `Delete`),
        /// read by name rather than evaluated.
        var readsVariable: Bool {
            switch self {
            case .inc, .dec, .delete: return true
            default: return false
            }
        }

        /// What the built-in gives for `args`, and what it writes to its `var` parameters, by
        /// argument position.
        func call(_ args: [Value]) throws -> (value: Value, outputs: [Int: Value]) {
            func number(_ i: Int) -> Double { i < args.count ? args[i].number : 0 }
            func integer(_ i: Int) -> Int { AIMPSkinFormat.integer(number(i)) }
            func text(_ i: Int) -> String { i < args.count ? args[i].string : "" }
            func value(_ value: Value) -> (Value, [Int: Value]) { (value, [:]) }
            switch self {
            case .inc, .dec:
                let step = args.count > 1 ? number(1) : 1
                return (.none, [0: .number(number(0) + (self == .inc ? step : -step))])
            // Denon's EQ bands read their number from their name: `Band_7` less its first five letters.
            case .delete:
                var chars = Array(text(0))
                // Clamped before it is added, so `Delete(S, 1, MaxInt)` takes the rest without overflowing.
                let start = Swift.max(1, integer(1)) - 1, count = Swift.max(0, integer(2))
                if start < chars.count { chars.removeSubrange(start..<start + Swift.min(chars.count - start, count)) }
                return (.none, [0: .string(String(chars))])
            case .toText: return value(.string(text(0)))
            case .toNumber: return value(.number(Double(text(0)) ?? number(1)))
            // An integer, decimal or hex as Delphi reads it (`$FF`, `0xFF`: Qodux builds its colours
            // from `'0xFF' + R + G + B`); anything else (`'1.5'`) is the fallback.
            case .toInteger:
                let digits = text(0).trimmingCharacters(in: .whitespaces)
                let hex = digits.hasPrefix("$") ? digits.dropFirst() : digits.lowercased().hasPrefix("0x") ? digits.dropFirst(2) : nil
                let parsed = hex.map { Int64($0, radix: 16) } ?? Int64(digits)
                return value(.number(parsed.map(Double.init) ?? number(1)))
            case .copy:
                let chars = Array(text(0)), start = Swift.max(1, integer(1)) - 1
                let count = args.count > 2 ? Swift.max(0, integer(2)) : chars.count
                return value(.string(start < chars.count ? String(chars[start..<start + Swift.min(chars.count - start, count)]) : ""))
            case .pos:
                guard let range = text(1).range(of: text(0)), !text(0).isEmpty else { return value(.number(0)) }
                return value(.number(Double(text(1).distance(from: text(1).startIndex, to: range.lowerBound) + 1)))
            case .chr: return value(.string(UInt32(exactly: Swift.max(0, integer(0))).flatMap { UnicodeScalar($0) }.map { String(Character($0)) } ?? ""))
            case .ord: return value(.number(Double(text(0).unicodeScalars.first?.value ?? 0)))
            case .insert:
                // Held to `Run.textLimit` as `+` is: `Insert(S, S, 1)` in a loop doubles `S` each pass.
                try Run.checkTextLength(text(0).utf8.count + text(1).utf8.count)
                var target = Array(text(1))
                target.insert(contentsOf: Array(text(0)), at: Swift.min(Swift.max(1, integer(2)) - 1, target.count))
                return (.none, [1: .string(String(target))])
            case .compareText, .compareStr:
                let a = self == .compareText ? text(0).lowercased() : text(0), b = self == .compareText ? text(1).lowercased() : text(1)
                return value(.number(a == b ? 0 : a < b ? -1 : 1))
            case .trim: return value(.string(text(0).trimmingCharacters(in: .whitespaces)))
            // An array's is its element count (Sirius REM-228S's five-band tone script walks its
            // `Tones: array[1..5]` by `Length(Tones)`; read as 0, its knobs wrote −15 dB everywhere).
            // ponytail: the elements set, not the declared bounds; a sparse array reads short.
            case .length:
                if case .array(let elements)? = args.first { return value(.number(Double(elements.count))) }
                return value(.number(Double(args.first?.string.count ?? 0)))
            case .uppercase: return value(.string(text(0).uppercased()))
            case .lowercase: return value(.string(text(0).lowercased()))
            case .format: return value(.string(try AIMPSkinScript.format(text(0), args.count > 1 ? args[1] : .none)))
            // Delphi's `Round`, which FastScript calls, rounds a half to even: `Round(2.5)` is 2.
            case .round: return value(.number(number(0).rounded(.toNearestOrEven)))
            case .trunc: return value(.number(number(0).rounded(.towardZero)))
            case .frac: return value(.number(number(0) - number(0).rounded(.towardZero)))
            case .abs: return value(.number(Swift.abs(number(0))))
            case .sqr: return value(.number(number(0) * number(0)))
            case .sqrt: return value(.number(number(0) >= 0 ? number(0).squareRoot() : 0))
            case .ln: return value(.number(number(0) > 0 ? Foundation.log(number(0)) : 0))
            case .exp: return value(.number(Foundation.exp(number(0))))
            case .sin: return value(.number(Foundation.sin(number(0))))
            case .cos: return value(.number(Foundation.cos(number(0))))
            case .arctan: return value(.number(atan(number(0))))
            case .log10: return value(.number(number(0) > 0 ? Foundation.log10(number(0)) : 0))
            case .pi: return value(.number(Double.pi))
            case .power: return value(.number(pow(number(0), number(1))))
            case .min: return value(.number(Swift.min(number(0), number(1))))
            case .max: return value(.number(Swift.max(number(0), number(1))))
            // Fixed at 0, so `Randomize` has nothing to seed.
            case .random: return value(.number(0))
            case .strToBool: return value(.number(["true", "1", "-1"].contains(text(0).lowercased()) ? 1 : 0))
            case .boolToStr: return value(.string(number(0) != 0 ? "True" : "False"))
            case .validInt: return value(.number(Int(text(0)) != nil ? 1 : 0))
            case .validFloat: return value(.number(Double(text(0)) != nil ? 1 : 0))
            case .formatFloat:
                // `0.00`, `#,##0.0`: as many decimals as the pattern has after its point, and at least
                // as many digits before it as it has zeros there (Dark's `00.0` seconds), each held
                // to `formatWidthLimit` as `Format`'s precision is.
                // The positive section only: a `;` starts a negative or zero one, which is not the pattern's.
                let parts = text(0).prefix { $0 != ";" }.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
                let limit = AIMPSkinScript.formatWidthLimit
                let whole = Swift.min(parts[0].filter { $0 == "0" }.count, limit)
                let decimals = parts.count > 1 ? Swift.min(parts[1].filter { $0 == "0" || $0 == "#" }.count, limit) : 0
                let width = whole + (decimals > 0 ? decimals + 1 : 0) + (number(1) < 0 ? 1 : 0)
                return value(.string(String(format: "%0\(width).\(decimals)f", number(1))))
            case .null: return value(.none)
            case .hsvToColor: return value(.number(Self.argb(hue: number(0), saturation: number(1), value: number(2))))
            case .hsvToColorAlpha:
                let alpha = args.count > 3 ? Int(Swift.max(0, Swift.min(255, number(3)))) : 255
                return value(.number(Self.argb(hue: number(0), saturation: number(1), value: number(2), alpha: alpha)))
            case .hslToColor:
                // `HSLToColor(H, S, L)`: hue, saturation and lightness each 0–1, as AIMP reads them:
                // DEFIX Hi-End's picker, `HSLToColor(X / (ActualWidth - 1), 1, 1 - Y / …)`.
                let l = Swift.min(1, Swift.max(0, number(2))), s = Swift.min(1, Swift.max(0, number(1)))
                let v = l + s * Swift.min(l, 1 - l)
                return value(.number(Self.argb(hue: number(0) * 360, saturation: v > 0 ? 2 * (1 - l / v) : 0, value: v)))
            case .colorToHSV:
                // `ColorToHSV(Color, var H, S, V)`: hue 0–360, saturation and value 0–1, of an ARGB
                // colour, as `HSVToColor` takes them back (DEFIX Hi-End puts its picker's cursor at
                // `S * 179`, `(1 - V) * 179`; Soot clamps its backdrop's to 0–1).
                let c = UInt32(truncatingIfNeeded: integer(0))
                let r = Double((c >> 16) & 0xFF) / 255, g = Double((c >> 8) & 0xFF) / 255, b = Double(c & 0xFF) / 255
                let high = Swift.max(r, g, b), low = Swift.min(r, g, b), d = high - low
                var h = 0.0
                if d > 0 { h = high == r ? 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) : high == g ? 60 * ((b - r) / d + 2) : 60 * ((r - g) / d + 4) }
                if h < 0 { h += 360 }
                return (.none, [1: .number(h.rounded()), 2: .number(high > 0 ? d / high : 0), 3: .number(high)])
            // Eight bare hex digits, `AARRGGBB`: DEFIX Hi-End and Soot keep `Copy(ColorToString(c), 3, 6)`,
            // the `RRGGBB`, and Kantaris shows `'#' + ColorToString(c)`.
            case .colorToString: return value(.string(String(format: "%08X", UInt32(truncatingIfNeeded: integer(0)))))
            case .stringToColor:
                // `$` then hex; eight bare hex digits, `AARRGGBB` (DEFIX Hi-End's `'FF006464'`, teal); six,
                // `RRGGBB`, opaque (its `'AFA78D'`, and the six `ColorToString` leaves after `Copy`: AIMP 5.40
                // shows its swatches in them); anything else is decimal, as `255` is 255.
                let s = text(0)
                if s.hasPrefix("$") { return value(.number(Double(UInt32(s.dropFirst(), radix: 16) ?? 0))) }
                // `UInt32(_:radix:)` takes a leading `+`, so the digits are checked first.
                if s.count == 8, s.allSatisfy(\.isHexDigit), let hex = UInt32(s, radix: 16) { return value(.number(Double(hex))) }
                if s.count == 6, s.allSatisfy(\.isHexDigit), let hex = UInt32(s, radix: 16) { return value(.number(Double(0xFF00_0000 | hex))) }
                return value(.number(Double(s) ?? 0))
            // `ARGBToColor(A, R, G, B)`: the colour of those four bytes (FLAT DARK's track-info
            // opacity scripts rebuild a font's colour so, at the alpha their counter holds).
            case .argbToColor where args.count >= 4:
                let byte = { (i: Int) in UInt32(Swift.max(0, Swift.min(255, integer(i)))) }
                return value(.number(Double(byte(0) << 24 | byte(1) << 16 | byte(2) << 8 | byte(3))))
            case .argbToColor:
                let v = UInt32(truncatingIfNeeded: integer(0))
                return value(.number(Double((v >> 16) & 0xFF | (v & 0xFF00) | (v & 0xFF) << 16)))
            // `ColorToARGB(Color, var A, R, G, B)`: an ARGB colour's four bytes.
            case .colorToARGB where args.count >= 5:
                let c = UInt32(truncatingIfNeeded: integer(0))
                return (.none, [1: .number(Double(c >> 24)), 2: .number(Double((c >> 16) & 0xFF)),
                                3: .number(Double((c >> 8) & 0xFF)), 4: .number(Double(c & 0xFF))])
            case .colorToARGB:
                let c = UInt32(truncatingIfNeeded: integer(0)), alpha = args.count > 1 ? UInt32(Swift.max(0, Swift.min(255, number(1)))) : 255
                return value(.number(Double(alpha << 24 | (c & 0xFF) << 16 | (c & 0xFF00) | (c >> 16) & 0xFF)))
            case .now: return value(.number(Self.dateTime(Date())))
            case .date: return value(.number(Self.dateTime(Date()).rounded(.down)))
            case .time:
                let now = Self.dateTime(Date())
                return value(.number(now - now.rounded(.down)))
            case .encodeDate:
                let parts = DateComponents(calendar: Self.civil, year: integer(0), month: integer(1), day: integer(2))
                return value(.number(parts.date.map { ($0.timeIntervalSince(Self.epoch) / 86_400).rounded() } ?? 0))
            case .encodeTime: return value(.number((number(0) * 3_600 + number(1) * 60 + number(2) + number(3) / 1_000) / 86_400))
            case .decodeTime:
                // Whole milliseconds first, as Delphi's `DecodeTime` takes them: split from the raw
                // fraction, `EncodeTime(12, 0, 0, 0)` read back as 11:59:59.999. A fraction that rounds
                // up to the next midnight is midnight.
                let day = 86_400_000
                let ms = AIMPSkinFormat.integer((Self.split(number(0)).time * Double(day)).rounded()) % day
                return (.none, [1: .number(Double(ms / 3_600_000)), 2: .number(Double(ms / 60_000 % 60)),
                                3: .number(Double(ms / 1_000 % 60)), 4: .number(Double(ms % 1_000))])
            case .decodeDate:
                let parts = Self.civil.dateComponents([.year, .month, .day], from: Self.civilInstant(number(0)))
                return (.none, [1: .number(Double(parts.year ?? 0)), 2: .number(Double(parts.month ?? 0)), 3: .number(Double(parts.day ?? 0))])
            case .dayOfWeek: return value(.number(Double(Self.civil.component(.weekday, from: Self.civilInstant(number(0))))))
            case .formatDateTime: return value(.string(Self.format(dateTime: number(1), pattern: text(0))))
            case .dateTimeToStr: return value(.string(Self.format(dateTime: number(0), pattern: "dd.mm.yyyy hh:nn:ss")))
            case .timeToStr: return value(.string(Self.format(dateTime: number(0), pattern: "hh:nn:ss")))
            case .dateToStr: return value(.string(Self.format(dateTime: number(0), pattern: "dd.mm.yyyy")))
            case .cast: return value(args.count == 1 ? args[0] : .bindingsClass)
            case .findResource: return value(.resource(text(0)))
            case .executeColorPicker, .isFadingEnabled: return value(.number(0))
            case .nothing: return value(.none)
            }
        }

        /// Delphi's `TDateTime` is a civil date and time, days since 1899-12-30: kept in UTC, so the
        /// local offset is applied once, at the real instant (local 03:00 in UTC−5 read as 22:00 the
        /// day before when the epoch was local too).
        private static let civil: Calendar = {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
            return calendar
        }()
        private static let epoch = DateComponents(calendar: civil, year: 1899, month: 12, day: 30).date!

        static func dateTime(_ date: Date) -> Double {
            let local = date.addingTimeInterval(TimeInterval(TimeZone.current.secondsFromGMT(for: date)))
            return local.timeIntervalSince(epoch) / 86_400
        }

        /// A `TDateTime`'s day, toward zero, and its time of day, unsigned: Delphi reads -1.25 as
        /// 1899-12-29 06:00, the day before the epoch and a quarter of it.
        static func split(_ dateTime: Double) -> (day: Double, time: Double) {
            let day = dateTime.rounded(.towardZero)
            return (day, Swift.abs(dateTime - day))
        }

        /// The civil date and time a `TDateTime` holds, as an instant read in `civil` (UTC): its
        /// fields are the civil ones, with no time zone to cross (a local offset looked up again
        /// at the encoded value is the other side of a DST change near it).
        static func civilInstant(_ dateTime: Double) -> Date {
            let (day, time) = split(dateTime)
            return epoch.addingTimeInterval((day + time) * 86_400)
        }

        /// Delphi's `FormatDateTime` for the letters skins use: `yyyy` `yy` `mm` `m` `dd` `d` `hh` `h`
        /// `nn` `n` `ss` `s` `zzz`; anything else (`:`, `.`, quoted text) as written.
        static func format(dateTime: Double, pattern: String) -> String {
            let parts = civil.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond], from: civilInstant(dateTime))
            var out = "", chars = Array(pattern)[...]
            var afterHour = false
            while let c = chars.first {
                var run = 1
                while run < chars.count, chars[chars.startIndex + run].lowercased() == c.lowercased() { run += 1 }
                let token = String(repeating: c.lowercased(), count: run)
                func pad(_ n: Int?, _ width: Int) -> String { String(format: "%0\(width)d", n ?? 0) }
                switch token.first {
                case "y": out += run >= 4 ? pad(parts.year, 4) : pad((parts.year ?? 0) % 100, 2)
                // `mm` right after an hour field (separators between) is minutes, as in Delphi.
                case "m": out += afterHour ? pad(parts.minute, run >= 2 ? 2 : 1) : pad(parts.month, run >= 2 ? 2 : 1)
                case "d": out += pad(parts.day, run >= 2 ? 2 : 1)
                case "h": out += pad(parts.hour, run >= 2 ? 2 : 1); afterHour = true
                case "n": out += pad(parts.minute, run >= 2 ? 2 : 1)
                case "s": out += pad(parts.second, run >= 2 ? 2 : 1)
                case "z": out += pad((parts.nanosecond ?? 0) / 1_000_000, 3)
                case "'", "\"":
                    chars.removeFirst()
                    while let q = chars.first, q != c { out.append(q); chars.removeFirst() }
                    if !chars.isEmpty { chars.removeFirst() }
                    continue
                default: out += String(chars.prefix(run))
                }
                // The last field read decides: an hour's makes the next `m` minutes; any other
                // field's (seconds, minutes, a date) makes it the month again. Text between keeps it.
                if let field = token.first, "ymdhnsz".contains(field) { afterHour = field == "h" }
                chars.removeFirst(run)
            }
            return out
        }

        /// `HSVToColor`: hue 0–360, saturation and value 0–1, as an ARGB number with `alpha` (0–255).
        /// Every corpus call passes 0–1: the Onkyos' and Sony's backlights `Position / 100`, Kantaris's
        /// picker `X / 179`, Antares's spectrum `State, 1, 1`; AIMP 5.40 lights the M-504's VU dials
        /// `HSVToColor(140, 1, 0.99)`, green.
        static func argb(hue: Double, saturation: Double, value: Double, alpha: Int = 255) -> Double {
            let h = hue.truncatingRemainder(dividingBy: 360) / 60, v = value
            let c = v * saturation, x = c * (1 - Swift.abs(h.truncatingRemainder(dividingBy: 2) - 1)), m = v - c
            let (r, g, b): (Double, Double, Double) = h < 1 ? (c, x, 0) : h < 2 ? (x, c, 0) : h < 3 ? (0, c, x)
                : h < 4 ? (0, x, c) : h < 5 ? (x, 0, c) : (c, 0, x)
            // Each channel held to 0–1: a saturation or value past 1 (or below 0) would carry into
            // the next byte, `HSVToColor(0, 1, 1.5)` a dark red instead of full red.
            func byte(_ f: Double) -> Int { AIMPSkinFormat.integer((Swift.min(1, Swift.max(0, f + m)) * 255).rounded()) }
            return Double(alpha << 24 | byte(r) << 16 | byte(g) << 8 | byte(b))
        }
    }

    /// Delphi's `Format(pattern, [values])`: `%d`, `%s`, `%f`, `%x` with width and precision
    /// (`%.2d` zero-pads to two), and `%%`.
    /// The widest `Format` pads and the most decimals `Format` and `FormatFloat` give:
    /// `%999999999d` would otherwise pad to a gigabyte.
    static let formatWidthLimit = 1_024

    /// Throws once the text would pass `Run.textLimit`, as `+` and `Insert` do: each field is held to
    /// `formatWidthLimit`, but a long pattern of them is not.
    static func format(_ pattern: String, _ values: Value) throws -> String {
        var list: [Value] = []
        if case .array(let elements) = values { list = elements.keys.sorted().compactMap { elements[$0] } }
        else if case .none = values {} else { list = [values] }
        var out = ""
        // Every piece of the output, literal text included, is held to `Run.textLimit`.
        func append(_ text: String) throws {
            try Run.checkTextLength(out.utf8.count + text.utf8.count)
            out += text
        }
        var next = 0
        var chars = Array(pattern)[...]
        while let c = chars.popFirst() {
            guard c == "%" else { try append(String(c)); continue }
            var spec = ""
            while let s = chars.first, "-0123456789.".contains(s) { spec.append(s); chars.removeFirst() }
            // A leading `-` aligns the field left, padded on the right (`%-5s`), as Delphi's does;
            // the width follows it.
            let leftAligned = spec.hasPrefix("-")
            spec = String(spec.drop { $0 == "-" })
            guard let kind = chars.popFirst() else { break }
            if kind == "%" { try append("%"); continue }
            let value = next < list.count ? list[next] : .number(0)
            next += 1
            let parts = spec.split(separator: ".", omittingEmptySubsequences: false)
            // Held to `formatWidthLimit`: `%999999999d` would otherwise pad to a gigabyte.
            let width = Swift.min(Int(parts.first ?? "") ?? 0, formatWidthLimit)
            // A negative precision (`%.-1s`) is none, as a negative width is no padding.
            let precision = parts.count > 1 ? Int(parts[1]).flatMap { $0 < 0 ? nil : Swift.min($0, formatWidthLimit) } : nil
            var text: String
            switch kind.lowercased() {
            case "d", "u":
                // Precision counts digits, the sign before them: `%.3d` of -7 is `-007`.
                let number = AIMPSkinFormat.integer(value.number)
                text = String(number.magnitude)
                if let precision, text.count < precision { text = String(repeating: "0", count: precision - text.count) + text }
                if number < 0 { text = "-" + text }
            case "f", "n": text = String(format: "%.\(precision ?? 2)f", value.number)
            case "x": text = String(AIMPSkinFormat.integer(value.number), radix: 16, uppercase: true)
            // `%.3s` keeps the first three characters, as Delphi's does.
            default: text = precision.map { String(value.string.prefix($0)) } ?? value.string
            }
            if width > text.count {
                let padding = String(repeating: " ", count: width - text.count)
                text = leftAligned ? text + padding : padding + text
            }
            try append(text)
        }
        return out
    }
}
