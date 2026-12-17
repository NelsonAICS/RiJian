import SwiftUI

extension Color {
    init(rgb: Int) {
        self.init(
            .sRGB, red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255, opacity: 1)
    }
    static func pair(_ light: Int, _ dark: Int) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
                return NSColor(
                    srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: 1)
            })
    }
    static let canvas = pair(0xf4f6f6, 0x22292b)
    static let paper = pair(0xffffff, 0x30383b)
    static let ink = pair(0x1b2729, 0xf5f8f8)
    static let quiet = pair(0x617076, 0xafbdbf)
    static let jade = pair(0x0b796b, 0x71d9bf)
    static let action = pair(0x117e70, 0x117565)
    static let rule = pair(0x17292e, 0xe9f4ff).opacity(0.105)
    static let thin = pair(0x182731, 0xc8fafd).opacity(0.055)
    static let mintFill = pair(0xdff2ee, 0x234942)
    static let palette = [0x447de0, 0x9a70d5, 0x20a282, 0xed9d3b, 0xed7b78, 0x5599ab, 0x849198, 0xcf76ad].map {
        Color(rgb: $0)
    }
}
extension Tag {
    var dot: Color { Color.palette[color % Color.palette.count] }
    var ink: Color {
        let colors = [0x305ea9, 0x7950ab, 0x137d66, 0x985d0c, 0xad4c4c, 0x31728a, 0x556369, 0x9b477c]
        let dark = [0xa9c8ff, 0xd8bafd, 0x94e4c7, 0xf7cf92, 0xffb0aa, 0xa3d8e8, 0xd3dde3, 0xf0b5dc]
        return .pair(colors[color % 8], dark[color % 8])
    }
}

