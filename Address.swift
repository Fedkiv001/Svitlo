import Foundation

struct Location: Codable, Equatable {
    let city, street, house, group: String
    var providerID:String? = nil
    var provider:Provider { Provider.all.first{$0.slug == providerID} ?? .toe }
    static let original = Location(city:"Тернопіль",street:"",house:"",group:"1.2")
    var label: String { [city,street,house].filter{ !$0.isEmpty }.joined(separator:", ") }
}

enum Directory {
    struct Place: Decodable, Identifiable, Hashable {
        struct Community: Decodable, Hashable { let name:String? }
        let id:Int
        let name:String
        let otg:Community?
        var title:String {
            guard let community = otg?.name, !community.isEmpty else { return name }
            return name + " · " + community + " ТГ"
        }
    }
    struct Places: Decodable {
        let items:[Place]
        enum CodingKeys:String,CodingKey { case items = "hydra:member" }
    }
    struct Buildings: Decodable {
        struct House:Decodable { let buildingName:String? }
        let buildingNames:[House]
    }
    struct Groups: Decodable {
        struct Entry: Decodable { let chergGpv:String? }
        let buildingGroups:[Entry]
        var result: String? {
            let values = Set(buildingGroups.map{ ($0.chergGpv ?? "").trimmingCharacters(in:.whitespacesAndNewlines) })
            guard values.count == 1, let value = values.first,
                  value.range(of:"^[1-9][0-9]?[.][1-9]$", options:.regularExpression) != nil else { return nil }
            return value
        }
        var message:String {
            if !buildingGroups.isEmpty && buildingGroups.allSatisfy({$0.chergGpv == "Не входить"}) {
                return "За даними обленерго, будинок не входить до графіка погодинних відключень."
            }
            return "Не вдалося визначити єдину чергу. Перевірте адресу на сайті обленерго."
        }
    }
    static let session = URLSession(configuration:.ephemeral)
    static func load<T:Decodable>(_ path:String, _ query:[URLQueryItem]) async throws -> T {
        var url = URLComponents(string:"https://api-poweron.toe.com.ua/api/" + path)!
        url.queryItems = query
        guard let endpoint = url.url else { throw URLError(.badURL) }
        let (data,response) = try await session.data(for:URLRequest(url:endpoint,timeoutInterval:25))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self,from:data)
    }
    struct Flat:Decodable {
        let buildingName:String?
        let chergGpv:String?
    }
    static func lviv<T:Decodable>(_ path:String, city:Place, street:Place? = nil) async throws -> [T] {
        var address = "https://power-api.loe.lviv.ua/api/" + path + "?pagination=false&city.id=" + String(city.id)
        if let street { address += "&street.id=" + String(street.id) }
        var request = URLRequest(url:URL(string:address)!,timeoutInterval:25)
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        let (data,response) = try await session.data(for:request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode([T].self,from:data)
    }
    static func places(city:Place?) async throws -> [Place] {
        let list:Places = try await load(city == nil ? "pw_cities":"pw_streets",[
            .init(name:"pagination",value:"false"),
            .init(name:city == nil ? "otg.id":"city.id",value:city.map{String($0.id)} ?? "")])
        return list.items.filter{!$0.name.trimmingCharacters(in:.whitespaces).isEmpty}
            .sorted{$0.title.localizedStandardCompare($1.title) == .orderedAscending}
    }
    static func buildings(_ city:Place,_ street:Place) async throws -> [String] {
        let data:Buildings = try await load("pw-accounts/building-names",params(city,street))
        return Set(data.buildingNames.compactMap{$0.buildingName}.filter{!$0.isEmpty})
            .sorted{$0.localizedStandardCompare($1) == .orderedAscending}
    }
    static func params(_ city:Place,_ street:Place) -> [URLQueryItem] {
        [.init(name:"cityId",value:String(city.id)),.init(name:"streetId",value:String(street.id))]
    }
    static func groups(_ city:Place,_ street:Place,_ house:String) async throws -> Groups {
        try await load("pw-accounts/building-groups",params(city,street)+[.init(name:"buildingNames",value:house)])
    }
}

extension Directory {
    struct Option:Decodable, Identifiable {
        let id:Int
        let value:String
    }
    struct YasnoGroup:Decodable { let group, subgroup:Int }
    static func yasno<T:Decodable>(_ provider:Provider,_ endpoint:String, city:Int?, street:Int?, house:Int? = nil, query:String? = nil) async throws -> T {
        let capital = provider.code == "80"
        var url = URLComponents(string:"https://app.yasno.ua/api/blackout-service/public/shutdowns/addresses/v2/" + endpoint)!
        var fields = [URLQueryItem(name:"regionId",value:capital ? "25":"3"),URLQueryItem(name:"dsoId",value:capital ? "902":provider.slug == "dnipro-cek" ? "303":"301")]
        if let city { fields.append(.init(name:"cityId",value:String(city))) }
        if let street { fields.append(.init(name:"streetId",value:String(street))) }
        if let house { fields.append(.init(name:"houseId",value:String(house))) }
        if let query { fields.append(.init(name:"query",value:query)) }
        url.queryItems = fields
        var req = URLRequest(url:url.url!,timeoutInterval:15)
        req.setValue("application/json",forHTTPHeaderField:"Accept")
        let (data,response) = try await session.data(for:req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self,from:data)
    }
}
