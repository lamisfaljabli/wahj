//
//  ConstellationGeometry.swift
//  WahjWidget
//
//  2026-12-24 widget redesign (her direction): "I'd rather have the real Wahj constellation than
//  an approximate generic symbol." This is a hand-maintained mirror of the per-index point/edge/
//  brightness tables inside Wahj/StarSelectionView.swift's `ConstellationDrawing` (points, edges,
//  pointScales) — the widget extension is a separate target and can't import that app-target
//  view, so the data (not the behavior: no lock state, no pulse, no lights-along-path) is
//  duplicated here, the same way Shared/WidgetSnapshot.swift is duplicated for this target.
//  If a constellation's shape changes in StarSelectionView.swift, mirror the same change here.
//

import CoreGraphics

enum ConstellationGeometry {
    static func points(for index: Int) -> [CGPoint] {
        let coordinates: [(CGFloat, CGFloat)]
        switch index {
        case 0:
            coordinates = [
                (0.10, 0.47), (0.23, 0.70), (0.42, 0.45), (0.29, 0.24),
                (0.60, 0.25), (0.78, 0.34), (0.94, 0.48)
            ]
        case 1:
            coordinates = [
                (0.10, 0.22), (0.24, 0.10), (0.35, 0.23), (0.47, 0.43),
                (0.81, 0.47), (0.76, 0.88), (0.49, 0.81)
            ]
        case 2:
            coordinates = [
                (0.12, 0.15), (0.29, 0.78), (0.50, 0.37), (0.70, 0.91), (0.88, 0.20)
            ]
        case 3:
            coordinates = [
                (0.30, 0.10), (0.70, 0.14), (0.39, 0.48), (0.50, 0.51),
                (0.61, 0.54), (0.24, 0.91), (0.76, 0.91)
            ]
        case 4:
            coordinates = [
                (0.18, 0.10), (0.29, 0.25), (0.34, 0.43), (0.44, 0.63), (0.59, 0.80),
                (0.76, 0.87), (0.88, 0.73), (0.84, 0.57), (0.72, 0.59)
            ]
        case 5:
            coordinates = [
                (0.79, 0.11), (0.94, 0.15), (0.90, 0.34), (0.76, 0.32), (0.62, 0.43),
                (0.48, 0.27), (0.30, 0.29), (0.16, 0.45), (0.23, 0.66), (0.43, 0.82), (0.65, 0.86)
            ]
        case 7:
            coordinates = [
                (0.43, 0.59), (0.20, 0.62), (0.79, 0.58), (0.66, 0.43), (0.59, 0.68),
                (0.75, 0.37), (0.20, 0.57), (0.80, 0.48), (0.65, 0.32)
            ]
        case 8:
            coordinates = [
                (0.10, 0.86), (0.30, 0.68), (0.50, 0.54), (0.56, 0.24), (0.88, 0.14), (0.80, 0.46)
            ]
        case 9:
            coordinates = [
                (0.50, 0.06), (0.70, 0.26), (0.50, 0.46), (0.30, 0.26), (0.54, 0.68), (0.46, 0.92)
            ]
        case 10:
            coordinates = [(0.34, 0.46), (0.68, 0.42), (0.51, 0.16)]
        case 11:
            coordinates = [(0.24, 0.32), (0.74, 0.76)]
        case 12:
            coordinates = [
                (0.07, 0.50), (0.93, 0.46), (0.47, 0.37), (0.59, 0.43),
                (0.52, 0.56), (0.41, 0.59), (0.49, 0.48)
            ]
        case 13:
            coordinates = [(0.62, 0.76), (0.76, 0.65)]
        default: // سهيل (index 6)
            coordinates = [
                (0.12, 0.62), (0.31, 0.48), (0.49, 0.58), (0.66, 0.40), (0.83, 0.52), (0.92, 0.28)
            ]
        }
        return coordinates.map { CGPoint(x: $0.0, y: $0.1) }
    }

    static func edges(for index: Int) -> [(Int, Int)] {
        switch index {
        case 0: return [(0, 1), (1, 2), (2, 3), (3, 0), (2, 4), (4, 5), (5, 6)]
        case 1: return [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 6), (6, 3)]
        case 3: return [(0, 1), (0, 2), (1, 4), (2, 3), (3, 4), (2, 5), (4, 6)]
        case 5: return [(0, 1), (1, 2), (2, 3), (3, 0), (3, 4), (4, 5), (5, 6), (6, 7), (7, 8), (8, 9), (9, 10)]
        case 7: return [(0, 3), (3, 8), (8, 5), (5, 7), (7, 2), (2, 4), (4, 0), (0, 1), (1, 6)]
        case 8: return [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (5, 2)]
        case 9: return [(0, 1), (1, 2), (2, 3), (3, 0), (2, 4), (4, 5)]
        case 10, 11, 13: return [(0, 1)]
        case 12: return [(0, 5), (5, 6), (6, 2), (2, 3), (3, 4), (4, 1)]
        default:
            let count = points(for: index).count
            return (0..<(count - 1)).map { ($0, $0 + 1) }
        }
    }

    static func pointScales(for index: Int) -> [CGFloat] {
        switch index {
        case 10: return [1.0, 1.05, 0.5]
        case 11: return [1.25, 0.55]
        case 12: return [1.3, 1.3, 0.55, 0.55, 0.55, 0.55, 0.55]
        case 13: return [1.6, 0.35]
        default: return Array(repeating: 1, count: points(for: index).count)
        }
    }
}
