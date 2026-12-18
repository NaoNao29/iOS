import SwiftUI

// MARK: - Helpers

private struct DayTarget: Identifiable {
    var id: Date { date }
    let date: Date
}

private func hoursColor(_ hours: Double) -> Color {
    switch hours {
    case 3: return .green
    case 8: return .orange
    case 11: return .red
    default: return .blue
    }
}

private func hoursLabel(_ hours: Double) -> String {
    switch hours {
    case 3: return "轻轻松松"
    case 8: return "干满一天"
    case 11: return "牛马拉满"
    default: return "自定义"
    }
}

// 两个小窗里的键盘焦点：自定义输入框 / 备注框
private enum SheetFocus: Hashable {
    case custom, note
}

// 两个小窗共用的自定义时长编辑器：中间大数字直接输，
// 两边 − / + 每次 0.5 小时，数字本身没有框没有横线
private struct CustomHoursEditor: View {
    @Binding var hours: Double
    @Binding var text: String
    var focus: FocusState<SheetFocus?>.Binding

    private func format(_ h: Double) -> String {
        h.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(h))" : "\(h)"
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: {
                hours = max(0.5, hours - 0.5)
                text = format(hours)
            }) {
                Image(systemName: "minus")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.pressSpring)
            Spacer()
            VStack(spacing: 2) {
                TextField("3", text: $text)
                    .font(.system(size: 30, weight: .bold))
                    .multilineTextAlignment(.center)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .focused(focus, equals: .custom)
                    .onChange(of: text) { _, newValue in
                        if let v = Double(newValue), v > 0 {
                            hours = min(16, max(0.5, v))
                        }
                    }
                Text("小时")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button(action: {
                hours = min(16, hours + 0.5)
                text = format(hours)
            }) {
                Image(systemName: "plus")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.pressSpring)
        }
        .onChange(of: hours) { _, newValue in
            text = format(newValue)
        }
    }
}

// MARK: - Liquid Glass (iOS 26/27), older iOS falls back to frosted material

extension View {
    @ViewBuilder func liquidGlass(cornerRadius: CGFloat = 24) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
        }
    }

    @ViewBuilder func liquidGlassCapsule() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: Capsule())
        } else {
            self.background(.ultraThinMaterial, in: Capsule())
        }
    }

    @ViewBuilder func liquidGlassTint(_ color: Color, cornerRadius: CGFloat = 18) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.tint(color.opacity(0.3)), in: RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            self.background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: cornerRadius))
        }
    }
}

// MARK: - 点按回弹（iOS 27 风格）
//
// 之前全是 .plain，按下去一点反应都没有，看着生硬；
// 现在这个样式按下去缩一点、暗一点，松开弹回来，整个 App 的按钮都用它
struct PressSpringButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressSpringButtonStyle {
    static var pressSpring: PressSpringButtonStyle { PressSpringButtonStyle() }
}

struct ContentView: View {
    @EnvironmentObject private var store: OvertimeStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var viewedMonth: Date = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
    @State private var daySheet: DayTarget? = nil
    @State private var showBatchSheet: Bool = false
    @State private var batchMode: Bool = false
    @State private var batchSelected: Set<Date> = []
    @State private var toastText: String? = nil
    @State private var savedTrigger: Int = 0
    @State private var showClearTodayConfirm: Bool = false
    @State private var showClearMonthConfirm: Bool = false
    @State private var selectedTab: Int = 0
    @Environment(\.scenePhase) private var scenePhase
    @State private var exemptionText: String = "0"
    @State private var monthDirection: Int = 1 // 切月时日历往哪边滑：1 下个月（从右边进），-1 上个月（从左边进）
    @FocusState private var exemptionFocused: Bool

