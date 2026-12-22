import SwiftUI
import UniformTypeIdentifiers

let bandHz: [Double] = [50,100,250,500,1000,2500,6000,12000]
let rooms = ["关闭", "录音室", "音乐厅", "影院", "爵士俱乐部", "宽阔声场"]
let sources = ["内置试听", "本地音乐", "系统声音", "纯节拍"]
let titles = ["均衡器", "声道控制", "空间音效", "双耳节拍", "预设库", "耳机控制"]
let symbols = ["slider.vertical.3","arrow.left.arrow.right","cube","waveform","square.grid.2x2","headphones"]
func clock(_ s: Double) -> String { String(format:"%02d:%02d",max(0,Int(s))/60,max(0,Int(s))%60) }
func hz(_ v: Double) -> String {
    v < 1000 ? String(format:"%.0f",v) : String(format:"%gk",(v/10).rounded()/100)
}
struct Sound: Codable, Equatable {
    var frequencies = bandHz, q = Array(repeating: 1.0, count: 8)
    var left = Array(repeating: 0.0,count:8), right = Array(repeating: 0.0,count:8)
    var balance=0.0, width=100.0, cross=0.0, delayL=0.0, delayR=0.0
    var swap=false, room=0, wet=20.0
    var beatOn=false, beat=10.0, base=200.0, tone = -34.0, noise = -80.0
    var bands: [Band] {
        (0..<8).map { Band(frequency: Float(frequencies[$0]), q:Float(q[$0]),left:Float(left[$0]),right:Float(right[$0])) }
    }
    var valid: Bool {
        func inBounds(_ values:[Double], _ r:ClosedRange<Double>)->Bool {values.count==8 && values.allSatisfy(r.contains)}
        return inBounds(frequencies,20...18000) && inBounds(q,0.3...5) && inBounds(left,-12...12) && inBounds(right,-12...12)
            && (-100...100).contains(balance) && (0...180).contains(width) && (0...45).contains(cross)
            && (0...30).contains(delayL) && (0...30).contains(delayR) && rooms.indices.contains(room)
            && (0...80).contains(wet) && (0.5...40).contains(beat) && (80...500).contains(base)
            && (-60 ... -22).contains(tone) && (-80 ... -12).contains(noise)
    }

}
struct Preset: Codable, Equatable, Identifiable {
    let name: String
    var sound: Sound
    var id:String { name }
    init(_ name:String, _ values:[Double], _ width:Double=100, _ room:Int=0, _ wet:Double=20, beat: Double?=nil){
        self.name=name
        sound=Sound()
        sound.left=values;sound.right=values;sound.width=width;sound.room=room;sound.wet=wet
        if let beat {sound.beatOn=true;sound.beat=beat}
    }
    init(name:String,sound:Sound){self.name=name;self.sound=sound}
}
let factory:[Preset] = [
    Preset("原声", [0,0,0,0,0,0,0,0]),
    Preset("清晰人声", [-3,-2,-1,0,1,2,1,0]),
    Preset("古典", [0,-1,-1,0,0,1,1.5,2],110,2,12),
    Preset("爵士", [1,1,0,0,1.5,1,0.5,-1],98,4,16),
    Preset("摇滚", [2,1,-1,-1,0,1.5,1,1],106),
    Preset("电影", [3,2,0,-1,0,2,1,0],120,3,24),
    Preset("阅读", [-2,-1,0,0,0,-1,-2,-3],92,0,20,beat:10),
    Preset("冥想", [0,0,0,0,0,-1,-1,-2],100,2,12,beat:6)
]
struct Saved:Codable {
    var sound:Sound
    var custom:[Preset]
    var gain:Double
}
@MainActor final class Readings: ObservableObject {
    @Published var bins=[Float](repeating:0,count:56)
    @Published var levels:[Float]=[0,0,0,0]
    @Published var elapsed=0.0
    @Published var length=0.0
    func clearSignal(){
        levels=[0,0,0,0];bins=[Float](repeating:0,count:56)
    }
    func reset(){
        clearSignal();elapsed=0;length=0
    }
    func poll(){
        var b=[Float](repeating:0,count:56), l:[Float]=[0,0,0,0], t=0.0, d=0.0
        labMeters(&l,&b,56,&t,&d)
        bins=zip(b,bins).map{max($0,$1*0.84)}
        levels=zip(l,levels).map{max($0,$1*0.82)}
        elapsed=t;length=d
    }
}
@MainActor final class Studio:ObservableObject {
    @Published var panel=0
    @Published var band=4
    @Published var channel=0
    @Published var sound=Sound(){didSet{ update() }}
    @Published var gain = -8.0 {didSet{update()}}
    @Published var bypass=false {didSet{update()}}
    @Published var customs:[Preset]=[] {didSet{saveSoon()}}
    @Published var device="读取输出中"
    @Published var rate=0.0
    @Published var source=0
    @Published var active=false
    @Published var paused=false
    @Published var file:URL?
    @Published var message=""
    @Published var confirmSystem=false
    @Published var limit=0
    @Published var remaining=0
    let meters=Readings()
    let qa=CommandLine.arguments.contains("--screens")
    private var timer:Timer?, saver:Timer?, polls=0
    private(set) var fade=1.0
    private var startTime=0.0, pausedAt=0.0
    private var now:Double {ProcessInfo.processInfo.systemUptime}
    var preset:String { (factory+customs).first{$0.sound == sound}?.name ?? "自定义" }
    init(){
        if !qa, let data=UserDefaults.standard.data(forKey:"studio.v1"),
           let s=try? JSONDecoder().decode(Saved.self,from:data),s.sound.valid,(-40...0).contains(s.gain){
            sound=s.sound;customs=s.custom.filter{$0.sound.valid};gain=s.gain
        }
        channel=sound.left==sound.right ? 0:1
        readDevice()
        timer=Timer(timeInterval:0.066,repeats:true){ [weak self] _ in MainActor.assumeIsolated{self?.tick()} }
        RunLoop.main.add(timer!,forMode:.common)
    }
    func save(){
        if qa{return}
        if let data=try? JSONEncoder().encode(Saved(sound:sound,custom:customs,gain:gain)){
            UserDefaults.standard.set(data,forKey:"studio.v1")
        }
    }
    func saveSoon(){
        saver?.invalidate()
        saver=Timer.scheduledTimer(withTimeInterval:0.4,repeats:false){[weak self] _ in
            MainActor.assumeIsolated {self?.save()}
        }
    }
    func readDevice(){
        var text=[CChar](repeating:0,count:512), sr=0.0
        labDevice(&text,512,&sr)
        let newName=sr==0 ? "没有可用输出" : String(cString:text)
        if device != newName {device=newName}
        if rate != sr {rate=sr}
    }
    func update(persist:Bool=true){
        let s=sound
        let mix=Mix(level:Float(gain+20*log10(max(fade,0.00001))),pan:Float(s.balance/100),
                    width:Float(s.width/100),delayLeft:Float(s.delayL),delayRight:Float(s.delayR),
                    blend:Float(s.cross/100),swap:s.swap ? 1:0,bypass:bypass ? 1:0,
                    room:Float(s.room),mix:Float(s.wet/100),carrier:Float(s.base),
                    beat:Float(s.beat),tone:s.beatOn ? Float(s.tone):-90,noise:s.beatOn ? Float(s.noise):-90)
        labUpdate(mix,s.bands)
        if persist{saveSoon()}
    }
    func apply(_ p:Preset){
        sound=p.sound;channel=sound.left==sound.right ? 0:1;bypass=false
        if source==3 && !sound.beatOn {stop();source=0}
    }
    func resetEQ(){
        var s=sound;s.left=Sound().left;s.right=s.left;s.frequencies=bandHz;s.q=Sound().q;sound=s;channel=0
    }
    func selectFile(_ url:URL?){
        guard let url, url.isFileURL else{return}
        change(1)
        file=url
    }
    @discardableResult
    func selectPath(_ input:String)->Bool {
        let path=(input.trimmingCharacters(in:.whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard path.hasPrefix("/"), !path.hasPrefix("//"), !path.utf8.contains(0) else{
            message="请输入本地音频文件的完整路径。"
            return false
        }
        let url=URL(fileURLWithPath:path)
        guard UTType(filenameExtension:url.pathExtension)?.conforms(to:.audio)==true,
              (try? url.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile)==true,
              FileManager.default.isReadableFile(atPath:path) else{
            message="请选择可读取的本地音频文件。"
            return false
        }
        selectFile(url)
        return true
    }
    func choose(){
        let studioWindow = NSApp.windows.first { $0.isVisible && $0.canBecomeMain && $0.sheetParent == nil }
        guard let window=NSApp.mainWindow ?? studioWindow ?? NSApp.keyWindow else{
            message="请将声场窗口置前，再选择音乐。"
            return
        }
        guard window.attachedSheet == nil else{return}
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // Let the source menu finish tracking before presenting the sheet.
        DispatchQueue.main.async { [weak self, weak window] in
            guard let window, window.isVisible, window.attachedSheet == nil else{return}
            let p=NSOpenPanel()
            p.canChooseFiles=true
            p.canChooseDirectories=false
            p.allowsMultipleSelection=false
            p.allowedContentTypes=[.audio]
            p.prompt="选择音乐"
            p.beginSheetModal(for:window){ [weak self] result in
                self?.selectFile(result == .OK ? p.url : nil)
            }
        }
    }
    func change(_ n:Int){
        stop();source=n
        if n==3 {sound.beatOn=true;bypass=false;panel=3}
    }
    func start(){
        guard !qa else{return}
        if source==1 && file==nil {choose();return}
        if source==2 {confirmSystem=true;return}
        begin()
    }
    func begin(){
        guard !qa && !active else{return}
        message=""
        if source==3 {sound.beatOn=true;bypass=false}
        if source==2 {bypass=false}
        fade=1;update(persist:false)
        let code=labStart(Int32(source),file?.path ?? "")
        if code != 0 {fail(code);return}
        active=true;startTime=now;remaining=limit*60
    }
    func pause(){
        if !active || source != 1 {return}
        paused.toggle();labPause(paused ? 1:0)
        if paused {pausedAt=now;meters.clearSignal()} else {startTime+=now-pausedAt}
    }
    func stop(){
        if active {labStop()}
        active=false;paused=false;message="";meters.reset();fade=1;remaining=0
    }
    func fail(_ code:Int32){
        stop()
        switch code {
        case -1:message="播放完毕"
        case 1,2:message="无法打开双声道输出，请检查「系统设置 → 声音」。"
        case 3:message="无法读取文件，请换用未受保护的音频文件。"
        case 4:message="无法隔离本应用声音，已停止处理。"
        case 5:message="没有接收到系统音频，请检查「隐私与安全性 → 屏幕与系统录音」并重新打开声场。"
        case 6:message="当前输出格式不兼容，请使用双声道立体声。"
        case 7:message="创建临时音频设备失败，已恢复原输出。"
        case 9:message="输出设备或采样率已改变，处理已停止。请确认输出后重新开始。"
        default:message="音频流已中断，请重新开始。"
        }
    }
    func tick(){
        polls+=1
        if polls%24==0 {readDevice()}
        guard active else{return}
        if polls%4==0 || source==1 {
            let code=labStatus()
            if code==10 {
                if message.isEmpty {message="等待系统声音。若播放器正在播放，请检查「隐私与安全性 → 屏幕与系统录音」。"}
            }else if code != 0 {fail(code);return}
            else if !message.isEmpty {message=""}
        }
        if paused{return}
        meters.poll()
        if limit>0 {updateTimer(elapsed:now-startTime)}
    }
    func updateTimer(elapsed:Double){
        guard active, !paused, limit>0 else{return}
        let left=Double(limit*60)-elapsed
        if left<=0 {stop();message="定时结束";return}
        if Int(ceil(left)) != remaining {remaining=Int(ceil(left))}
        if left<3 {fade=left/3;update(persist:false)}
    }
}
