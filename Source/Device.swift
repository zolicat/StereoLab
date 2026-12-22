import SwiftUI
import MomentumBluetooth
import MomentumCore
import IOBluetooth

enum HeadsetSelection {
    static func select(_ paired:[MomentumHeadsetCandidate]) throws -> String {
        let online=paired.filter(\.isConnected)
        if online.isEmpty && !paired.isEmpty {throw MomentumBluetoothError.notConnected}
        return try MomentumHeadsetAddressResolver.resolve(online)
    }
}
@MainActor final class Headset:ObservableObject {
    @Published var devices:MomentumSnapshot?
    @Published var controls:MomentumControlsSnapshot?
    @Published var busy=false
    @Published var note="请先在 Mac 蓝牙设置里连接 MOMENTUM 4。"
    @Published var eq:[Double]=[]
    @Published var amount=0.0
    private var client:MomentumHeadsetClient?
    var version:String { client?.firmware?.version ?? "未知" }
    var eqState:String { client?.eqState ?? "" }
    var writable:Bool {client?.firmware?.kind == .sliders}
    func accept(_ c:MomentumControlsSnapshot){
        amount=Double(c.transparencyLevel)
        eq=MomentumControlPresentation.gains(bandCount:Int(c.eqConfig.bandCount),bands:c.eqBands)
        controls=c
    }
    func action(_ work:@escaping @MainActor () async throws -> Void){
        if busy{return}
        busy=true;note="正在与耳机通信…"
        Task{
            defer{busy=false}
            do{
                try await work()
                note="已读取耳机反馈  ·  "+Date().formatted(date:.omitted,time:.standard)
            }catch{
                switch error {
                case MomentumBluetoothError.notConnected: note="已配对，尚未连接。请在蓝牙设置中连接 MOMENTUM 4。"
                case MomentumBluetoothError.headsetNotPaired: note="未找到配对记录，请核对设备名称及蓝牙权限。"
                case MomentumBluetoothError.responseTimedOut(let command):
                    note=String(format:"耳机未返回指令 0x%04X。请检查连接与控制通道后刷新。",command)
                default: note="读取失败。"+error.localizedDescription
                }
                if client?.isHeadsetConnected != true{devices=nil;client=nil}
                controls=nil
            }
        }
    }
    func connect(){
        action{[self] in
            devices=nil;controls=nil;client=nil
            let all=IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
            let found=all.compactMap{ device -> MomentumHeadsetCandidate? in
                guard device.name?.localizedCaseInsensitiveContains("MOMENTUM 4")==true,
                      let address=device.addressString else{return nil}
                return MomentumHeadsetCandidate(address:address,isConnected:device.isConnected())
            }
            let selected=try HeadsetSelection.select(found)
            let c=MomentumHeadsetClient(headsetAddress:selected)
            client=c
            devices=try await c.snapshot()
            accept(try await c.controlsSnapshot())
        }
    }
    func change(_ body:@escaping @MainActor (MomentumHeadsetClient) async throws -> MomentumControlsSnapshot){
        guard let c=client else{return}
        action{[self] in accept(try await body(c))}
    }
    func switchTo(_ device:MomentumDevice){
        guard let c=client else{return}
        action{[self] in devices=try await c.switchPeer(to:device.index,expectedName:device.name)}
    }
}
struct Hardware:View{
    @ObservedObject var h:Headset
    @State private var peer:MomentumDevice?
    var body:some View{
        VStack(alignment:.leading,spacing:18){
            HStack(spacing:19){
                Image(systemName:"headphones").font(.system(size:52,weight:.regular)).foregroundStyle(glow)
                VStack(alignment:.leading,spacing:8){
                    Text("MOMENTUM 4").font(.system(size:21,weight:.bold))
                    Text(h.devices==nil ? "尚未读取" : "上次电量   "+(h.devices?.batteryPercentage.map{"\($0)%"} ?? "未知")).font(mono(13))
                }.foregroundStyle(.white)
                Spacer()
                Button(h.devices==nil ? "读取耳机":"刷新状态"){h.connect()}.buttonStyle(Key(on:true))
            }.padding(25).background(monitor,in:RoundedRectangle(cornerRadius:11))
            Text(h.note).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true).accessibilityIdentifier("headsetStatus")
            if let c=h.controls {editor(c)}
            else {
                Divider()
                Text("连接与权限").font(.headline)
                Text("蓝牙连接用于读取耳机电量、降噪状态、均衡器与配对设备。点「读取耳机」才会访问蓝牙。请保留蓝牙名称中的 MOMENTUM 4，并关闭其他占用耳机控制通道的应用。")
                Text("连接音频线或 USB 时，软件均衡、空间、声道与节拍仍可使用。耳机里的参数只有在这里主动调整后才会写入。")
                Button("打开蓝牙设置"){NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.BluetoothSettings")!)}.buttonStyle(Key(dark:true))
            }
            if let d=h.devices {
                Divider()
                Text("多点连接").font(.headline)
                ForEach(d.devices){dev in
                    HStack{
                        Text(dev.name).lineLimit(1);Spacer()
                        if dev.index==d.ownIndex {Text("本机").foregroundStyle(dim)}
                        else if dev.isConnected{Text("已连接").foregroundStyle(oxide)}
                        else{Button("切换连接"){peer=dev}}
                    }
                }
            }
            Text("非官方控制模块  ·  基于 M4 Companion  ·  MIT").font(.footnote).foregroundStyle(dim)
        }.disabled(h.busy).lineSpacing(4)
        .alert("切换耳机的配对设备？",isPresented:Binding(get:{peer != nil},set:{if !$0{peer=nil}})){
            Button("取消",role:.cancel){}
            Button("切换"){if let target=peer{h.switchTo(target)}}
        }message:{Text("若连接数已满，耳机可能断开另一台设备。")}
    }
    @ViewBuilder func editor(_ c:MomentumControlsSnapshot)->some View{
        let mode=MomentumNoiseControlMode.resolve(ancEnabled:c.ancEnabled,adaptiveEnabled:c.ancModes.adaptiveEnabled)
        HStack{
            Text("降噪模式").font(.headline)
            Text(mode == .off ? "已关闭":mode == .adaptive ? "自适应中":"手动调节").foregroundStyle(dim);Spacer()
            Button("关闭"){h.change{try await $0.setAncEnabled(false)}}.buttonStyle(Key(dark:mode == .off))
            Button("自适应"){h.change{try await $0.setAdaptiveEnabled(true)}}.buttonStyle(Key(dark:mode == .adaptive))
            Button("手动"){h.change{try await $0.setCustomMode(restoringLevel:Int(h.amount))}}.buttonStyle(Key(dark:mode == .custom))
        }
        HStack{
            Text("降噪")
            Slider(value:$h.amount,in:0...100,step:1,onEditingChanged:{moving in
                if !moving{let n=Int(h.amount);h.change{try await $0.setTransparencyLevel(n)}}
            }).disabled(mode != .custom)
            Text("通透  \(Int(h.amount))").font(mono())
        }
        Divider()
        HStack{
            Text("耳机均衡器").font(.headline);Spacer()
            if c.eqConfig.bandCount==0 {
                Text("硬件 EQ 暂不可用").foregroundStyle(oxide)
            }else if !h.writable {Text("只读").foregroundStyle(dim)}else if c.soundMode == .equalizer {
                Button("写入耳机"){let gains=h.eq;h.change{try await $0.setEqBands(gains)}}.buttonStyle(Key(dark:true))
            }else{
                Button("切换至均衡器模式"){h.change{try await $0.setAudioMode(.equalizer)}}.buttonStyle(Key(dark:true))
            }
        }
        Text("固件 "+h.version+"  ·  "+c.soundMode.displayName+"  ·  "+h.eqState).foregroundStyle(dim)
        if c.eqConfig.bandCount==0 {
            Text("耳机未返回完整的均衡器参数。可继续使用降噪和软件均衡器。").font(.callout)
        }else if c.soundMode == .equalizer && c.eqConfig.minimumGainDB<c.eqConfig.maximumGainDB {
            let labels=MomentumControlPresentation.eqBandLabels(count:h.eq.count)
            VStack{
                ForEach(h.eq.indices,id:\.self){i in
                    Scale(name:labels[i],value:$h.eq[i],range:c.eqConfig.minimumGainDB...c.eqConfig.maximumGainDB,step:0.5,suffix:"dB").disabled(!h.writable)
                }
            }
            Text(h.writable ? "调整后点「写入耳机」。切换降噪模式或刷新时，未写入的改动将恢复为耳机读数。" : "此固件在声场里仅显示耳机现有参数。可通过软件均衡器自由调整音色。").font(.callout).foregroundStyle(dim)
        }
    }
}
