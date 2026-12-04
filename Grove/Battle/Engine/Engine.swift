import Foundation

// MARK: - Result

public struct BattleResult: Sendable, Equatable {
    /// Who won, by side (0 is always the player's friend), not by name: two
    /// fighters can share a name.
    public enum Outcome: Sendable, Equatable { case win(side: Int), draw }
    public var outcome: Outcome
    /// The winning side, or nil for a draw.
    public var winner: Int? { if case .win(let side) = outcome { return side } else { return nil } }
    public var turns: Int
    public var fighters: [Fighter]     // [side0, side1] — self-describing, for the UI
    public var events: [ReplayEvent]   // the ordered, structured play-by-play
    public var log: [String]           // convenience: events.map(\.text)
}

// MARK: - Combatant (mutable battle state)

private struct Combatant {
    var card: BattleCard
    var plan: BattlePlan
    let maxHP: Int
    let maxStamina: Int
    var hp: Int
    var stamina: Int
    var specialUsed = false
    var evasionCharges: Int = 0    // feint dodges the next couple of incoming hits
    var guardReduction: Double = 0 // consumed by the next incoming hit
    var stunned = false
    var stunImmuneTurns = 0

    init(_ card: BattleCard, _ plan: BattlePlan, rules: BattleRules) {
        self.card = card
        self.plan = plan
        // Room so a fight breathes. Move power is flat while HP grows with
        // level, so the base keeps low-level fights from ending in two hits.
        self.maxHP = rules.baseHP + card.stats.hp * 3
        self.maxStamina = card.stats.sta
        self.hp = maxHP
        self.stamina = maxStamina
    }

    var fighter: Fighter {
        Fighter(name: card.name, type: card.type, archetype: card.archetype,
                level: card.level, maxHP: maxHP, maxStamina: maxStamina)
    }
}

/// A beat produced inside an action, before `simulate` stamps it with the round
/// number and the HP/stamina snapshot.
private struct RawEvent { var kind: ReplayEvent.Kind; var text: String }

// MARK: - Rules

/// The balance numbers a match is fought under. Each match saves its version,
/// so changing the numbers never changes how an earlier match replays, and
/// both sides of a live fight must agree on it.
public struct BattleRules: Hashable, Sendable {
    public let version: Int
    let baseHP: Int

    /// Launch numbers: HP is 3× the HP stat, nothing more.
    public static let v1 = BattleRules(version: 1, baseHP: 0)
    /// +30 HP for everyone: a Level 2 fight runs ~5 rounds instead of ~3;
    /// Level 20 barely moves (~9 → ~10).
    public static let v2 = BattleRules(version: 2, baseHP: 30)
    public static let current = v2

    /// The rules a saved match was fought under. Matches saved before
    /// versioning have none: v1. A version this build doesn't know (saved by
    /// a newer build) falls back to the newest it does.
    public static func version(_ v: Int?) -> BattleRules {
        switch v {
        case nil, 1?: return .v1
        default:      return .current
        }
    }
}

// MARK: - Engine

private let staminaRegen = 6
private let breatherRegen = 14
private let turnCap = 60

/// Simulate a full match deterministically. Same cards + plans + seed → identical
/// result and log, every time and on every device.
public func simulate(_ aCard: BattleCard, _ aPlan: BattlePlan,
                     vs bCard: BattleCard, _ bPlan: BattlePlan,
                     seed: UInt64, rules: BattleRules = .current) -> BattleResult {
    var state = BattleState(aCard, aPlan, vs: bCard, bPlan, seed: seed, rules: rules)
    while !state.isOver { state.playRound() }
    return state.result
}

/// A match in progress, one round at a time. Each round, each side either
/// picks a move (a live fight) or leaves it to their battle plan (`nil`);
/// a match where nobody picks is exactly `simulate`. The same cards, plans,
/// seed and picks give the same fight on every device.
public struct BattleState {
    private var rng: SeededRNG
    private var c: [Combatant]
    public private(set) var events: [ReplayEvent] = []
    /// The round last played (0 before the first).
    public private(set) var turn = 0

    public init(_ aCard: BattleCard, _ aPlan: BattlePlan,
                vs bCard: BattleCard, _ bPlan: BattlePlan, seed: UInt64,
                rules: BattleRules = .current) {
        rng = SeededRNG(seed: seed)
        c = [Combatant(aCard, aPlan, rules: rules), Combatant(bCard, bPlan, rules: rules)]
    }

    // MARK: What a side can see and do

