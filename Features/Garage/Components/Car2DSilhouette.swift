import SwiftUI

// Side-profile car silhouettes drawn with SwiftUI Canvas.
// clockwise: false = upper semicircle (arc goes upward) in SwiftUI's Y-down coordinate system.
struct Car2DSilhouette: View {
    let type: CarSilhouetteType
    var tint: Color = GAC.textMuted

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let wr = w * 0.078   // wheel radius
            let wy = h * 0.80    // wheel center / body bottom Y

            let frontWX: CGFloat
            let rearWX: CGFloat
            switch type {
            case .coupe: frontWX = w * 0.27; rearWX = w * 0.72
            case .sedan: frontWX = w * 0.27; rearWX = w * 0.74
            case .suv:   frontWX = w * 0.27; rearWX = w * 0.73
            }

            // Wheels drawn first — body fill will cover their upper halves,
            // but arch cutouts in the body reveal them in the wheel wells.
            var wheels = Path()
            for cx in [frontWX, rearWX] {
                wheels.addEllipse(in: CGRect(
                    x: cx - wr, y: wy - wr, width: wr * 2, height: wr * 2
                ))
            }
            ctx.fill(wheels, with: .color(tint.opacity(0.5)))

            // Body shape with wheel arch cutouts
            let body: Path
            switch type {
            case .coupe: body = coupePath(w: w, h: h, wy: wy, wr: wr, fwx: frontWX, rwx: rearWX)
            case .sedan: body = sedanPath(w: w, h: h, wy: wy, wr: wr, fwx: frontWX, rwx: rearWX)
            case .suv:   body = suvPath(w: w, h: h, wy: wy, wr: wr, fwx: frontWX, rwx: rearWX)
            }
            ctx.fill(body, with: .color(tint))
        }
        .aspectRatio(2.2, contentMode: .fit)
    }
}

// MARK: - Path builders

private func coupePath(w: CGFloat, h: CGFloat, wy: CGFloat, wr: CGFloat,
                       fwx: CGFloat, rwx: CGFloat) -> Path {
    var p = Path()
    p.move(to: .init(x: w*0.09, y: wy))
    // Front face curve up
    p.addCurve(
        to:       .init(x: w*0.16, y: h*0.53),
        control1: .init(x: w*0.06, y: wy),
        control2: .init(x: w*0.09, y: h*0.59)
    )
    // Hood
    p.addLine(to: .init(x: w*0.28, y: h*0.44))
    // A-pillar up to roof
    p.addCurve(
        to:       .init(x: w*0.38, y: h*0.22),
        control1: .init(x: w*0.30, y: h*0.43),
        control2: .init(x: w*0.33, y: h*0.22)
    )
    // Flat roofline
    p.addLine(to: .init(x: w*0.67, y: h*0.22))
    // Fastback C-pillar
    p.addCurve(
        to:       .init(x: w*0.85, y: h*0.53),
        control1: .init(x: w*0.76, y: h*0.22),
        control2: .init(x: w*0.86, y: h*0.38)
    )
    // Rear bumper down
    p.addCurve(
        to:       .init(x: w*0.91, y: wy),
        control1: .init(x: w*0.85, y: h*0.59),
        control2: .init(x: w*0.92, y: h*0.71)
    )
    // Bottom: rear bumper → rear arch → between → front arch → front bumper
    p.addLine(to: .init(x: rwx + wr, y: wy))
    p.addArc(center: .init(x: rwx, y: wy), radius: wr,
             startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
    p.addLine(to: .init(x: fwx + wr, y: wy))
    p.addArc(center: .init(x: fwx, y: wy), radius: wr,
             startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
    p.addLine(to: .init(x: w*0.09, y: wy))
    p.closeSubpath()
    return p
}

private func sedanPath(w: CGFloat, h: CGFloat, wy: CGFloat, wr: CGFloat,
                       fwx: CGFloat, rwx: CGFloat) -> Path {
    var p = Path()
    p.move(to: .init(x: w*0.07, y: wy))
    // Front face (more upright)
    p.addCurve(
        to:       .init(x: w*0.13, y: h*0.49),
        control1: .init(x: w*0.04, y: wy),
        control2: .init(x: w*0.07, y: h*0.56)
    )
    // Longer, flatter hood
    p.addLine(to: .init(x: w*0.30, y: h*0.40))
    // A-pillar (upright)
    p.addLine(to: .init(x: w*0.36, y: h*0.24))
    // Flat roofline
    p.addLine(to: .init(x: w*0.66, y: h*0.24))
    // C-pillar (3-box drop)
    p.addLine(to: .init(x: w*0.73, y: h*0.37))
    // Trunk lid
    p.addLine(to: .init(x: w*0.84, y: h*0.39))
    // Rear face
    p.addCurve(
        to:       .init(x: w*0.92, y: wy),
        control1: .init(x: w*0.90, y: h*0.39),
        control2: .init(x: w*0.93, y: h*0.61)
    )
    p.addLine(to: .init(x: rwx + wr, y: wy))
    p.addArc(center: .init(x: rwx, y: wy), radius: wr,
             startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
    p.addLine(to: .init(x: fwx + wr, y: wy))
    p.addArc(center: .init(x: fwx, y: wy), radius: wr,
             startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
    p.addLine(to: .init(x: w*0.07, y: wy))
    p.closeSubpath()
    return p
}

private func suvPath(w: CGFloat, h: CGFloat, wy: CGFloat, wr: CGFloat,
                     fwx: CGFloat, rwx: CGFloat) -> Path {
    var p = Path()
    p.move(to: .init(x: w*0.06, y: wy))
    // Upright front face
    p.addLine(to: .init(x: w*0.06, y: h*0.42))
    // Short angled hood
    p.addLine(to: .init(x: w*0.19, y: h*0.31))
    // Near-vertical A-pillar
    p.addLine(to: .init(x: w*0.24, y: h*0.18))
    // High flat roofline
    p.addLine(to: .init(x: w*0.76, y: h*0.18))
    // Near-vertical C-pillar
    p.addLine(to: .init(x: w*0.82, y: h*0.31))
    // Rear face
    p.addLine(to: .init(x: w*0.93, y: h*0.38))
    p.addLine(to: .init(x: w*0.93, y: wy))
    p.addLine(to: .init(x: rwx + wr, y: wy))
    p.addArc(center: .init(x: rwx, y: wy), radius: wr,
             startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
    p.addLine(to: .init(x: fwx + wr, y: wy))
    p.addArc(center: .init(x: fwx, y: wy), radius: wr,
             startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
    p.addLine(to: .init(x: w*0.06, y: wy))
    p.closeSubpath()
    return p
}

#Preview {
    VStack(spacing: 24) {
        Car2DSilhouette(type: .coupe, tint: GAC.blue)
            .frame(width: 200, height: 90)
        Car2DSilhouette(type: .sedan, tint: GAC.textMuted)
            .frame(width: 200, height: 90)
        Car2DSilhouette(type: .suv, tint: GAC.amber)
            .frame(width: 200, height: 90)
    }
    .padding(24)
    .background(GAC.bg)
}
