import Foundation

struct CustomSuperset: Codable, Hashable, Identifiable, Sendable {
    static let roundRange = 1...999

    var id = UUID()
    var exerciseIDs: [UUID]
    var rounds: Int
    var restSeconds: Int
    var unlimitedRounds: Bool?
}

/// An editor row is either a standalone exercise or a complete superset.
struct CustomWorkoutBlock: Identifiable {
    var items: [CustomItem]
    var superset: CustomSuperset?
    var usesLegacyLinks = false

    var id: UUID { superset?.id ?? items[0].id }
    var section: WorkoutSection { items[0].resolvedSection }
}

extension CustomItem {
    /// Keep the exercise's place and effort targets. Use a suitable target and load for the new movement.
    func replacingExercise(with starter: Self) -> Self {
        var replacement = self
        replacement.exerciseID = starter.exerciseID
        if starter.exerciseID != exerciseID {
            replacement.weight = starter.weight
            replacement.weightBySet = nil
            replacement.repsBySet = nil
            replacement.wattTarget = starter.wattTarget
            if ExerciseLibrary.bundled.exercise(id: starter.exerciseID)?.kind != .cardio {
                replacement.targetHeartRateZone = nil
            }
        }
        switch (goal, starter.goal) {
        case (.reps, .seconds), (.seconds, .reps):
            replacement.goal = starter.goal
        default: break
        }
        return replacement
    }
}

