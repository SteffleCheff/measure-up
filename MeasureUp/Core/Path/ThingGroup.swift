import Foundation

/// The things of a stage that train the same area, as one row of the stage's page.
struct ThingGroup: Identifiable {
    let area: Thing.Area
    let things: [Thing]

    var id: Thing.Area { area }

    /// In the order of the areas on the map, each with its things in the order of the map.
    static func groups(of things: [Thing]) -> [ThingGroup] {
        let byArea = Dictionary(grouping: things, by: \.area)
        return Thing.Area.allCases.compactMap { area in byArea[area].map { ThingGroup(area: area, things: $0) } }
    }

    func learnedCount(_ states: [Thing.ID: ThingProgress]) -> Int { things.filter { states[$0.id]?.isLearned == true }.count }

    /// The line under the name: what is still to learn. `next` is left out, because the page shows it on its own.
    func summary(_ states: [Thing.ID: ThingProgress], next: Thing.ID?) -> String {
        let open = things.filter { states[$0.id]?.isLearned != true }
        if open.isEmpty { return "All learned" }
        let others = open.filter { $0.id != next }
        return (others.isEmpty ? open : others).map(\.title).joined(separator: ", ")
    }
}