    public var fighters: [Fighter] { [c[0].fighter, c[1].fighter] }
    public var isOver: Bool { turn >= turnCap || c[0].hp <= 0 || c[1].hp <= 0 }
    public func hp(_ side: Int) -> Int { c[side].hp }
    public func stamina(_ side: Int) -> Int { c[side].stamina }
    public func card(_ side: Int) -> BattleCard { c[side].card }
    /// Whether `side`'s special is still unused. (It also needs the stamina.)
    public func specialAvailable(_ side: Int) -> Bool { !c[side].specialUsed }
    /// Stamina `side` will have when the next round starts (after the regen).
    public func staminaNextRound(_ side: Int) -> Int { min(c[side].maxStamina, c[side].stamina + staminaRegen) }
    /// Whether `side` loses their next move to a daze.
    public func isDazed(_ side: Int) -> Bool { c[side].stunned }
    /// What `side`'s battle plan would pick at the start of the next round.
    public func planChoice(_ side: Int) -> PlanAction {
        var me = c[side]
        me.stamina = staminaNextRound(side)
        return choose(me: me, foe: c[1 - side])
    }

    // MARK: Playing

    /// Play the next round. `choices[side]` is that side's move, or nil to let
    /// their battle plan decide when they act. A pick also covers a bonus
    /// move from speed in the same round.
    public mutating func playRound(_ choices: [PlanAction?] = [nil, nil]) {
        guard !isOver else { return }
        turn += 1
        c[0].stamina = min(c[0].maxStamina, c[0].stamina + staminaRegen)
        c[1].stamina = min(c[1].maxStamina, c[1].stamina + staminaRegen)

        for side in order() {
            let foeSide = 1 - side
            if c[side].hp <= 0 || c[foeSide].hp <= 0 { continue }
            if c[side].stunned {
                c[side].stunned = false
                c[side].stunImmuneTurns = 2  // shake it off — immune to stun for a couple turns
                record([RawEvent(kind: .dazedSkip, text: "\(c[side].card.name) is dazed and skips a turn.")],
                       actor: side)
                continue
            }
            var me = c[side], foe = c[foeSide]
            if me.stunImmuneTurns > 0 { me.stunImmuneTurns -= 1 }
            let action = choices[side] ?? choose(me: me, foe: foe)
            var raw: [RawEvent] = []
            apply(action, me: &me, foe: &foe, rng: &rng, raw: &raw)
            c[side] = me; c[foeSide] = foe
            record(raw, actor: side)
            if c[foeSide].hp <= 0 { return }
        }
        // Speed's real edge: the much faster occasionally act again.
        let fast = c[0].card.stats.spd >= c[1].card.stats.spd ? 0 : 1
        let slow = 1 - fast
        let spdRatio = Double(c[fast].card.stats.spd) / Double(max(1, c[slow].card.stats.spd))
        let extraChance = min(0.85, max(0.0, (spdRatio - 1.2) * 0.95))
        if c[fast].hp > 0 && c[slow].hp > 0 && rng.chance(extraChance) {
            var me = c[fast], foe = c[slow]
            if me.stunImmuneTurns > 0 { me.stunImmuneTurns -= 1 }
            var raw: [RawEvent] = [RawEvent(kind: .extraMove, text: "\(me.card.name) is a blur — an extra move!")]
            apply(choices[fast] ?? choose(me: me, foe: foe), me: &me, foe: &foe, rng: &rng, raw: &raw)
            c[fast] = me; c[slow] = foe
            record(raw, actor: fast)
        }
    }

    /// The match so far (final once `isOver`).
    public var result: BattleResult {
        let outcome: BattleResult.Outcome
        let dead0 = c[0].hp <= 0, dead1 = c[1].hp <= 0
        if dead0 && dead1 { outcome = .draw }
        else if dead1 { outcome = .win(side: 0) }
        else if dead0 { outcome = .win(side: 1) }
        else {
            let p0 = Double(c[0].hp) / Double(c[0].maxHP)
            let p1 = Double(c[1].hp) / Double(c[1].maxHP)
            outcome = abs(p0 - p1) < 0.02 ? .draw : .win(side: p0 > p1 ? 0 : 1)
        }
        return BattleResult(outcome: outcome, turns: turn,
                            fighters: fighters,
                            events: events, log: events.map(\.text))
    }

    // Stamp a batch of raw beats by one actor with the round and the state they left.
    private mutating func record(_ raw: [RawEvent], actor: Int) {
        for r in raw {
            events.append(ReplayEvent(round: turn, actor: actor, kind: r.kind, text: r.text,
                                      hpAfter: [c[0].hp, c[1].hp],
                                      staminaAfter: [c[0].stamina, c[1].stamina]))
        }
    }

    private mutating func order() -> [Int] {
        if c[0].card.stats.spd != c[1].card.stats.spd {
            return c[0].card.stats.spd > c[1].card.stats.spd ? [0, 1] : [1, 0]
        }
        return rng.coin() ? [0, 1] : [1, 0]
    }
}

// MARK: - Decision (walk the gambit list, first true rule fires)

private func choose(me: Combatant, foe: Combatant) -> PlanAction {
    for rule in me.plan.rules where matches(rule.when, me: me, foe: foe) {
        return rule.then
    }
    return .strike
}

