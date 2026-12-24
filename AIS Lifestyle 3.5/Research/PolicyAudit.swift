import Foundation

// Developer-only reconstruction of the known-channel experiment in Table 2.
// No patient inputs. Uses Double and a tie tolerance, unlike the exact rational
// arithmetic in the supplement. Not compiled into either application.
nonisolated enum PolicyAudit {
    static let rows = [1, 2, 4, 5, 6]  // 4U + 2V* + H
    static let restricted = (0..<42).filter { j in
        j < 6 || ([0,1,2,5].contains((j-6)/6) && [0,1,2,5].contains((j-6)%6))
    }

    // U is checked before waiting. Both fees are charged on blocked paths too.
    static func gain(_ j: Int, _ row: Int, _ gate: Int, _ center: Int, _ price: Int) -> Double {
        let u = row >= 4, v = (row & 2) != 0
        let first = ExercisePolicy.step(plan: j, revised: u, updatedMet: nil)
        let delayed = first == .wait
        let fee = 0.005 * ((j >= 6 ? 1.0 : 0) + (delayed ? 1.0 : 0))
        guard gate >= (delayed ? 2 : 1) else { return -fee }
        let flip = Double(center + (v ? 2 : 0) + gate - 2) / 100
        let reward = row % 2 == 1 ? Double(price) / 1000 : -1
        func payout(_ bit: Bool) -> Double {
            ExercisePolicy.step(plan: j, revised: u, updatedMet: bit) == .propose ? reward : 0
        }
        return (1 - flip) * payout(v) + flip * payout(!v) - fee
    }

    // Transportation dual. Anchor the blocked column at zero. The other two
    // prices meet at a vertex of the vertical, horizontal and diagonal lines.
    static func worst(_ costs: [[Double]], _ mass: [[Double]]) -> Double {
        let r = mass.map { $0.reduce(0,+) }
        let c = (0..<3).map { col in mass.reduce(0.0) { $0 + $1[col] } }
        let vertical = Set(costs.map { $0[1] - $0[0] })
        let horizontal = Set(costs.map { $0[2] - $0[0] })
        let diagonal = Set(costs.map { $0[2] - $0[1] })
        var best = -Double.infinity
        func visit(_ x: Double, _ y: Double) {
            var total = x * c[1] + y * c[2]
            for i in costs.indices {
                let a = costs[i]
                total += r[i] * min(a[0], a[1] - x, a[2] - y)
            }
            best = max(best, total)
        }
        for x in vertical {
            for y in horizontal { visit(x,y) }
            for d in diagonal { visit(x,x+d) }
        }
        for y in horizontal { for d in diagonal { visit(y-d,y) } }
        return best
    }

    static func binomial(_ n: Int, _ p: Double) -> [Double] {
        var a = [1.0]
        for _ in 0..<n {
            a.append(0)
            for k in a.indices.reversed() {
                a[k] = a[k]*(1-p) + (k == 0 ? 0 : a[k-1]*p)
            }
        }
        return a
    }

    // Six recorded counts, five possible clean rows and three gate paths.
    static func population(_ context: String, _ gamma: Int) -> [[[Double]]] {
        let zero = Array(repeating: [0.0,0,0], count: rows.count)
        var mass = Array(repeating: zero, count: 6)
        let long = context == "pregnancy" || context == "postpartum"
        let histories = context == "growth" ? 1 : 2
        for history in 0..<histories {
            var state = [1.0,0,0,0]
            for t in 0..<(long ? 24 : 12) {
                let stage = long ? min(t/4,5-t/4) : 0
                var next = [0.0,0,0,0]
                for old in 0..<4 {
                    let ps = Double(15 + 36*(old/2) + 9*stage + 8*history)/100
                    for s in 0...1 {
                        let pr = Double(4 + 44*s + 32*(old%2))/100
                        for u in 0...1 {
                            next[2*s+u] += state[old] * (s == 1 ? ps : 1-ps) * (u == 1 ? pr : 1-pr)
                        }
                    }
                }
                state = next
                if (context == "postpartum") != (t >= 12) { continue }
                for status in 0..<4 {
                    let s = status/2, u = status%2
                    let blocked = Double(4+14*s+8*u)/100, expiry = Double(3+6*s+20*u)/100
                    let gates = [blocked,expiry,1-blocked-expiry]
                    for (n,p) in binomial(6,Double(80-27*s)/100).enumerated() {
                        let row = 4*u + (n >= 5 ? 2 : 0) + (n < 5-2*u ? 1 : 0)
                        let index = rows.firstIndex(of: row)!
                        let truth = binomial(n,Double(92-15*s-7*stage)/100)
                        let extras = binomial(6-n,Double(gamma)/100)
                        for (k,a) in truth.enumerated() {
                            for (f,b) in extras.enumerated() {
                                let weight = state[status]*p*a*b
                                for z in 0..<3 { mass[min(5,k+f)][index][z] += weight*gates[z] }
                            }
                        }
                    }
                }
            }
        }
        for m in mass.indices {
            let total = mass[m].flatMap { $0 }.reduce(0,+)
            mass[m] = mass[m].map { row in row.map { $0/total } }
        }
        return mass
    }
}

@main
struct Replication {
    static func main() {
        let contexts = ["growth","adult","pregnancy","postpartum"]
        let expected = [[154,4,0],[154,28,13],[222,62,26],[220,80,34]]
        let tolerance = 1e-10
        var settings = 0
        var export = "context,gamma,count,center,b_milli,nominal,frozen,robust\n"
        precondition(PolicyAudit.restricted.count == 22)
        for (index,context) in contexts.enumerated() {
            var passes = [0,0,0]
            for gamma in [0,1,5,10] {
                let tables = PolicyAudit.population(context,gamma)
                for center in stride(from: 10, through: 35, by: 5) {
                    for price in [250,500,1000,1500,2000,3000,4000,8000] {
                        let differences = PolicyAudit.restricted.map { k in
                            PolicyAudit.rows.map { i in
                                (0..<3).map { z in
                                    PolicyAudit.gain(30,i,z,center,price) - PolicyAudit.gain(k,i,z,center,price)
                                }
                            }
                        }
                        for (m,mass) in tables.enumerated() {
                            settings += 1
                            let nominal = differences.map { costs -> Double in
                                var result = 0.0
                                for i in mass.indices {
                                    for z in 0..<3 { result += mass[i][z] * costs[i][z] }
                                }
                                return result
                            }
                            let gain = nominal.min()!
                            guard gain > tolerance else { continue }
                            let bounds = differences.map { PolicyAudit.worst($0,mass) }
                            let frozen = bounds.indices.filter { nominal[$0] - gain < tolerance }.map { bounds[$0] }.min()!
                            let robust = bounds.min()!
                            precondition(robust <= frozen + tolerance && frozen <= gain + tolerance)
                            export += "\(context),\(gamma),\(m),\(center),\(price),\(gain),\(frozen),\(robust)\n"
                            passes[0] += 1
                            if frozen > tolerance { passes[1] += 1 }
                            if robust > tolerance { passes[2] += 1 }
                        }
                    }
                }
            }
            print(context, passes)
            precondition(passes == expected[index])
        }
        precondition(settings == 4608)
        print("PASS: 4,608 settings. Nominal 750, frozen 174, robust 73.")
        if CommandLine.arguments.count == 2 {
            try! export.write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
        }
    }
}
