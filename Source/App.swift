import SwiftUI
import AppKit
let ink=Color(red:0.14,green:0.15,blue:0.15)
let dim=Color(red:0.38,green:0.39,blue:0.38)
let paper=Color(red:0.962,green:0.956,blue:0.931)
let rail=Color(red:0.912,green:0.905,blue:0.88)
let line=ink.opacity(0.15)
let orange=Color(red:0.94,green:0.32,blue:0.095)
let oxide=Color(red:0.72,green:0.216,blue:0.04)
let monitor=Color(red:0.104,green:0.127,blue:0.131)
let glow=Color(red:1,green:0.47,blue:0.21)
func mono(_ size:CGFloat=12)->Font{ .system(size:size,weight:.medium,design:.monospaced) }
struct Key:ButtonStyle{
    var on=false
    var dark=false
    func makeBody(configuration c:Configuration)->some View{
        c.label.font(.system(size:13,weight:.medium)).lineLimit(1)
            .padding(.horizontal,14).frame(height:34)
            .background(on ? orange : (dark ? ink:Color.white.opacity(0.46)),in:RoundedRectangle(cornerRadius:7))
            .foregroundStyle(on || dark ? Color.white:ink)
            .overlay(RoundedRectangle(cornerRadius:7).stroke(line,lineWidth:0.8))
            .opacity(c.isPressed ? 0.7:1).offset(y:c.isPressed ? 1:0)
    }
}
struct TagText:View{
    let label:String
    init(_ s:String){label=s}
    var body:some View{Text(label).font(mono(11)).tracking(1.1).foregroundStyle(dim)}
}
struct MeterRow:View{
    @ObservedObject var r:Readings
    var body:some View{
        ForEach(0..<2,id:\.self){ ch in
            HStack(spacing:8){
                Text(ch==0 ? "L":"R").font(mono(11)).foregroundStyle(dim)
                GeometryReader{ g in
                    let w=g.size.width/24
                    let v=20*log10(max(0.00001,Double(r.levels[ch])))
                    HStack(spacing:2){
                        ForEach(0..<24,id:\.self){ i in
                            Rectangle().fill(v > Double(i*2-48) ? (i>20 ? orange:ink):ink.opacity(0.12)).frame(width:w-2)
                        }
                    }
                }.frame(height:8)
            }
        }
    }
}
struct Readout: View {
    @ObservedObject var readings: Readings
    func level(_ index:Int)->String {
        let v=readings.levels[index]
        return v>0.0001 ? String(format:"%.1f",20*log10f(v)):"—"
    }
    var body:some View {
        Grid(alignment:.trailing,horizontalSpacing:14,verticalSpacing:5) {
            GridRow {Text("dBFS"); Text("L"); Text("R")}
            GridRow {Text("输入");Text(level(2));Text(level(3))}
            GridRow {Text("输出");Text(level(0));Text(level(1))}
        }.font(mono(11)).foregroundStyle(dim).monospacedDigit()
    }
}
struct Side:View{
    @ObservedObject var m:Studio
    var body:some View{
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:9){
                Image(systemName:"waveform").font(.system(size:21,weight:.bold)).foregroundStyle(.white)
                    .frame(width:35,height:35).background(orange,in:RoundedRectangle(cornerRadius:9))
                VStack(alignment:.leading,spacing:0){
                    Text("声场").font(.system(size:21,weight:.heavy))
                    Text("STEREOLAB").font(mono(10)).tracking(1.6)
                }
            }.padding(.leading,10).padding(.bottom,34)
            ForEach(titles.indices,id:\.self){i in
                if i==4 {Divider().padding(.vertical,17)}
                Button{m.panel=i}label:{
                    HStack(spacing:12){
                        Image(systemName:symbols[i]).font(.system(size:16,weight:.medium))
                            .frame(width:22)
                        Text(titles[i]).font(.system(size:14,weight:.medium))
                        Spacer()
                        if i==m.panel{Circle().fill(glow).frame(width:6,height:6)}
                    }.padding(.horizontal,12).frame(height:43)
                        .foregroundStyle(i==m.panel ? .white:ink)
                        .background(i==m.panel ? ink:Color.clear,in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.bottom,4)
            }
            Spacer(minLength:20)
            VStack(alignment:.leading,spacing:12){
                Readout(readings:m.meters)
                VStack(spacing:2){MeterRow(r:m.meters)}
                Divider()
                HStack{Text("前级增益");Spacer();Text(String(format:"%.1f dB",m.gain)).font(mono(12))}
                Slider(value:$m.gain,in:-40...0,step:0.5).labelsHidden().controlSize(.small).accessibilityLabel("前级增益")
                HStack{Text("−40");Spacer();Text("0")}.foregroundStyle(dim).font(mono(10))
            }.padding(.horizontal,9)
        }.padding(.horizontal,15).padding(.top,49).padding(.bottom,25).frame(width:194)
            .background(rail)
    }
}
struct TimeBox:View{
    @ObservedObject var meter:Readings
    var body:some View{
        Text(clock(meter.elapsed)+(meter.length>0 ? " / "+clock(meter.length):"")).font(mono(12))
    }
}
struct Transport:View{
    @ObservedObject var m:Studio
    @State private var showPath=false
    @State private var localPath=""
    var body:some View{
        VStack(spacing:9){
            HStack(spacing:12){
                Menu{
                    ForEach(sources.indices,id:\.self){i in
                        Button(sources[i]){if i==1 {m.choose()} else {m.change(i)}}
                    }
                    Divider()
                    Button("输入本地路径…"){localPath="";showPath=true}
                }label: {
                    Label(sources[m.source],systemImage:["pianokeys","music.note","macwindow","waveform"][m.source])
                }.menuStyle(.borderlessButton).fixedSize().padding(.horizontal,9).frame(minWidth:120,minHeight:34).background(rail,in:RoundedRectangle(cornerRadius:7))
                if m.source==1 {
                    Button{m.choose()}label:{ Text(m.file?.lastPathComponent ?? "选择音乐").lineLimit(1).truncationMode(.middle) }.buttonStyle(.plain).help("更换文件")
                }else if !m.active {
                    Text(["电钢琴 · 循环试听","","各播放器实时处理","仅播放左右耳音调"][m.source]).foregroundStyle(dim).lineLimit(1)
                }
                if m.active {TimeBox(meter:m.meters)}
                Spacer(minLength:1)
                if m.active && m.limit>0{Text(clock(Double(m.remaining))).font(mono()).foregroundStyle(oxide)}
                else {
                    Menu{
                        ForEach([0,5,10,15,25,30,45,60,90],id:\.self){i in
                            Button(i==0 ? "不定时":"\(i) 分钟"){m.limit=i}
                        }
                    }label:{Label(m.limit==0 ? "定时":"\(m.limit) min",systemImage:"timer")}
                        .menuStyle(.borderlessButton).fixedSize().disabled(m.active).help("到时淡出并停止处理，系统播放器将继续原声播放")
                }
                if m.source==1 && m.active {Button(m.paused ? "继续":"暂停"){m.pause()}.buttonStyle(Key())}
                if m.source != 3{
                    Button(m.bypass ? "恢复音效":"旁通"){m.bypass.toggle()}.buttonStyle(Key(dark:m.bypass)).help("保留前级增益，切回原始声音")
                }
                Button{if m.active {m.stop()}else{m.start()}}label:{
                    Label(m.active ? "停止":(m.source==2 ? "启用":"播放"),systemImage:m.active ? "stop.fill":"play.fill").frame(minWidth:68)
                }.buttonStyle(Key(on:!m.active,dark:m.active)).keyboardShortcut(.return,modifiers:.command)
            }
            if !m.message.isEmpty{
                Text(m.message).foregroundStyle(oxide).font(.system(size:12)).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.padding(.horizontal,26).padding(.vertical,18).background(paper)
            .alert("打开本地音乐",isPresented:$showPath){
                TextField("音频文件的完整路径",text:$localPath)
                Button("取消",role:.cancel){localPath=""}
                Button("打开"){
                    m.selectPath(localPath)
                    localPath=""
                }
            }message:{
                Text("在访达中选中文件，按 ⌥⌘C 复制路径，再粘贴到这里。也可把音乐文件直接拖到声场窗口。")
            }
            .alert("启用系统声音处理？",isPresented:$m.confirmSystem){
                Button("取消",role:.cancel){}
                Button("启用处理"){m.begin()}
            }message:{
                Text("先调低耳机音量。macOS 可能询问系统录音权限。声场实时处理其他应用的声音，不保存或上传。停止、退出或定时结束时，原播放器会立即恢复原音量并继续播放。")
            }
    }
}
struct StudioView:View{
    @ObservedObject var m:Studio
    @StateObject var headset=Headset()
    var body:some View{
        HStack(spacing:0){
            Side(m:m)
            Divider()
            VStack(spacing:0){
                HStack(spacing:12){
                    Circle().fill(m.active && !m.paused ? orange:dim.opacity(0.45)).frame(width:7,height:7)
                    Text(m.active ? (m.paused ? "暂停":(m.bypass ? "旁通":"运行中")):"待机").font(.system(size:12,weight:.medium))
                    Rectangle().fill(line).frame(width:1,height:13)
                    Image(systemName:"speaker.wave.2").foregroundStyle(dim)
                    Text(m.device).font(.system(size:12)).lineLimit(1)
                    if m.rate>0 {Text(String(format:"%g kHz",m.rate/1000)).font(mono(11)).foregroundStyle(dim)}
                    Spacer()
                    Menu{
                        ForEach(factory+m.customs){p in Button(p.name){m.apply(p)}}
                        Divider();Button("管理预设"){m.panel=4}
                    }label:{Label(m.preset,systemImage:"slider.horizontal.3")}.fixedSize().menuStyle(.borderlessButton)
                }.frame(height:52).padding(.horizontal,28)
                Divider()
                ScrollView{
                    VStack(alignment:.leading,spacing:20){
                        HStack(alignment:.firstTextBaseline){
                            Text(titles[m.panel]).font(.system(size:26,weight:.bold))
                            Spacer()
                            TagText(["PARAMETRIC EQ","CHANNEL MATRIX","ACOUSTICS","BINAURAL BEATS","PRESETS","MOMENTUM 4"][m.panel])
                        }
                        switch m.panel {
                        case 0:Equalizer(m:m)
                        case 1:Matrix(m:m)
                        case 2:Spaces(m:m)
                        case 3:Beats(m:m)
                        case 4:Library(m:m)
                        default:Hardware(h:headset)
                        }
                    }.padding(.horizontal,28).padding(.top,20).padding(.bottom,18)
                }.id(m.panel)
                Divider()
                Transport(m:m)
            }
        }.frame(minWidth:982,minHeight:718)
            .background(paper).foregroundStyle(ink).tint(orange).preferredColorScheme(.light)
            .dropDestination(for:URL.self){ urls,_ in
                guard urls.count==1, let url=urls.first,url.isFileURL,
                      (url.host ?? "").isEmpty || url.host=="localhost" else{return false}
                return m.selectPath(url.path)
            }
    }
}
#if !TEST_MODEL
@main @MainActor struct StereoLab:App{
    @StateObject private var model=Studio()
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    var body:some Scene{
        Window("声场 · StereoLab",id:"studio"){
            StudioView(m:model)
                .onAppear{delegate.model=model;delegate.setup()}
                .onDisappear{model.save();model.stop()}
        }.windowStyle(.hiddenTitleBar).defaultSize(width:1080,height:765)
            .windowResizability(.contentMinSize)
    }
}
@MainActor final class Delegate:NSObject,NSApplicationDelegate{
    weak var model:Studio?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
    func applicationWillTerminate(_ notification:Notification){model?.save();labStop()}
    func setup(){
        guard let k=CommandLine.arguments.firstIndex(of:"--screens"),CommandLine.arguments.indices.contains(k+1) else{return}
        let dir=URL(fileURLWithPath:CommandLine.arguments[k+1])
        DispatchQueue.main.asyncAfter(deadline:.now()+0.65){self.snapshot(0,dir)}
    }
    func snapshot(_ i:Int,_ folder:URL){
        guard i<6,let m=model else{NSApp.terminate(nil);return}
        if i==0 {m.apply(factory[1])}
        m.panel=i
        if i==2 {m.sound.room=2}
        DispatchQueue.main.asyncAfter(deadline:.now()+0.35){
            if let w=NSApp.windows.first(where:{$0.contentView != nil && $0.frame.width>950}),
               let view=w.contentView,let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds){
                view.cacheDisplay(in:view.bounds,to:rep)
                let data=rep.representation(using:.png,properties:[:])
                try? data?.write(to:folder.appendingPathComponent("panel-\(i).png"))
            }
            self.snapshot(i+1,folder)
        }
    }
}
#endif
