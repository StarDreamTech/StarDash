import SwiftUI

// The same colors identify a metric in both island sizes.
enum MetricPalette {
    static let cpu = Color(red: 0.36, green: 0.77, blue: 1)
    static let memory = Color(red: 0.66, green: 0.56, blue: 1)
    static let disk = Color(red: 1, green: 0.72, blue: 0.36)
    static let download = Color(red: 0.25, green: 0.86, blue: 0.7)
    static let upload = Color(red: 0.62, green: 0.64, blue: 1)
}

struct UsageBar: View {
    let fraction: Double?
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { bounds in
            Capsule().fill(Color.primary.opacity(0.13))
                .overlay(alignment: .leading) {
                    if let fraction {
                        Capsule().fill(color)
                            .frame(width: bounds.size.width * min(max(fraction, 0), 1))
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: fraction)
                    }
                }
        }
        .accessibilityHidden(true)
    }
}

struct IslandReadings: View {
    @ObservedObject var model: AppModel
    private var metrics: MetricsSnapshot { model.snapshot }

    var body: some View {
        GeometryReader { proxy in
            let hasGauges = model.showCPU || model.showStorage
            let showPercent = !model.showNetwork || proxy.size.width >= 162
            let chartWidth: CGFloat = !hasGauges ? 60 : (proxy.size.width >= 180 ? 20 : 0)
            HStack(spacing: 10) {
                if hasGauges {
                    VStack(spacing: 4) {
                        if model.showCPU {
                            gauge("cpu", "CPU", metrics.cpuPercent.map { $0 / 100 }, MetricPalette.cpu, showPercent)
                        }
                        if model.showStorage {
                            gauge("internaldrive.fill", "磁盘", metrics.storage?.fraction, MetricPalette.disk, showPercent)
                        }
                    }
                    .frame(maxWidth: .infinity)
                } else if !model.showNetwork {
                    Image(nsImage: .starDashMark)
                    Text("星盘")
                }
                if model.showNetwork {
                    VStack(spacing: 4) {
                        speed(download: true, chartWidth: chartWidth)
                        speed(download: false, chartWidth: chartWidth)
                    }
                    .frame(width: chartWidth > 0 ? chartWidth + 68 : 65)
                }
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
        .help("CPU 与启动磁盘已用比例 · ↓ 下载  ↑ 上传")
    }

    private func gauge(_ icon: String, _ title: String, _ fraction: Double?, _ color: Color, _ showPercent: Bool) -> some View {
        let text = fraction.map { String(format: "%.0f%%", $0 * 100) } ?? "—"
        return HStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 13)
            UsageBar(fraction: fraction, color: color).frame(height: 4)
            if showPercent { Text(text).minimumScaleFactor(0.85).frame(width: 29, alignment: .trailing) }
        }
        .frame(height: 13)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(text)")
    }

    private func speed(download: Bool, chartWidth: CGFloat) -> some View {
        let icon = download ? "arrow.down" : "arrow.up"
        let title = download ? "下载" : "上传"
        let color = download ? MetricPalette.download : MetricPalette.upload
        let value = download ? metrics.network?.download : metrics.network?.upload
        let text = value.map { MetricText.rate($0, compact: true) } ?? "—"
        return HStack(spacing: 3) {
            Image(systemName: icon).fontWeight(.bold).foregroundStyle(color)
            if chartWidth > 0 {
                Sparkline(history: model.networkHistory, download: download, color: color, miniature: true)
                    .frame(width: chartWidth, height: 11)
            }
            Text(text).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: 13)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(text)")
    }
}

struct BatteryStatus: View {
    let reading: BatteryReading

