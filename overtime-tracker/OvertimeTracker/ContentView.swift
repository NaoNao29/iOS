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

struct ContentView: View {
    @EnvironmentObject private var store: OvertimeStore

    @State private var viewedMonth: Date = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
    @State private var daySheet: DayTarget? = nil
    @State private var showBatchSheet: Bool = false
    @State private var batchMode: Bool = false
    @State private var batchSelected: Set<Date> = []
    @State private var toastText: String? = nil
    @State private var savedTrigger: Int = 0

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

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    header
                    heroCard
                    monthSwitcher
                    if batchMode { batchToolbar }
                    calendarCard
                    detailCard
                    copyButton
                    Text("累计总加班：\(OvertimeStore.formatHours(store.totalHoursAllTime()))")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .padding(.bottom, 24)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
            }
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
                        batchSelected.removeAll()
                        batchMode = false
                    }
                    .buttonStyle(.bordered)
                    Button("去记录") {
                        showBatchSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial)
            }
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
                    .font(.system(size: 34, weight: .bold))
            }
            Spacer()
            Button(action: {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    batchMode.toggle()
                    if !batchMode { batchSelected.removeAll() }
                }
            }) {
                Text(batchMode ? "完成" : "批量")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(batchMode ? Color.blue : Color(.secondarySystemBackground))
                    .foregroundColor(batchMode ? .white : .primary)
                    .cornerRadius(20)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Hero

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(monthFormatter.string(from: viewedMonth))总加班")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white.opacity(0.85))
                Spacer()
                Button("记今天") {
                    daySheet = DayTarget(date: Date())
                }
                .font(.subheadline.weight(.bold))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color.white)
                .foregroundColor(.green)
                .cornerRadius(16)
                .buttonStyle(.plain)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(OvertimeStore.formatHours(monthTotal))
                    .font(.system(size: 52, weight: .bold))
                    .foregroundColor(.white)
                Text("共 \(monthRecords.count) 天")
                    .font(.headline)
                    .foregroundColor(.white.opacity(0.9))
            }
            if monthRecords.isEmpty {
                Text("这个月还没开工，点下面日历任意一天开始记。")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.85))
            } else {
                Text("平均每天 \(String(format: "%.1f", monthTotal / Double(monthRecords.count))) 小时")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.85))
            }
            HStack(spacing: 8) {
                ForEach(quickHours, id: \.self) { h in
                    let c = store.count(ofHours: h, forMonthContaining: viewedMonth)
                    Text("\(Int(h))h × \(c)天")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.22))
                        .cornerRadius(12)
                }
            }
        }
        .padding(20)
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
                    .frame(width: 44, height: 44)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            Spacer()
            Text(monthFormatter.string(from: viewedMonth))
                .font(.title3.weight(.bold))
            if !isCurrentMonth {
                Button("本月") {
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
                    .frame(width: 44, height: 44)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private func shiftMonth(by value: Int) {
        if let next = calendar.date(byAdding: .month, value: value, to: viewedMonth) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                viewedMonth = next
                batchSelected.removeAll()
            }
        }
    }

    // MARK: - Batch toolbar

    private var batchToolbar: some View {
        VStack(spacing: 10) {
            Text("批量模式：点日历选多天，再统一记一个时长")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                Button("选工作日") { selectWeekdays() }
                Button("全选本月") { selectAllDays() }
                Button("清空") { batchSelected.removeAll() }
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.bordered)
        }
        .padding(14)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(16)
    }

    private func selectWeekdays() {
        let days = calendarDays(for: viewedMonth).compactMap { $0 }
        batchSelected = Set(days.filter { day in
            let w = calendar.component(.weekday, from: day)
            return w >= 2 && w <= 6
        })
    }

    private func selectAllDays() {
        batchSelected = Set(calendarDays(for: viewedMonth).compactMap { $0 })
    }

    // MARK: - Calendar

    private var calendarCard: some View {
        VStack(spacing: 10) {
            HStack {
                ForEach(["日", "一", "二", "三", "四", "五", "六"], id: \.self) { w in
                    Text(w)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(Array(calendarDays(for: viewedMonth).enumerated()), id: \.offset) { _, day in
                    if let day = day {
                        dayCell(day)
                    } else {
                        Color.clear.frame(height: 64)
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.systemBackground))
        .cornerRadius(24)
        .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 2)
        .gesture(
            DragGesture()
                .onEnded { value in
                    if abs(value.translation.width) > 60 && abs(value.translation.width) > abs(value.translation.height) {
                        shiftMonth(by: value.translation.width < 0 ? 1 : -1)
                    }
                }
        )
    }

    private func dayCell(_ day: Date) -> some View {
        let rec = store.record(for: day)
        let isToday = calendar.isDate(day, inSameDayAs: Date())
        let isBatchSelected = batchSelected.contains(store.startOfDay(day))
        let bg: Color = {
            if isBatchSelected { return Color.blue }
            if let r = rec { return hoursColor(r.hours).opacity(0.16) }
            return Color(.secondarySystemBackground)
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
            VStack(spacing: 2) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.system(size: 17, weight: isToday ? .bold : .semibold))
                if isBatchSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                } else if let r = rec {
                    Text("\(Int(r.hours))h")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(hoursColor(r.hours))
                } else {
                    Text(" ")
                        .font(.system(size: 12))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .foregroundColor(isBatchSelected ? .white : .primary)
            .background(bg)
            .cornerRadius(14)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isToday && !isBatchSelected ? Color.blue : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let r = rec {
                Button("改成 3小时") { store.setHours(3, for: day, note: r.note); showToast("\(dayFormatter.string(from: day)) 已改成 3小时") }
                Button("改成 8小时") { store.setHours(8, for: day, note: r.note); showToast("\(dayFormatter.string(from: day)) 已改成 8小时") }
                Button("改成 11小时") { store.setHours(11, for: day, note: r.note); showToast("\(dayFormatter.string(from: day)) 已改成 11小时") }
                Button("删除记录", role: .destructive) { store.remove(for: day); showToast("\(dayFormatter.string(from: day)) 已删除") }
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
        let firstWeekday = calendar.component(.weekday, from: first)
        var days: [Date?] = Array(repeating: nil, count: firstWeekday - 1)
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
                        }
                        .contentShape(Rectangle())
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            store.remove(record: r)
                            showToast("\(dayFormatter.string(from: r.date)) 已删除")
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                    if index < monthRecords.count - 1 {
                        Divider()
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.systemBackground))
        .cornerRadius(24)
        .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 2)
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
                .background(Color(.secondarySystemBackground))
                .cornerRadius(16)
        }
        .buttonStyle(.plain)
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
    @State private var note: String = ""

    private let calendar = Calendar.current

    private var record: OvertimeRecord? { store.record(for: date) }
    private var title: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f.string(from: date)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(record == nil ? "这天还没记，选一个时长就记上了" : "已记 \(OvertimeStore.formatHours(record!.hours))，点一个就改成那个")
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    ForEach([3.0, 8.0, 11.0], id: \.self) { h in
                        Button(action: { save(h, note: note) }) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(OvertimeStore.formatHours(h))
                                        .font(.title3.weight(.bold))
                                    Text(hoursLabel(h))
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if record?.hours == h {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.title2)
                                        .foregroundColor(hoursColor(h))
                                } else {
                                    Image(systemName: "chevron.right")
                                        .foregroundColor(.secondary)
                                }
                            }
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(record?.hours == h ? hoursColor(h).opacity(0.14) : Color(.secondarySystemBackground))
                            .cornerRadius(18)
                            .overlay(
                                RoundedRectangle(cornerRadius: 18)
                                    .stroke(record?.hours == h ? hoursColor(h) : Color.clear, lineWidth: 2)
                            )
                        }
                        .buttonStyle(.plain)
                        .sensoryFeedback(.selection, trigger: record?.hours ?? 0)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("自定义")
                            .font(.headline)
                        Stepper(value: $customHours, in: 0.5...16, step: 0.5) {
                            Text(OvertimeStore.formatHours(customHours))
                                .font(.headline)
                        }
                        TextField("备注（可选，例如：项目上线）", text: $note)
                            .textFieldStyle(.roundedBorder)
                        Button("保存自定义") {
                            save(customHours, note: note)
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(14)
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(18)

                    if record != nil {
                        Button(role: .destructive) {
                            store.remove(for: date)
                            onSaved("\(shortDate(date)) 已删除")
                            onClose()
                        } label: {
                            Text("清除这天记录")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Color(.secondarySystemBackground))
                                .cornerRadius(14)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { onClose() }
                }
            }
            .onAppear {
                note = record?.note ?? ""
                customHours = record?.hours ?? 3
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
    @State private var useCustom: Bool = false
    @State private var note: String = ""

    private var sortedDates: [Date] { dates.sorted() }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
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

                    ForEach([3.0, 8.0, 11.0], id: \.self) { h in
                        Button(action: {
                            useCustom = false
                            pickedHours = h
                        }) {
                            HStack {
                                Text(OvertimeStore.formatHours(h)).font(.headline)
                                Text(hoursLabel(h)).font(.subheadline).foregroundColor(.secondary)
                                Spacer()
                                if !useCustom && pickedHours == h {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(hoursColor(h))
                                }
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(!useCustom && pickedHours == h ? hoursColor(h).opacity(0.14) : Color(.secondarySystemBackground))
                            .cornerRadius(16)
                        }
                        .buttonStyle(.plain)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Button(action: { useCustom = true }) {
                            HStack {
                                Text("自定义").font(.headline)
                                Spacer()
                                if useCustom { Image(systemName: "checkmark.circle.fill").foregroundColor(.blue) }
                            }
                        }
                        .buttonStyle(.plain)
                        if useCustom {
                            Stepper(value: $customHours, in: 0.5...16, step: 0.5) {
                                Text(OvertimeStore.formatHours(customHours)).font(.headline)
                            }
                        }
                        TextField("备注（可选，会写到每一天）", text: $note)
                            .textFieldStyle(.roundedBorder)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(18)

                    Button(action: saveAll) {
                        Text("为 \(dates.count) 天保存")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.blue)
                            .foregroundColor(.white)
                            .cornerRadius(16)
                    }
                    .buttonStyle(.plain)
                    .disabled(dates.isEmpty)
                }
                .padding(20)
            }
            .navigationTitle("批量记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { onClose() }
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
