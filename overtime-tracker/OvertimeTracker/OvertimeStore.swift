import Foundation

struct OvertimeRecord: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date // 当天 00:00
    var hours: Double
    var note: String

    init(id: UUID = UUID(), date: Date, hours: Double, note: String = "") {
        self.id = id
        self.date = date
        self.hours = hours
        self.note = note
    }
}

final class OvertimeStore: ObservableObject {
    @Published var records: [OvertimeRecord] = [] {
        didSet { save() }
    }

    // 每月豁免时长（小时），按 "yyyy-MM" 存，只显示，不扣总时长
    @Published var exemptionByMonth: [String: Double] = [:] {
        didSet { saveExemption() }
    }

    private let storageKey = "overtimeRecords.v1"
    private let exemptionKey = "exemptionHoursByMonth.v1"
    private let calendar = Calendar.current

    init() {
        load()
        loadExemption()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([OvertimeRecord].self, from: data) else {
            records = []
            return
        }
        records = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    private func loadExemption() {
        guard let data = UserDefaults.standard.data(forKey: exemptionKey),
              let decoded = try? JSONDecoder().decode([String: Double].self, from: data) else {
            exemptionByMonth = [:]
            return
        }
        exemptionByMonth = decoded
    }

    private func saveExemption() {
        if let data = try? JSONEncoder().encode(exemptionByMonth) {
            UserDefaults.standard.set(data, forKey: exemptionKey)
        }
    }

    // MARK: - Exemption hours (per month)

    private func monthKey(for date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"
        return f.string(from: date)
    }

    func exemptionHours(forMonthContaining date: Date) -> Double {
        exemptionByMonth[monthKey(for: date)] ?? 0
    }

    func setExemptionHours(_ hours: Double, forMonthContaining date: Date) {
        exemptionByMonth[monthKey(for: date)] = max(0, hours)
    }

    // MARK: - Helpers

    func startOfDay(_ date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    func record(for date: Date) -> OvertimeRecord? {
        let day = startOfDay(date)
        return records.first { startOfDay($0.date) == day }
    }

    func setHours(_ hours: Double, for date: Date, note: String = "") {
        let day = startOfDay(date)
        if let index = records.firstIndex(where: { startOfDay($0.date) == day }) {
            records[index].hours = hours
            records[index].note = note
        } else {
            records.append(OvertimeRecord(date: day, hours: hours, note: note))
        }
        records.sort { $0.date > $1.date }
    }

    func setHours(_ hours: Double, for dates: [Date], note: String = "") {
        for date in dates {
            let day = startOfDay(date)
            if let index = records.firstIndex(where: { startOfDay($0.date) == day }) {
                records[index].hours = hours
                records[index].note = note
            } else {
                records.append(OvertimeRecord(date: day, hours: hours, note: note))
            }
        }
        records.sort { $0.date > $1.date }
    }

    func remove(for date: Date) {
        let day = startOfDay(date)
        records.removeAll { startOfDay($0.date) == day }
    }

    func remove(record: OvertimeRecord) {
        records.removeAll { $0.id == record.id }
    }

    func removeAll(forMonthContaining date: Date) {
        let start = monthStart(containing: date)
        guard let end = calendar.date(byAdding: .month, value: 1, to: start) else { return }
        records.removeAll { $0.date >= start && $0.date < end }
    }

    // MARK: - Monthly stats

    func monthStart(containing date: Date) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: comps) ?? startOfDay(date)
    }

    func records(forMonthContaining date: Date) -> [OvertimeRecord] {
        let start = monthStart(containing: date)
        guard let end = calendar.date(byAdding: .month, value: 1, to: start) else { return [] }
        return records.filter { $0.date >= start && $0.date < end }
            .sorted { $0.date > $1.date }
    }

    func totalHours(forMonthContaining date: Date) -> Double {
        records(forMonthContaining: date).reduce(0) { $0 + $1.hours }
    }

    func count(ofHours hours: Double, forMonthContaining date: Date) -> Int {
        records(forMonthContaining: date).filter { $0.hours == hours }.count
    }

    func totalHoursAllTime() -> Double {
        records.reduce(0) { $0 + $1.hours }
    }

    // MARK: - Formatting

    static func formatHours(_ hours: Double) -> String {
        if hours == Double(Int(hours)) {
            return "\(Int(hours))小时"
        }
        return String(format: "%g小时", hours)
    }

    func monthSummaryText(forMonthContaining date: Date) -> String {
        let monthRecords = records(forMonthContaining: date)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy年M月"
        let monthText = formatter.string(from: date)
        var lines: [String] = []
        lines.append("\(monthText)加班统计")
        lines.append("总时长：\(Self.formatHours(totalHours(forMonthContaining: date)))")
        lines.append("加班天数：\(monthRecords.count)天")
        for h in [3.0, 8.0, 11.0] {
            let c = count(ofHours: h, forMonthContaining: date)
            if c > 0 {
                lines.append("\(Self.formatHours(h))：\(c)天")
            }
        }
        let other = monthRecords.filter { ![3.0, 8.0, 11.0].contains($0.hours) }
        if !other.isEmpty {
            lines.append("其他：\(other.count)天，共\(Self.formatHours(other.reduce(0) { $0 + $1.hours }))")
        }
        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "M月d日"
        for r in monthRecords.sorted(by: { $0.date < $1.date }) {
            let noteText = r.note.isEmpty ? "" : "（\(r.note)）"
            lines.append("\(dayFormatter.string(from: r.date))：\(Self.formatHours(r.hours))\(noteText)")
        }
        return lines.joined(separator: "\n")
    }
}