    var body: some View {
        HStack(spacing: 6) {
            Text(reading.state).foregroundStyle(.secondary)
            if let value = reading.percentage {
                Text("\(value)%").fontWeight(.semibold).monospacedDigit()
                HStack(spacing: 1) {
                    RoundedRectangle(cornerRadius: 3).strokeBorder(.secondary, lineWidth: 1)
                        .frame(width: 23, height: 12)
                        .overlay(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(value <= 20 ? Color.orange : .green)
                                .frame(width: 19 * CGFloat(value) / 100, height: 8)
                                .padding(.leading, 2)
                        }
                    Capsule().fill(.secondary).frame(width: 1.5, height: 5)
                }
            }
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("电池 \(reading.percentage.map { "\($0)%" } ?? "") \(reading.state)")
    }
}

struct DashboardMetrics: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    private var metrics: MetricsSnapshot { model.snapshot }
    private var hasUsage: Bool { model.showCPU || model.showMemory || model.showStorage }
    private var dark: Bool { scheme == .dark }

    var body: some View {
        if hasUsage || model.showNetwork {
            VStack(spacing: model.compact ? 10 : 15) {
                if hasUsage {
                    HStack(spacing: 22) {
                        if model.showCPU && !model.compact {
                            CPUDial(percent: metrics.cpuPercent, error: metrics.errors["cpu"])
                        }
                        if model.showStorage || model.showMemory || (model.compact && model.showCPU) {
                            VStack(spacing: model.compact ? 8 : 15) {
                                if model.showCPU && model.compact {
                                    meter("CPU", "cpu", metrics.cpuPercent.map { $0 / 100 }, dark ? MetricPalette.cpu : .blue,
                                          "", metrics.errors["cpu"])
                                }
                                if model.showMemory {
                                    meter("内存", "memorychip", metrics.memory?.fraction, dark ? MetricPalette.memory : .purple,
                                          metrics.memory.map { "\(MetricText.bytes($0.used)) / \(MetricText.bytes($0.total))" },
                                          metrics.errors["memory"])
                                }
                                if model.showStorage {
                                    meter("存储", "internaldrive", metrics.storage?.fraction, dark ? MetricPalette.disk : .orange,
                                          metrics.storage.map { "可用 \(MetricText.storage($0.available)) · 共 \(MetricText.storage($0.total))" },
                                          metrics.errors["storage"])
                                }
                            }
                        }
                    }
                }
                if model.showNetwork {
                    if hasUsage { Divider() }
                    HStack(spacing: 15) {
                        NetworkColumn(download: true, snapshot: metrics, history: model.networkHistory, compact: model.compact)
                        Divider().frame(height: model.compact ? 16 : 58)
                        NetworkColumn(download: false, snapshot: metrics, history: model.networkHistory, compact: model.compact)
                    }
                }
            }
            .padding(model.compact ? 12 : 16)
            .frame(maxWidth: .infinity)
            .background(Color.primary.opacity(dark ? 0.055 : 0.035), in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.primary.opacity(0.07)))
        } else if !model.showBattery || metrics.battery.present == false {
            Text("在“显示项目”中选择要查看的状态").font(.callout).foregroundStyle(.secondary)
        }
    }

    private func meter(_ title: String, _ icon: String, _ fraction: Double?, _ color: Color,
                       _ detail: String?, _ error: String?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(color).frame(width: 16)
                Text(title).fontWeight(.medium)
                if model.compact {
                    UsageBar(fraction: fraction, color: color).frame(height: 5).padding(.horizontal, 5)
                } else { Spacer() }
                Text(fraction.map { String(format: "%.0f%%", $0 * 100) } ?? "—")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit().frame(width: 40, alignment: .trailing)
            }
            if !model.compact {
                UsageBar(fraction: fraction, color: color).frame(height: 5)
                Text(detail ?? (error == nil ? "采集中" : "不可用"))
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
        }
        .font(.system(size: 12))
        .accessibilityElement(children: .combine)
        .help(error ?? "\(title)已用比例  \(detail ?? "")")
    }
}

