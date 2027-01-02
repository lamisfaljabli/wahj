import CoreGraphics
import SwiftUI

// Shape data for the launch intro (Step 4), ported from the approved Desktop handoff's
// Appendix A. Reference canvas 402×874 pt. This file is pure data — no animation, no drawing
// logic (that's LaunchIntroView.swift) — so the two can be checked against the handoff
// independently. Do not hand-tune any of these numbers; they come from the approved design.
enum LaunchIntroShapes {
    static let canvasSize = CGSize(width: 402, height: 874)

    struct WordMetrics {
        let center: CGPoint
        let zoomAnchor: CGPoint
        let startZoom: CGFloat
        let pairSpan: CGFloat
        let joinWawHeh: CGPoint
        let joinHehJeem: CGPoint
    }

    static let word = WordMetrics(
        center: CGPoint(x: 201, y: 424),
        zoomAnchor: CGPoint(x: 296.98, y: 415.97),
        startZoom: 1.7,
        pairSpan: 201.65,
        joinWawHeh: CGPoint(x: 264.65, y: 424),
        joinHehJeem: CGPoint(x: 167.34, y: 421.71)
    )

    // One dissolving cell of the word: a cover circle (radius R, shrinking to the dot radius r)
    // and its place in the dissolve wave (go, 0...1, و first).
    struct Cell {
        let x: CGFloat
        let y: CGFloat
        let R: CGFloat
        let r: CGFloat
        let go: CGFloat
        var point: CGPoint { CGPoint(x: x, y: y) }
    }

    // A quiet background star: where an intro dot goes when there's no constellation yet.
    struct SkyDot {
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        let opacity: CGFloat
    }

    static let dotCenter = CGPoint(x: 122.6, y: 450.59)
    static let dotRadius: CGFloat = 11.43

    static let wawPath = SVGPath.parse("M302.7 366.97Q309.13 366.97 314.99 370.19Q320.85 373.4 325.35 379.69Q329.85 385.98 332.43 395.13Q335 404.28 335 416.14Q335 422.57 333.64 429.43Q332.28 436.29 329.35 442.8Q326.42 449.3 321.56 454.44Q316.7 459.59 309.7 462.66Q302.7 465.74 293.26 465.74Q285.55 465.74 277.76 463.31Q269.97 460.88 263.1 454.59L270.54 439.58Q274.68 440.58 279.68 441.51Q284.69 442.44 291.12 442.44Q294.84 442.44 299.27 441.72Q303.7 441.01 307.77 438.08Q311.84 435.15 314.27 428.57Q310.13 429.15 306.7 429.43Q303.27 429.72 300.84 429.72Q292.69 429.72 286.9 428Q281.11 426.29 277.47 423.07Q273.82 419.85 272.11 415.35Q270.39 410.85 270.39 405.42Q270.39 398.27 272.61 391.48Q274.83 384.69 279.04 379.12Q283.26 373.54 289.26 370.26Q295.26 366.97 302.7 366.97ZM291.55 400.7Q291.55 402.99 292.76 404.56Q293.98 406.13 296.34 406.92Q298.69 407.71 302.13 407.71Q305.56 407.71 308.56 407.28Q311.56 406.85 313.7 406.28Q313.27 402.99 311.7 399.06Q310.13 395.13 307.41 392.27Q304.7 389.41 300.84 389.41Q298.41 389.41 296.27 390.98Q294.12 392.55 292.83 395.13Q291.55 397.7 291.55 400.7Z")

