import Foundation
import simd

/// Particles, ambient barn dust motes, floating score popups, screen shake, and warm flashes
/// for the 2027 PS5 Hi-Res presentation.
final class EffectsManager {
    private struct Particle {
        var pos: SIMD2<Float>
        var vel: SIMD2<Float>
        var size: Float
        var endSize: Float
        var color: RGBA
        var age: Float = 0
        var life: Float
        var sprite: String
        var additive: Bool
        var gravity: Float
        var rot: Float = 0
        var vrot: Float = 0
    }

    private struct Popup {
        var text: String
        var pos: SIMD2<Float>
        var color: RGBA
        var age: Float = 0
        var life: Float = 0.85
    }

    private struct DustMote {
        var pos: SIMD2<Float>
        var speed: Float
        var drift: Float
        var size: Float
        var phase: Float
    }

    private var particles: [Particle] = []
    private var popups: [Popup] = []
    private var motes: [DustMote] = []
    private var rngState: UInt64 = 0xCAFE_BABE_1234_5678

    var shakeIntensity: Float = 0
    var flashColor = RGBA(1, 0.85, 0.45, 0)
    var flashStrength: Float = 0

    init() {
        for i in 0..<32 {
            motes.append(DustMote(
                pos: SIMD2(rand01() * 880 + 72, rand01() * 680 + 40),
                speed: 8 + rand01() * 14,
                drift: 6 + rand01() * 12,
                size: 3.5 + Float(i % 4) * 2.2,
                phase: rand01() * 6.283
            ))
        }
    }

    private func rand01() -> Float {
        rngState = rngState &* 6364136223846793005 &+ 1442695040888963407
        return Float((rngState >> 33) & 0xFFFF) / 65535.0
    }

    func clear() {
        particles.removeAll(keepingCapacity: true)
        popups.removeAll(keepingCapacity: true)
        shakeIntensity = 0
        flashStrength = 0
    }

    func spawnEggBurst(at p: SIMD2<Float>, points: Int) {
        let gold = color(1.0, 0.88, 0.34, 1, intensity: 1.9)
        let white = color(1.0, 0.96, 0.82, 1, intensity: 2.2)
        //Expanding glow ring
        particles.append(Particle(pos: p, vel: .zero, size: 18, endSize: 108, color: gold, life: 0.38, sprite: "ring", additive: true, gravity: 0))
        // Sparkle starburst
        for _ in 0..<18 {
            let a = rand01() * 6.283
            let spd = 65 + rand01() * 180
            particles.append(Particle(
                pos: p,
                vel: SIMD2(cosf(a) * spd, sinf(a) * spd + 35),
                size: 10 + rand01() * 10,
                endSize: 2,
                color: rand01() > 0.35 ? gold : white,
                life: 0.42 + rand01() * 0.25,
                sprite: rand01() > 0.4 ? "spark" : "dot",
                additive: true,
                gravity: -160,
                rot: rand01() * 3.14,
                vrot: (rand01() - 0.5) * 6.0
            ))
        }
        popups.append(Popup(text: "+\(points)", pos: p + SIMD2(0, 14), color: color(1.0, 0.95, 0.45, 1, intensity: 1.35)))
    }

    func spawnGrainBurst(at p: SIMD2<Float>) {
        let amber = color(1.0, 0.78, 0.25, 1, intensity: 1.4)
        let frost = color(0.45, 0.92, 1.0, 1, intensity: 2.0)
        particles.append(Particle(pos: p, vel: .zero, size: 14, endSize: 132, color: frost, life: 0.48, sprite: "ring", additive: true, gravity: 0))
        for _ in 0..<14 {
            let a = rand01() * 6.283
            let spd = 50 + rand01() * 125
            particles.append(Particle(
                pos: p,
                vel: SIMD2(cosf(a) * spd, sinf(a) * spd + 50),
                size: 7 + rand01() * 7,
                endSize: 2,
                color: rand01() > 0.45 ? frost : amber,
                life: 0.45 + rand01() * 0.2,
                sprite: "dot",
                additive: true,
                gravity: -140
            ))
        }
        popups.append(Popup(text: "FREEZE +50", pos: p + SIMD2(0, 16), color: color(0.58, 0.96, 1.0, 1, intensity: 1.3)))
    }

    func spawnDustPuff(at p: SIMD2<Float>) {
        for _ in 0..<5 {
            particles.append(Particle(
                pos: p + SIMD2((rand01() - 0.5) * 14, 0),
                vel: SIMD2((rand01() - 0.5) * 38, 12 + rand01() * 28),
                size: 10 + rand01() * 6,
                endSize: 24,
                color: color(0.92, 0.80, 0.58, 0.42),
                life: 0.28 + rand01() * 0.14,
                sprite: "dot",
                additive: false,
                gravity: -12
            ))
        }
    }

