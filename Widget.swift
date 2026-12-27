import SwiftUI
import UserNotifications

let source = URL(string:"https://raw.githubusercontent.com/yaroslav2901/OE_OUTAGE_DATA/main/data/Ternopiloblenerho.json")!
let mint = Color(red:0.48,green:0.92,blue:0.78)
let amber = Color(red:1,green:0.73,blue:0.34)
let center = UNUserNotificationCenter.current()
let defaults = UserDefaults.standard

@MainActor final class Model: ObservableObject {
    @Published var now = Date()
    @Published var feed: Feed?
    @Published var offline = false
    @Published var loading = false
    @Published var allowed = false
    @Published var issue = false
    @Published var checked = defaults.object(forKey:"checked") as? Date
    var days:[Day] { (feed ?? Feed(fact:.init(data:[:]),regionId:"Ternopil")).days(now) }
    init() {
        if let data = defaults.data(forKey:"feed") { feed = try? JSONDecoder().decode(Feed.self,from:data) }
    }
    func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let (data,response) = try await URLSession.shared.data(for: URLRequest(url:source,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20))
            let parsed = try JSONDecoder().decode(Feed.self,from:data)
            guard (response as? HTTPURLResponse)?.statusCode == 200, parsed.regionId == "Ternopil" else { throw URLError(.badServerResponse) }
            feed = parsed
            checked = Date()
            defaults.set(data,forKey:"feed")
            defaults.set(checked,forKey:"checked")
            offline = false
        } catch { offline = true }
        now = Date()
        await schedule()
    }
    func schedule() async {
        let settings = await center.notificationSettings()
        allowed = [.authorized,.provisional].contains(settings.authorizationStatus)
        guard allowed,feed != nil else { return }
        let pending = await center.pendingNotificationRequests().filter{$0.identifier.hasPrefix("off-")}
        var keep = Set<String>()
        issue = false
        for event in combined(days) where event.start > Date() {
            let id = "off-" + String(Int(event.start.timeIntervalSince1970))
            keep.insert(id)
            if pending.contains(where:{$0.identifier == id}) || defaults.bool(forKey:id) { continue }
            let content = UNMutableNotificationContent()
            content.title = "Тернопіль · Група 1.2"
            content.body = "Планове відключення о " + stamp(event.start) + " за Києвом."
            content.sound = .default
            let delay = event.reminder.timeIntervalSinceNow
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval:max(1,delay),repeats:false)
            do {
                try await center.add(.init(identifier:id,content:content,trigger:trigger))
                defaults.set(true,forKey:id)
            } catch { issue = true }
        }
        let obsolete = pending.map(\.identifier).filter{!keep.contains($0)}
        center.removePendingNotificationRequests(withIdentifiers:obsolete)
        for id in obsolete { defaults.removeObject(forKey:id) }
        for id in defaults.dictionaryRepresentation().keys where id.hasPrefix("off-") {
            if let ts = Double(id.dropFirst(4)), ts < Date().timeIntervalSince1970 { defaults.removeObject(forKey:id) }
        }
    }
    func bell() async {
        if !allowed {
            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
            return
        }
        let content = UNMutableNotificationContent()
        content.title = "Світло · Тест"
        content.body = "Тернопіль, група 1.2. Нагадування за 15 хв до відключення."
        content.sound = .default
        do { try await center.add(.init(identifier:"test",content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:2,repeats:false))) }
        catch { issue = true }
    }
}

private struct CompactLayout: Layout {
    static let scale: CGFloat = 0.75
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let original = subviews[0].sizeThatFits(.unspecified)
        return CGSize(width: ceil(original.width * Self.scale), height: ceil(original.height * Self.scale))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: CGPoint(x:bounds.midX,y:bounds.midY), anchor:.center, proposal:.unspecified)
    }
}

struct Card: View {
    @ObservedObject var model: Model
    var body: some View {
        CompactLayout {
            FullCard(model:model).scaleEffect(CompactLayout.scale)
        }
    }
}