    static let hehPath = SVGPath.parse("M168.77 432.86V410.42H173.63Q174.91 410.42 175.92 410.42Q176.92 410.42 178.06 410.49Q179.2 410.56 180.77 410.56Q180.63 409.28 180.27 407.13Q179.92 404.99 179.92 402.7Q179.92 396.84 182.56 392.05Q185.21 387.27 190.28 384.48Q195.35 381.69 202.64 381.69Q210.08 381.69 215.08 384.48Q220.08 387.27 222.73 392.05Q225.37 396.84 225.37 402.7Q225.37 404.99 225.08 407.13Q224.8 409.28 224.51 410.56Q227.66 410.56 229.66 410.49Q231.66 410.42 232.87 410.42Q234.09 410.42 234.66 410.42H237.09Q236.23 399.42 232.3 391.7Q228.37 383.98 221.3 379.4Q214.22 374.83 204.14 373.12Q194.07 371.4 180.92 372.4L182.49 349.96Q202.64 349.39 217.94 353.39Q233.23 357.39 242.95 367.11Q252.67 376.83 256.03 392.98Q259.39 409.13 255.81 432.86H229.23Q221.8 432.86 215.22 432.08Q208.65 431.29 203.22 429.57Q197.36 431.29 189.78 432.08Q182.2 432.86 173.77 432.86ZM202.64 411.99Q204.64 410.85 205.65 408.78Q206.65 406.71 206.65 403.85Q206.65 401.42 205.5 399.92Q204.36 398.41 202.64 398.41Q201.07 398.41 199.79 399.92Q198.5 401.42 198.5 403.85Q198.5 406.71 199.5 408.78Q200.5 410.85 202.64 411.99ZM168.77 410.42H170.2V432.86H168.77Q164.48 432.86 164.48 421.71Q164.48 410.42 168.77 410.42Z")

    static let jeemPath = SVGPath.parse("M164.48 432.86Q154.9 432.86 148.76 431.15Q142.61 429.43 138.61 425.5Q134.61 421.57 131.03 415.14L146.47 407.99Q148.04 408.85 149.97 409.35Q151.9 409.85 155.12 410.14Q158.33 410.42 163.34 410.42H168.77V432.86ZM160.91 471.31 165.77 489.03Q158.19 491.89 151.19 493.97Q144.18 496.04 136.68 497.04Q129.18 498.04 120.31 498.04Q108.74 498.04 99.02 495.25Q89.3 492.47 82.15 487.11Q75 481.75 71 474.03Q67 466.31 67 456.3Q67 446.58 70.57 437.86Q74.15 429.15 81.36 421.71Q88.58 414.28 99.59 408.21Q110.59 402.13 125.46 397.7Q122.46 396.27 119.53 395.13Q116.6 393.98 113.67 393.05Q110.74 392.13 107.95 391.63Q105.16 391.13 102.59 391.13Q98.3 391.13 94.73 392.63Q91.16 394.13 88.08 397.13Q85.01 400.13 81.72 404.56L69.14 397.56Q73.57 388.41 79.08 382.05Q84.58 375.69 91.58 372.26Q98.59 368.83 107.31 368.83Q114.17 368.83 120.53 370.9Q126.89 372.97 132.68 376.05Q138.47 379.12 143.61 382.05Q148.76 384.98 153.05 386.91Q157.33 388.84 160.76 388.55V406.99Q146.9 410.42 134.18 414.57Q121.46 418.71 111.52 424.21Q101.59 429.72 95.8 437.15Q90.01 444.58 90.01 454.44Q90.01 460.88 94.44 465.59Q98.87 470.31 107.66 472.95Q116.45 475.6 129.32 475.6Q136.18 475.6 141.61 475.03Q147.04 474.46 151.76 473.53Q156.48 472.6 160.91 471.31Z")

    static let dotPath = SVGPath.parse("M122.89 462.45 111.17 450.59 122.32 438.72 134.04 450.59Z")

