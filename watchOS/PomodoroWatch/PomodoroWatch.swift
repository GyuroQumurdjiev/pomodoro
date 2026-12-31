import SwiftUI
import UserNotifications
import WatchKit
import CryptoKit
import Security
import Combine

typealias Obj = [String: Any]

// Retained for the lifetime of the app, including the frontmost inactive state.
final class AlertDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.sound, .banner, .list])
        if notification.request.identifier.hasPrefix("pomodoro-finish") {
            DispatchQueue.main.async { WKInterfaceDevice.current().play(.notification) }
        }
    }
}
struct SyncError: Error, LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
@MainActor final class Model: ObservableObject {
    @Published var rows: [String: Obj] = [:]
    @Published var timer: Obj = [:]
    @Published var left = 1500
    @Published var selected = "General Work"
    @Published var status = "Local only"
    @Published var key = ""
    @Published var code = ""
    @Published var authURL: URL?
    @Published var challenge = ""
    @Published var busy = false
    @Published var alerts = false
    @Published var alertStatus = "Checking notifications…"
    @Published var palette = UserDefaults.standard.string(forKey:"watch.palette") ?? "Orange" {
        didSet { UserDefaults.standard.set(palette,forKey:"watch.palette") }
    }
    private let alertDelegate = AlertDelegate()
    private var alertJob: Task<Void,Never>?
    private var alertGeneration = 0
    private var verifier = ""
    private var refreshToken = ""
    private var device = UUID().uuidString.lowercased()
    private var clock: Int64 = 0
    private var lastSync = Date.distantPast
    private let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("pomodoro-watch.json")
    private let path = "/pomodoro-v5-state.json"
    private let service = "PomodoroWatch.Dropbox"
    var phase: String { timer["phase"] as? String ?? "Focus" }
    var running: Bool { timer["running"] as? Bool ?? false }
    var pending: Bool { timer["pending"] as? Bool ?? false }
    var duration: Int { timer["duration"] as? Int ?? 1500 }
    var cycle: Int { timer["cycle"] as? Int ?? 0 }
    var tasks: [String] { ["General Work"] + rows.values.compactMap { r in
        guard (r["k"] as? String ?? "").hasPrefix("task:"), let v = r["v"] as? Obj, v["active"] as? Bool == true, let name = v["name"] as? String, name != "General Work" else { return nil }; return name
    }.sorted() }
    var history: [Obj] { rows.values.compactMap { ($0["k"] as? String ?? "").hasPrefix("history:") ? $0["v"] as? Obj : nil } }
    var connected: Bool { !refreshToken.isEmpty }
    func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    func day(_ date: Date = Date()) -> String { let f = DateFormatter(); f.locale = Locale(identifier:"en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f.string(from: date) }
    func value(_ k: String, _ fallback: Int) -> Int { rows[k]?["v"] as? Int ?? fallback }
    func seconds(_ p: String) -> Int { 60 * value("setting:" + (p == "Focus" ? "focusdur" : p == "Short break" ? "shortdur" : "longdur"), p == "Focus" ? 25 : p == "Short break" ? 5 : 15) }
    init() {
        UNUserNotificationCenter.current().delegate = alertDelegate
        if let data = try? Data(contentsOf: file), let obj = (try? JSONSerialization.jsonObject(with: data)) as? Obj {
            rows = obj["rows"] as? [String:Obj] ?? [:]; clock = obj["clock"] as? Int64 ?? 0
            device = obj["device"] as? String ?? device; key = obj["key"] as? String ?? ""; selected = obj["selected"] as? String ?? selected
        }
        let query: Obj = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:"refresh",kSecReturnData as String:true]
        var result: CFTypeRef?; if SecItemCopyMatching(query as CFDictionary,&result) == errSecSuccess, let d = result as? Data { refreshToken = String(data:d,encoding:.utf8) ?? "" }
        status = connected ? "Connected" : "Local only"
        loadTimer()
    }
    func persist() {
        do { let data = try JSONSerialization.data(withJSONObject:["rows":rows,"clock":clock,"device":device,"key":key,"selected":selected]); try data.write(to:file,options:.atomic) }
        catch { status = "Local save failed: " + error.localizedDescription }
    }
    func put(_ k: String,_ v: Any) { clock = max(now(),clock+1); rows[k] = ["k":k,"v":v,"t":clock,"d":device]; persist() }
    func fresh(_ p: String, _ start: Bool = false, _ count: Int? = nil) {
        let n = seconds(p)
        timer = ["phase":p,"duration":n,"remaining":n,"running":start,"pending":false,"cycle":count ?? cycle,"end":start ? now()+Int64(n)*1000 : 0,"sessionId":UUID().uuidString.lowercased(),"finishedAt":0,"selected":selected]
        left = n
    }
    func loadTimer() {
        if let t = rows["timer"]?["v"] as? Obj {
            timer = t
            if let s = t["selected"] as? String, tasks.contains(s) { selected = s }
            if pending, let id = t["sessionId"] as? String, rows["history:"+id] != nil { fresh("Focus") }
        } else { fresh("Focus") }
        let expired = running && (timer["end"] as? Int64 ?? 0) <= now()
        tick()
        if !expired { scheduleAlert() }
    }
    func commit(reschedule: Bool = true) {
        timer["selected"] = selected; put("timer",timer)
        if reschedule { scheduleAlert() }
    }
    func toggle() {
        guard !pending else { return }
        if running { tick(); guard running else { return }; timer["running"] = false; timer["remaining"] = left; timer["end"] = 0 }
        else { timer["running"] = true; timer["end"] = now()+Int64(left)*1000 }
        commit()
    }
    func reset() { fresh("Focus"); commit() }
    func tick() {
        if running {
            let end = timer["end"] as? Int64 ?? now()
            left = max(0,Int(ceil(Double(end-now())/1000)))
            if left == 0 {
                if phase == "Focus" { timer["running"] = false; timer["pending"] = true; timer["remaining"] = 0; timer["end"] = 0; timer["finishedAt"] = end }
                else { fresh("Focus") }
                // The system owns delivery at the deadline. Do not cancel its
                // pending request when the foreground countdown reaches zero.
                commit(reschedule:false)
            }
        } else { left = timer["remaining"] as? Int ?? duration }
    }
    func record(_ task: String, _ n: Int = 1, _ id: String = UUID().uuidString.lowercased(), _ date: Date = Date(), _ label: String = "Manual") {
        guard (1...100).contains(n), tasks.contains(task), rows["history:"+id] == nil else { return }
        put("history:"+id,["date":day(date),"time":ISO8601DateFormatter().string(from:date),"task":task,"n":n,"label":label])
    }
    func assign(_ task: String) {
        guard pending, let id = timer["sessionId"] as? String else { return }
        selected = task
        record(task,1,id,Date(timeIntervalSince1970:Double(timer["finishedAt"] as? Int64 ?? now())/1000),"Focus")
        let next = cycle+1
        fresh(next % max(1,value("setting:cycles",4)) == 0 ? "Long break" : "Short break",true,next); commit()
    }
    func addTask(_ name: String) { let s = name.trimmingCharacters(in:.whitespacesAndNewlines); guard !s.isEmpty,s.count <= 150 else { return }; put("task:"+s,["name":s,"active":true]) }
    func removeTask(_ name: String) { guard name != "General Work" else { return }; put("task:"+name,["name":name,"active":false]); if selected == name { selected = "General Work"; persist() } }
    func count(_ prefix: String) -> Int { history.filter { ($0["date"] as? String ?? "").hasPrefix(prefix) }.reduce(0){$0+($1["n"] as? Int ?? 1)} }
    func requestAlerts() async {
        let center = UNUserNotificationCenter.current()
        do {
            _ = try await center.requestAuthorization(options:[.alert,.sound])
            await checkAlerts()
            if running { scheduleAlert() }
        } catch { alertStatus = "Permission error: " + error.localizedDescription }
    }
    func checkAlerts() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        alerts = settings.authorizationStatus == .authorized
        if !alerts { alertStatus = "Notifications disabled — check Watch settings" }
        else if settings.soundSetting == .disabled { alertStatus = "Notifications on; sound disabled" }
        else { alertStatus = "Notifications allowed" }
    }
    func scheduleAlert() {
        let center = UNUserNotificationCenter.current()
        let deadline = timer["end"] as? Int64 ?? 0
        let isRunning = running
        let session = timer["sessionId"] as? String ?? ""
        let currentPhase = phase
        let id = "pomodoro-finish-" + session + "-" + String(deadline)
        alertGeneration += 1
        let generation = alertGeneration
        let prior = alertJob
        alertJob = Task { @MainActor [weak self] in
            await prior?.value
            guard let self = self, generation == self.alertGeneration else { return }
            let pending = await center.pendingNotificationRequests()
            guard generation == self.alertGeneration else { return }
            // Never remove an alert simply because tick() has reached zero.
            // Only explicit timer changes or reconciliation reach this method.
            if isRunning && deadline <= self.now() { return }
            let obsolete = pending.filter {
                $0.identifier.hasPrefix("pomodoro-finish") && (!isRunning || $0.identifier != id)
            }.map { $0.identifier }
            center.removePendingNotificationRequests(withIdentifiers:obsolete)
            guard isRunning else { return }
            let settings = await center.notificationSettings()
            guard generation == self.alertGeneration else { return }
            self.alerts = settings.authorizationStatus == .authorized
            guard self.alerts else { self.alertStatus = "Allow notifications in Watch settings"; return }
            if pending.contains(where: { $0.identifier == id }) {
                self.alertStatus = "Completion alert scheduled"; return
            }
            let delay = Double(deadline-self.now())/1000
            guard delay > 0 else { return }
            let content = UNMutableNotificationContent()
            content.title = currentPhase == "Focus" ? "Pomodoro complete" : "Break complete"
            content.body = currentPhase == "Focus" ? "Assign your focus session." : "Ready for another focus session."
            content.sound = .default
            let request = UNNotificationRequest(identifier:id,content:content,
                trigger:UNTimeIntervalNotificationTrigger(timeInterval:max(0.1,delay),repeats:false))
            do {
                try await center.add(request)
                if generation == self.alertGeneration {
                    self.alertStatus = "Completion alert scheduled"
                }
            } catch {
                if generation == self.alertGeneration { self.alertStatus = "Alert failed: " + error.localizedDescription }
            }
        }
    }
    func testAlert() async {
        let center = UNUserNotificationCenter.current()
        await checkAlerts()
        guard alerts else { return }
        let c = UNMutableNotificationContent()
        c.title = "Pomodoro test"; c.body = "Sound and haptic test"; c.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier:"pomodoro-finish-test",content:c,
                trigger:UNTimeIntervalNotificationTrigger(timeInterval:10,repeats:false)))
            alertStatus = "Test alert in 10 seconds"
        } catch { alertStatus = "Test failed: " + error.localizedDescription }
    }
    func b64(_ d: Data) -> String { d.base64EncodedString().replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"") }
    func beginAuth() {
        guard !connected, !busy, key.range(of:"^[A-Za-z0-9_-]{8,80}$",options:.regularExpression) != nil else { status = "Enter the public Dropbox app key"; return }
        verifier = UUID().uuidString + UUID().uuidString
        challenge = b64(Data(SHA256.hash(data:Data(verifier.utf8))))
        var u = URLComponents(string:"https://www.dropbox.com/oauth2/authorize")!
        u.queryItems = ["client_id":key,"response_type":"code","token_access_type":"offline","code_challenge":challenge,"code_challenge_method":"S256","scope":"files.metadata.read files.content.read files.content.write"].map{URLQueryItem(name:$0.key,value:$0.value)}
        authURL = u.url; persist()
    }
    func token(_ params: [String:String]) async throws -> Obj {
        var request = URLRequest(url:URL(string:"https://api.dropboxapi.com/oauth2/token")!); request.httpMethod = "POST"; request.timeoutInterval = 30
        request.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn:"-._~")
        request.httpBody = Data(params.map{($0.key.addingPercentEncoding(withAllowedCharacters:allowed) ?? "")+"="+($0.value.addingPercentEncoding(withAllowedCharacters:allowed) ?? "")}.joined(separator:"&").utf8)
        let (d,r) = try await URLSession.shared.data(for:request)
        guard (r as? HTTPURLResponse)?.statusCode == 200, let o = try JSONSerialization.jsonObject(with:d) as? Obj else { throw SyncError(message:"Dropbox authorization failed") }; return o
    }
    func finishAuth() async {
        guard !busy,!connected,!verifier.isEmpty,!code.isEmpty else { return }; busy = true
        do {
            let o = try await token(["grant_type":"authorization_code","code":code.trimmingCharacters(in:.whitespacesAndNewlines),"client_id":key,"code_verifier":verifier])
            guard let refresh = o["refresh_token"] as? String else { throw SyncError(message:"No refresh token") }
            let q: Obj = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:"refresh"]
            SecItemDelete(q as CFDictionary)
            var item = q; item[kSecValueData as String] = Data(refresh.utf8); item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(item as CFDictionary,nil) == errSecSuccess else { throw SyncError(message:"Keychain save failed") }
            refreshToken = refresh; verifier = ""; code = ""; authURL = nil; challenge = ""; persist(); status = "Connected"
        } catch { status = error.localizedDescription }
        busy = false; if connected { await sync() }
    }
    func disconnect() {
        guard !busy else { return }; SecItemDelete([kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:"refresh"] as CFDictionary)
        refreshToken = ""; verifier = ""; authURL = nil; challenge = ""; status = "Local only"
    }
    func request(_ route:String,_ arg:Obj,_ token:String,_ upload:Data? = nil) async throws -> (Data,Int) {
        let content = route == "files/download" || route == "files/upload"
        var r = URLRequest(url:URL(string:(content ? "https://content.dropboxapi.com/2/" : "https://api.dropboxapi.com/2/")+route)!); r.httpMethod = "POST"; r.timeoutInterval = 30
        r.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        let data = try JSONSerialization.data(withJSONObject:arg)
        if content { r.setValue(String(decoding:data,as:UTF8.self),forHTTPHeaderField:"Dropbox-API-Arg"); if let upload = upload { r.setValue("application/octet-stream",forHTTPHeaderField:"Content-Type"); r.httpBody = upload } }
        else { r.setValue("application/json",forHTTPHeaderField:"Content-Type"); r.httpBody = data }
        let (d,response) = try await URLSession.shared.data(for:r); return (d,(response as? HTTPURLResponse)?.statusCode ?? 0)
    }
    func object(_ d:Data) throws -> Obj { guard let o = try JSONSerialization.jsonObject(with:d) as? Obj else { throw SyncError(message:"Invalid Dropbox JSON") }; return o }
    func newer(_ a:Obj,_ b:Obj?) -> Bool { guard let b = b else { return true }; let at = a["t"] as? Int64 ?? 0, bt = b["t"] as? Int64 ?? 0; return at > bt || (at == bt && (a["d"] as? String ?? "") > (b["d"] as? String ?? "")) }
    func validate(_ remote:[String:Obj]) throws {
        for (k,r) in remote {
            guard r["k"] as? String == k, let t = r["t"] as? Int64,t >= 0, r["d"] is String, r["v"] != nil else { throw SyncError(message:"Invalid cloud record; not overwritten") }
            if k.hasPrefix("history:") { guard let v = r["v"] as? Obj, v["date"] is String,v["task"] is String,let n = v["n"] as? Int,(1...100).contains(n) else { throw SyncError(message:"Invalid history") } }
            else if k.hasPrefix("task:") { guard let v = r["v"] as? Obj,v["active"] is Bool, let name = v["name"] as? String,k == "task:"+name else { throw SyncError(message:"Invalid task") } }
            else if k == "timer" { guard let v = r["v"] as? Obj, let p = v["phase"] as? String,["Focus","Short break","Long break"].contains(p),let n = v["duration"] as? Int,(1...10800).contains(n),let l = v["remaining"] as? Int,(0...n).contains(l),v["running"] is Bool,v["pending"] is Bool,v["sessionId"] is String, ["end","cycle","finishedAt"].allSatisfy({ (v[$0] as? Int64 ?? -1) >= 0 }) else { throw SyncError(message:"Invalid timer") } }
            else if ["goal:month","goal:year","setting:focusdur","setting:shortdur","setting:longdur","setting:cycles"].contains(k) { guard let n = r["v"] as? Int, (k.hasPrefix("goal:") ? 0...200000 : 1...180).contains(n) else { throw SyncError(message:"Invalid setting") } }
            else { throw SyncError(message:"Unknown record; cloud left unchanged") }
        }
    }
    func sync() async {
        guard connected,!busy else { return }; busy = true; lastSync = Date(); status = "Syncing…"; defer { busy = false }
        do {
            let o = try await token(["grant_type":"refresh_token","refresh_token":refreshToken,"client_id":key])
            guard let access = o["access_token"] as? String else { throw SyncError(message:"Dropbox access missing") }
            for _ in 0..<5 {
                let (md,ms) = try await request("files/get_metadata",["path":path],access)
                var rev: String?; var remote:[String:Obj] = [:]
                if ms == 200 {
                    let meta = try object(md); guard let revision = meta["rev"] as? String,let size = meta["size"] as? Int,size <= 30*1024*1024 else { throw SyncError(message:"Invalid cloud file") }; rev = revision
                    let (d,s) = try await request("files/download",["path":"rev:"+revision],access)
                    guard s == 200 else { throw SyncError(message:"Download failed") }
                    let doc = try object(d); guard doc["schema"] as? Int == 1,let rr = doc["rows"] as? [String:Obj] else { throw SyncError(message:"Invalid cloud schema") }; remote = rr; try validate(remote)
                } else if ms != 409 || !((try? object(md)["error_summary"] as? String) ?? "").hasPrefix("path/not_found") { throw SyncError(message:"Dropbox metadata error "+String(ms)) }
                var merged = remote; var dirty = false
                for (k,r) in rows where newer(r,merged[k]) { merged[k] = r; dirty = true }
                try validate(merged)
                if dirty {
                    let mode: Any = rev != nil ? [".tag":"update","update":rev!] as Obj : "add"
                    let data = try JSONSerialization.data(withJSONObject:["schema":1,"rows":merged]); guard data.count <= 30*1024*1024 else { throw SyncError(message:"Cloud file too large") }
                    let (_,s) = try await request("files/upload",["path":path,"mode":mode,"autorename":false,"strict_conflict":true,"mute":true],access,data)
                    if s == 409 { continue }; guard s == 200 else { throw SyncError(message:"Upload failed "+String(s)) }
                }
                var changed = false
                for (k,r) in merged { clock = max(clock,r["t"] as? Int64 ?? 0); if newer(r,rows[k]) { rows[k] = r; if k == "timer" { changed = true } } }
                persist(); if changed || (pending && rows["history:"+(timer["sessionId"] as? String ?? "")] != nil) { loadTimer() }
                status = "Synced"; return
            }
            throw SyncError(message:"Conflict; retry sync")
        } catch { status = "Not synced: "+error.localizedDescription }
    }
    func autoSync() async { if Date().timeIntervalSince(lastSync) >= 30 { await sync() } }
}
@main struct PomodoroWatch: App {
    @StateObject private var model = Model()
    var body: some Scene { WindowGroup { Home(m:model) } }
}
struct Home: View {
    @ObservedObject var m: Model
    @Environment(\.scenePhase) var scene
    @State private var newTask = ""
    @State private var manual = 1
    @State private var remove = false
    private let pulse = Timer.publish(every:1,on:.main,in:.common).autoconnect()
    private var accent: Color {
        switch m.palette {
        case "Sage": return Color(red:0.36,green:0.82,blue:0.62)
        case "Ice": return Color(red:0.34,green:0.74,blue:0.98)
        default: return Color(red:1,green:0.48,blue:0.12)
        }
    }
    private var phaseColor: Color { m.phase == "Focus" ? accent : Color(red:0.32,green:0.76,blue:0.92) }
    private var progress: Double { min(1,max(0,1-Double(m.left)/Double(max(1,m.duration)))) }
    var body: some View {
        NavigationStack {
            List {
                timerFace
                    .listRowBackground(Color.clear)
                if m.pending {
                    Section {
                        ForEach(m.tasks,id:\.self) { t in
                            Button { m.assign(t); Task { await m.sync() } } label: { taskLabel(t, icon:"checkmark.circle") }
                        }
                    } header: { Text("Assign focus").font(.system(size:12,weight:.semibold)) }
                } else {
                    NavigationLink { taskChoices } label: { taskLabel(m.selected,icon:"folder") }
                    HStack(spacing:6) {
                        Button { m.toggle(); Task { await m.sync() } } label: {
                            Label(m.running ? "Pause" : "Start",systemImage:m.running ? "pause.fill" : "play.fill")
                                .font(.system(size:14,weight:.semibold)).frame(maxWidth:.infinity,minHeight:36)
                        }.buttonStyle(.borderedProminent).tint(accent).foregroundStyle(.black)
                        Button { m.reset(); Task { await m.sync() } } label: {
                            Image(systemName:m.phase == "Focus" ? "arrow.counterclockwise" : "xmark")
                                .font(.system(size:14,weight:.semibold)).frame(width:30).frame(minHeight:36)
                        }.buttonStyle(.bordered).accessibilityLabel(m.phase == "Focus" ? "Reset" : "Cancel break")
                    }.listRowBackground(Color.clear)
                }
                NavigationLink { stats } label: { menuLabel("Activity", "chart.bar.xaxis") }
                NavigationLink { taskPage } label: { menuLabel("Tasks & manual","checklist") }
                NavigationLink { settings } label: { menuLabel("Settings & Dropbox","gearshape") }
                Text(m.status).font(.system(size:11)).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }.navigationTitle("Kvantodoro")
        }
        .tint(accent)
        .task { await m.requestAlerts(); m.tick(); await m.sync() }
        .onReceive(pulse) { _ in
            if scene == .active { m.tick(); Task { await m.autoSync() } }
        }
        .onChange(of:scene) { _,v in
            if v == .active { m.tick(); Task { await m.checkAlerts(); await m.sync() } }
        }
    }
    var timerFace: some View {
        VStack(spacing:3) {
            ZStack {
                Circle().stroke(phaseColor.opacity(0.16),lineWidth:8)
                Circle().trim(from:0,to:progress)
                    .stroke(phaseColor,style:StrokeStyle(lineWidth:8,lineCap:.round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing:2) {
                    Text(m.pending ? "COMPLETE" : m.phase.uppercased())
                        .font(.system(size:10,weight:.semibold)).tracking(0.5).foregroundStyle(phaseColor)
                    Text(String(format:"%02d:%02d",m.left/60,m.left%60))
                        .font(.system(size:33,weight:.semibold,design:.rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                    Text(m.pending ? "Assign session" : m.running ? "IN PROGRESS" : "READY / PAUSED")
                        .font(.system(size:9,weight:.medium)).foregroundStyle(.secondary)
                }.padding(12)
            }.aspectRatio(1,contentMode:.fit).frame(maxWidth:145).frame(maxWidth:.infinity)
                .padding(.vertical,4)
                .accessibilityLabel("\(m.phase), \(m.left/60) minutes \(m.left%60) seconds remaining")
            Text("\(m.count(m.day())) today · cycle \(m.cycle % max(1,m.value("setting:cycles",4)) + 1)/\(m.value("setting:cycles",4))")
                .font(.system(size:11)).foregroundStyle(.secondary)
        }.padding(.vertical,4)
    }
    func taskLabel(_ name:String,icon:String) -> some View {
        HStack(spacing:7) {
            Image(systemName:icon).foregroundStyle(accent).font(.system(size:12))
            Text(name).font(.system(size:13,weight:.medium)).lineLimit(2)
                .fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
        }.padding(.vertical,7).frame(minHeight:38,alignment:.leading)
    }
    func menuLabel(_ name:String,_ icon:String) -> some View {
        Label(name,systemImage:icon).font(.system(size:13,weight:.medium))
            .padding(.vertical,5).frame(minHeight:34,alignment:.leading)
    }
    var taskChoices: some View {
        List {
            ForEach(m.tasks,id:\.self) { t in
                Button {
                    m.selected = t; m.persist()
                } label: {
                    HStack {
                        Text(t).font(.system(size:13)).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                        if m.selected == t { Image(systemName:"checkmark").foregroundStyle(accent) }
                    }.frame(minHeight:38)
                }
            }
        }.navigationTitle("Select task")
    }
    var stats: some View {
        List {
            Text("Today: \(m.count(m.day()))")
            Text("Month: \(m.count(String(m.day().prefix(7)))) / \(m.value("goal:month",0))")
            Text("Year: \(m.count(String(m.day().prefix(4)))) / \(m.value("goal:year",0))")
            Section("Last 7 days") {
                ForEach(0..<7,id:\.self) { i in
                    let d = m.day(Calendar.current.date(byAdding:.day,value:-i,to:Date()) ?? Date())
                    HStack { Text(String(d.suffix(5))); Spacer(); Text("\(m.count(d))") }
                }
            }
            Section("By task") {
                ForEach(m.tasks,id:\.self) { t in
                    HStack { Text(t); Spacer(); Text(String(m.history.filter{ $0["task"] as? String == t }.reduce(0){$0+($1["n"] as? Int ?? 1)})) }
                }
            }
        }.font(.system(size:13)).navigationTitle("Activity")
    }
    var taskPage: some View {
        List {
            NavigationLink { taskChoices } label: { taskLabel(m.selected,icon:"folder") }
            NavigationLink {
                numberEditor("Manual count",value:$manual,range:1...100)
            } label: { valueRow("Count",manual) }
            Button("Record manually") { m.record(m.selected,manual); Task { await m.sync() } }
            TextField("New task",text:$newTask)
            Button("Add task") { m.addTask(newTask); newTask = ""; Task { await m.sync() } }
            Button("Remove selected",role:.destructive) { remove = true }.disabled(m.selected == "General Work")
        }.font(.system(size:13)).navigationTitle("Tasks")
        .confirmationDialog("Remove task? History is retained.",isPresented:$remove){
            Button("Remove",role:.destructive){m.removeTask(m.selected); Task{await m.sync()}}
        }
    }
    func valueRow(_ name:String,_ value:Int) -> some View {
        HStack { Text(name); Spacer(minLength:4); Text(String(value)).monospacedDigit().foregroundStyle(accent) }
            .font(.system(size:13)).padding(.vertical,5).frame(minHeight:34)
    }
    func setting(_ name:String,_ k:String,_ fallback:Int,_ range:ClosedRange<Int>) -> some View {
        NavigationLink {
            numberEditor(name,value:Binding(get:{m.value(k,fallback)},set:{
                m.put(k,$0)
                if k.hasPrefix("setting:") && !m.running && !m.pending { m.reset() }
            }),range:range)
        } label: { valueRow(name,m.value(k,fallback)) }
    }
    func numberEditor(_ name:String,value:Binding<Int>,range:ClosedRange<Int>) -> some View {
        // The Crown is reserved for numeric adjustment only on this dedicated page.
        let crown = Binding<Double>(get:{Double(value.wrappedValue)},set:{v in
            let n = min(range.upperBound,max(range.lowerBound,Int(v.rounded())))
            if n != value.wrappedValue { value.wrappedValue = n }
        })
        return VStack(spacing:12) {
            Text(name).font(.system(size:13))
            Text(String(value.wrappedValue)).font(.system(size:33,weight:.semibold,design:.rounded))
                .monospacedDigit().foregroundStyle(accent)
            HStack {
                Button { if value.wrappedValue > range.lowerBound { value.wrappedValue -= 1 } } label: { Image(systemName:"minus") }
                Button { if value.wrappedValue < range.upperBound { value.wrappedValue += 1 } } label: { Image(systemName:"plus") }
            }.buttonStyle(.bordered)
            Text("Turn Crown to adjust").font(.system(size:10)).foregroundStyle(.secondary)
        }.focusable().digitalCrownRotation(crown,from:Double(range.lowerBound),through:Double(range.upperBound),by:1,sensitivity:.medium,isContinuous:false,isHapticFeedbackEnabled:true)
    }
    var settings: some View {
        List {
            Section("Timer") {
                setting("Focus min","setting:focusdur",25,1...180)
                setting("Short min","setting:shortdur",5,1...180)
                setting("Long min","setting:longdur",15,1...180)
                setting("Cycles","setting:cycles",4,1...180)
            }
            Section("Alerts") {
                Button("Enable alerts"){Task{await m.requestAlerts()}}
                Button("Test alert (10 sec)"){Task{await m.testAlert()}}
                Text(m.alertStatus).font(.system(size:11)).foregroundStyle(.secondary)
            }
            Section("Appearance") {
                ForEach(["Orange","Sage","Ice"],id:\.self) { name in
                    Button { m.palette = name } label: {
                        HStack { Text(name); Spacer(); if m.palette == name { Image(systemName:"checkmark").foregroundStyle(accent) } }
                    }
                }
            }
            Section("Goals") {
                setting("Month","goal:month",0,0...200000)
                setting("Year","goal:year",0,0...200000)
            }
            Section("Dropbox") {
                if m.connected { Button("Sync now"){Task{await m.sync()}}; Button("Disconnect",role:.destructive){m.disconnect()} }
                else {
                    TextField("Public app key",text:$m.key)
                    Button("Connect Dropbox"){m.beginAuth()}
                    if let url = m.authURL {
                        Link("Open Dropbox",destination:url)
                        Text("Or open the pairing page on your phone and enter the key and challenge.").font(.system(size:11))
                        Text(m.challenge).font(.system(size:10,design:.monospaced))
                        TextField("Authorization code",text:$m.code)
                        Button("Finish connection"){Task{await m.finishAuth()}}
                    }
                }
                Text(m.status).font(.system(size:11))
            }
            Section("About") {
                Text("Pomodoro • Open source (MIT)")
                Link("Source & privacy",destination:URL(string:"https://gyuroqumurdjiev.github.io/pomodoro/watchOS/privacy.html")!)
            }
        }.font(.system(size:13)).navigationTitle("Settings")
    }
}
