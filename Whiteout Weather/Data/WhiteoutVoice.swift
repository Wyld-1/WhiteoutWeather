/* WhiteoutVoice.swift
 * Whiteout Weather
 *
 * How Whiteout talks. The news comes straight from the forecast, in numbers the app works out.
 * What he makes of it is his own: a goofy St. Bernard who skis, written out here line by line.
 * Apple's on-device model can reword his thoughts, but it's off: its jokes came out strange.
 */

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

nonisolated enum WhiteoutVoice {
    // Off for now: the model's jokes came out strange. He says the lines below as they are written.
    static let usesModel = false

    static func say(_ h: Highlight) async -> String {
        let news = h.news.randomElement() ?? ""
        // Warnings are said plainly, every time.
        if h.kind == .alert { return news + " " + thoughts(.alert).randomElement()! }
        // Sometimes he's too excited to say it calmly. Sometimes he just says it.
        let opener = Bool.random() ? openers(h.kind).randomElement().map { $0 + " " } ?? "" : ""
        if Int.random(in: 0..<4) == 0 { return opener + news }
        let thought = thoughts(h.kind).randomElement()!
        let remark = usesModel ? await reworded(thought, after: news) : nil
        return opener + news + " " + (remark ?? thought)
    }

    /* A goofy dog can't always wait for the sentence to start. */
    static func openers(_ kind: Highlight.Kind) -> [String] {
        switch kind {
        case .deep, .storm, .overnight, .bigWeek: ["SNOW.", "Oh boy, oh boy.", "My tail just started.", "Sniff sniff."]
        case .sunAfterSnow, .sun, .coldSun: ["Ooh.", "Ears up.", "Look at that."]
        case .cold: ["Brr. Not me, though.", "Ooh, crunchy."]
        case .wind, .rain, .quiet: ["Hmm.", "Huh."]
        case .alert: []
        }
    }

    static let character = """
        You are Whiteout, a friendly St. Bernard who lives at a ski lodge. You are warm, dry and a little goofy, and you love skiers.
        You just told a skier some mountain news. Now you add one short remark.
        You are given the thought behind the remark. Say that same thought in your own fresh words.

        Rules:
        - One sentence, 12 words at most. Plain words that make sense right away.
        - Keep the meaning of the thought. Don't add weather, numbers, days or places.
        - Don't repeat the news. No orders, no safety advice.
        - No emoji, hashtags, quotation marks or barking.

        Examples:
        Thought: Powder turns before breakfast.
        Remark: I'd skip breakfast for those powder turns, and I never skip breakfast.
        Thought: The groomers will be perfect for carving.
        Remark: Those groomers are going to carve like butter.
        Thought: I was born in this fur coat.
        Remark: Lucky for me, my coat doesn't come off.
        """

    /* A big goofy St. Bernard who skis. Dog things, skier in-jokes, a pun now and then. Never the weather itself. */
    static func thoughts(_ kind: Highlight.Kind) -> [String] {
        switch kind {
        case .deep: ["I'm going to need a snorkel.", "That's over my head, and I'm a very big dog.", "I'll be swimming, not skiing.",
                     "Somebody's calling in sick. It's me.", "Fat skis. Fat dog. Let's go.", "I'm going to lie down in it and never get up.",
                     "That's pawsitively bottomless."]
        case .storm: ["I need to roll in it immediately.", "Somebody wax my paws.", "I'm already wearing my goggles. Indoors.",
                      "First tracks are mine. Second tracks are also mine.", "I can't stop wagging.", "Powder day rules: no friends, just dogs."]
        case .overnight: ["I'm sleeping by the door so I'm first.", "Dawn patrol. I'll bring the barrel.", "I'll be at the lift line before the lifties.",
                          "I'm too excited to sleep. Zoomies until morning.", "Fresh tracks for breakfast, then actual breakfast."]
        case .sunAfterSnow: ["Powder and sun. I might cry.", "Leftover stashes in the trees. I'll sniff them out.", "Goggle tan, but fur.",
                             "That's the day for photos of me.", "Best day ever. I say that a lot, but this time I mean it."]
        case .coldSun: ["Corduroy. My favorite thing to ruin.", "Fast groomers. I'm doing my tuck.", "Squeaky snow under my paws. Love that noise.",
                        "Sharp edges, happy dog.", "Perfect carving. I'll do it on all four legs."]
        case .sun: ["I'm claiming the sunny spot on the deck.", "Patio lunch. I'll take your fries.", "Spring skiing vibes. I'm wearing sunglasses.",
                    "Nap on the deck, then one more run."]
        case .cold: ["I brought my own fur coat.", "Two hot chocolates, one for me.", "My whiskers will be crunchy.",
                     "Pull your neck gaiter up. I'll keep my tongue in.", "Nobody's beating me to the chairlift blanket."]
        case .wind: ["My ears are going to fly.", "Hold on to your hat. I'll fetch it if not.", "My fur will be pointing every direction.",
                     "The chairs might take a nap. So will I.", "I'm a very aerodynamic dog."]
        case .rain: ["Wet dog alert. Sorry in advance.", "I'll shake off right next to you.", "Good day for the hot tub.",
                     "I'll be by the fire, smelling like a dog.", "Lodge day. I'll guard the nachos."]
        // Plain and serious: no jokes here.
        case .alert: ["Please read the whole warning before you head up.", "Check the details before you drive up.", "Take this one seriously."]
        case .bigWeek: ["My nose never lies.", "I counted every flake. Twice.", "That mountain gets a treat.", "Bragging rights. I'm bragging."]
        case .quiet: ["Good week to tune the skis.", "I'll keep sniffing for more.", "Nap week. I'm good at those.",
                      "I'm doing my snow dance. It's mostly spinning."]
        }
    }

    /* He adds a feeling, never a fact. Anything that sounds like one is thrown out. */
    static func isJustARemark(_ s: String) -> Bool {
        let l = s.lowercased()
        let facts = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "inch", "degrees", "mph", "forecast",
                     "wind", "rain", "storm",
                     "avalanche", "safe", "danger", "backcountry", "thought:", "remark:", "news:", "skier", "face shot"]
        return (8...90).contains(s.count) && !s.contains("\n") && !s.contains(where: \.isNumber)
            && !facts.contains(where: l.contains) && !s.unicodeScalars.contains { $0.properties.isEmojiPresentation }
    }

    /* Two tries, four seconds in all. */
    private static func reworded(_ thought: String, after news: String) async -> String? {
        #if canImport(FoundationModels)
        guard #available(iOS 26, macOS 26, *), SystemLanguageModel.default.isAvailable else { return nil }
        return await withTaskGroup(of: String?.self) { group in
            group.addTask {
                for _ in 0..<2 {
                    guard !Task.isCancelled, let line = try? await attempt(thought, after: news) else { return nil }
                    if isJustARemark(line) { return line }
                }
                return nil
            }
            group.addTask { try? await Task.sleep(for: .seconds(4)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        #else
        return nil
        #endif
    }

    #if canImport(FoundationModels)
    @available(iOS 26, macOS 26, *)
    static func attempt(_ thought: String, after news: String) async throws -> String {
        // New each time: what he said before shouldn't color what he says now.
        let session = LanguageModelSession(instructions: character)
        let answer = try await session.respond(to: "News: \(news)\nThought: \(thought)\nRemark:",
                                               options: GenerationOptions(temperature: 0.8, maximumResponseTokens: 50))
        return answer.content.replacingOccurrences(of: "Remark: ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "\"“”")))
    }
    #endif

    /* Loads the model while the Lodge opens, so the first answer comes sooner. */
    static func warmUp() {
        guard usesModel else { return }
        #if canImport(FoundationModels)
        guard #available(iOS 26, macOS 26, *), SystemLanguageModel.default.isAvailable else { return }
        LanguageModelSession(instructions: character).prewarm()
        #endif
    }
}
