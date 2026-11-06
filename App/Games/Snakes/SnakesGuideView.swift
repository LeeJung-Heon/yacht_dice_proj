import SwiftUI
import GameCore

struct SnakesIntroView: View {
    let map: Snakes.MapID
    let onStart: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 20) {
                ScrollView {
                    VStack(spacing: 18) {
                        SnakesMapThumbnail(map: map).frame(height: 120).accessibilityHidden(true)
                        Text(SnakesGuide.title(map)).font(.title2.bold()).multilineTextAlignment(.center)
                            .accessibilityIdentifier("snakes.intro").accessibilityAddTraits(.isHeader)
                        Text(SnakesGuide.rule(map)).font(.body).fixedSize(horizontal: false,vertical: true)
                            .multilineTextAlignment(.center)
                    }
                }.scrollBounceBehavior(.basedOnSize)
                SnakesButton(title: "시작",id: "snakes.intro.start",prominent: true,action: onStart)
            }
            .padding(24).frame(maxWidth: 430,maxHeight: 540)
            .background(SnakesStyle.paper,in: RoundedRectangle(cornerRadius: 44))
            .padding(20)
            .accessibilityAddTraits(.isModal)
        }
    }
}

struct SnakesGuideView: View {
    let map: Snakes.MapID?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading,spacing: 20) {
                    Text(SnakesGuide.common).font(.body).fixedSize(horizontal: false,vertical: true)
                        .padding(20).frame(maxWidth: .infinity,alignment: .leading)
                        .background(SnakesStyle.well,in: RoundedRectangle(cornerRadius: 28))
                        .accessibilityIdentifier("snakes.guideSheet")
                    ForEach(map.map { [$0] } ?? Snakes.MapID.allCases,id: \.self) { item in
                        VStack(alignment: .leading,spacing: 12) {
                            SnakesMapThumbnail(map: item).frame(height: 110).accessibilityHidden(true)
                            Text(SnakesGuide.title(item)).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                            Text(SnakesGuide.rule(item)).font(.body).fixedSize(horizontal: false,vertical: true)
                            Label(SnakesGuide.upName(item),systemImage: "arrow.up.right").font(.callout.bold())
                            Label(SnakesGuide.downName(item),systemImage: "arrow.down.right").font(.callout.bold())
                        }.padding(20).frame(maxWidth: .infinity,alignment: .leading)
                            .background(.white.opacity(0.75),in: RoundedRectangle(cornerRadius: 28))
                    }
                }.padding(16)
            }
            .background(SnakesStyle.paper).foregroundStyle(SnakesStyle.ink)
            .navigationTitle("규칙").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } } }
        }.tint(SnakesStyle.green).preferredColorScheme(.light)
    }
}

/// 3D 장면을 여섯 개 띄우지 않고 맵의 구조와 재질색을 작은 그림으로 요약한다.
struct SnakesMapThumbnail: View {
    let map: Snakes.MapID

    var body: some View {
        GeometryReader { geometry in
            let palette = SnakesPalette.of(map)
            ZStack {
                Canvas { context,size in
                    let scale = min(size.width/150,size.height/90)
                    func p(_ x: CGFloat,_ y: CGFloat) -> CGPoint { CGPoint(x: size.width/2+x*scale,y: size.height/2+y*scale) }
                    func shape(_ points: [CGPoint],_ color: Color) {
                        var path = Path(); path.addLines(points); path.closeSubpath(); context.fill(path,with: .color(color))
                    }
                    shape([p(-64,7),p(0,35),p(64,7),p(64,17),p(0,45),p(-64,17)],RGB(hex: palette.base).color)
                    shape([p(-64,7),p(0,-21),p(64,7),p(0,35)],RGB(hex: palette.tiles[0]).color)
                    for i in 1..<5 {
                        var line = Path(); line.move(to: p(-64+CGFloat(i)*12.8,7-CGFloat(i)*5.6)); line.addLine(to: p(CGFloat(i)*12.8,35-CGFloat(i)*5.6))
                        context.stroke(line,with: .color(RGB(hex: palette.base).color.opacity(0.45)),lineWidth: scale)
                    }
                    var route = Path(); route.move(to: p(-30,14)); route.addCurve(to: p(22,-5),control1: p(-15,-23),control2: p(9,22))
                    context.stroke(route,with: .color(RGB(hex: palette.down).color),style: StrokeStyle(lineWidth: 5*scale,lineCap: .round))
                }
                Image(systemName: symbol).font(.system(size: min(geometry.size.height*0.44,42),weight: .semibold))
                    .foregroundStyle(RGB(hex: palette.up).color)
                    .shadow(color: .black.opacity(0.12),radius: 1,y: 2)
                    .offset(x: -geometry.size.width*0.12,y: -geometry.size.height*0.12)
            }
        }
    }

    private var symbol: String {
        switch map { case .gym: "tree.fill"; case .ice: "cablecar.fill"; case .pool: "water.waves"; case .workshop: "gearshape.2.fill"; case .moon: "moon.stars.fill" }
    }
}
