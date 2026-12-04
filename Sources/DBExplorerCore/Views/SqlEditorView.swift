import SwiftUI
import AppKit

/// A lightweight NSTextView wrapper with keyword highlighting.
/// Ported in spirit from veloxdb's CodeMirror 6 SQL editor — dialect-aware colors, no parser.
public struct SqlEditorView: NSViewRepresentable {
    @Binding var text: String
    var engine: EngineType
    var onSubmit: () -> Void

    public init(text: Binding<String>, engine: EngineType, onSubmit: @escaping () -> Void) {
        self._text = text
        self.engine = engine
        self.onSubmit = onSubmit
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, engine: engine, onSubmit: onSubmit)
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let textView = NSTextView()
        textView.isRichText = true
        textView.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.backgroundColor = NSColor.textBackgroundColor
        textView.textColor = NSColor.textColor
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.allowsUndo = true
        textView.delegate = context.coordinator
        textView.string = text
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = false
        textView.autoresizingMask = [.width]
        context.coordinator.textView = textView
        context.coordinator.rehighlight()

        scroll.documentView = textView
        return scroll
    }

    public func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.engine = engine
        context.coordinator.onSubmit = onSubmit
        guard let textView = context.coordinator.textView else { return }
        if textView.string != text {
            textView.string = text
            context.coordinator.rehighlight()
        }
    }

    public final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        var engine: EngineType
        var onSubmit: () -> Void
        weak var textView: NSTextView?
        private var isHighlighting = false

        init(text: Binding<String>, engine: EngineType, onSubmit: @escaping () -> Void) {
            self.text = text
            self.engine = engine
            self.onSubmit = onSubmit
        }

        private var highlightWork: DispatchWorkItem?

        public func textDidChange(_ notification: Notification) {
            guard let textView, !isHighlighting else { return }
            text.wrappedValue = textView.string
            highlightWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.rehighlight() }
            highlightWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
        }

        public func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                let flags = NSApp.currentEvent?.modifierFlags ?? []
                if flags.contains(.command) {
                    onSubmit()
                    return true
                }
            }
            return false
        }

        func rehighlight() {
            guard let textView, let storage = textView.textStorage else { return }
            isHighlighting = true
            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.setAttributes([
                .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular),
                .foregroundColor: NSColor.textColor,
            ], range: full)

            let ns = storage.string as NSString
            apply(pattern: SqlHighlighter.commentPattern, color: NSColor.systemGray, in: ns, storage: storage)
            apply(pattern: SqlHighlighter.stringPattern, color: NSColor.systemOrange, in: ns, storage: storage)
            apply(pattern: SqlHighlighter.numberPattern, color: NSColor.systemPurple, in: ns, storage: storage)
            apply(pattern: SqlHighlighter.keywordPatternCached(for: engine), color: NSColor.systemTeal, in: ns, storage: storage)
            storage.endEditing()
            isHighlighting = false
        }

        private func apply(pattern: NSRegularExpression, color: NSColor, in ns: NSString, storage: NSTextStorage) {
            let full = NSRange(location: 0, length: ns.length)
            pattern.enumerateMatches(in: ns as String, options: [], range: full) { match, _, _ in
                guard let match else { return }
                storage.addAttribute(.foregroundColor, value: color, range: match.range)
            }
        }
    }
}

enum SqlHighlighter {
    static let commentPattern = try! NSRegularExpression(pattern: "(--[^\n]*|/\\*[\\s\\S]*?\\*/|#.*$)", options: [.anchorsMatchLines])
    static let stringPattern = try! NSRegularExpression(pattern: "('(?:\\.|[^'])*'|\"(?:\\.|[^\"])*\")", options: [])
    static let numberPattern = try! NSRegularExpression(pattern: "\\b\\d+(\\.\\d+)?\\b", options: [])

    static func keywordPattern(for engine: EngineType) -> NSRegularExpression {
        let words: [String]
        switch engine {
        case .redis:
            words = ["GET","SET","DEL","EXISTS","EXPIRE","TTL","KEYS","SCAN","HGET","HSET","HGETALL","HDEL","LPUSH","RPUSH","LRANGE","SADD","SMEMBERS","ZADD","ZRANGE","SELECT","PING","INFO","TYPE","INCR","DECR","MGET","MSET","FLUSHDB","AUTH"]
        case .mongodb:
            words = ["db","find","aggregate","count","countDocuments","insertOne","insertMany","updateOne","updateMany","deleteOne","deleteMany","match","project","group","sort","limit","skip","lookup","unwind","addFields","out","merge"]
        default:
            words = ["SELECT","FROM","WHERE","JOIN","INNER","LEFT","RIGHT","FULL","OUTER","CROSS","GROUP","BY","ORDER","HAVING","LIMIT","OFFSET","INSERT","INTO","VALUES","UPDATE","SET","DELETE","CREATE","ALTER","DROP","TABLE","VIEW","INDEX","DATABASE","SCHEMA","AND","OR","NOT","AS","ON","IN","IS","NULL","TRUE","FALSE","DISTINCT","UNION","ALL","CASE","WHEN","THEN","ELSE","END","WITH","PRIMARY","KEY","FOREIGN","REFERENCES","DEFAULT","CAST","COUNT","SUM","AVG","MIN","MAX","EXPLAIN","ANALYZE","DESC","ASC","LIKE","BETWEEN","EXISTS","RETURNING","ILIKE","RETURNING","PRAGMA","SHOW","DESCRIBE","USE"]
        }
        let alt = words.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        return try! NSRegularExpression(pattern: "\\b(?:" + alt + ")\\b", options: [.caseInsensitive])
    }

    private static var keywordCache: [EngineType: NSRegularExpression] = [:]

    static func keywordPatternCached(for engine: EngineType) -> NSRegularExpression {
        if let cached = keywordCache[engine] { return cached }
        let compiled = keywordPattern(for: engine)
        keywordCache[engine] = compiled
        return compiled
    }
}