    // 3 -> "3"，3.5 -> "3.5"
    private func formatNumber(_ hours: Double) -> String {
        hours.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(hours))" : "\(hours)"
    }

    private let calendar = Calendar.current
    private let quickHours: [Double] = [3, 8, 11]

    private var monthRecords: [OvertimeRecord] {
        store.records(forMonthContaining: viewedMonth)
    }
    private var monthTotal: Double {
        store.totalHours(forMonthContaining: viewedMonth)
    }
    private var isCurrentMonth: Bool {
        calendar.isDate(viewedMonth, equalTo: Date(), toGranularity: .month)
    }

    private var monthFormatter: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"
        return f
    }
    private var dayFormatter: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f
    }
    private var weekdayFormatter: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEEE"
        return f
    }
    private var todayText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f.string(from: Date())
    }

    // 液态玻璃要有东西可折射：底层放柔和渐变 + 色块，玻璃卡片浮在上面
    // 注意：v4 把这层放在 TabView 外面，被 TabView 自带的不透明底色盖住了，
    // 背景就变成死灰色、玻璃也没东西可折。所以每页里面各放一份背景。
    // 深色模式另外给一套深色渐变：浅色那套在深色下太亮，白字都糊在上面了。
    private var backgroundLayers: some View {
        ZStack {
            if colorScheme == .dark {
                LinearGradient(colors: [Color(red: 0.04, green: 0.13, blue: 0.10), Color(red: 0.04, green: 0.09, blue: 0.17), Color(red: 0.09, green: 0.06, blue: 0.15)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
                Circle()
                    .fill(Color.green.opacity(0.32))
                    .frame(width: 260, height: 260)
                    .blur(radius: 60)
                    .offset(x: -120, y: -260)
                Circle()
                    .fill(Color.blue.opacity(0.28))
                    .frame(width: 240, height: 240)
                    .blur(radius: 60)
                    .offset(x: 140, y: 80)
            } else {
                LinearGradient(colors: [Color(red: 0.88, green: 0.96, blue: 0.90), Color(red: 0.88, green: 0.94, blue: 1.0), Color(red: 0.95, green: 0.90, blue: 0.96)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
                Circle()
                    .fill(Color.green.opacity(0.28))
                    .frame(width: 260, height: 260)
                    .blur(radius: 60)
                    .offset(x: -120, y: -260)
                Circle()
                    .fill(Color.blue.opacity(0.25))
                    .frame(width: 240, height: 240)
                    .blur(radius: 60)
                    .offset(x: 140, y: 80)
            }
        }
    }

    var body: some View {
        ZStack {
            backgroundLayers

            TabView(selection: $selectedTab) {
                // 首页：只放记加班用的东西，内容刚好一屏，不用上下滑
                ZStack {
                    backgroundLayers
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 12) {
                            header
                            heroCard
                            monthSwitcher
                            if batchMode { batchToolbar }
                            calendarCard
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 12)
                    }
                    .scrollContentBackground(.hidden)
                }
                .tabItem {
                    Label("首页", systemImage: "house.fill")
                }
                .tag(0)

                // 明细页：本月明细、复制汇总、清零本月、累计总时长
                ZStack {
                    backgroundLayers
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 14) {
                            detailCard
                            copyButton
                            if !monthRecords.isEmpty {
                                Button("清零本月（\(monthFormatter.string(from: viewedMonth))）") {
                                    showClearMonthConfirm = true
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .buttonStyle(.pressSpring)
                            }
                            Text("累计总加班：\(OvertimeStore.formatHours(store.totalHoursAllTime()))")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                                .padding(.bottom, 24)
                                .contentTransition(.numericText())
                                .animation(.spring(response: 0.4, dampingFraction: 0.85), value: store.totalHoursAllTime())
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                    }
                    .scrollContentBackground(.hidden)
                }
                .tabItem {
                    Label("明细", systemImage: "list.bullet")
                }
                .tag(1)

                // 第三页：账号 / 备忘录
                ZStack {
                    backgroundLayers
                    VaultView()
                }
                .tabItem {
                    Label("备忘", systemImage: "note.text")
                }
                .tag(2)

                // 第四页：照片（扩大模糊底 + 本体阴影 + 参数）
                ZStack {
                    backgroundLayers
                    PhotoView()
                }
                .tabItem {
                    Label("照片", systemImage: "photo.on.rectangle")
                }
                .tag(3)

                // 第五页：剪贴板（打开 App 自动识别复制的文本/图片）
                ZStack {
                    backgroundLayers
                    ClipboardView()
                }
                .tabItem {
                    Label {
                        Text("剪贴板")
                    } icon: {
                        Image(systemName: "doc.on.clipboard")
                            .imageScale(.small)
                    }
                }
                .tag(4)
            }
            .onAppear { ClipboardStore.shared.capture() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { ClipboardStore.shared.capture() }
            }
            .background(Color.clear)
            .sensoryFeedback(.success, trigger: savedTrigger)

            if let toast = toastText {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(Color.black.opacity(0.85))
                        .cornerRadius(24)
                        .padding(.bottom, 28)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: toastText)
            }
        }
        .sheet(item: $daySheet) { target in
            DaySheetView(date: target.date) {
                daySheet = nil
            } onSaved: { text in
                showToast(text)
                savedTrigger += 1
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showBatchSheet) {
            BatchSheetView(dates: batchSelected.sorted()) {
                showBatchSheet = false
            } onSaved: { text in
                batchSelected.removeAll()
                batchMode = false
                showToast(text)
                savedTrigger += 1
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .safeAreaInset(edge: .bottom) {
            if batchMode && !batchSelected.isEmpty {
                HStack(spacing: 12) {
                    Text("已选 \(batchSelected.count) 天")
                        .font(.headline)
                    Spacer()
                    Button("取消") {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            batchSelected.removeAll()
                            batchMode = false
                        }
                    }
                    .buttonStyle(.bordered)
                    Button("去记录") {
                        showBatchSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .liquidGlass(cornerRadius: 20)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .alert("清零今天？", isPresented: $showClearTodayConfirm) {
            Button("清零", role: .destructive) {
                store.remove(for: Date())
                showToast("今天已清零")
                savedTrigger += 1
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("今天的加班记录会被删掉，可以重新记。")
        }
        .alert("清零本月？", isPresented: $showClearMonthConfirm) {
            Button("全部清零", role: .destructive) {
                store.removeAll(forMonthContaining: viewedMonth)
                batchSelected.removeAll()
                batchMode = false
                showToast("\(monthFormatter.string(from: viewedMonth))已清零")
                savedTrigger += 1
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("这个月所有的加班记录都会被删掉，删了就找不回来了。")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("今天 \(todayText)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Text("🐮 牛马日记")
                    .font(.system(size: 30, weight: .bold))
            }
            Spacer()
            Button(action: {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    batchMode.toggle()
                    if !batchMode { batchSelected.removeAll() }
                }
            }) {
                Group {
                    if batchMode {
                        Text("完成")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .foregroundColor(.white)
                            .liquidGlassTint(.blue, cornerRadius: 20)
                    } else {
                        Text("批量")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .foregroundColor(.primary)
                            .liquidGlassCapsule()
                    }
                }
            }
            .buttonStyle(.pressSpring)
        }
    }

    // MARK: - Hero

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("\(monthFormatter.string(from: viewedMonth))总加班")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                // 豁免时长放这行：数字就是一行白字，点它直接改，
                // 没有框没有横线，宽度跟着数字走，不限 99
                HStack(spacing: 3) {
                    Text("豁免时长")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white.opacity(0.85))
                    TextField("0", text: $exemptionText)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)
                        .keyboardType(.decimalPad)
                        .textFieldStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                        .multilineTextAlignment(.center)
                        .focused($exemptionFocused)
                        .onChange(of: exemptionText) { _, newValue in
                            if let v = Double(newValue) {
                                store.setExemptionHours(max(0, v), forMonthContaining: viewedMonth)
                            }
                        }
                    Text("小时")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white.opacity(0.85))
                }
                if exemptionFocused {
                    Button("完成") { exemptionFocused = false }
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.25))
                        .foregroundColor(.white)
                        .cornerRadius(12)
                        .buttonStyle(.pressSpring)
                }
                if store.record(for: Date()) != nil {
                    Button(action: { showClearTodayConfirm = true }) {
                        Text("清零今天")
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .foregroundColor(.white)
                            .liquidGlass(cornerRadius: 16)
                    }
                    .buttonStyle(.pressSpring)
                }
                Button(action: { daySheet = DayTarget(date: Date()) }) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                        Text("记今天")
                    }
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .foregroundColor(.white)
                    .liquidGlassTint(.green, cornerRadius: 16)
                }
                .buttonStyle(.pressSpring)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(OvertimeStore.formatHours(monthTotal))
                    .font(.system(size: 46, weight: .bold))
                    .foregroundColor(.white)
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.4, dampingFraction: 0.85), value: monthTotal)
                Text("共 \(monthRecords.count) 天")
                    .font(.headline)
                    .foregroundColor(.white.opacity(0.9))
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.4, dampingFraction: 0.85), value: monthRecords.count)
            }
            if monthRecords.isEmpty {
                Text("这个月还没开工，点下面日历任意一天开始记。")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.85))
            } else {
                Text("平均每天 \(String(format: "%.1f", monthTotal / Double(monthRecords.count))) 小时")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.85))
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.4, dampingFraction: 0.85), value: monthTotal)
            }
            HStack(spacing: 8) {
                ForEach(quickHours, id: \.self) { h in
                    let c = store.count(ofHours: h, forMonthContaining: viewedMonth)
                    Text("\(Int(h))h × \(c)天")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.22))
                        .cornerRadius(12)
                        .contentTransition(.numericText())
                        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: c)
                }
            }
        }
        .onAppear {
            exemptionText = formatNumber(store.exemptionHours(forMonthContaining: viewedMonth))
        }
        .onChange(of: viewedMonth) { _, newValue in
            exemptionText = formatNumber(store.exemptionHours(forMonthContaining: newValue))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color(red: 0.16, green: 0.62, blue: 0.35), Color(red: 0.10, green: 0.45, blue: 0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .cornerRadius(24)
        .shadow(color: Color.green.opacity(0.25), radius: 12, x: 0, y: 6)
    }

    // MARK: - Month switcher

    private var monthSwitcher: some View {
        HStack {
            Button(action: { shiftMonth(by: -1) }) {
                Image(systemName: "chevron.left")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.pressSpring)
            Spacer()
            Text(monthFormatter.string(from: viewedMonth))
                .font(.title3.weight(.bold))
            if !isCurrentMonth {
                Button("本月") {
                    monthDirection = viewedMonth < store.monthStart(containing: Date()) ? 1 : -1
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        viewedMonth = store.monthStart(containing: Date())
                        batchSelected.removeAll()
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.blue)
            }
            Spacer()
            Button(action: { shiftMonth(by: 1) }) {
                Image(systemName: "chevron.right")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.pressSpring)
        }
    }

    private func shiftMonth(by value: Int) {
        if let next = calendar.date(byAdding: .month, value: value, to: viewedMonth) {
            monthDirection = value
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                viewedMonth = next
                batchSelected.removeAll()
            }
        }
    }

    // MARK: - Batch toolbar

    private var batchToolbar: some View {
        VStack(spacing: 10) {
            Text("批量模式：点日历选多天，再统一记一个时长；「全选本月」直接给工作日记 3小时、周末记 11小时")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                Button("选工作日") { selectWeekdays() }
                Button("全选本月") { selectAllDays() }
                Button("清空本月") { showClearMonthConfirm = true }
                Button("清空") { batchSelected.removeAll() }
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.bordered)
        }
        .padding(14)
        .liquidGlass(cornerRadius: 16)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private func selectWeekdays() {
        let days = calendarDays(for: viewedMonth).compactMap { $0 }
        batchSelected = Set(days.filter { day in
            let w = calendar.component(.weekday, from: day)
            return w >= 2 && w <= 6
        })
    }

    private func selectAllDays() {
        // 全选本月：不用再选时长，直接记好——工作日 3小时，周末 11小时
        let days = calendarDays(for: viewedMonth).compactMap { $0 }
        let weekdays = days.filter { let w = calendar.component(.weekday, from: $0); return w >= 2 && w <= 6 }
        let weekends = days.filter { let w = calendar.component(.weekday, from: $0); return w == 1 || w == 7 }
        store.setHours(3, for: weekdays)
        store.setHours(11, for: weekends)
        batchSelected.removeAll()
        batchMode = false
        showToast("本月工作日已记 3小时，周末已记 11小时")
        savedTrigger += 1
    }

    // MARK: - Calendar

    private var calendarCard: some View {
        VStack(spacing: 8) {
            HStack {
                // 周一开头，周日放最后（周六右边）
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { w in
                    Text(w)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(Array(calendarDays(for: viewedMonth).enumerated()), id: \.offset) { _, day in
                    if let day = day {
                        dayCell(day)
                    } else {
                        Color.clear.frame(height: 48)
                    }
                }
            }
            // 切月：整个日历格子按方向滑进来、旧的滑出去，不再是直接换一张
            .id(viewedMonth)
            .transition(.asymmetric(
                insertion: .move(edge: monthDirection > 0 ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: monthDirection > 0 ? .leading : .trailing).combined(with: .opacity)
            ))
        }
        .padding(14)
        .liquidGlass(cornerRadius: 24)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: viewedMonth)
    }

    private func dayCell(_ day: Date) -> some View {
        let rec = store.record(for: day)
        let isToday = calendar.isDate(day, inSameDayAs: Date())
        let isBatchSelected = batchSelected.contains(store.startOfDay(day))
        let bg: Color = {
            if isBatchSelected { return Color.blue }
            // 深色下色块要更亮一点才看得清；没记的格子用半透明主色，
            // 不用 secondarySystemBackground，那个在深色下是一块死黑
            if let r = rec { return hoursColor(r.hours).opacity(colorScheme == .dark ? 0.28 : 0.16) }
            return Color.primary.opacity(0.07)
        }()
        return Button(action: {
            if batchMode {
                let d = store.startOfDay(day)
                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                    if batchSelected.contains(d) { batchSelected.remove(d) } else { batchSelected.insert(d) }
                }
            } else {
                daySheet = DayTarget(date: day)
            }
        }) {
            VStack(spacing: 1) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.system(size: 16, weight: isToday ? .bold : .semibold))
                if isBatchSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                } else if let r = rec {
                    Text("\(Int(r.hours))h")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(hoursColor(r.hours))
                } else {
                    Text(" ")
                        .font(.system(size: 11))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .foregroundColor(isBatchSelected ? .white : .primary)
            .background(bg)
            // 记上 / 清掉某天：格子底色淡入淡出地变，不再是直接跳色
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: rec?.hours)
            .cornerRadius(14)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isToday && !isBatchSelected ? Color.blue : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.pressSpring)
        .contextMenu {
            if let r = rec {
                Button("改成 3小时") { store.setHours(3, for: day, note: r.note); showToast("\(dayFormatter.string(from: day)) 已改成 3小时") }
                Button("改成 8小时") { store.setHours(8, for: day, note: r.note); showToast("\(dayFormatter.string(from: day)) 已改成 8小时") }
                Button("改成 11小时") { store.setHours(11, for: day, note: r.note); showToast("\(dayFormatter.string(from: day)) 已改成 11小时") }
                Button("清零这天", role: .destructive) { store.remove(for: day); showToast("\(dayFormatter.string(from: day)) 已清零") }
            } else {
                Button("记 3小时") { store.setHours(3, for: day); showToast("\(dayFormatter.string(from: day)) · 3小时 已记"); savedTrigger += 1 }
                Button("记 8小时") { store.setHours(8, for: day); showToast("\(dayFormatter.string(from: day)) · 8小时 已记"); savedTrigger += 1 }
                Button("记 11小时") { store.setHours(11, for: day); showToast("\(dayFormatter.string(from: day)) · 11小时 已记"); savedTrigger += 1 }
            }
        }
    }

    private func calendarDays(for month: Date) -> [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: month),
              let first = calendar.date(from: calendar.dateComponents([.year, .month], from: month)) else {
            return []
        }
        // 周一开头：周日(weekday=1)前面补 6 格，周一(weekday=2)补 0 格
        let firstWeekday = calendar.component(.weekday, from: first)
        let leadingBlanks = (firstWeekday + 5) % 7
        var days: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for d in range {
            if let date = calendar.date(byAdding: .day, value: d - 1, to: first) {
                days.append(date)
            }
        }
        return days
    }

    // MARK: - Detail

    private var detailCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("本月明细")
                .font(.headline)
                .padding(.bottom, 6)
            if monthRecords.isEmpty {
                Text("这个月还没有记录。")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(Array(monthRecords.enumerated()), id: \.element.id) { index, r in
                    Button(action: { daySheet = DayTarget(date: r.date) }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(dayFormatter.string(from: r.date))
                                    .font(.headline)
                                Text(weekdayFormatter.string(from: r.date))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if !r.note.isEmpty {
                                Text(r.note)
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Text(OvertimeStore.formatHours(r.hours))
                                .font(.headline)
                                .foregroundColor(hoursColor(r.hours))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(hoursColor(r.hours).opacity(0.14))
                                .cornerRadius(10)
                                .contentTransition(.numericText())
                        }
                        .contentShape(Rectangle())
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.pressSpring)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            store.remove(record: r)
                            showToast("\(dayFormatter.string(from: r.date)) 已清零")
                        } label: {
                            Label("清零", systemImage: "trash")
                        }
                    }
                    if index < monthRecords.count - 1 {
                        Divider()
                    }
                }
            }
        }
        .padding(16)
        .liquidGlass(cornerRadius: 24)
        // 增删一条记录：行淡入淡出，不再是直接出现 / 消失
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: monthRecords.count)
    }

    private var copyButton: some View {
        Button(action: {
            UIPasteboard.general.string = store.monthSummaryText(forMonthContaining: viewedMonth)
            showToast("本月汇总已复制")
        }) {
            Text("复制本月汇总")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .liquidGlass(cornerRadius: 16)
        }
        .buttonStyle(.pressSpring)
    }

    private func showToast(_ text: String) {
        withAnimation { toastText = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toastText == text {
                withAnimation { toastText = nil }
            }
        }
    }
}

