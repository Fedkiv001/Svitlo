import SwiftUI

struct AddressView: View {
    let current:Location
    let finish:(Location?)->Void
    enum Step { case city, company, town, street, house, group, confirm }
    @State private var step:Step = .city
    @State private var city:Directory.Place?
    @State private var provider:Provider = .toe
    @State private var townID:Int?
    @State private var street:Directory.Place?
    @State private var house = ""
    @State private var houseID:Int?
    @State private var queue = ""
    @State private var query = ""
    @State private var busy = false
    @State private var message = ""
    @State private var rows:[Directory.Option] = []
    @State private var accounts:[Directory.Flat] = []
    @State private var request = UUID()
    @State private var manual = false

    private var remote:Bool { provider.yasno && (step == .street || step == .house) }
    private var title:String {
        switch step {
        case .city: return "Населений пункт"
        case .company: return "Оператор мережі"
        case .town: return "Уточніть населений пункт"
        case .street: return "Вулиця"
        case .house: return "Номер будинку"
        case .group: return "Виберіть свою чергу"
        case .confirm: return "Черга відключень"
        }
    }
    private func go(_ next:Step) {
        step = next
        query = ""; message = ""; rows = []; queue = ""
        if next == .city { city = nil; provider = .toe }
        if [.city,.company,.town,.street,.group].contains(next) { street = nil; accounts = [] }
        if next != .confirm { house = ""; houseID = nil }
        if [.city,.company,.town].contains(next) { townID = nil }
        manual = next == .group
        busy = ![.city,.company].contains(next)
        request = UUID()
    }
    private func start() {
        if provider.code == "12" { go(.town) }
        else { go(provider.automatic ? .street:.group) }
    }
    private func back() {
        switch step {
        case .confirm: go(manual ? .group:.house)
        case .house: go(.street)
        case .street,.group,.town: go(provider.code == "12" ? .company:.city)
        default: go(.city)
        }
    }
    private func choose(_ item:Directory.Option) {
        switch step {
        case .town: townID = item.id; go(.street)
        case .street: street = .init(id:item.id,name:item.value,otg:nil); go(.house)
        case .house: house = item.value; houseID = item.id; go(.confirm)
        case .group: queue = item.value
        default: break
        }
    }
    private var taskKey:String { request.uuidString + (remote ? query:"") }
    private func load() async {
        guard let city, step != .company else { return }
        let key = taskKey
        busy = true; message = ""; rows = []
        defer { if key == taskKey { busy = false } }
        do {
            var list:[Directory.Option] = []
            if step == .group {
                let (feed,_) = try await provider.fetch()
                let groups = Set(feed.fact.data.values.flatMap{$0.keys}.filter{$0.hasPrefix("GPV")}.map{String($0.dropFirst(3))})
                if groups.isEmpty && key == taskKey { message = "Джерело поки не опублікувало перелік черг." }
                list = groups.sorted{$0.localizedStandardCompare($1) == .orderedAscending}.enumerated().map{.init(id:$0.offset,value:$0.element)}
            } else if step == .confirm {
                guard let street else { return }
                let result:Directory.Groups
                if provider == .loe {
                    result = .init(buildingGroups:accounts.filter{$0.buildingName == house}.map{.init(chergGpv:$0.chergGpv)})
                } else if provider.yasno {
                    let g:Directory.YasnoGroup = try await Directory.yasno(provider,"group",city:townID,street:street.id,house:houseID)
                    result = .init(buildingGroups:[.init(chergGpv:String(g.group)+"."+String(g.subgroup))])
                } else { result = try await Directory.groups(city,street,house) }
                guard key == taskKey else { return }
                queue = result.result ?? ""
                if queue.isEmpty { message = result.message }
                return
            } else if provider.yasno {
                let term = step == .town ? city.name:query.trimmingCharacters(in:.whitespaces)
                if term.count < (step == .house ? 1:3) { message = step == .house ? "Введіть номер будинку":"Введіть щонайменше три літери"; return }
                try await Task.sleep(nanoseconds:350_000_000)
                list = try await Directory.yasno(provider,step == .town ? "cities":step == .street ? "streets":"houses",city:townID,street:street?.id,query:term)
            } else if step == .street {
                let streets:[Directory.Place] = provider == .loe ? try await Directory.lviv("pw_streets",city:city) : try await Directory.places(city:city)
                list = streets.filter{!$0.name.isEmpty}.map{.init(id:$0.id,value:$0.name)}.sorted{$0.value.localizedStandardCompare($1.value) == .orderedAscending}
            } else if let street {
                let numbers:[String]
                if provider == .loe {
                    let items:[Directory.Flat] = try await Directory.lviv("pw_accounts",city:city,street:street)
                    guard key == taskKey else { return }
                    accounts = items
                    numbers = Set(items.compactMap{$0.buildingName}.filter{!$0.isEmpty}).sorted{$0.localizedStandardCompare($1) == .orderedAscending}
                } else { numbers = try await Directory.buildings(city,street) }
                list = numbers.enumerated().map{.init(id:$0.offset,value:$0.element)}
            }
            guard key == taskKey else { return }
            rows = list
        } catch {
            if key == taskKey && !Task.isCancelled { message = "Джерело тимчасово недоступне." }
        }
    }
    private var cities:[Settlement] {
        let term = query.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        if term.isEmpty { return Array(Settlement.catalog.prefix(100)) }
        let found = Settlement.catalog.filter{$0.place.name.lowercased().contains(term)}
        return Array((found.filter{$0.place.name.lowercased() == term} + found.filter{$0.place.name.lowercased() != term}).prefix(150))
    }
    private func row(_ label:String, _ detail:String = "", action:@escaping ()->Void) -> some View {
        Button(action:action) {
            HStack {
                VStack(alignment:.leading) {
                    Text(label)
                    if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Image(systemName:label == queue ? "checkmark.circle.fill":"chevron.right").foregroundStyle(mint)
            }.padding(.vertical,4).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    @ViewBuilder private var results:some View {
        if step == .city {
            let options = cities
            if options.isEmpty { Text("Збігів серед підтримуваних міст немає.") }
            else {
                List(options) { option in
                    row(option.place.name,option.subtitle) {
                        city = option.place; provider = option.provider
                        if provider.code == "12" { go(.company) } else { start() }
                    }
                }
            }
        } else if step == .company {
            List(Provider.all.filter{$0.code == "12"}) { p in row(p.name) { provider = p; start() } }
        } else if busy { ProgressView("Перевіряємо дані…") }
        else if !message.isEmpty {
            VStack(spacing:14) {
                Text(message).multilineTextAlignment(.center)
                if message.contains("недоступне") { Button("Повторити"){ request = UUID() } }
            }
        } else if step == .confirm {
            Text(queue).font(.system(size:54,weight:.bold)).foregroundStyle(mint)
        } else {
            let filtered = rows.filter{remote || query.isEmpty || $0.value.localizedStandardContains(query)}
            if filtered.isEmpty { Text("Нічого не знайдено") }
            else { List(filtered) { item in row(item.value){ choose(item) } } }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Image(systemName:"mappin.and.ellipse").foregroundStyle(mint)
                Text(city == nil ? "Україна · 16 областей і Київ" : step == .company ? provider.area + " область" : provider.name).font(.headline)
                Spacer()
                Text("Черга " + current.group).foregroundStyle(mint)
            }
            Text("Зараз · " + current.label).font(.callout).foregroundStyle(.secondary)
            Divider()
            HStack {
                if city != nil { Button(action:back){Image(systemName:"chevron.left")}.help("Назад") }
                Text(title).font(.title2.bold())
                Spacer()
                if city != nil && step != .company && step != .group {
                    Button("Знаю чергу"){go(.group)}
                }
            }
            if let city {
                Text([city.name,street?.name,house.isEmpty ? nil:house].compactMap{$0}.joined(separator:", ")).foregroundStyle(mint)
            }
            if step == .group && !provider.automatic {
                Text("Для цього оператора доступний вибір черги вручну.").font(.callout).foregroundStyle(.secondary)
            }
            if ![.company,.town,.confirm].contains(step) {
                TextField(step == .city ? "Введіть назву міста або села":"Пошук",text:$query).textFieldStyle(.roundedBorder).controlSize(.large)
            }
            results.listStyle(.inset).frame(maxWidth:.infinity,maxHeight:.infinity).id(request)
            HStack {
                if city != nil && step != .company { Link("Джерело",destination:provider.website) }
                Spacer()
                Button("Скасувати"){finish(nil)}.keyboardShortcut(.cancelAction)
                if let city,!queue.isEmpty {
                    Button("Зберегти · " + queue) {
                        finish(Location(city:city.name,street:street?.name ?? "",house:house,group:queue,providerID:provider.slug))
                    }.keyboardShortcut(.defaultAction)
                }
            }
        }.padding(22).frame(width:470,height:540)
        .background(Color(red:0.07,green:0.13,blue:0.17)).environment(\.colorScheme,.dark)
        .task(id:taskKey) { await load() }
    }
}