struct FullCard: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Image(systemName:"bolt.fill").foregroundStyle(amber).font(.title2)
                Text("Тернопіль").font(.system(size:18,weight:.bold))
                Text("1.2").font(.headline).padding(.horizontal,9).padding(.vertical,4).background(.white.opacity(0.12),in:Capsule())
                Spacer()
                Button { Task { await model.bell() } } label: {
                    Image(systemName:model.allowed && !model.issue ? "bell.fill":"bell.slash.fill").foregroundStyle(model.allowed && !model.issue ? mint:amber)
                }.help(model.allowed ? "Тестове сповіщення":"Дозволити сповіщення в параметрах macOS")
                Button { Task { await model.refresh() } } label: { Image(systemName:"arrow.clockwise") }.disabled(model.loading).help("Оновити графік")
                Menu {
                    Link("Тернопільобленерго",destination:URL(string:"https://poweron.toe.com.ua/")!)
                    Link("Джерело графіка",destination:source)
                    Button("Завершити роботу") { NSApp.terminate(nil) }
                } label: { Image(systemName:"ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.buttonStyle(.plain)
            ForEach(Array(model.days.enumerated()),id:\.offset) { index, day in
                Divider()
                VStack(alignment:.leading,spacing:7) {
                    HStack {
                        Text(index == 0 ? "Сьогодні":"Завтра").font(.headline)
                        Text(stamp(day.date,"d MMMM")).foregroundStyle(.secondary)
                        Spacer()
                        if index == 0 { Text("Київ  " + stamp(model.now)).monospacedDigit().foregroundStyle(mint) }
                    }
                    HStack(spacing:1) {
                        ForEach(0..<48,id:\.self) { i in
                            RoundedRectangle(cornerRadius:2).fill(day.slots[i] == 2 ? amber : day.slots[i] == 1 ? mint : Color.white.opacity(0.16))
                        }
                    }.frame(height:13)
                    HStack { ForEach(0..<5,id:\.self) { i in
                        if i > 0 { Spacer() }
                        Text(String(format:"%02d",i*6))
                    }}.font(.system(size:10,weight:.medium,design:.monospaced)).foregroundStyle(.secondary)
                    if day.outages.isEmpty {
                        Text(day.slots.contains(0) ? "Немає актуального графіка":"Відключень за графіком немає")
                            .foregroundStyle(day.slots.contains(0) ? Color.white.opacity(0.7):mint)
                    } else {
                        Text(day.outages.map(\.label).joined(separator:"   ·   ")).foregroundStyle(amber).monospacedDigit().fixedSize(horizontal:false,vertical:true)
                    }
                }
            }
            Divider()
            HStack {
                Circle().fill(amber).frame(width:7,height:7)
                Text("Відключення")
                Spacer()
                Text(model.offline ? "Немає зв’язку" : model.loading ? "Оновлення…" : "Перевірено " + (model.checked.map{stamp($0)} ?? "—"))
            }.font(.caption).foregroundStyle(.secondary)
            if model.days.allSatisfy({ $0.slots.allSatisfy { $0 == 0 } }),
               let last = model.feed?.fact.data.keys.compactMap({Double($0)}).max() {
                Text("Останній графік у джерелі — " + stamp(Date(timeIntervalSince1970:last),"dd.MM.yyyy")).font(.caption).foregroundStyle(.secondary)
            }
            if !model.allowed || model.issue {
                Button(model.issue ? "Помилка сповіщень · Перевірити":"Увімкнути сповіщення за 15 хв") { Task { await model.bell() } }.buttonStyle(.plain).foregroundStyle(amber)
            }
        }.padding(18).frame(width:346).background(LinearGradient(colors:[Color(red:0.09,green:0.19,blue:0.22),Color(red:0.06,green:0.09,blue:0.15)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:22))
        .overlay(RoundedRectangle(cornerRadius:22).stroke(.white.opacity(0.14),lineWidth:1))
        .environment(\.colorScheme,.dark)
    }
}

final class DesktopWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    var hasPermissionButton: () -> Bool = { false }
    private var dragAnchor: NSPoint?

    // Window coordinates start at the bottom left. Leave controls to SwiftUI.
    override func sendEvent(_ event: NSEvent) {
        let point = event.locationInWindow
        switch event.type {
        case .leftMouseDown:
            dragAnchor = nil
            let toolbar = point.y >= frame.height - 38 && point.x >= frame.width - 74
            let permission = hasPermissionButton() && point.y < 30 && point.x < 210
            if !toolbar && !permission {
                dragAnchor = point
                return
            }
        case .leftMouseDragged:
            if let anchor = dragAnchor {
                let cursor = convertPoint(toScreen:point)
                setFrameOrigin(NSPoint(x:cursor.x-anchor.x, y:cursor.y-anchor.y))
                return
            }
        case .leftMouseUp:
            if dragAnchor != nil {
                dragAnchor = nil
                saveFrame(usingName:"Ternopil")
                return
            }
        default: break
        }
        super.sendEvent(event)
    }
}
@main
@MainActor final class App: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var window: DesktopWindow!
    let model = Model()
    var host: NSHostingView<Card>!
    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    func resize() {
        let size = NSHostingView(rootView:Card(model:model)).fittingSize
        if window.frame.size == size { return }
        var frame = window.frame
        frame.origin.y = frame.maxY - size.height
        frame.size = size
        window.setFrame(window.constrainFrameRect(frame,to:window.screen),display:true)
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        center.delegate = self
        host = NSHostingView(rootView:Card(model:model))
        if CommandLine.arguments.contains("--preview") {
            let renderer = ImageRenderer(content:Card(model:model))
            if let data = renderer.nsImage?.tiffRepresentation {
                try? NSBitmapImageRep(data:data)?.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:"/tmp/SvitloPreview.png"))
            }
            exit(0)
        }
        host.sizingOptions = []
        let area = NSScreen.main!.visibleFrame
        window = DesktopWindow(contentRect:NSRect(x:area.maxX-370,y:area.maxY-410,width:346,height:390),styleMask:.borderless,backing:.buffered,defer:false)
        window.contentView = host
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = true
        window.isMovableByWindowBackground = false
        window.hasPermissionButton = { [weak model] in model?.allowed != true || model?.issue == true }
        window.level = NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow))+1)
        window.collectionBehavior = [.canJoinAllSpaces,.stationary,.ignoresCycle]
        window.setFrameUsingName("Ternopil", force:true)
        window.setFrameAutosaveName("Ternopil")
        resize()
        window.orderFrontRegardless()
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(wake),name:NSWorkspace.didWakeNotification,object:nil)
        Task {
            async let permission = center.requestAuthorization(options:[.alert,.sound])
            await model.refresh()
            resize()
            _ = try? await permission
            await model.schedule()
            resize()
        }
        Timer.scheduledTimer(withTimeInterval:15,repeats:true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let old = self.model.now
                self.model.now = Date()
                if !kyiv.isDate(old,inSameDayAs:self.model.now) || Date().timeIntervalSince(self.model.checked ?? .distantPast) >= 300 {
                    if !self.model.offline || !kyiv.isDate(old,equalTo:self.model.now,toGranularity:.minute) { await self.model.refresh() }
                } else if !kyiv.isDate(old,equalTo:self.model.now,toGranularity:.minute) {
                    await self.model.schedule()
                }
                self.resize()
            }
        }
    }
    @objc func wake() { Task { await model.refresh(); resize() } }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void) { completionHandler([.banner,.sound,.list]) }
}