// MARK: - Day sheet: tap a day, pick hours, it saves at once

private struct DaySheetView: View {
    @EnvironmentObject private var store: OvertimeStore
    let date: Date
    let onClose: () -> Void
    let onSaved: (String) -> Void

    @State private var customHours: Double = 3
    @State private var customText: String = "3"
    @State private var note: String = ""
    @FocusState private var focusedField: SheetFocus?

    private let calendar = Calendar.current

    private var record: OvertimeRecord? { store.record(for: date) }

    // 3 -> "3"，3.5 -> "3.5"，输入框里看着干净
    private func formatCustom(_ hours: Double) -> String {
        hours.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(hours))" : "\(hours)"
    }
    private var title: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f.string(from: date)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                // 内容收紧一点，整个小窗刚好塞进半屏高度，底部「清零当天」
                // 不用再往下翻就能完整看到
                VStack(alignment: .leading, spacing: 12) {
                    Text(record == nil ? "这天还没记，选一个时长就记上了" : "已记 \(OvertimeStore.formatHours(record!.hours))，点一个就改成那个")
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    // 3 个时长并排一排，不用每行占一整行
                    HStack(spacing: 10) {
                        ForEach([3.0, 8.0, 11.0], id: \.self) { h in
                            Button(action: { save(h, note: note) }) {
                                VStack(spacing: 3) {
                                    Text(OvertimeStore.formatHours(h))
                                        .font(.headline.weight(.bold))
                                    Text(hoursLabel(h))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Image(systemName: record?.hours == h ? "checkmark.circle.fill" : "circle")
                                        .font(.subheadline)
                                        .foregroundColor(record?.hours == h ? hoursColor(h) : Color.secondary.opacity(0.4))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(record?.hours == h ? hoursColor(h).opacity(0.14) : Color(.secondarySystemBackground))
                                .cornerRadius(16)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16)
                                        .stroke(record?.hours == h ? hoursColor(h) : Color.clear, lineWidth: 2)
                                )
                            }
                            .buttonStyle(.pressSpring)
                        }
                    }
                    .sensoryFeedback(.selection, trigger: record?.hours ?? 0)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("自定义")
                            .font(.headline)
                        CustomHoursEditor(hours: $customHours, text: $customText, focus: $focusedField)
                        TextField("备注（可选，例如：项目上线）", text: $note)
                            .padding(10)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            .focused($focusedField, equals: .note)
                        Button("保存自定义") {
                            save(customHours, note: note)
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(14)
                        .buttonStyle(.pressSpring)
                    }
                    .padding(12)
                    .liquidGlass(cornerRadius: 18)

                    if record != nil {
                        // 点了直接清，不再二次提醒
                        Button(role: .destructive) {
                            store.remove(for: date)
                            onSaved("\(shortDate(date)) 已清零")
                            onClose()
                        } label: {
                            Label("清零当天", systemImage: "trash")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                                .liquidGlass(cornerRadius: 14)
                        }
                        .buttonStyle(.pressSpring)
                    }
                }
                .padding(20)
                .padding(.bottom, 20)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { onClose() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { focusedField = nil }
                }
            }
            .onAppear {
                note = record?.note ?? ""
                customHours = record?.hours ?? 3
                customText = formatCustom(customHours)
            }
        }
    }

    private func save(_ hours: Double, note: String) {
        store.setHours(hours, for: date, note: note)
        onSaved("\(shortDate(date)) · \(OvertimeStore.formatHours(hours)) 已记")
        onClose()
    }

    private func shortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f.string(from: date)
    }
}

