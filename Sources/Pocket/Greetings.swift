import CoreGraphics
import Foundation

struct GreetingReaction: Equatable {
    enum Symbol: Int, CaseIterable { case notice = 1, heart, note, sparkle }
    let symbol: Symbol
    let progress: Double
}

struct GreetingPose: Equatable {
    let partner: PokemonCompanion
    let direction: Int
    let reaction: GreetingReaction?
}

/// Match from one snapshot of the whole desktop before anyone moves this frame.
/// Times use the animation clock. Encounters never edit a companion's settings.
struct Greetings {
    struct Member {
        let species: PokemonCompanion
        let body: Spacing.Neighbour
        let screen: CGRect
        let available: Bool

        func distance(to other: Member) -> CGFloat {
            let offset = other.body.offset(from: body.foot, size: body.size)
            return hypot(offset.dx, offset.dy)
        }

        func range(with other: Member) -> CGFloat {
            // Notice each other just before the normal sidestep carries them apart.
            1.35 * (body.size + other.body.size) / 2 + 48
        }
    }

    private struct Pair: Hashable {
        let a: PokemonCompanion
        let b: PokemonCompanion

        init(_ first: PokemonCompanion, _ second: PokemonCompanion) {
            (a, b) = first.rawValue < second.rawValue ? (first, second) : (second, first)
        }
    }

    private struct Meeting {
        let start: Double
        let caller: PokemonCompanion
        let musical: Bool
        var finished = false
        var separated = false

        func pose(for member: Member, with other: Member, at now: Double) -> GreetingPose {
            let offset = other.body.offset(from: member.body.foot, size: member.body.size)
            let angle = atan2(offset.dx, -offset.dy)
            let direction = offset == .zero ? (member.species == caller ? 2 : 6) : Int((angle * 4 / .pi).rounded()) & 7
            let age = now - start
            let leads = member.species == caller
            let delay = leads ? 0.0 : 0.52
            let pulse: GreetingReaction?
            if age >= 1.38 && age < 2.28 {
                pulse = GreetingReaction(symbol: musical ? .sparkle : .heart, progress: (age - 1.38) / 0.90)
            } else if age >= delay && age < delay + 0.84 {
                let symbol: GreetingReaction.Symbol = musical ? .note : (leads ? .notice : .sparkle)
                pulse = GreetingReaction(symbol: symbol, progress: (age - delay) / 0.84)
            } else {
                pulse = nil
            }
            return GreetingPose(partner: other.species, direction: direction, reaction: pulse)
        }
    }

    private var meetings: [Pair: Meeting] = [:]
    private var sequence = 0
    static let duration = 2.38
    static let cooldown = 15.0

    mutating func update(at now: Double, members: [Member]) -> [PokemonCompanion: GreetingPose] {
        guard members.count > 1 else {
            meetings.removeAll()
            return [:]
        }
        var poses: [PokemonCompanion: GreetingPose] = [:]
        var busy = Set<PokemonCompanion>()
        var candidates: [(first: Member, second: Member, distance: CGFloat)] = []
        let present = Set(members.map(\.species))
        meetings = meetings.filter { present.contains($0.key.a) && present.contains($0.key.b) }

        for (index, first) in members.enumerated() {
            for second in members.dropFirst(index + 1) {
                let key = Pair(first.species, second.species)
                let distance = first.distance(to: second)
                let range = first.range(with: second)
                let sameScreen = first.screen == second.screen
                let available = sameScreen && first.available && second.available
                if var meeting = meetings[key] {
                    let age = now - meeting.start
                    if !sameScreen || distance > range * 1.35 { meeting.separated = true }
                    if !available || meeting.separated || age >= Self.duration { meeting.finished = true }
                    if !meeting.finished {
                        poses[first.species] = meeting.pose(for: first, with: second, at: now)
                        poses[second.species] = meeting.pose(for: second, with: first, at: now)
                    }
                    // Let both walk a little before another member can get their attention.
                    if age < Self.duration + 4 {
                        busy.insert(first.species)
                        busy.insert(second.species)
                    }
                    if !meeting.separated || age < Self.duration + Self.cooldown {
                        meetings[key] = meeting
                        continue
                    }
                    meetings[key] = nil
                }
                if available && distance <= range {
                    candidates.append((first, second, distance))
                }
            }
        }

        // Nearest neighbours get first choice. A party of six can form three pairs.
        for (first, second, _) in candidates.sorted(by: { $0.distance < $1.distance }) {
            guard !busy.contains(first.species), !busy.contains(second.species) else { continue }
            let caller = sequence.isMultiple(of: 2) ? first.species : second.species
            let meeting = Meeting(start: now, caller: caller, musical: !sequence.isMultiple(of: 2))
            sequence &+= 1
            meetings[Pair(first.species, second.species)] = meeting
            busy.insert(first.species)
            busy.insert(second.species)
            poses[first.species] = meeting.pose(for: first, with: second, at: now)
            poses[second.species] = meeting.pose(for: second, with: first, at: now)
        }
        return poses
    }
}
