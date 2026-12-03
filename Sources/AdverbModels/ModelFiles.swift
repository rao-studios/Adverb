//
//  ModelFiles.swift
//  AdverbModels
//
//  WHAT: What a model folder says about the model without loading it: its type, whether it has a
//        vision tower, its context length, whether its template can think (and how it is told to),
//        its sampling defaults.
//

import AdverbCore
import Foundation

struct ModelFiles {
    let directory: URL
    let config: JSONValue
    let chatTemplate: String
    let generation: JSONValue?

    static func load(_ directory: URL) -> ModelFiles? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("config.json")),
              let config = try? JSONValue.parse(data) else { return nil }
        func json(_ name: String) -> JSONValue? {
            (try? Data(contentsOf: directory.appendingPathComponent(name))).flatMap { try? JSONValue.parse($0) }
        }
        var template = (try? String(contentsOf: directory.appendingPathComponent("chat_template.jinja"), encoding: .utf8)) ?? ""
        if template.isEmpty { template = json("chat_template.json")?["chat_template"]?.stringValue ?? "" }
        if template.isEmpty { template = json("tokenizer_config.json")?["chat_template"]?.stringValue ?? "" }
        return ModelFiles(directory: directory, config: config, chatTemplate: template, generation: json("generation_config.json"))
    }

    var modelType: String { config["model_type"]?.stringValue ?? "unknown" }
    var hasVision: Bool { config["vision_config"] != nil }
    /// Inkling-2: replies in frames of its own (`InklingFrames`), reads pictures with its own tower.
    var isInkling: Bool { modelType.hasPrefix("inkling2") }
    var maxPositions: Int {
        (config["max_position_embeddings"] ?? config["text_config"]?["max_position_embeddings"]
            ?? config["text_config"]?["model_max_length"])?.intValue ?? 32_768
    }
    /// The template turns thinking on and off (`enable_thinking`), writes `<think>` itself, or hears an effort
    /// (Inkling-2's `reasoning_effort`).
    var thinks: Bool {
        chatTemplate.contains("enable_thinking") || chatTemplate.contains("<think>") || chatTemplate.contains("<|think|>")
            || takesReasoningEffort
    }
    var takesThinkingSwitch: Bool { chatTemplate.contains("enable_thinking") }
    /// The template takes how hard to think as a word of its `effort_map` (Inkling-2), not a switch.
    var takesReasoningEffort: Bool { chatTemplate.contains("reasoning_effort") && chatTemplate.contains("effort_map") }

    var temperature: Double? { generation?["temperature"]?.doubleValue }
    var topP: Double? { generation?["top_p"]?.doubleValue }
    var topK: Int? { generation?["top_k"]?.intValue }

    func info(id: String) -> ModelInfo {
        ModelInfo(id: id, revision: ModelHome.commit(of: directory), title: ModelCatalog.spec(id)?.title,
                  contextTokens: min(maxPositions, 262_144), acceptsImages: hasVision, thinks: thinks)
    }
}
