//
//  InklingFrames.swift
//  AdverbModels
//
//  WHAT: Inkling-2's reply, read token by token. Inkling writes every reply as frames it opens
//        itself (its template has no generation prompt):
//
//            <|message_model|><|content_thinking|>REASONING<|end_message|>
//            <|message_model|><|content_text|>ANSWER<|end_message|>
//            <|content_model_end_sampling|>
//
//        so each token is routed to the thinking, to the answer, nowhere (a marker), or ends the
//        reply (the answer's frame closed, the sampling ended, another role began).
//  PIN:  MARKERS ARE TOKEN IDS. Each marker is one special token, so frames are found by id and a
//        marker is never cut across two pieces of text (Frigate's InklingStreamAdapter, the same
//        rule; that one is private to MLXLMCommon's own generation, which Adverb does not use).
//  PIN:  THINKING OFF IS AN EFFORT, AND THE ANSWER IS OPENED FOR IT (Craft, 2026-11-23). Told
//        "none", Inkling still thinks unless its answer frame is opened for it, so the prompt ends
//        with `answerOpening` and the reply starts inside the answer. A thought the budget closes
//        is ended and the answer opened the same way (`closingThought`).
//  PIN:  Adverb offers Inkling no tools: a call's frame is read as answer text.
//

import AdverbCore
import Foundation
import MLXLMCommon

struct InklingFrames {
    enum Route: Equatable {
        case thinking
        case text
        /// A frame opened or closed, or a header's name: nothing to show.
        case marker
        /// The reply is over.
        case stop
    }

    /// The markers' token ids.
    struct Markers: Equatable {
        var message: Int
        var thinking: Int
        var text: Int
        var end: Int
        var endSampling: Int
        /// A turn of another role: the model would be writing the next prompt.
        var otherRoles: Set<Int>
        /// Content kinds Adverb does not route (a call, XML, an image): read as answer text.
        var otherContent: Set<Int>

        init(message: Int, thinking: Int, text: Int, end: Int, endSampling: Int, otherRoles: Set<Int> = [], otherContent: Set<Int> = []) {
            self.message = message; self.thinking = thinking; self.text = text; self.end = end; self.endSampling = endSampling
            self.otherRoles = otherRoles; self.otherContent = otherContent
        }

        /// Nil when the tokenizer is not Inkling's.
        init?(tokenizer: any Tokenizer) {
            guard let message = tokenizer.convertTokenToId("<|message_model|>"),
                  let thinking = tokenizer.convertTokenToId("<|content_thinking|>"),
                  let text = tokenizer.convertTokenToId("<|content_text|>"),
                  let end = tokenizer.convertTokenToId("<|end_message|>"),
                  let endSampling = tokenizer.convertTokenToId("<|content_model_end_sampling|>"),
                  Set([message, thinking, text, end, endSampling]).count == 5
            else { return nil }
            self.init(message: message, thinking: thinking, text: text, end: end, endSampling: endSampling,
                      otherRoles: Set(["<|message_user|>", "<|message_system|>", "<|message_tool|>"].compactMap(tokenizer.convertTokenToId)),
                      otherContent: Set(["<|content_invoke_tool_json|>", "<|content_invoke_tool_text|>", "<|content_xml|>",
                                         "<|content_image|>", "<|content_tool_error|>"].compactMap(tokenizer.convertTokenToId)))
        }
    }

    private enum State: Equatable { case between, header(Int), thinking, text }

    /// A header longer than this is not a name: what follows is the answer.
    static let longestHeader = 64

    let markers: Markers
    private var state: State

    /// `answerOpen`: the prompt ended with `answerOpening`, so the reply begins inside the answer.
    init(markers: Markers, answerOpen: Bool) {
        self.markers = markers
        state = answerOpen ? .text : .between
    }

    var isThinking: Bool { state == .thinking }

    /// The answer opened for the model: its message, as text.
    var answerOpening: [Int] { [markers.message, markers.text] }
    /// What ends a thought the budget ran out on and opens the answer.
    var closingThought: [Int] { [markers.end] + answerOpening }

    /// After `closingThought` is fed: the reply goes on inside the answer.
    mutating func closeThought() { state = .text }

    mutating func route(_ token: Int) -> Route {
        if token == markers.endSampling || markers.otherRoles.contains(token) { return .stop }
        switch state {
        case .between:
            if token == markers.message { state = .header(0); return .marker }
            if token == markers.end { return .marker }
            // Text outside any frame: the answer, as written.
            return .text
        case .header(let count):
            if token == markers.thinking { state = .thinking; return .marker }
            if token == markers.text || markers.otherContent.contains(token) { state = .text; return .marker }
            if token == markers.end { state = .between; return .marker }
            if count + 1 >= Self.longestHeader { state = .text; return .text }
            state = .header(count + 1)
            return .marker
        case .thinking:
            if token == markers.end { state = .between; return .marker }
            return .thinking
        case .text:
            if token == markers.end { return .stop }
            return .text
        }
    }

    /// The effort Inkling's template is told, in the words of its `effort_map`: "none" with thinking off, else by the
    /// budget. Never "high": at high Inkling redrafted inside its thought and never ended (Craft, 2026-11-24).
    static func effort(_ thinking: AdverbCore.ThinkingMode) -> String {
        switch thinking {
        case .off: "none"
        case .on(let budget): budget <= 1_024 ? "low" : "medium"
        }
    }
}
