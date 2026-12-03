//
//  ModelCatalog.swift
//  AdverbCore
//
//  WHAT: The models Adverb offers, each pinned to a commit of a repository under
//        huggingface.co/rao-studios: the writer (plans, pages, voice-overs, translations), the
//        eyes (reads the stills), the voices. And the set this Mac is offered.
//  PIN:  Literals, reviewed in a diff, never fetched (AIIModels' rule). A revision is a 40-hex
//        commit; nil only while a mirror is still to be published, and then the model cannot be
//        downloaded. Every repository here is a Rao mirror: the upstream it was made from is named
//        beside it, never fetched.
//  PIN:  ONE MODEL FOR EVERYTHING (the person's choice, 2026-12-03): Inkling 2 Mini writes, and it
//        reads each contact sheet with the vision tower its own checkpoint carries, so no eyes are
//        offered and no second model is ever loaded. The voices are Kokoro packs (Inkling does not
//        speak). Gemma 4, Nemotron 3 Super, Ministral 3 and the Qwen mirrors stay published on
//        rao-studios and are not listed here; a settings file that names one gives way to Inkling.
//

import Foundation

public enum ModelSlot: String, Codable, Sendable, CaseIterable, Hashable {
    /// Plans the month, writes each page, the voice-over and its translations.
    case text
    /// Reads the stills (the review pass), when the writer cannot.
    case vision
    /// Speaks the voice-over.
    case speech

    public var title: String {
        switch self {
        case .text: "Writer"
        case .vision: "Eyes"
        case .speech: "Voice"
        }
    }
}

public struct ModelSpec: Sendable, Equatable, Hashable, Identifiable {
    /// The repository: "rao-studios/Inkling-2-Mini".
    public var id: String
    public var revision: String?
    public var slot: ModelSlot
    public var title: String
    /// One line on what it is for, as onboarding and Settings say it.
    public var summary: String
    /// config.json's model_type, or "kokoro" for a voice pack.
    public var family: String
    public var downloadBytes: Int64
    public var minimumMemoryGB: Int
    public var contextTokens: Int
    public var acceptsImages: Bool
    public var license: String
    /// What the mirror was made from: "thinkingmachines/Inkling-2-Mini@ed40e7da…".
    public var upstream: String
    /// A voice pack's id (the speech slot): what a campaign's voice names.
    public var packID: String?
    /// The repository and commit this mirror copies byte for byte ("org/name@<40 hex>"): a copy of
    /// that, already on this Mac, is this model (ModelSearch). Nil for Rao's own conversions.
    public var sameWeightsAs: String?

    public init(id: String, revision: String?, slot: ModelSlot, title: String, summary: String, family: String,
                downloadBytes: Int64, minimumMemoryGB: Int, contextTokens: Int = 32_768, acceptsImages: Bool = false,
                license: String = "Apache-2.0", upstream: String, packID: String? = nil, sameWeightsAs: String? = nil) {
        self.id = id; self.revision = revision; self.slot = slot; self.title = title; self.summary = summary
        self.family = family; self.downloadBytes = downloadBytes; self.minimumMemoryGB = minimumMemoryGB
        self.contextTokens = contextTokens; self.acceptsImages = acceptsImages; self.license = license
        self.upstream = upstream; self.packID = packID; self.sameWeightsAs = sameWeightsAs
    }

    /// `sameWeightsAs`, split.
    public var sameWeights: (repo: String, commit: String)? {
        guard let value = sameWeightsAs, let at = value.lastIndex(of: "@") else { return nil }
        return (String(value[..<at]), String(value[value.index(after: at)...]))
    }

    public var isInstallable: Bool { revision != nil }
    public var url: URL { URL(string: "https://huggingface.co/\(id)")! }
    public var sizeGB: Double { Double(downloadBytes) / 1_073_741_824 }
    /// "17.2 GB", "53 MB".
    public var sizeLabel: String {
        sizeGB >= 1 ? String(format: "%.1f GB", sizeGB) : String(format: "%.0f MB", Double(downloadBytes) / 1_048_576)
    }

    public func fits(memoryGB: Int) -> Bool { memoryGB >= minimumMemoryGB }
}

/// What one Mac runs: a writer, eyes when the writer has none, and the voice packs.
public struct ModelSet: Sendable, Equatable {
    public var text: ModelSpec
    public var vision: ModelSpec?
    public var speech: [ModelSpec]

    public init(text: ModelSpec, vision: ModelSpec? = nil, speech: [ModelSpec]) {
        self.text = text; self.vision = vision; self.speech = speech
    }

    public var all: [ModelSpec] { [text] + (vision.map { [$0] } ?? []) + speech }
    public var downloadBytes: Int64 { all.reduce(0) { $0 + $1.downloadBytes } }
}