private func matches(_ cond: Condition, me: Combatant, foe: Combatant) -> Bool {
    switch cond {
    case .foeHPBelow(let f):      return Double(foe.hp) < Double(foe.maxHP) * f
    case .myHPBelow(let f):       return Double(me.hp) < Double(me.maxHP) * f
    case .myStaminaBelow(let s):  return me.stamina < s
    case .foeIsArchetype(let a):  return foe.card.archetype == a
    case .specialReady:           return !me.specialUsed && me.stamina >= me.card.special.stamina
    case .feintOpportunity:       return me.evasionCharges == 0 && foe.card.stats.atk >= 80
    case .foeControllable:        return !foe.stunned && foe.stunImmuneTurns == 0
    case .always:                 return true
    }
}

// MARK: - Execution

private func apply(_ action: PlanAction, me: inout Combatant, foe: inout Combatant,
                   rng: inout SeededRNG, raw: inout [RawEvent]) {
    switch action {
    case .catchBreath:
        me.stamina = min(me.maxStamina, me.stamina + breatherRegen)
        raw.append(RawEvent(kind: .catchBreath, text: "\(me.card.name) catches its breath."))
    case .useSpecial:
        if me.specialUsed || me.stamina < me.card.special.stamina {
            resolve(me.card.strike, me: &me, foe: &foe, rng: &rng, raw: &raw, breatherIfBroke: true)
        } else {
            me.specialUsed = true
            resolve(me.card.special, me: &me, foe: &foe, rng: &rng, raw: &raw, breatherIfBroke: false)
        }
    case .utility:
        resolve(me.card.utility, me: &me, foe: &foe, rng: &rng, raw: &raw, breatherIfBroke: true)
    case .strike:
        resolve(me.card.strike, me: &me, foe: &foe, rng: &rng, raw: &raw, breatherIfBroke: true)
    }
}

/// Carry out one move: spend stamina, apply self-buffs, roll to hit, deal damage
/// (type × ATK/DEF, softened by an exponent so nothing one-shots), apply foe effects.
private func resolve(_ move: Move, me: inout Combatant, foe: inout Combatant,
                     rng: inout SeededRNG, raw: inout [RawEvent], breatherIfBroke: Bool) {
    if me.stamina < move.stamina {
        if breatherIfBroke {
            me.stamina = min(me.maxStamina, me.stamina + breatherRegen)
            raw.append(RawEvent(kind: .winded, text: "\(me.card.name) is winded and catches its breath."))
        }
        return
    }
    me.stamina -= move.stamina

    if let e = move.effect {
        switch e {
        case .evade:          me.evasionCharges = 2
        case .guardUp(let v): me.guardReduction = v
        case .rally(let v):
            let heal = Int(Double(me.maxHP) * v)
            me.hp = min(me.maxHP, me.hp + heal)
            raw.append(RawEvent(kind: .heal(move: move.name, amount: heal),
                                text: "\(me.card.name) uses \(move.name) and recovers \(heal) HP."))
        default: break
        }
    }

    if move.power > 0 {
        let dodge = foe.evasionCharges > 0 ? 0.5 : 0.0
        if foe.evasionCharges > 0 { foe.evasionCharges -= 1 }
        if !rng.chance(move.accuracy * (1.0 - dodge)) {
            raw.append(RawEvent(kind: .miss(move: move.name), text: "\(me.card.name)'s \(move.name) misses!"))
            return
        }
        let mult = me.card.type.multiplier(against: foe.card.type)
        let ratio = pow(Double(me.card.stats.atk) / Double(max(1, foe.card.stats.def)), 0.92)
        var dmg = Int((Double(move.power) * ratio * mult * rng.variance(0.12)).rounded())
        if foe.guardReduction > 0 {
            dmg = Int(Double(dmg) * (1 - foe.guardReduction))
            foe.guardReduction = 0
        }
        dmg = max(1, dmg)
        foe.hp -= dmg
        let eff: Effectiveness = mult > 1.0 ? .advantaged : (mult < 1.0 ? .resisted : .neutral)
        var line = "\(me.card.name) uses \(move.name) for \(dmg)."
        if eff == .advantaged { line += " Super effective!" } else if eff == .resisted { line += " Not very effective." }
        raw.append(RawEvent(kind: .strike(move: move.name, damage: dmg, effectiveness: eff), text: line))

        if let e = move.effect {
            switch e {
            case .stun:
                if foe.stunImmuneTurns > 0 {
                    raw.append(RawEvent(kind: .shrugOff, text: "\(foe.card.name) shrugs off the hex."))
                } else {
                    foe.stunned = true
                    raw.append(RawEvent(kind: .stunApplied, text: "\(foe.card.name) is dazed!"))
                }
            case .drain(let s): foe.stamina = max(0, foe.stamina - s)
            default: break
            }
        }
    } else if let e = move.effect {
        switch e {
        case .evade:   raw.append(RawEvent(kind: .feint(move: move.name), text: "\(me.card.name) uses \(move.name) — harder to hit now."))
        case .guardUp: raw.append(RawEvent(kind: .brace(move: move.name), text: "\(me.card.name) braces for the next blow."))
        default: break
        }
    }
}