    // Pen stroke of the و, used to draw it on at the start of the intro (not the final glyph
    // shape itself): [x, y, half-width] along the stroke.
    static let wawPenPath: [(CGFloat, CGFloat, CGFloat)] = [
        (313.7, 418.57, 10.01), (311.74, 418.07, 10.86), (309.72, 418.04, 11.09), (307.7, 418.18, 10.98), (305.68, 418.35, 10.86), (303.65, 418.51, 11.15), (301.63, 418.57, 11.15), (299.6, 418.57, 11.15),
        (297.58, 418.57, 11.15), (295.55, 418.54, 10.86), (293.54, 418.27, 10.92), (291.66, 417.53, 11.48), (289.82, 416.67, 11.48), (288.03, 415.71, 11.65), (286.39, 414.52, 11.78), (284.92, 413.14, 11.61),
        (283.59, 411.61, 11.55), (282.49, 409.89, 11.42), (281.73, 408.02, 11.25), (281.33, 406.03, 10.96), (281.09, 404.02, 10.86), (280.89, 402, 10.58), (281.03, 399.99, 10.58), (281.37, 397.99, 10.29),
        (281.81, 396, 10.22), (282.34, 394.04, 10.05), (282.99, 392.13, 9.93), (283.82, 390.27, 9.99), (284.83, 388.51, 9.99), (285.99, 386.87, 10.12), (287.3, 385.31, 10.01), (288.7, 383.85, 10.01),
        (290.18, 382.45, 10.23), (291.76, 381.19, 10.56), (293.51, 380.15, 10.56), (295.38, 379.36, 10.79), (297.31, 378.76, 10.98), (299.3, 378.36, 11.15), (301.31, 378.19, 11.15), (303.34, 378.29, 11.43),
        (305.33, 378.65, 11.48), (307.29, 379.19, 11.31), (309.17, 379.95, 11.08), (310.93, 380.95, 11.08), (312.56, 382.15, 10.98), (314.05, 383.52, 11.03), (315.43, 385.01, 10.81), (316.7, 386.59, 10.69),
        (317.86, 388.25, 10.68), (318.92, 389.98, 10.56), (319.88, 391.77, 10.45), (320.88, 393.54, 10.28), (322.11, 395.14, 9.93), (323.35, 396.74, 9.02), (323.61, 398.72, 9.36), (323.45, 400.73, 10.16),
        (323.51, 402.76, 10.51), (323.65, 404.79, 10.41), (323.71, 406.81, 10.46), (323.69, 408.83, 10.85), (323.52, 410.86, 10.96), (323.07, 412.84, 11.72), (322.68, 414.82, 12.29), (322.58, 416.85, 12.29),
        (322.66, 418.87, 12.29), (322.99, 420.87, 11.72), (323.44, 422.86, 10.96), (323.67, 424.86, 10.45), (323.69, 426.89, 10.06), (323.58, 428.92, 9.78), (323.27, 430.92, 9.61), (322.76, 432.88, 9.42),
        (321.99, 434.76, 9.59), (321.15, 436.61, 9.71), (320.22, 438.41, 9.82), (319.18, 440.15, 9.83), (318.03, 441.82, 10.01), (316.76, 443.4, 10.23), (315.38, 444.88, 10.41), (313.95, 446.31, 10.58),
        (312.45, 447.68, 10.81), (310.84, 448.93, 10.85), (309.11, 449.99, 11.08), (307.29, 450.86, 11.25), (305.41, 451.61, 11.31), (303.48, 452.27, 11.59), (301.55, 452.86, 11.78), (299.61, 453.47, 11.72),
        (297.61, 453.74, 11.72), (295.58, 453.73, 11.72), (293.55, 453.73, 11.72), (291.52, 453.73, 11.72), (289.5, 453.72, 11.72), (287.47, 453.64, 11.61), (285.46, 453.43, 11.43), (283.46, 453.12, 11.25),
        (281.47, 452.67, 10.98), (279.51, 452.16, 10.68), (277.56, 451.61, 10.62), (275.57, 451.23, 9.82), (273.58, 450.84, 7.93), (271.79, 449.9, 5.83), (270.25, 448.58, 3.94)
    ]

