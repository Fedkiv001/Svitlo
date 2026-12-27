import Foundation

let kyiv: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Kyiv")!
    return c
}()
func stamp(_ date: Date, _ format: String = "HH:mm") -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier:"uk_UA")
    f.timeZone = kyiv.timeZone
    f.dateFormat = format
    return f.string(from:date)
}
struct Feed: Codable {
    struct Fact: Codable {
        let data: [String:[String:[String:String]]]
    }
    let fact: Fact
    let regionId: String
    func days(_ now:Date, group:String = "1.2") -> [Day] {
        (0...1).map { offset in
            let date = kyiv.date(byAdding:.day,value:offset,to:kyiv.startOfDay(for:now))!
            let values = fact.data[String(Int(date.timeIntervalSince1970))]?["GPV" + group]
            var slots = [String:Int]()
            for h in 0..<24 {
                let pair:[Int]
                switch values?[String(h+1)] {
                case "yes": pair = [1,1]
                case "no": pair = [2,2]
                case "first": pair = [2,1]
                case "second": pair = [1,2]
                default: pair = [0,0]
                }
                for j in 0...1 { slots[String(format:"%02d:%02d",h,30*j)] = pair[j] }
            }
            return Day(date,slots)
        }
    }
}
struct Outage: Equatable {
    let start: Date
    var end: Date
    var reminder: Date { start.addingTimeInterval(-900) }
    var label: String { stamp(start) + " – " + (end == kyiv.startOfDay(for:end) ? "24:00" : stamp(end)) }
}
struct Day {
    let date: Date
    let slots: [Int]
    let outages: [Outage]
    init(_ date: Date, _ values: [String:Int]?) {
        self.date = kyiv.startOfDay(for:date)
        slots = (0..<48).map { values?[String(format:"%02d:%02d",$0/2,$0%2*30)] ?? 0 }
        var result = [Outage]()
        for i in slots.indices where slots[i] == 2 {
            guard let start = kyiv.date(bySettingHour:i/2, minute:i%2*30, second:0, of:self.date),
                  kyiv.component(.hour,from:start) == i/2 else { continue }
            let end = kyiv.date(byAdding:.minute,value:30,to:start)!
            if result.last?.end == start { result[result.count-1].end = end }
            else { result.append(Outage(start:start,end:end)) }
        }
        outages = result
    }
}
func combined(_ days:[Day]) -> [Outage] {
    var result = [Outage]()
    for event in days.flatMap({$0.outages}) {
        if result.last?.end == event.start { result[result.count-1].end = event.end }
        else { result.append(event) }
    }
    return result
}
