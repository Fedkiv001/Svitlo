import Foundation

struct Provider: Equatable, Identifiable {
    let code, area, name, slug, file, regionID:String
    var id:String { slug }
    init(_ code:String,_ area:String,_ name:String,_ slug:String,_ file:String = "",_ regionID:String = "") {
        self.code=code; self.area=area; self.name=name; self.slug=slug; self.file=file
        self.regionID = regionID.isEmpty ? slug : regionID
    }
    static let toe = Provider("61","Тернопільська","Тернопільобленерго","ternopilska-oblast","Ternopiloblenerho","Ternopil")
    static let loe = Provider("46","Львівська","Львівобленерго","lvivska-oblast","Lvivoblenerho","Lviv")
    static let all:[Provider] = [
        toe,loe,
        .init("80","м. Київ","ДТЕК Київські електромережі","kyiv"),
        .init("32","Київська","ДТЕК Київські регіональні електромережі","kiivska-oblast"),
        .init("12","Дніпропетровська","ДТЕК Дніпровські електромережі","dnipro-dnem"),
        .init("12","Дніпропетровська","ЦЕК","dnipro-cek"),
        .init("51","Одеська","ДТЕК Одеські електромережі","odeska-oblast"),
        .init("05","Вінницька","Вінницяобленерго","vinnitska-oblast","Vinnytsiaoblenerho","vinnytsia"),
        .init("18","Житомирська","Житомиробленерго","zhytomyrska-oblast","Zhytomyroblenergo","Zhytomyr"),
        .init("21","Закарпатська","Закарпаттяобленерго","zakarpatska-oblast","Zakarpattiaoblenerho","Uzhhorod"),
        .init("23","Запорізька","Запоріжжяобленерго","zaporizka-oblast","Zaporizhzhiaoblenergo","Zaporizhzhia"),
        .init("26","Івано-Франківська","Прикарпаттяобленерго","ivano-frankivska-oblast","Prykarpattiaoblenerho","Ivano-Frankivsk"),
        .init("53","Полтавська","Полтаваобленерго","poltavska-oblast","Poltavaoblenergo","Poltava"),
        .init("56","Рівненська","Рівнеобленерго","rivnenska-oblast","Rivneoblenergo","Rivne"),
        .init("63","Харківська","Харківобленерго","kharkivska-oblast","Kharkivoblenerho","Kharkiv"),
        .init("68","Хмельницька","Хмельницькобленерго","khmelnytska-oblast","Khmelnytskoblenerho","Khmelnytskoblenerho"),
        .init("71","Черкаська","Черкасиобленерго","cherkaska-oblast","Cherkasyoblenergo","Cherkasy"),
        .init("74","Чернігівська","Чернігівобленерго","chernihivska-oblast","Chernihivoblenergo","Chernihivoblenergo")
    ]
    static let mirror = URL(string:"https://raw.githubusercontent.com/chaichuk/UA-power-outages-monitor/main/artifacts/last-message.json")!
    var source:URL {
        if yasno {
            let key = code == "80" ? "25/dsos/902" : slug == "dnipro-cek" ? "3/dsos/303":"3/dsos/301"
            return URL(string:"https://app.yasno.ua/api/blackout-service/public/shutdowns/regions/"+key+"/planned-outages")!
        }
        if file.isEmpty { return Self.mirror }
        let repo = code == "05" ? "vn-progr/gpv-voe-vinnytsia" : "yaroslav2901/OE_OUTAGE_DATA"
        return URL(string:"https://raw.githubusercontent.com/" + repo + "/main/data/" + file + ".json")!
    }
    var website:URL {
        switch code {
        case "61": return URL(string:"https://poweron.toe.com.ua/")!
        case "46": return URL(string:"https://poweron.loe.lviv.ua/")!
        case "80","12": return URL(string:"https://yasno.ua/schedule-turn-off-electricity")!
        default: return source
        }
    }
    var yasno:Bool { code == "80" || code == "12" }
    var automatic:Bool { self == .toe || self == .loe || yasno }
    func fetch() async throws -> (Feed,URL) {
        for url in source == Self.mirror ? [source] : [source,Self.mirror] {
            do {
                let (data,response) = try await URLSession.shared.data(for:URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:18))
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
                let feed = try decode(data,mirror:url == Self.mirror)
                return (feed,url)
            } catch { try Task.checkCancellation() }
        }
        throw URLError(.badServerResponse)
    }
    func decode(_ data:Data,mirror:Bool) throws -> Feed {
        if !mirror && yasno { return try decodeYasno(data) }
        if !mirror {
            let feed = try JSONDecoder().decode(Feed.self,from:data)
            guard feed.regionId == regionID else { throw URLError(.cannotParseResponse) }
            return feed
        }
        struct Catalog:Decodable {
            struct Region:Decodable {
                let cpu:String
                let schedule:[String:[String:[String:Int]]]
            }
            let regions:[Region]
        }
        let catalog = try JSONDecoder().decode(Catalog.self,from:data)
        guard let region = catalog.regions.first(where:{$0.cpu == slug}) else { throw URLError(.resourceUnavailable) }
        return normalize(region.schedule)
    }

    func decodeYasno(_ data:Data) throws -> Feed {
        struct Interval:Decodable { let start,end:Int; let type:String }
        struct Plan:Decodable { let date:String?; let status:String; let slots:[Interval]? }
        struct Pair:Decodable { let today,tomorrow:Plan? }
        let groups = try JSONDecoder().decode([String:Pair].self,from:data)
        var schedule = [String:[String:[String:Int]]]()
        for (key,pair) in groups where key.range(of:"^[0-9]+[.][0-9]+$",options:.regularExpression) != nil {
            schedule[key] = [:]
            for day in [pair.today,pair.tomorrow].compactMap({$0}) {
                guard let date = day.date, day.status == "NoOutages" || (day.status == "ScheduleApplies" && day.slots != nil) else { continue }
                var values = Array(repeating:1,count:48)
                for slot in day.slots ?? [] where day.status == "ScheduleApplies" {
                    guard slot.start >= 0,slot.start < slot.end,slot.end <= 1440,slot.start%30 == 0,slot.end%30 == 0 else { throw URLError(.cannotParseResponse) }
                    let state = slot.type == "Definite" ? 2:slot.type == "NotPlanned" ? 1:0
                    for i in (slot.start/30)..<(slot.end/30) { values[i] = state }
                }
                var slots = [String:Int]()
                for i in values.indices { slots[String(format:"%02d:%02d",i/2,i%2*30)] = values[i] }
                schedule[key]?[String(date.prefix(10))] = slots
            }
        }
        guard !schedule.isEmpty else { throw URLError(.cannotParseResponse) }
        return normalize(schedule)
    }

    private func normalize(_ schedule:[String:[String:[String:Int]]]) -> Feed {
        let format = DateFormatter()
        format.locale = Locale(identifier:"en_US_POSIX")
        format.timeZone = kyiv.timeZone
        format.dateFormat = "yyyy-MM-dd"
        var result:[String:[String:[String:String]]] = [:]
        for (group,days) in schedule {
            for (day,slots) in days {
                guard let date = format.date(from:day) else { continue }
                var hours = [String:String]()
                for h in 0..<24 {
                    switch (slots[String(format:"%02d:00",h)],slots[String(format:"%02d:30",h)]) {
                    case (1,1): hours[String(h+1)]="yes"
                    case (2,2): hours[String(h+1)]="no"
                    case (2,1): hours[String(h+1)]="first"
                    case (1,2): hours[String(h+1)]="second"
                    default: break
                    }
                }
                result[String(Int(date.timeIntervalSince1970)),default:[:]]["GPV"+group] = hours
            }
        }
        return Feed(fact:.init(data:result),regionId:regionID)
    }
}

struct Settlement:Identifiable {
    let provider:Provider
    let place:Directory.Place
    var id:String { provider.slug + "-" + String(place.id) }
    var subtitle:String {
        let area = provider.code == "80" ? "м. Київ" : provider.area + " обл."
        return [area,place.otg?.name].compactMap{$0}.joined(separator:" · ")
    }
    static let catalog:[Settlement] = {
        guard let url = Bundle.main.url(forResource:"Cities",withExtension:"tsv"),
              let data = try? String(contentsOf:url,encoding:.utf8) else { return [] }
        return parse(data)
    }()
    static func parse(_ data:String) -> [Settlement] {
        let regions = Dictionary(grouping:Provider.all,by:{$0.code})
        return data.split(separator:"\n").compactMap { line in
            let f = line.split(separator:"\t",omittingEmptySubsequences:false).map(String.init)
            guard f.count == 4,let region = regions[f[0]]?.first,let id = Int(f[1]) else {return nil}
            return Settlement(provider:region,place:.init(id:id,name:f[2],otg:f[3].isEmpty ? nil:.init(name:f[3])))
        }
    }
}