    // The clip edge (left contour of the و) that هج comes out from behind.
    static let wawLeftContour: [CGPoint] = [
        CGPoint(x: 292.68, y: 366.86), CGPoint(x: 285.05, y: 369.86), CGPoint(x: 280.31, y: 372.86), CGPoint(x: 277.58, y: 375.86), CGPoint(x: 274.88, y: 378.86), CGPoint(x: 272.52, y: 381.86), CGPoint(x: 270.73, y: 384.86), CGPoint(x: 269.38, y: 387.86), CGPoint(x: 268.2, y: 390.86), CGPoint(x: 267.21, y: 393.86),
        CGPoint(x: 266.28, y: 396.86), CGPoint(x: 265.84, y: 399.86), CGPoint(x: 265.65, y: 402.86), CGPoint(x: 265.85, y: 408.86), CGPoint(x: 266.46, y: 411.86), CGPoint(x: 267.47, y: 414.86), CGPoint(x: 269.08, y: 417.86), CGPoint(x: 271.36, y: 420.86), CGPoint(x: 274.13, y: 423.86), CGPoint(x: 278.76, y: 426.86),
        CGPoint(x: 307.44, y: 432.86), CGPoint(x: 304.99, y: 435.86), CGPoint(x: 301.18, y: 438.86), CGPoint(x: 267.08, y: 441.86), CGPoint(x: 263.36, y: 444.86), CGPoint(x: 261.74, y: 447.86), CGPoint(x: 261.18, y: 450.86), CGPoint(x: 261.51, y: 453.86), CGPoint(x: 262.83, y: 456.86), CGPoint(x: 265.77, y: 459.86)
    ]