extension CustomWorkout {
    @discardableResult
    mutating func replaceExercise(_ id: UUID, with replacement: CustomItem) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }),
              items[index].exerciseID != replacement.exerciseID else { return false }
        var replacement = replacement
        replacement.id = id
        items[index] = replacement
        return true
    }

    var exerciseBlocks: [CustomWorkoutBlock] {
        let groups = supersetGroups
        let configured = configuredSupersetsByExercise
        var blocks: [CustomWorkoutBlock] = []
        for index in items.indices {
            let item = items[index]
            if let group = configured[item.id] {
                if blocks.last?.superset?.id == group.id, blocks.last?.section == item.resolvedSection {
                    blocks[blocks.count - 1].items.append(item)
                } else {
                    blocks.append(CustomWorkoutBlock(items: [item], superset: group))
                }
            } else if let group = groups[index] {
                if index > 0, groups[index - 1] == group {
                    let last = blocks.count - 1
                    let rounds = max(blocks[last].superset?.rounds ?? 1, item.sets)
                    blocks[last].items.append(item)
                    blocks[last].superset?.rounds = rounds
                    blocks[last].superset?.restSeconds = item.restSeconds
                } else {
                    blocks.append(CustomWorkoutBlock(items: [item], superset: CustomSuperset(
                        id: item.id, exerciseIDs: [], rounds: item.sets, restSeconds: item.restSeconds
                    ), usesLegacyLinks: true))
                }
            } else {
                blocks.append(CustomWorkoutBlock(items: [item]))
            }
        }
        return blocks
    }

    func superset(containing exerciseID: UUID) -> CustomSuperset? {
        exerciseBlocks.first { block in block.items.contains { $0.id == exerciseID } }?.superset
    }

    var configuredSupersetsByExercise: [UUID: CustomSuperset] {
        Dictionary((supersets ?? []).flatMap { group in group.exerciseIDs.map { ($0, group) } },
                   uniquingKeysWith: { first, _ in first })
    }

    /// Group selected blocks in workout order, at the first selected position.
    @discardableResult
    mutating func makeSuperset(blockIDs: Set<UUID>) -> Bool {
        var blocks = exerciseBlocks
        let indices = blocks.indices.filter { blockIDs.contains(blocks[$0].id) }
        guard let first = indices.first, let last = indices.last, indices.count == blockIDs.count,
              indices.allSatisfy({ blocks[$0].section == blocks[first].section }) else { return false }
        let exercises = indices.flatMap { blocks[$0].items }
        let rounds = indices.map { blocks[$0].superset?.rounds ?? blocks[$0].items[0].sets }.max() ?? 1
        let rest = blocks[last].superset?.restSeconds ?? exercises.last?.restSeconds ?? 0
        let unlimited = indices.contains { blocks[$0].superset?.unlimitedRounds == true }
        let group = CustomSuperset(exerciseIDs: [], rounds: rounds, restSeconds: rest,
                                   unlimitedRounds: unlimited ? true : nil)
        for index in indices.reversed() { blocks.remove(at: index) }
        blocks.insert(CustomWorkoutBlock(items: exercises, superset: group), at: first)
        setExerciseBlocks(blocks)
        return true
    }

    @discardableResult
    mutating func addExercise(_ id: UUID, toSuperset groupID: UUID, before nextID: UUID? = nil) -> Bool {
        var blocks = exerciseBlocks
        guard let target = blocks.firstIndex(where: { $0.superset?.id == groupID }),
              let source = blocks.firstIndex(where: { $0.items.contains { $0.id == id } }),
              let index = blocks[source].items.firstIndex(where: { $0.id == id }), nextID != id,
              nextID.map({ next in blocks[target].items.contains { $0.id == next } }) ?? true else { return false }
        let previousOrder = blocks[target].items.map(\.id)
        var exercise = blocks[source].items.remove(at: index)
        exercise.section = blocks[target].section
        let insertionIndex = nextID.flatMap { next in blocks[target].items.firstIndex { $0.id == next } }
            ?? blocks[target].items.count
        blocks[target].items.insert(exercise, at: insertionIndex)
        guard blocks[target].items.map(\.id) != previousOrder else { return false }
        blocks[target].usesLegacyLinks = false
        if blocks[source].items.isEmpty { blocks.remove(at: source) }
        setExerciseBlocks(blocks)
        return true
    }

    /// Extract one member. Without a drop location, place it just after its former superset.
    @discardableResult
    mutating func extractExercise(_ id: UUID, to section: WorkoutSection? = nil, before nextID: UUID? = nil) -> Bool {
        var blocks = exerciseBlocks
        guard let source = blocks.firstIndex(where: { block in
            block.superset != nil && block.items.contains { $0.id == id }
        }), let index = blocks[source].items.firstIndex(where: { $0.id == id }) else { return false }

        let destinationSection = section ?? blocks[source].section
        let insertionIndex: Int
        if let nextID {
            guard let target = blocks.firstIndex(where: { $0.id == nextID && $0.section == destinationSection }) else { return false }
            insertionIndex = target
        } else {
            insertionIndex = section == nil ? source + 1 : blocks.endIndex
        }

        var item = blocks[source].items.remove(at: index)
        item.section = destinationSection
        let removedBlock = blocks[source].items.isEmpty
        if removedBlock { blocks.remove(at: source) }
        let destination = removedBlock && source < insertionIndex ? insertionIndex - 1 : insertionIndex
        blocks.insert(CustomWorkoutBlock(items: [item]), at: destination)
        setExerciseBlocks(blocks)
        return true
    }

    mutating func updateSuperset(_ id: UUID, rounds: Int? = nil, restSeconds: Int? = nil,
                                 unlimitedRounds: Bool? = nil) {
        var blocks = exerciseBlocks
        guard let index = blocks.firstIndex(where: { $0.superset?.id == id }) else { return }
        blocks[index].usesLegacyLinks = false
        if let rounds { blocks[index].superset?.rounds = rounds.clamped(to: CustomSuperset.roundRange) }
        if let restSeconds { blocks[index].superset?.restSeconds = restSeconds.clamped(to: CustomItem.restRange) }
        if let unlimitedRounds { blocks[index].superset?.unlimitedRounds = unlimitedRounds ? true : nil }
        setExerciseBlocks(blocks)
    }

    mutating func ungroupSuperset(_ id: UUID) {
        var blocks = exerciseBlocks
        guard let index = blocks.firstIndex(where: { $0.superset?.id == id }) else { return }
        let members = blocks.remove(at: index).items.map { CustomWorkoutBlock(items: [$0]) }
        blocks.insert(contentsOf: members, at: index)
        setExerciseBlocks(blocks)
    }

    mutating func reorderBlocks(in section: WorkoutSection, orderedIDs: [UUID]) {
        var blocks = exerciseBlocks
        let indices = blocks.indices.filter { blocks[$0].section == section }
        let original = indices.map { blocks[$0] }
        let byID = Dictionary(original.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard orderedIDs.count == original.count, Set(orderedIDs) == Set(byID.keys) else { return }
        for (index, id) in zip(indices, orderedIDs) {
            if let block = byID[id] { blocks[index] = block }
        }
        setExerciseBlocks(blocks)
    }

    mutating func reorderSuperset(_ id: UUID, orderedIDs: [UUID]) {
        var blocks = exerciseBlocks
        guard let index = blocks.firstIndex(where: { $0.superset?.id == id }) else { return }
        let original = blocks[index].items
        let byID = Dictionary(original.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard original.count == orderedIDs.count, Set(orderedIDs) == Set(byID.keys) else { return }
        blocks[index].items = orderedIDs.compactMap { byID[$0] }
        blocks[index].usesLegacyLinks = false
        setExerciseBlocks(blocks)
    }

    mutating func removeExercises(_ ids: Set<UUID>) {
        var blocks = exerciseBlocks
        for index in blocks.indices { blocks[index].items.removeAll { ids.contains($0.id) } }
        setExerciseBlocks(blocks.filter { !$0.items.isEmpty })
    }

    mutating func duplicateExercise(_ id: UUID) {
        var blocks = exerciseBlocks
        guard let index = blocks.firstIndex(where: { $0.items.contains(where: { $0.id == id }) }),
              var copy = blocks[index].items.first(where: { $0.id == id }) else { return }
        copy.id = UUID()
        blocks.insert(CustomWorkoutBlock(items: [copy]), at: index + 1)
        setExerciseBlocks(blocks)
    }

    mutating func moveExercise(_ id: UUID, to section: WorkoutSection) {
        guard var item = items.first(where: { $0.id == id }), item.resolvedSection != section else { return }
        removeExercises([id])
        item.section = section
        item.supersetWithNext = nil
        items.append(item)
        normalize()
    }

    private mutating func setExerciseBlocks(_ blocks: [CustomWorkoutBlock]) {
        supersets = blocks.compactMap { block in
            guard !block.usesLegacyLinks, var group = block.superset else { return nil }
            group.exerciseIDs = block.items.map(\.id)
            return group
        }
        items = blocks.flatMap { block in
            block.items.enumerated().map { index, item in
                var item = item
                item.supersetWithNext = block.usesLegacyLinks && index < block.items.count - 1 ? true : nil
                if !block.usesLegacyLinks, let group = block.superset { item.sets = group.rounds }
                return item
            }
        }
        normalize()
    }
}