// MARK: - Batch sheet

private struct BatchSheetView: View {
    @EnvironmentObject private var store: OvertimeStore
    let dates: [Date]
    let onClose: () -> Void
    let onSaved: (String) -> Void

    @State private var pickedHours: Double? = 3
    @State private var customHours: Double = 3
    @State private var customText: String = "3"
    @State private var useCustom: Bool = false
    @State private var note: String = ""
    @FocusState private var focusedField: SheetFocus?

    private var sortedDates: [Date] { dates.sorted() }

    var body: some View {
        NavigationStack {
            ScrollView {
                // 跟点某天那个小窗一样的布局：3 个时长并排，自定义同一套编辑器
                VStack(alignment: .leading, spacing: 12) {
                    Text("一次给 \(dates.count) 天记同一个时长，已有的会被覆盖。")
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(sortedDates, id: \.self) { d in
                            Text(shortDate(d))
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(Color(.secondarySystemBackground))
                                .cornerRadius(10)
                        }
                    }

                    HStack(spacing: 10) {
                        ForEach([3.0, 8.0, 11.0], id: \.self) { h in
                            Button(action: {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    useCustom = false
                                    pickedHours = h
                                }
                            }) {
                                VStack(spacing: 3) {
                                    Text(OvertimeStore.formatHours(h))
                                        .font(.headline.weight(.bold))
                                    Text(hoursLabel(h))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Image(systemName: !useCustom && pickedHours == h ? "checkmark.circle.fill" : "circle")
                                        .font(.subheadline)
                                        .foregroundColor(!useCustom && pickedHours == h ? hoursColor(h) : Color.secondary.opacity(0.4))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(!useCustom && pickedHours == h ? hoursColor(h).opacity(0.14) : Color(.secondarySystemBackground))
                                .cornerRadius(16)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16)
                                        .stroke(!useCustom && pickedHours == h ? hoursColor(h) : Color.clear, lineWidth: 2)
                                )
                            }
                            .buttonStyle(.pressSpring)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("自定义").font(.headline)
                            Spacer()
                            Image(systemName: useCustom ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(useCustom ? .blue : Color.secondary.opacity(0.4))
                        }
                        CustomHoursEditor(hours: $customHours, text: $customText, focus: $focusedField)
                        TextField("备注（可选，会写到每一天）", text: $note)
                            .padding(10)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            .focused($focusedField, equals: .note)
                    }
                    .padding(12)
                    .liquidGlass(cornerRadius: 18)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            useCustom = true
                        }
                    }

                    Button(action: saveAll) {
                        Text("为 \(dates.count) 天保存")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.blue)
                            .foregroundColor(.white)
                            .cornerRadius(16)
                    }
                    .buttonStyle(.pressSpring)
                    .disabled(dates.isEmpty)
                }
                .padding(20)
                .padding(.bottom, 20)
            }
            .navigationTitle("批量记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { onClose() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { focusedField = nil }
                }
            }
        }
    }

    private func saveAll() {
        let hours = useCustom ? customHours : (pickedHours ?? 3)
        store.setHours(hours, for: dates, note: note)
        onSaved("已给 \(dates.count) 天记了 \(OvertimeStore.formatHours(hours))")
        onClose()
    }

    private func shortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M/d"
        return f.string(from: date)
    }
}