struct Card: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View {
        content.background(Color.paper, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.rule, lineWidth: 0.7)
                    .allowsHitTesting(false)
            )
            .shadow(color: .black.opacity(0.025), radius: 1, y: 1)
    }
}
extension View {
    func card(_ radius: CGFloat = 13) -> some View { modifier(Card(radius: radius)) }
    func fillLeft() -> some View { frame(maxWidth: .infinity, alignment: .leading) }
    func bodyPadding() -> some View { padding(.horizontal, 18).padding(.vertical, 14) }
    func pointer() -> some View { modifier(Hover()) }
}
struct Hover: ViewModifier {
    @State private var over = false
    func body(content: Content) -> some View {
        content.contentShape(Rectangle())
            .background(over ? Color.thin : .clear, in: RoundedRectangle(cornerRadius: 8))
            .onHover { over = $0 }
    }
}
struct Press: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduce
    var hover = true
    func makeBody(configuration: Configuration) -> some View {
        Group {
            if hover { configuration.label.pointer() } else { configuration.label.contentShape(Rectangle()) }
        }
        .opacity(!enabled ? 0.43 : configuration.isPressed ? 0.65 : 1)
        .scaleEffect(configuration.isPressed && !reduce ? 0.98 : 1)
        .animation(reduce ? nil : .easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
struct IconButton: View {
    let symbol: String
    let label: String
    var active = false
    var color: Color = .quiet
    var action: () -> Void
    init(
        _ symbol: String, _ label: String, active: Bool = false, color: Color = .quiet,
        action: @escaping () -> Void
    ) {
        self.symbol = symbol
        self.label = label
        self.active = active
        self.color = color
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                .foregroundStyle(active ? Color.jade : color)
                .frame(width: 30, height: 30)
                .background(active ? Color.mintFill : .clear, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(Press()).help(label).accessibilityLabel(label)
    }
}
struct Action: View {
    let label: String
    var symbol: String?
    var primary = false
    var danger = false
    let action: () -> Void
    init(
        _ label: String, _ symbol: String? = nil, primary: Bool = false, danger: Bool = false,
        action: @escaping () -> Void
    ) {
        self.label = label
        self.symbol = symbol
        self.primary = primary
        self.danger = danger
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .medium)) }
                Text(label).lineLimit(1)
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, primary ? 13 : 5).frame(height: 32)
            .foregroundStyle(primary ? Color.white : (danger ? .red : .quiet))
            .background(
                primary ? (danger ? Color.red : Color.action) : .clear,
                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }.buttonStyle(Press())
    }
}
struct SubHeader<Tools: View>: View {
    @Environment(Session.self) private var app
    let title: String
    @ViewBuilder let tools: Tools
    init(_ title: String, @ViewBuilder tools: () -> Tools = { EmptyView() }) {
        self.title = title
        self.tools = tools()
    }
    var body: some View {
        ZStack {
            Text(title).font(.system(size: 15, weight: .semibold))
            HStack(spacing: 5) {
                Action("返回", "chevron.left") { app.goBack() }
                Spacer()
                tools
            }
        }.frame(height: 55).padding(.horizontal, 13)
        Rule()
    }
}
struct Rule: View {
    var body: some View { Rectangle().fill(Color.rule).frame(height: 0.75) }
}
struct Footer<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        Rule()
        HStack(spacing: 9) { content }.padding(.horizontal, 18).frame(height: 60)
    }
}
struct Segments: View {
    var labels: [String]
    var symbols: [String] = []
    let index: Int
    let onSelect: (Int) -> Void
    @Namespace private var ns
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        HStack(spacing: 2) {
            ForEach(labels.indices, id: \.self) { i in
                Button {
                    withAnimation(reduce ? nil : .snappy(duration: 0.22)) { onSelect(i) }
                } label: {
                    HStack(spacing: 5) {
                        if i < symbols.count {
                            Image(systemName: symbols[i]).font(.system(size: 13, weight: .medium))
                        }
                        Text(labels[i]).lineLimit(1)
                    }
                    .font(.system(size: 13, weight: i == index ? .semibold : .medium))
                    .frame(maxWidth: .infinity).frame(height: 27)
                    .foregroundStyle(i == index ? Color.jade : Color.quiet)
                    .background {
                        if i == index {
                            RoundedRectangle(cornerRadius: 7).fill(Color.pair(0xffffff, 0x455054))
                                .shadow(color: .black.opacity(0.12), radius: 1.4, y: 1)
                                .matchedGeometryEffect(id: "active", in: ns)
                        }
                    }
                }
                .buttonStyle(Press(hover: false))
                .accessibilityAddTraits(index == i ? .isSelected : [])
            }
        }.padding(3).background(Color.thin, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct TagChip: View {
    let tag: Tag
    var selectable = false
    var selected = true
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(tag.dot).frame(width: 6, height: 6)
            Text(tag.name).lineLimit(1)
        }
        .font(.system(size: selectable ? 12 : 11.5, weight: .medium))
        .foregroundStyle(selected ? tag.ink : Color.quiet)
        .padding(.horizontal, 8).frame(height: selectable ? 27 : 22)
        .background(selected ? tag.dot.opacity(0.115) : Color.thin, in: RoundedRectangle(cornerRadius: 7))
        .overlay(
            RoundedRectangle(cornerRadius: 7).strokeBorder(selected && selectable ? tag.dot.opacity(0.85) : .clear)
        )
        .accessibilityAddTraits(selected && selectable ? .isSelected : [])
    }
}
struct Wrap: Layout {
    var gap: CGFloat = 6
    private func arrange(_ width: CGFloat, _ views: Subviews) -> (CGSize, [CGPoint]) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var line: CGFloat = 0
        var points = [CGPoint]()
        for item in views {
            let size = item.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += line + gap
                line = 0
            }
            points.append(CGPoint(x: x, y: y))
            line = max(line, size.height)
            x += size.width + gap
        }
        return (CGSize(width: width, height: y + line), points)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? 384, subviews).0
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let points = arrange(bounds.width, subviews).1
        for (view, point) in zip(subviews, points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }
}
struct TagSelect: View {
    var addButton = true
    @Environment(Session.self) private var app
    @Binding var ids: [UUID]
    var body: some View {
        Wrap {
            ForEach(app.data.tags) { tag in
                Button {
                    if ids.contains(tag.id) { ids.removeAll { $0 == tag.id } } else { ids.append(tag.id) }
                } label: {
                    TagChip(tag: tag, selectable: true, selected: ids.contains(tag.id))
                }.buttonStyle(Press())
            }
            if addButton {
                Button {
                    app.push(.tags)
                } label: {
                    Label("自定义", systemImage: "plus").font(.system(size: 12)).foregroundStyle(Color.jade).padding(
                        .horizontal, 7
                    ).frame(height: 27)
                }.buttonStyle(Press())
            }
        }
    }
}
struct Filter: View {
    @Environment(Session.self) private var app
    @Binding var id: UUID?
    var body: some View {
        Menu {
            Button("全部标签") { id = nil }
            Divider()
            ForEach(app.data.tags) { tag in
                Button {
                    id = tag.id
                } label: {
                    Label(tag.name, systemImage: id == tag.id ? "checkmark" : "tag")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal.decrease")
                Text(id.flatMap(app.data.tag)?.name ?? "全部标签").lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium))
            }.font(.system(size: 12)).foregroundStyle(id == nil ? Color.quiet : Color.jade)
                .frame(height: 27).padding(.horizontal, 4).pointer()
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).tint(id == nil ? Color.quiet : Color.jade)
            .fixedSize().help("按标签筛选")
    }
}
struct Tick: View {
    let done: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            ZStack {
                if done {
                    Circle().fill(Color.jade)
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(
                        Color.paper)
                } else {
                    Circle().strokeBorder(Color.quiet.opacity(0.55), lineWidth: 1.3)
                }
            }.frame(width: 18, height: 18).frame(width: 28, height: 28)
        }.buttonStyle(Press(hover: false)).accessibilityLabel(done ? "取消完成" : "标为完成")
    }
}
struct Track: View {
    let progress: Int
    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(Color.thin).overlay(alignment: .leading) {
                Capsule().fill(Color(rgb: 0x29a58f)).frame(width: proxy.size.width * CGFloat(progress) / 100)
            }
        }.frame(height: 5).accessibilityLabel("进度 \(progress)%")
    }
}
struct Empty: View {
    @Environment(Session.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduced
    var title: String
    var detail: String
    var body: some View {
        VStack(spacing: 9) {
            Image(nsImage: Artwork.image(for: app.scene)).resizable().scaledToFill().frame(
                width: 108, height: 108, alignment: .leading
            )
            .clipShape(Circle()).id(app.scene).transition(.opacity)
            .animation(reduced ? nil : .easeInOut(duration: 0.32), value: app.scene)
            .accessibilityHidden(true).padding(.bottom, 6)
            Text(title).font(.system(size: 16, weight: .semibold))
            Text(detail).font(.system(size: 13)).foregroundStyle(Color.quiet)
        }.frame(maxWidth: .infinity).multilineTextAlignment(.center)
    }
}
struct Caption: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 12)).foregroundStyle(Color.quiet).lineSpacing(4).fixedSize(
            horizontal: false, vertical: true
        ).fillLeft()
    }
}

