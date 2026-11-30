import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: OvertimeStore

    @State private var selectedDate: Date = Date()
    @State private var selectedHours: Double? = nil
    @State private var customHours: Double = 3
    @State private var useCustom: Bool = false
    @State private var note: String = ""
    @State private var viewedMonth: Date = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
    @State private var showSaved: Bool = false
    @State private var showCopied: Bool = false
    @State private var showDeleteConfirm: Bool = false

    private let calendar = Calendar.current
    private let quickHours: [Double] = [3, 8, 11]

    private var selectedRecord: OvertimeRecord? {
        store.record(for: selectedDate)
    }

    private var monthRecords: [OvertimeRecord] {
        store.records(forMonthContaining: viewedMonth)
    }

    private var monthTotal: Double {
        store.totalHours(forMonthContaining: viewedMonth)
    }

    private var monthFormatter: DateFormatter {
        let f = DateFormatter()
        f.dateFormat = "yyyy年M月"
        return f
    }

    private var dayFormatter: DateFormatter {
        let f = DateFormatter()
        f.dateFormat = "M月d日"
        return f
    }

    private var weekdayFormatter: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEEE"
        return f
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 本月总计
                    VStack(spacing: 4) {
                        Text("\(monthFormatter.string(from: viewedMonth))总加班")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Text(OvertimeStore.formatHours(monthTotal))
                            .font(.system(size: 44, weight: .bold))
                        Text("共 \(monthRecords.count) 天")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(16)

                    // 记一天
                    VStack(alignment: .leading, spacing: 12) {
                        Text("记加班")
                            .font(.headline)

                        DatePicker("日期", selection: $selectedDate, displayedComponents: .date)
                            .datePickerStyle(.compact)
                            .onChange(of: selectedDate) { newValue in
                                loadSelectedDay(newValue)
                                viewedMonth = store.monthStart(containing: newValue)
                            }

                        Text("加班时长")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        HStack(spacing: 10) {
                            ForEach(quickHours, id: \.self) { h in
                                Button(action: {
                                    useCustom = false
                                    selectedHours = h
                                }) {
                                    Text(OvertimeStore.formatHours(h))
                                        .font(.headline)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                        .background(!useCustom && selectedHours == h ? Color.blue : Color(.tertiarySystemBackground))
                                        .foregroundColor(!useCustom && selectedHours == h ? .white : .primary)
                                        .cornerRadius(12)
                                }
                            }
                        }

                        HStack {
                            Button(action: { useCustom = true }) {
                                Text("自定义")
                                    .font(.subheadline)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(useCustom ? Color.blue : Color(.tertiarySystemBackground))
                                    .foregroundColor(useCustom ? .white : .primary)
                                    .cornerRadius(10)
                            }
                            if useCustom {
                                Stepper(value: $customHours, in: 0...16, step: 0.5) {
                                    Text(OvertimeStore.formatHours(customHours))
                                        .font(.headline)
                                }
                            } else {
                                Spacer()
                                if let r = selectedRecord {
                                    Text("已记：\(OvertimeStore.formatHours(r.hours))")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                } else {
                                    Text("当天还没记")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }

                        TextField("备注（可选，例如：项目上线）", text: $note)
                            .textFieldStyle(.roundedBorder)

                        HStack(spacing: 10) {
                            Button(action: saveDay) {
                                Text("保存")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color.blue)
                                    .foregroundColor(.white)
                                    .cornerRadius(12)
                            }
                            .disabled(effectiveHours == nil)

                            if selectedRecord != nil {
                                Button(action: { showDeleteConfirm = true }) {
                                    Text("删除")
                                        .font(.headline)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(Color(.tertiarySystemBackground))
                                        .foregroundColor(.red)
                                        .cornerRadius(12)
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(16)

                    // 月份切换 + 统计
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Button(action: { shiftMonth(by: -1) }) {
                                Image(systemName: "chevron.left")
                                    .padding(8)
                            }
                            Spacer()
                            Text(monthFormatter.string(from: viewedMonth))
                                .font(.headline)
                            Spacer()
                            Button(action: { shiftMonth(by: 1) }) {
                                Image(systemName: "chevron.right")
                                    .padding(8)
                            }
                        }

                        HStack(spacing: 10) {
                            ForEach(quickHours, id: \.self) { h in
                                let c = store.count(ofHours: h, forMonthContaining: viewedMonth)
                                VStack(spacing: 2) {
                                    Text(OvertimeStore.formatHours(h))
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                    Text("\(c)天")
                                        .font(.headline)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color(.tertiarySystemBackground))
                                .cornerRadius(12)
                            }
                        }

                        // 日历
                        monthCalendar

                        // 明细
                        Text("本月明细")
                            .font(.headline)
                        if monthRecords.isEmpty {
                            Text("这个月还没有记录，上面选个时长保存一条试试。")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        } else {
                            ForEach(monthRecords) { r in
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
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedDate = r.date
                                    loadSelectedDay(r.date)
                                }
                                .padding(.vertical, 4)
                                Divider()
                            }
                        }

                        Button(action: copySummary) {
                            Text("复制本月汇总")
                                .font(.subheadline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color(.tertiarySystemBackground))
                                .cornerRadius(10)
                        }
                    }
                    .padding(16)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(16)

                    Text("累计总加班：\(OvertimeStore.formatHours(store.totalHoursAllTime()))")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .padding(.bottom, 8)
                }
                .padding()
            }
            .navigationTitle("加班记录")
            .onAppear {
                loadSelectedDay(selectedDate)
                viewedMonth = store.monthStart(containing: selectedDate)
            }
            .alert("已保存", isPresented: $showSaved) {
                Button("好", role: .cancel) {}
            }
            .alert("已复制到剪贴板", isPresented: $showCopied) {
                Button("好", role: .cancel) {}
            }
            .alert("删除这天的记录？", isPresented: $showDeleteConfirm) {
                Button("删除", role: .destructive) {
                    store.remove(for: selectedDate)
                    selectedHours = nil
                    note = ""
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private var effectiveHours: Double? {
        if useCustom { return customHours }
        return selectedHours
    }

    private func loadSelectedDay(_ date: Date) {
        if let r = store.record(for: date) {
            note = r.note
            if quickHours.contains(r.hours) {
                useCustom = false
                selectedHours = r.hours
                customHours = r.hours
            } else {
                useCustom = true
                customHours = r.hours
                selectedHours = nil
            }
        } else {
            selectedHours = nil
            note = ""
            useCustom = false
            customHours = 3
        }
    }

    private func saveDay() {
        guard let h = effectiveHours else { return }
        store.setHours(h, for: selectedDate, note: note)
        viewedMonth = store.monthStart(containing: selectedDate)
        showSaved = true
    }

    private func shiftMonth(by value: Int) {
        if let next = calendar.date(byAdding: .month, value: value, to: viewedMonth) {
            viewedMonth = next
        }
    }

    private func copySummary() {
        UIPasteboard.general.string = store.monthSummaryText(forMonthContaining: viewedMonth)
        showCopied = true
    }

    private var monthCalendar: some View {
        let days = calendarDays(for: viewedMonth)
        let weekdays = ["日", "一", "二", "三", "四", "五", "六"]
        return VStack(spacing: 6) {
            HStack {
                ForEach(weekdays, id: \.self) { w in
                    Text(w)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(days, id: \.self) { day in
                    if let day = day {
                        let rec = store.record(for: day)
                        VStack(spacing: 1) {
                            Text("\(calendar.component(.day, from: day))")
                                .font(.subheadline)
                            Text(rec == nil ? "" : "\(Int(rec!.hours))h")
                                .font(.caption2)
                                .foregroundColor(.blue)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(calendar.isDate(day, inSameDayAs: selectedDate) ? Color.blue.opacity(0.15) : Color(.tertiarySystemBackground))
                        .cornerRadius(8)
                        .onTapGesture {
                            selectedDate = day
                            loadSelectedDay(day)
                        }
                    } else {
                        Color.clear
                            .frame(height: 44)
                    }
                }
            }
        }
    }

    private func calendarDays(for month: Date) -> [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: month),
              let first = calendar.date(from: calendar.dateComponents([.year, .month], from: month)) else {
            return []
        }
        let firstWeekday = calendar.component(.weekday, from: first) // 1 = Sunday
        var days: [Date?] = Array(repeating: nil, count: firstWeekday - 1)
        for d in range {
            if let date = calendar.date(byAdding: .day, value: d - 1, to: first) {
                days.append(date)
            }
        }
        return days
    }
}