    func spawnDeathExplosion(at p: SIMD2<Float>) {
        shakeIntensity = 0.018
        flashColor = color(1.0, 0.46, 0.18, 1)
        flashStrength = 0.58
        let gold = color(1.0, 0.80, 0.24, 1, intensity: 1.8)
        let teal = color(0.24, 0.94, 0.90, 1, intensity: 1.6)
        let red = color(1.0, 0.34, 0.18, 1, intensity: 2.0)
        particles.append(Particle(pos: p, vel: .zero, size: 22, endSize: 190, color: red, life: 0.5, sprite: "ring", additive: true, gravity: 0))
        for i in 0..<34 {
            let a = rand01() * 6.283
            let spd = 85 + rand01() * 260
            let c = (i % 3 == 0) ? gold : ((i % 3 == 1) ? teal : red)
            particles.append(Particle(
                pos: p,
                vel: SIMD2(cosf(a) * spd, sinf(a) * spd + 85),
                size: 12 + rand01() * 14,
                endSize: 3,
                color: c,
                life: 0.55 + rand01() * 0.42,
                sprite: rand01() > 0.35 ? "spark" : "dot",
                additive: true,
                gravity: -280,
                rot: rand01() * 3.14,
                vrot: (rand01() - 0.5) * 9.0
            ))
        }
    }

    func spawnExtraLifeFlash() {
        flashColor = color(1.0, 0.95, 0.52, 1)
        flashStrength = 0.32
    }

    func update(dt: Double) {
        let fdt = Float(min(0.05, dt))
        shakeIntensity = max(0, shakeIntensity - fdt * 0.042)
        flashStrength = max(0, flashStrength - fdt * 1.45)

        for i in motes.indices {
            motes[i].pos.y += motes[i].speed * fdt
            motes[i].pos.x += sinf(motes[i].phase + motes[i].pos.y * 0.015) * motes[i].drift * fdt
            if motes[i].pos.y > 720 { motes[i].pos.y = 32; motes[i].pos.x = rand01() * 880 + 72 }
        }

        var idx = particles.count - 1
        while idx >= 0 {
            particles[idx].age += fdt
            if particles[idx].age >= particles[idx].life {
                particles.remove(at: idx)
            } else {
                particles[idx].vel.y += particles[idx].gravity * fdt
                particles[idx].pos += particles[idx].vel * fdt
                particles[idx].rot += particles[idx].vrot * fdt
            }
            idx -= 1
        }

        var pidx = popups.count - 1
        while pidx >= 0 {
            popups[pidx].age += fdt
            popups[pidx].pos.y += 42 * fdt
            if popups[pidx].age >= popups[pidx].life {
                popups.remove(at: pidx)
            }
            pidx -= 1
        }
    }

    func draw(time: Double, into world: inout SpriteBatch, additive: inout SpriteBatch, hud: inout SpriteBatch) {
        // Gentle golden ambient dust motes catching sunbeams
        for m in motes {
            let twinkle = 0.45 + 0.55 * sinf(Float(time) * 2.1 + m.phase)
            additive.sprite("dot", x: m.pos.x, y: m.pos.y, w: m.size * 2.4, h: m.size * 2.4, color: glow(color(1.0, 0.90, 0.55, 1), 0.16 * twinkle))
        }
        for p in particles {
            let t = p.age / max(0.001, p.life)
            let sz = p.size + (p.endSize - p.size) * t
            let a = (1.0 - t) * (1.0 - t)
            if p.additive {
                additive.sprite(p.sprite, x: p.pos.x, y: p.pos.y, w: sz, h: sz, rotation: p.rot, color: glow(p.color, a))
            } else {
                let c = RGBA(p.color.x * a, p.color.y * a, p.color.z * a, p.color.w * a)
                world.sprite(p.sprite, x: p.pos.x, y: p.pos.y, w: sz, h: sz, rotation: p.rot, color: c)
            }
        }
        for pop in popups {
            let t = pop.age / max(0.001, pop.life)
            let a = 1.0 - max(0, (t - 0.5) * 2.0)
            let col = RGBA(pop.color.x * a, pop.color.y * a, pop.color.z * a, a)
            hud.text(pop.text, x: pop.pos.x + 1, y: pop.pos.y - 1, size: 17, style: .title, align: .center, color: RGBA(0, 0, 0, a * 0.7))
            hud.text(pop.text, x: pop.pos.x, y: pop.pos.y, size: 17, style: .title, align: .center, color: col)
        }
    }

    func shakeOffset(time: Double) -> SIMD2<Float> {
        guard shakeIntensity > 0.0001 else { return .zero }
        return SIMD2(
            sinf(Float(time) * 73.0) * shakeIntensity,
            cosf(Float(time) * 91.0) * shakeIntensity
        )
    }
}