    static let cells: [Cell] = [
        Cell(x: 305.27, y: 457.88, R: 12.01, r: 8, go: 0.0728), Cell(x: 280.97, y: 416.42, R: 13.15, r: 8.86, go: 0.2113), Cell(x: 298.84, y: 446.87, R: 12.58, r: 8, go: 0.2104), Cell(x: 271.97, y: 453.44, R: 12.58, r: 7.86, go: 0.1975), Cell(x: 326.14, y: 402.56, R: 12.72, r: 8.86, go: 0.0765),
        Cell(x: 311.27, y: 425.43, R: 12.29, r: 8.29, go: 0.1839), Cell(x: 284.4, y: 386.84, R: 13.44, r: 9.72, go: 0.1709), Cell(x: 315.85, y: 446.44, R: 12.44, r: 9.43, go: 0.1251), Cell(x: 280.54, y: 446.3, R: 12.72, r: 7.58, go: 0.3), Cell(x: 280.54, y: 401.42, R: 13.58, r: 10.01, go: 0.1982),
        Cell(x: 324.57, y: 434.72, R: 12.01, r: 8.58, go: 0.1108), Cell(x: 310.7, y: 377.4, R: 14.72, r: 9.58, go: 0.0548), Cell(x: 288.26, y: 458.73, R: 11.72, r: 8.43, go: 0.1872), Cell(x: 295.55, y: 418.28, R: 13.72, r: 10.15, go: 0.2213), Cell(x: 311.99, y: 411.28, R: 12.58, r: 8.43, go: 0.0651),
        Cell(x: 295.98, y: 377.55, R: 14.72, r: 9.86, go: 0.1763), Cell(x: 318.71, y: 389.55, R: 14.44, r: 10.01, go: 0.1593), Cell(x: 327.28, y: 418.85, R: 11.72, r: 8.86, go: 0.0291), Cell(x: 216.65, y: 405.99, R: 13.72, r: 9.72, go: 0.4531), Cell(x: 192.5, y: 355.11, R: 12.86, r: 8.29, go: 0.5912),
        Cell(x: 233.52, y: 426.43, R: 11.58, r: 8.15, go: 0.3537), Cell(x: 174.06, y: 415.85, R: 11.15, r: 7.86, go: 0.6086), Cell(x: 188.78, y: 405.28, R: 13.86, r: 9.72, go: 0.4581), Cell(x: 225.23, y: 362.54, R: 13.01, r: 8.86, go: 0.3957), Cell(x: 211.08, y: 391.27, R: 13.72, r: 9.58, go: 0.5007),
        Cell(x: 189.07, y: 423.71, R: 12.15, r: 9, go: 0.4717), Cell(x: 236.09, y: 412.85, R: 12.72, r: 8.29, go: 0.3743), Cell(x: 218.51, y: 423.57, R: 12.58, r: 9.29, go: 0.4906), Cell(x: 203.5, y: 419.71, R: 12.58, r: 9.43, go: 0.4385), Cell(x: 250.1, y: 404.85, R: 13.29, r: 9.29, go: 0.3425),
        Cell(x: 172.91, y: 427, R: 11.29, r: 7.72, go: 0.656), Cell(x: 240.52, y: 374.69, R: 13.29, r: 9, go: 0.3306), Cell(x: 243.09, y: 390.41, R: 13.44, r: 10.58, go: 0.3802), Cell(x: 225.66, y: 376.55, R: 13.29, r: 8.43, go: 0.3361), Cell(x: 249.53, y: 423.43, R: 12.15, r: 9.15, go: 0.3153),
        Cell(x: 208.65, y: 362.97, R: 13.29, r: 10.58, go: 0.5087), Cell(x: 189.92, y: 366.4, R: 12.58, r: 8.29, go: 0.4688), Cell(x: 194.21, y: 390.98, R: 13.58, r: 9.43, go: 0.5128), Cell(x: 154.76, y: 408.85, R: 14.72, r: 8.72, go: 0.7015), Cell(x: 87.44, y: 440.29, R: 12.15, r: 8, go: 0.8223),
        Cell(x: 94.87, y: 422.86, R: 13.15, r: 10.01, go: 0.8559), Cell(x: 150.33, y: 393.13, R: 12.72, r: 9.43, go: 0.7307), Cell(x: 135.89, y: 401.56, R: 12.44, r: 9.58, go: 0.6766), Cell(x: 75.86, y: 470.31, R: 13.44, r: 8.86, go: 0.9333), Cell(x: 109.31, y: 491.04, R: 12.44, r: 8.43, go: 0.7209),
        Cell(x: 107.74, y: 414.42, R: 13.01, r: 9.86, go: 0.7843), Cell(x: 90.3, y: 485.03, R: 13.01, r: 8.72, go: 0.9001), Cell(x: 111.6, y: 375.55, R: 14.15, r: 9.15, go: 0.7279), Cell(x: 160.19, y: 424.14, R: 14.58, r: 9.72, go: 0.6253), Cell(x: 83.44, y: 457.3, R: 11.01, r: 8, go: 0.9373),
        Cell(x: 155.9, y: 482.32, R: 13.01, r: 9.58, go: 0.5959), Cell(x: 80.72, y: 392.55, R: 13.86, r: 9.86, go: 0.9027), Cell(x: 142.75, y: 419.14, R: 13.58, r: 9.43, go: 0.7557), Cell(x: 141.61, y: 485.03, R: 12.86, r: 9.72, go: 0.6577), Cell(x: 132.18, y: 383.98, R: 13.86, r: 9.72, go: 0.7471),
        Cell(x: 116.88, y: 387.98, R: 13.29, r: 8.72, go: 0.6958), Cell(x: 122.03, y: 408.85, R: 12.72, r: 9.72, go: 0.737), Cell(x: 90.73, y: 471.45, R: 10.72, r: 8, go: 0.8987), Cell(x: 94.87, y: 381.41, R: 13.86, r: 10.72, go: 0.7832), Cell(x: 80.29, y: 431.15, R: 12.44, r: 8, go: 0.8896),
        Cell(x: 123.46, y: 480.74, R: 12.58, r: 8.15, go: 0.805), Cell(x: 73.29, y: 449.3, R: 13.15, r: 8.58, go: 0.8691), Cell(x: 127.75, y: 492.18, R: 12.15, r: 8, go: 0.7472), Cell(x: 105.31, y: 478.74, R: 10.86, r: 8.15, go: 0.8796)
    ]