enum Artwork {
    // NSImage caches named bundle resources on demand.
    static func image(for scene: LakeScene) -> NSImage {
        NSImage(named: scene.rawValue) ?? NSImage(named: LakeScene.morning.rawValue)
            ?? NSImage(size: NSSize(width: 1, height: 1))
    }
}

extension LakeScene {
    var backdrop: Color {
        switch self {
        case .morning: return .pair(0xe6f1ee, 0x273e41)
        case .daytime: return .pair(0xe2f3fb, 0x203c4a)
        case .sunset: return .pair(0xffe9d9, 0x473137)
        case .night: return Color(rgb: 0x162e49)
        }
    }
}

struct JadeSwitch: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(reduce ? nil : .snappy(duration: 0.19)) { configuration.isOn.toggle() }
        } label: {
            HStack(spacing: 9) {
                configuration.label.font(.system(size: 13))
                Spacer(minLength: 0)
                Capsule().fill(configuration.isOn ? Color.action : Color.quiet.opacity(0.46))
                    .frame(width: 33, height: 20)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 16, height: 16).shadow(
                            color: .black.opacity(0.18), radius: 1, y: 1
                        ).padding(2)
                    }
            }.contentShape(Rectangle())
        }.buttonStyle(Press(hover: false)).accessibilityValue(configuration.isOn ? "开" : "关")
    }
}
