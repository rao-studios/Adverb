import Foundation
import Testing
@testable import AdverbCore
@testable import AdverbModels

@Suite struct GenerationGuardsTests {
    @Test func aLoopIsSeenAndProseIsNot() {
        let stretch = Array(100..<140)
        let looping = Array(0..<300) + Array(repeating: stretch, count: 5).flatMap { $0 }
        #expect(MLXLanguageModel.isLooping(looping))
        var varied: [Int] = []
        var x = 7
        for _ in 0..<2_000 { x = (x &* 1_103_515_245 &+ 12_345) & 0x7fff; varied.append(x % 5_000) }
        #expect(!MLXLanguageModel.isLooping(varied))
        #expect(!MLXLanguageModel.isLooping(Array(repeating: stretch, count: 3).flatMap { $0 }), "three times is a pattern, not yet a loop")
        #expect(!MLXLanguageModel.isLooping([1, 2, 3]))
    }

    @Test func thinkingIsSplitFromTheAnswerAsItArrives() {
        var opened = ThinkingSplitter(startsThinking: false)
        var pieces = opened.feed("  <thi") + opened.feed("nk>Plan the scenes.</th") + opened.feed("ink>\n<!doctype html>") + opened.finish()
        #expect(pieces.contains(.thinking("Plan the scenes.")))
        #expect(pieces.compactMap { if case .text(let t) = $0 { return t }; return nil }.joined() == "<!doctype html>")
        var inside = ThinkingSplitter(startsThinking: true)
        pieces = inside.feed("First, the headline.") + inside.feed("</think>\n\n{\"ok\": true}") + inside.finish()
        #expect(pieces.first == .thinking("First, the headline."))
        #expect(pieces.compactMap { if case .text(let t) = $0 { return t }; return nil }.joined() == "{\"ok\": true}")
        var plain = ThinkingSplitter(startsThinking: false)
        #expect((plain.feed("{\"a\": 1}") + plain.finish()) == [.text("{\"a\": 1}")])
        #expect(ThinkingSplitter.partialSuffix("abc</th", of: "</think>") == 4)
        // Gemma 4's block.
        var gemma = ThinkingSplitter(startsThinking: false)
        pieces = gemma.feed("<|channel>thought\nThe headline first.<chan") + gemma.feed("nel|>Read every page.") + gemma.finish()
        #expect(pieces.first == .thinking("\nThe headline first."))
        #expect(pieces.compactMap { if case .text(let t) = $0 { return t }; return nil }.joined() == "Read every page.")
        #expect(gemma.tags == ThinkingSplitter.gemma)
        #expect(ThinkingSplitter.openAtEnd(of: "<|turn>model\n<|channel>thought\n") == ThinkingSplitter.gemma)
        #expect(ThinkingSplitter.openAtEnd(of: "<|turn>model\n<|channel>thought\n<channel|>") == nil, "thinking off: the block is closed")
        #expect(ThinkingSplitter.openAtEnd(of: "<|im_start|>assistant\n<think>\n") == ThinkingSplitter.qwen)
    }

    @Test func aModelFolderSaysWhatItIs() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("adverb-model-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #"{"model_type": "gemma4", "vision_config": {}, "text_config": {"max_position_embeddings": 262144}}"#
            .write(to: folder.appendingPathComponent("config.json"), atomically: true, encoding: .utf8)
        try "{% if enable_thinking %}<|think|>{% endif %}".write(to: folder.appendingPathComponent("chat_template.jinja"), atomically: true, encoding: .utf8)
        try #"{"temperature": 1.0, "top_p": 0.95, "top_k": 64}"#.write(to: folder.appendingPathComponent("generation_config.json"), atomically: true, encoding: .utf8)
        let files = try #require(ModelFiles.load(folder))
        let info = files.info(id: "mlx-community/gemma-4-31b-it-4bit")
        #expect(info.acceptsImages && info.thinks && info.contextTokens == 262_144 && info.title == "gemma-4-31b-it-4bit")
        #expect(files.topK == 64 && files.takesThinkingSwitch && !files.takesReasoningEffort && !files.isInkling)
        #expect(ModelInstaller.resolve(folder.path)?.path == folder.path)
    }