    static let quietSky: [SkyDot] = [
        SkyDot(x: 387.8, y: 777.74, size: 0.8, opacity: 0.7), SkyDot(x: 294.16, y: 433.61, size: 0.8, opacity: 0.4), SkyDot(x: 305.82, y: 719.36, size: 0.8, opacity: 0.4), SkyDot(x: 279.26, y: 786.63, size: 0.8, opacity: 0.4), SkyDot(x: 372.89, y: 330.76, size: 1.25, opacity: 0.4), SkyDot(x: 328.18, y: 589.83, size: 0.8, opacity: 0.4),
        SkyDot(x: 286.71, y: 210.12, size: 1.25, opacity: 0.7), SkyDot(x: 357.99, y: 683.78, size: 0.8, opacity: 0.4), SkyDot(x: 301.62, y: 657.1, size: 0.8, opacity: 0.4), SkyDot(x: 316.52, y: 304.08, size: 0.8, opacity: 0.4), SkyDot(x: 380.35, y: 554.25, size: 0.8, opacity: 0.4), SkyDot(x: 365.44, y: 107.27, size: 0.8, opacity: 0.7),
        SkyDot(x: 335.63, y: 813.32, size: 1.25, opacity: 0.4), SkyDot(x: 298.36, y: 495.87, size: 1.25, opacity: 0.7), SkyDot(x: 320.72, y: 366.34, size: 0.8, opacity: 0.7), SkyDot(x: 313.27, y: 142.85, size: 0.8, opacity: 0.4), SkyDot(x: 343.08, y: 236.81, size: 0.8, opacity: 0.7), SkyDot(x: 350.54, y: 460.29, size: 0.8, opacity: 0.4),
        SkyDot(x: 212.18, y: 375.23, size: 1.25, opacity: 0.4), SkyDot(x: 91.98, y: 98.38, size: 0.8, opacity: 0.4), SkyDot(x: 249.45, y: 692.68, size: 1.25, opacity: 0.4), SkyDot(x: 185.62, y: 442.51, size: 0.8, opacity: 0.7), SkyDot(x: 155.81, y: 348.55, size: 0.8, opacity: 0.4), SkyDot(x: 256.9, y: 116.17, size: 0.8, opacity: 0.4),
        SkyDot(x: 207.98, y: 312.97, size: 0.8, opacity: 0.7), SkyDot(x: 193.07, y: 666, size: 0.8, opacity: 0.4), SkyDot(x: 241.99, y: 469.19, size: 0.8, opacity: 0.7), SkyDot(x: 219.63, y: 598.72, size: 0.8, opacity: 0.7), SkyDot(x: 215.43, y: 536.46, size: 0.8, opacity: 0.4), SkyDot(x: 264.35, y: 339.66, size: 0.8, opacity: 0.7),
        SkyDot(x: 163.26, y: 572.04, size: 1.25, opacity: 0.7), SkyDot(x: 309.07, y: 80.59, size: 0.8, opacity: 0.7), SkyDot(x: 234.54, y: 245.7, size: 0.8, opacity: 0.4), SkyDot(x: 204.73, y: 151.74, size: 0.8, opacity: 0.4), SkyDot(x: 271.8, y: 563.15, size: 0.8, opacity: 0.4), SkyDot(x: 200.53, y: 89.48, size: 1.25, opacity: 0.4),
        SkyDot(x: 148.36, y: 125.06, size: 0.8, opacity: 0.4), SkyDot(x: 178.17, y: 219.02, size: 0.8, opacity: 0.4), SkyDot(x: 129.25, y: 415.82, size: 0.8, opacity: 0.7), SkyDot(x: 111.09, y: 607.62, size: 0.8, opacity: 0.4), SkyDot(x: 20.71, y: 424.72, size: 0.8, opacity: 0.4), SkyDot(x: 126, y: 254.59, size: 1.25, opacity: 0.4),
        SkyDot(x: 99.44, y: 321.87, size: 0.8, opacity: 0.4), SkyDot(x: 32.36, y: 710.47, size: 0.8, opacity: 0.4), SkyDot(x: 118.54, y: 831.11, size: 0.8, opacity: 0.7), SkyDot(x: 77.08, y: 451.4, size: 1.25, opacity: 0.4), SkyDot(x: 62.17, y: 804.42, size: 0.8, opacity: 0.7), SkyDot(x: 39.81, y: 133.96, size: 1.25, opacity: 0.7),
        SkyDot(x: 133.45, y: 478.08, size: 0.8, opacity: 0.4), SkyDot(x: 28.16, y: 648.21, size: 1.25, opacity: 0.7), SkyDot(x: 222.89, y: 759.95, size: 0.8, opacity: 0.4), SkyDot(x: 17.45, y: 263.49, size: 0.8, opacity: 0.7), SkyDot(x: 106.89, y: 545.36, size: 0.8, opacity: 0.7), SkyDot(x: 227.09, y: 822.21, size: 0.8, opacity: 0.4),
        SkyDot(x: 121.8, y: 192.33, size: 0.8, opacity: 0.4), SkyDot(x: 69.63, y: 227.91, size: 0.8, opacity: 0.4), SkyDot(x: 47.27, y: 357.44, size: 0.8, opacity: 0.4), SkyDot(x: 84.53, y: 674.89, size: 0.8, opacity: 0.7), SkyDot(x: 13.25, y: 201.23, size: 0.8, opacity: 0.4), SkyDot(x: 24.91, y: 486.98, size: 0.8, opacity: 0.4),
        SkyDot(x: 140.9, y: 701.57, size: 0.8, opacity: 0.7), SkyDot(x: 54.72, y: 580.93, size: 0.8, opacity: 0.4), SkyDot(x: 170.71, y: 795.53, size: 0.8, opacity: 0.4), SkyDot(x: 114.34, y: 768.85, size: 1.25, opacity: 0.4)
    ]
}

