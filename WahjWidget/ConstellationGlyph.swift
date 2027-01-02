//
//  ConstellationGlyph.swift
//  WahjWidget
//
//  2026-12-24 widget redesign (her direction): the constellation itself should be the widget's
//  main progress feature, not a generic cluster of dots. This draws the user's actual active
//  constellation (ConstellationGeometry.swift) with the same reveal grammar as My Sky's
//  `ConstellationDrawing` — a gentle curved line between stars, gold glow + sparkle once a star
//  is lit, a plain dim point when it isn't — scaled down for the widget, not reinvented.
//

import SwiftUI

struct ConstellationGlyph: View {
    var index: Int
    var lit: Double         // 0...1 — same fraction as constellationPoints/100
    var litColor: Color
    var dimColor: Color

    private var points: [CGPoint] { ConstellationGeometry.points(for: index) }
    private var edges: [(Int, Int)] { ConstellationGeometry.edges(for: index) }
    private var scales: [CGFloat] { ConstellationGeometry.pointScales(for: index) }

    private func scale(for i: Int) -> CGFloat {
        scales.indices.contains(i) ? scales[i] : 1
    }

    // Mirrors ConstellationDrawing.curvedLine exactly — same bulge-by-edge-index formula, so a
    // shape looks like the same constellation, not a redrawn approximation of it.
    private func curvedLine(from a: CGPoint, to b: CGPoint, edgeIndex: Int) -> Path {
        Path { path in
            path.move(to: a)
            let dx = b.x - a.x, dy = b.y - a.y
            let length = max((dx * dx + dy * dy).squareRoot(), 1)
            let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let bulge = length * 0.12 * (edgeIndex.isMultiple(of: 2) ? 1 : -1)
            let control = CGPoint(x: mid.x - dy / length * bulge, y: mid.y + dx / length * bulge)
            path.addQuadCurve(to: b, control: control)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let resolved = points.map { CGPoint(x: $0.x * geo.size.width, y: $0.y * geo.size.height) }
            let litCount = min(resolved.count, Int(max(0, min(1, lit)) * Double(resolved.count)))

            ZStack {
                ForEach(edges.indices, id: \.self) { i in
                    let edge = edges[i]
                    let edgeLit = edge.0 < litCount && edge.1 < litCount
                    curvedLine(from: resolved[edge.0], to: resolved[edge.1], edgeIndex: i)
                        .stroke(edgeLit ? litColor : dimColor.opacity(0.7),
                                style: StrokeStyle(lineWidth: edgeLit ? 2.2 : 1,
                                                    lineCap: .round,
                                                    dash: edgeLit ? [] : [2, 4]))
                        .shadow(color: edgeLit ? litColor.opacity(0.7) : .clear, radius: 3)
                }

                ForEach(resolved.indices, id: \.self) { i in
                    let pointLit = i < litCount
                    let s = scale(for: i)
                    ZStack {
                        if pointLit {
                            Circle()
                                .fill(litColor.opacity(0.35))
                                .frame(width: max(22 * s, 14), height: max(22 * s, 14))
                                .blur(radius: 2.5)
                            Image(systemName: "sparkle")
                                .font(.system(size: max(11 * s, 7)))
                                .foregroundStyle(litColor)
                        } else {
                            Circle()
                                .fill(dimColor)
                                .frame(width: max(4.5 * s, 2.6), height: max(4.5 * s, 2.6))
                        }
                    }
                    .position(resolved[i])
                }
            }
        }
    }
}

#Preview {
    ZStack {
        Color(red: 0.1, green: 0.07, blue: 0.15)
        HStack(spacing: 16) {
            ConstellationGlyph(index: 0, lit: 0.0, litColor: .yellow, dimColor: .white.opacity(0.4))
            ConstellationGlyph(index: 0, lit: 0.5, litColor: .yellow, dimColor: .white.opacity(0.4))
            ConstellationGlyph(index: 0, lit: 1.0, litColor: .yellow, dimColor: .white.opacity(0.4))
        }
        .frame(height: 100)
        .padding()
    }
}