public enum ModelCatalog {
    // MARK: - The writer, and its own eyes

    /// Thinking Machines Lab's Inkling-2-Mini: 26.4B parameters, 3.4B active (8 of 128 experts), its middle 12 of 24
    /// layers read three times, a 1M-token context. It thinks in frames of its own and hears an effort, not a switch
    /// (`InklingFrames`); its vision tower (`model.visual`, 0.64 GB of the shard) reads a picture over the loaded text
    /// model (Frigate's `Inkling2OwnVision`). Craft's mirror, the shard byte for byte as published (NVFP4 and MXFP8
    /// experts, BF16 elsewhere), without the multi-token-prediction head; Craft uses the same copy.
    public static let inkling2Mini = ModelSpec(
        id: "rao-studios/Inkling-2-Mini", revision: "82141c1899c282ec91573f0a8dc5f2a07410d75b", slot: .text, title: "Inkling 2 Mini",
        summary: "The writer and its own eyes: plans, pages, voice-overs and translations, and it reads each contact sheet with its own vision tower. Thinking Machines Lab's, Apache-2.0. Shared with Craft.",
        family: "inkling2_loop", downloadBytes: 19_552_348_660, minimumMemoryGB: 32, contextTokens: 1_048_576, acceptsImages: true,
        upstream: "thinkingmachines/Inkling-2-Mini@ed40e7da625f594fc9c4990f5f66be24873c22d7")

    // MARK: - Voices

    public static let paradeePackID = "paradee-af-heart"
    public static let kokoroPackID = "kokoro-82m-en"

    public static let paradee = ModelSpec(
        id: "rao-studios/kokoro-paradee-8m-coreml", revision: "0b1168b9a8fe4078abfeb8b857d6699a6a4ce942", slot: .speech,
        title: "Heart (Kokoro, distilled)",
        summary: "Kokoro's af_heart voice distilled to 8M parameters, with exact word timing at any line length. English.",
        family: "kokoro", downloadBytes: 55_926_761, minimumMemoryGB: 8,
        upstream: "MithrilMan/teacher-in-the-loop@115a6c0469632a84fbcc6c8ed0ad7b1e06154b92, converted by Ambient (2026-10-31)",
        packID: paradeePackID)

    public static let kokoro82M = ModelSpec(
        id: "rao-studios/kokoro-82m-coreml-en", revision: "2d5d158fc82d3f86c80ce6151e521f5dbb59c1ad", slot: .speech,
        title: "Kokoro 82M voices",
        summary: "Kokoro-82M with eight English voices, American and British. Built to take more languages.",
        family: "kokoro", downloadBytes: 697_746_320, minimumMemoryGB: 8,
        upstream: "hexgrad/Kokoro-82M v1.0, Core ML windows (FluidInference), as Mary ships them",
        packID: kokoroPackID)

    /// The writer: Inkling 2 Mini alone.
    public static let text: [ModelSpec] = [inkling2Mini]
    /// Eyes for a writer that cannot read images: none, since Inkling reads them itself. A writer named by path
    /// that cannot see goes without the review.
    public static let vision: [ModelSpec] = []
    public static let speech: [ModelSpec] = [paradee, kokoro82M]
    /// Every model once.
    public static var all: [ModelSpec] {
        var seen = Set<String>()
        return (text + vision + speech).filter { seen.insert($0.id).inserted }
    }

    public static func spec(_ id: String) -> ModelSpec? { all.first { $0.id == id } }
    public static func speechSpec(pack: String) -> ModelSpec? { speech.first { $0.packID == pack } }
    public static func models(_ slot: ModelSlot) -> [ModelSpec] {
        switch slot {
        case .text: text
        case .vision: vision
        case .speech: speech
        }
    }

    /// What a Mac is offered: Inkling 2 Mini, whatever its memory (a Mac under 32 GB is told it is below what the
    /// model is rated for), and the voices. Inkling reads images, so there are no eyes.
    public static func recommended(memoryGB: Int = physicalMemoryGB) -> ModelSet {
        ModelSet(text: inkling2Mini, vision: nil, speech: [paradee, kokoro82M])
    }

    /// The eyes for a writer: none when it reads images itself.
    public static func vision(for text: ModelSpec, memoryGB: Int = physicalMemoryGB) -> ModelSpec? {
        guard !text.acceptsImages else { return nil }
        let published = vision.filter(\.isInstallable)
        return published.first { $0.fits(memoryGB: memoryGB - text.minimumMemoryGB / 2) } ?? published.last
    }

    public static var physicalMemoryGB: Int { Int(ProcessInfo.processInfo.physicalMemory >> 30) }
}