// A minimal SVG path-data parser (M, L, H, V, Q, C, Z — absolute commands only, exactly what
// Appendix A uses). Used once, at first access, to build each letter's Path.
enum SVGPath {
    static func parse(_ d: String) -> Path {
        var path = Path()
        var current = CGPoint.zero
        var start = CGPoint.zero
        let scanner = Scanner(string: d)
        scanner.charactersToBeSkipped = CharacterSet(charactersIn: " ,")
        var command: Character = "M"

        func number() -> CGFloat? {
            if let v = scanner.scanDouble() { return CGFloat(v) }
            return nil
        }

        while !scanner.isAtEnd {
            if let c = scanner.scanCharacters(from: CharacterSet(charactersIn: "MLHVQCZmlhvqcz")) {
                command = c.last!
            }
            switch command {
            case "M":
                guard let x = number(), let y = number() else { continue }
                current = CGPoint(x: x, y: y); start = current
                path.move(to: current)
                command = "L" // an implicit lineto sequence may follow
            case "L":
                guard let x = number(), let y = number() else { continue }
                current = CGPoint(x: x, y: y)
                path.addLine(to: current)
            case "H":
                guard let x = number() else { continue }
                current = CGPoint(x: x, y: current.y)
                path.addLine(to: current)
            case "V":
                guard let y = number() else { continue }
                current = CGPoint(x: current.x, y: y)
                path.addLine(to: current)
            case "Q":
                guard let cx = number(), let cy = number(), let x = number(), let y = number() else { continue }
                current = CGPoint(x: x, y: y)
                path.addQuadCurve(to: current, control: CGPoint(x: cx, y: cy))
            case "C":
                guard let c1x = number(), let c1y = number(), let c2x = number(), let c2y = number(),
                      let x = number(), let y = number() else { continue }
                current = CGPoint(x: x, y: y)
                path.addCurve(to: current, control1: CGPoint(x: c1x, y: c1y), control2: CGPoint(x: c2x, y: c2y))
            case "Z", "z":
                path.closeSubpath()
                current = start
            default:
                break
            }
        }
        return path
    }
}