    @Test func anInklingFolderSaysItSeesAndHearsAnEffort() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("adverb-inkling-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #"{"model_type": "inkling2_loop", "vision_config": {"model_type": "inkling2_vision"}, "text_config": {"model_max_length": 1048576}}"#
            .write(to: folder.appendingPathComponent("config.json"), atomically: true, encoding: .utf8)
        try #"{%- set effort_map = {"none": 0.0, "medium": 0.7} -%}{{ reasoning_effort }}"#
            .write(to: folder.appendingPathComponent("chat_template.jinja"), atomically: true, encoding: .utf8)
        let files = try #require(ModelFiles.load(folder))
        #expect(files.isInkling && files.hasVision && files.takesReasoningEffort && !files.takesThinkingSwitch)
        let info = files.info(id: ModelCatalog.inkling2Mini.id)
        #expect(info.acceptsImages && info.thinks && info.title == "Inkling 2 Mini")
        #expect(info.contextTokens == 262_144, "its 1M context, held to what Adverb budgets for")
        #expect(!ModelPool.carriesVisionTower(folder, files: files), "a config without model.visual tensors carries no tower")
        try #"{"weight_map": {"model.llm.embed.weight": "a.safetensors", "model.visual.backbone.x": "a.safetensors"}}"#
            .write(to: folder.appendingPathComponent("model.safetensors.index.json"), atomically: true, encoding: .utf8)
        #expect(ModelPool.carriesVisionTower(folder, files: files))
    }

    @Test func inklingsFramesAreReadByToken() {
        // message 1, thinking 2, text 3, end 4, end of sampling 5, a user turn 6, a call 7.
        let markers = InklingFrames.Markers(message: 1, thinking: 2, text: 3, end: 4, endSampling: 5, otherRoles: [6], otherContent: [7])
        func routes(_ tokens: [Int], answerOpen: Bool) -> [InklingFrames.Route] {
            var frames = InklingFrames(markers: markers, answerOpen: answerOpen)
            return tokens.map { frames.route($0) }
        }
        // Thinking on: a thought, then the answer, then its end.
        #expect(routes([1, 2, 100, 101, 4, 1, 3, 200, 4], answerOpen: false)
                == [.marker, .marker, .thinking, .thinking, .marker, .marker, .marker, .text, .stop])
        // Thinking off: the answer was opened in the prompt.
        #expect(routes([200, 201, 4], answerOpen: true) == [.text, .text, .stop])
        #expect(routes([200, 5], answerOpen: true) == [.text, .stop])
        #expect(routes([200, 6], answerOpen: true) == [.text, .stop], "a turn of another role ends the reply")
        // A header's name is not shown; a call's payload is read as text; words outside a frame are the answer.
        #expect(routes([1, 300, 7, 301], answerOpen: false) == [.marker, .marker, .marker, .text])
        #expect(routes([400], answerOpen: false) == [.text])
        // A header too long to be a name: what follows is the answer.
        let long = routes([1] + Array(repeating: 500, count: InklingFrames.longestHeader + 1), answerOpen: false)
        #expect(long.last == .text && long.filter { $0 == .text }.count == 2)

        var frames = InklingFrames(markers: markers, answerOpen: false)
        _ = frames.route(1); _ = frames.route(2)
        #expect(frames.isThinking)
        #expect(frames.closingThought == [4, 1, 3] && frames.answerOpening == [1, 3])
        frames.closeThought()
        #expect(!frames.isThinking && frames.route(200) == .text && frames.route(4) == .stop)
    }

    @Test func inklingHearsAnEffortItsTemplateNames() {
        #expect(InklingFrames.effort(.off) == "none")
        #expect(InklingFrames.effort(.on(budget: 512)) == "low")
        #expect(InklingFrames.effort(.on(budget: 4_096)) == "medium", "never high: Inkling can think without end at high")
    }

    @Test func inklingsTowerIsAskedTheWholeRequest() {
        let request = ModelRequest(system: "The skill.", turns: [
            .user([.text("Review the sheet.", stable: false), .jpeg(Data([0xFF])), .text("The page.", stable: false)]),
            .assistant("{\"ok\": tru"),
            .user("Answer again."),
        ])
        #expect(MLXLanguageModel.ownVisionQuestion(request)
                == "The skill.\n\nReview the sheet.\n\nThe page.\n\nYour earlier answer:\n{\"ok\": tru\n\nAnswer again.")
        // The review's sheet (2152×638, ContactSheet) in 40-pixel tiles, none resized.
        #expect(MLXLanguageModel.ownVisionTiles(width: 2_152, height: 638) == 54 * 16)
        #expect(MLXLanguageModel.ownVisionTiles(width: 40, height: 40) == 1 && MLXLanguageModel.ownVisionTiles(width: 41, height: 1) == 2)
    }
}