private struct CPUDial: View {
    let percent: Double?
    let error: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let amount = min(max((percent ?? 0) / 100, 0), 1)
        ZStack {
            Circle().trim(from: 0, to: 0.76)
                .stroke(.primary.opacity(0.12), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(133.2))
            if amount > 0 {
                Circle().trim(from: 0, to: 0.76 * amount)
                    .stroke(AngularGradient(colors: [MetricPalette.cpu, .blue, MetricPalette.memory],
                                            center: .center, startAngle: .zero, endAngle: .degrees(274)),
                            style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(133.2))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: amount)
            }
            VStack(spacing: 2) {
                Text(percent.map { String(format: "%.0f%%", $0) } ?? "—")
                    .font(.system(size: 25, weight: .semibold, design: .rounded)).monospacedDigit()
                Text("CPU").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            }
            Image(systemName: "cpu").font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary).offset(y: 43)
        }
        .frame(width: 106, height: 106)
        .accessibilityElement(children: .combine)
        .help(error ?? percent.map { String(format: "CPU 使用率 %.1f%%", $0) } ?? "采集中")
    }
}

private struct NetworkColumn: View {
    let download: Bool
    let snapshot: MetricsSnapshot
    let history: NetworkHistory
    let compact: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let color = scheme == .dark ? (download ? MetricPalette.download : MetricPalette.upload)
                                    : (download ? Color(red: 0, green: 0.52, blue: 0.41) : .indigo)
        let rate = download ? snapshot.network?.download : snapshot.network?.upload
        let title = download ? "下载" : "上传"
        let text = rate.map { MetricText.rate($0) } ?? (snapshot.errors["network"] == nil ? "采集中" : "不可用")
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: download ? "arrow.down" : "arrow.up").fontWeight(.bold)
                Text(title)
                if compact { Spacer(minLength: 2); Text(text).foregroundStyle(.primary).monospacedDigit() }
            }
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
            if !compact {
                Text(text).font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit()
                Sparkline(history: history, download: download, color: color).frame(height: 27)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .help(snapshot.errors["network"] ?? "\(title)速率 · 最近 60 秒，按本方向峰值缩放")
    }
}

private struct Sparkline: View {
    let history: NetworkHistory
    let download: Bool
    let color: Color
    var miniature = false

    var body: some View {
        Canvas { context, size in
            let radius: CGFloat = miniature ? 1 : 2
            let floor = size.height - radius
            for y in miniature ? [] : [floor / 2, floor] {
                var rule = Path()
                rule.move(to: CGPoint(x: 0, y: y))
                rule.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(rule, with: .color(.secondary.opacity(0.23)), style: StrokeStyle(lineWidth: 0.6, dash: [2, 3]))
            }
            guard let end = history.points.last?.date else { return }
            let window = miniature ? 20 : NetworkHistory.window
            let samples = history.points.filter { end.timeIntervalSince($0.date) <= window }
            let rates = samples.map { download ? $0.rate.download : $0.rate.upload }
            let peak = max(rates.max() ?? 0, 1)
            let points = zip(samples, rates).map { point, value in
                CGPoint(x: radius + (size.width - radius * 2) * (1 - end.timeIntervalSince(point.date) / window),
                        y: floor - (floor - radius) * value / peak)
            }
            guard let start = points.first, let last = points.last else { return }
            var line = Path()
            line.addLines(points)
            var fill = line
            fill.addLine(to: CGPoint(x: last.x, y: floor))
            fill.addLine(to: CGPoint(x: start.x, y: floor))
            fill.closeSubpath()
            context.fill(fill, with: .linearGradient(Gradient(colors: [color.opacity(0.36), color.opacity(0.02)]),
                                                    startPoint: .zero, endPoint: CGPoint(x: 0, y: floor)))
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: miniature ? 1.1 : 1.6, lineCap: .round, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: last.x - radius, y: last.y - radius, width: radius * 2, height: radius * 2)), with: .color(color))
        }
        .accessibilityHidden(true)
    }
}
