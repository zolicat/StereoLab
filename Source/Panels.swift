import SwiftUI

func stroke(_ c: GraphicsContext,_ a:CGPoint,_ b:CGPoint,_ color:Color,_ width:CGFloat=1){
    var p=Path();p.move(to:a);p.addLine(to:b);c.stroke(p,with:.color(color),lineWidth:width)
}
func glyph(_ c:GraphicsContext,_ s:String,_ x:Double,_ y:Double,_ color:Color = .white,_ size:Double=11,anchor:UnitPoint = .center){
    c.draw(Text(s).font(mono(size)).foregroundColor(color),at:CGPoint(x:x,y:y),anchor:anchor)
}
struct Scale:View{
    var name:String
    @Binding var value:Double
    let range:ClosedRange<Double>
    var step:Double=1
    var suffix:String=""
    var body:some View{
        HStack(spacing:13){
            Text(name).frame(width:94,alignment:.leading)
            Slider(value:$value,in:range,step:step).labelsHidden().controlSize(.small).accessibilityLabel(name)
            Text(String(format:step<0.1 ? "%.2f":step<1 ? "%.1f":"%.0f",value)+" "+suffix)
                .font(mono()).frame(width:83,alignment:.trailing)
        }.frame(minHeight:29)
    }
}
struct Axis: View {
    @ObservedObject var m:Studio
    @ObservedObject var readings:Readings
    var body:some View{
        Canvas{ctx,size in
            let l=47.0,w=size.width-75,h=size.height-57
            let bands=m.sound.bands
            let ch=m.channel
            func x(_ f:Double)->Double { l+w*log10(f/20)/3 }
            func y(_ d:Double)->Double { 23+h/2-h*min(max(d,-15),15)/30 }
            for i in 0..<readings.bins.count {
                let step=w/Double(readings.bins.count),height=h*Double(readings.bins[i])
                let rect=CGRect(x:l+step*Double(i),y:y(-15)-height,width:step-3,height:height)
                ctx.fill(Path(rect),with:.color(.white.opacity(0.13)))
            }
            for d in [-12,-6,0,6,12]{
                let py=y(Double(d))
                stroke(ctx,.init(x:l,y:py),.init(x:l+w,y:py),.white.opacity(d==0 ? 0.40:0.13))
                glyph(ctx,d>0 ? "+\(d)":"\(d)",l-12,py,.white.opacity(0.65),10,anchor:.trailing)
            }
            for f:Double in [20,50,100,200,500,1000,2000,5000,10000,20000]{
                let px=x(f)
                stroke(ctx,.init(x:px,y:23),.init(x:px,y:23+h),.white.opacity(0.11))
                glyph(ctx,hz(f),px,size.height-17,.white.opacity(0.66),10)
            }
            let split=m.sound.left != m.sound.right
            for side in (split ? (ch==2 ? [0,1]:[1,0]) : [ch==2 ? 1:0]){
                let primary=side==(ch==2 ? 1:0)
                let color=primary ? glow:Color.white.opacity(0.7)
                var curve=Path()
                let sr=m.rate>0 ? m.rate:48000
                bands.withUnsafeBufferPointer{b in
                    for i in 0...260 {
                        let f=20*pow(1000.0,Double(i)/260)
                        if f>=sr*0.5 {break}
                        let d=Double(labResponse(b.baseAddress,sr,Float(f),Int32(side)))
                        let pt=CGPoint(x:x(f),y:y(d))
                        if i==0{curve.move(to:pt)}else{curve.addLine(to:pt)}
                    }
                }
                ctx.stroke(curve,with:.color(color),style:StrokeStyle(lineWidth:primary ? 2.3:1.4,dash:primary ? []:[4,3]))
                if primary{
                    for i in 0..<8{
                        let f=m.sound.frequencies[i]
                        let db=Double(labResponse(bands,sr,Float(f),Int32(side)))
                        let radius=m.band==i ? 5.0:3.2
                        let dot=Path(ellipseIn:CGRect(x:x(f)-radius,y:y(db)-radius,width:2*radius,height:2*radius))
                        ctx.fill(dot,with:.color(m.band==i ? glow:monitor));ctx.stroke(dot,with:.color(color),lineWidth:1.6)
                    }
                }
            }
        }.frame(height:208).background(monitor,in:RoundedRectangle(cornerRadius:11))
        .accessibilityLabel("均衡器频响与实时频谱")
    }
}
struct Fader:View{
    @ObservedObject var m:Studio
    let i:Int
    var value:Double{ m.channel==2 ? m.sound.right[i]:m.sound.left[i] }
    func adjust(_ n:Double){
        m.band=i
        var s=m.sound
        let v=min(12,max(-12,(n*2).rounded()/2))
        if m.channel != 2{s.left[i]=v}
        if m.channel != 1{s.right[i]=v}
        m.sound=s
    }
    var body:some View{
        let sel=m.band==i
        VStack(spacing:7){
            Text(hz(m.sound.frequencies[i])).font(mono(12))
            GeometryReader{g in
                let w=g.size.width,h=g.size.height
                let y=9+(h-18)*(12-value)/24
                Canvas{c,size in
                    for tick in 0...12{
                        let py=9+Double(tick)/12*(h-18)
                        let ext=tick%3==0 ? 18.0:11.0
                        stroke(c,.init(x:w/2-ext,y:py),.init(x:w/2+ext,y:py),ink.opacity(tick==6 ? 0.62:0.24))
                    }
                    stroke(c,.init(x:w/2,y:8),.init(x:w/2,y:h-8),ink.opacity(0.72),3)
                    stroke(c,.init(x:w/2,y:h/2),.init(x:w/2,y:y),orange,3)
                }
                RoundedRectangle(cornerRadius:4).fill(sel ? orange:ink).frame(width:31,height:17)
                    .overlay(Rectangle().fill(.white.opacity(0.83)).frame(width:21,height:1))
                    .position(x:w/2,y:y)
            }.frame(height:115).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0).onChanged{ adjust(12-($0.location.y-9)*24/97) })
                .onTapGesture(count:2){adjust(0)}
            Text(String(format:"%+.1f",value)).font(mono()).foregroundStyle(sel ? oxide:ink)
        }.frame(maxWidth:.infinity).padding(.vertical,8)
            .background(sel ? ink.opacity(0.054):.clear,in:RoundedRectangle(cornerRadius:7))
            .contentShape(Rectangle()).onTapGesture{m.band=i}
            .accessibilityElement(children:.ignore).accessibilityLabel("\(hz(m.sound.frequencies[i])) Hz，增益 \(value) 分贝")
            .accessibilityAdjustableAction{adjust(value+($0 == .increment ? 0.5:-0.5))}
    }
}
struct Equalizer:View{
    @ObservedObject var m:Studio
    var body:some View{
        VStack(spacing:13){
            Axis(m:m,readings:m.meters)
            HStack{
                Text("8 段参数均衡").font(.headline)
                TagText("Hz  /  dB")
                Spacer()
                Picker("声道",selection:$m.channel){
                    Text("双声道").tag(0);Text("左 L").tag(1);Text("右 R").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width:208).help("双声道同时设置所调频段的左右增益，频率和 Q 始终共用")
                Button{m.resetEQ()}label:{Label("复位",systemImage:"arrow.counterclockwise")}.buttonStyle(.plain).padding(.leading,12)
            }
            HStack(spacing:5){ForEach(0..<8,id:\.self){i in Fader(m:m,i:i)}}
            Divider()
            HStack(spacing:20){
                Text(String(format:"B%02d",m.band+1)).font(mono(13)).foregroundStyle(oxide)
                Text("中心频率")
                Slider(value:Binding(get:{log(m.sound.frequencies[m.band])},set:{m.sound.frequencies[m.band]=min(18000,max(20,exp($0).rounded()))}),in:log(20.0)...log(18000.0)).accessibilityLabel("中心频率")
                Text("\(Int(m.sound.frequencies[m.band])) Hz").font(mono()).frame(width:68,alignment:.trailing)
                Text("Q")
                Slider(value:$m.sound.q[m.band],in:0.3...5,step:0.1).accessibilityLabel("品质因数")
                Text(String(format:"%.1f",m.sound.q[m.band])).font(mono()).frame(width:28)
            }.controlSize(.small).frame(height:30)
        }
    }
}
struct Matrix:View{
    @ObservedObject var m:Studio
    var body:some View{
        let s=m.sound
        Canvas{c,size in
            let w=size.width
            for i in 0...1 {
                let yy=i==0 ? 47.0:111.0,py=s.swap ? 158-yy:yy
                let a=i==0 ? glow:Color.white
                glyph(c,i==0 ? "L":"R",35,yy,a,16)
                glyph(c,i==0 ? "L":"R",w-35,yy,.white,16)
                let muted=s.balance == (py<70 ? 100:-100)
                var path=Path();path.move(to:.init(x:58,y:yy));path.addLine(to:.init(x:w*0.31,y:yy))
                path.addCurve(to:.init(x:w*0.69,y:py),control1:.init(x:w*0.46,y:yy),control2:.init(x:w*0.54,y:py))
                path.addLine(to:.init(x:w-58,y:py));c.stroke(path,with:.color(a.opacity(muted ? 0.25:0.9)),lineWidth:2)
                if s.cross>0 || s.width != 100{
                    stroke(c,.init(x:w*0.26,y:yy),.init(x:w*0.74,y:158-py),a.opacity(0.4),1)
                }
                glyph(c,String(format:"%.1f ms",i==0 ? s.delayL:s.delayR),w-95,yy-15,.white.opacity(0.7))
            }
        }.frame(height:158).background(monitor,in:RoundedRectangle(cornerRadius:11))
        HStack{
            Toggle("互换左右声道",isOn:$m.sound.swap).toggleStyle(.switch).controlSize(.small)
            Spacer()
            Button("单声道"){m.sound.width=0}.buttonStyle(Key(on:s.width==0))
            Button("复位声道"){
                var v=m.sound;v.swap=false;v.width=100;v.cross=0;v.balance=0;v.delayL=0;v.delayR=0;m.sound=v
            }.buttonStyle(Key())
        }
        VStack(spacing:12){
            Scale(name:"左右平衡",value:$m.sound.balance,range:-100...100,suffix:"%")
            Scale(name:"立体声宽度",value:$m.sound.width,range:0...180,suffix:"%")
            Scale(name:"低频串音",value:$m.sound.cross,range:0...45,suffix:"%")
            Divider()
            Scale(name:"左声道延迟",value:$m.sound.delayL,range:0...30,step:0.1,suffix:"ms")
            Scale(name:"右声道延迟",value:$m.sound.delayR,range:0...30,step:0.1,suffix:"ms")
        }
        Text("平衡负值偏左，正值偏右。宽度 100% 保留原立体声，低频串音让两耳听到少量对侧的低频。").foregroundStyle(dim).font(.callout)
    }
}
struct Spaces:View{
    @ObservedObject var m:Studio
    let hints=["保留声音原有的空间感","短反射，声音贴近","延长尾音，扩大纵深","突出对白周围的空间","适中的反射与包围感","增强左右差异与侧向反射"]
    var body:some View{
        HStack(spacing:26){
            VStack(spacing:6){
                ForEach(rooms.indices,id:\.self){i in
                    Button{m.sound.room=i}label:{
                        HStack(spacing:16){
                            Text("0\(i)").font(mono()).foregroundStyle(i==m.sound.room ? glow:dim)
                            Text(rooms[i]);Spacer()
                            if i==m.sound.room {Image(systemName:"checkmark")}
                        }.frame(height:47).padding(.horizontal,16)
                            .foregroundStyle(i==m.sound.room ? .white:ink)
                            .background(i==m.sound.room ? ink:rail,in:RoundedRectangle(cornerRadius:7))
                    }.buttonStyle(.plain)
                }
            }.frame(width:200)
            Canvas{c,size in
                let w=size.width,h=size.height,cx=w/2,cy=h/2+10
                let n=m.sound.room, cnt=[0,4,11,8,6,9][n]
                let ratio=[1.0,0.88,0.68,0.64,0.79,0.48][n]
                for i in 0...18{let x=w*Double(i)/18;stroke(c,.init(x:x,y:0),.init(x:x,y:h),.white.opacity(0.055))}
                for i in 0...12{let y=h*Double(i)/12;stroke(c,.init(x:0,y:y),.init(x:w,y:y),.white.opacity(0.055))}
                for i in 0..<(cnt+1){
                    let t=Double(i)/Double(max(cnt,1)),r=20+t*(min(w*0.44,114/ratio)-20)
                    let box=CGRect(x:cx-r,y:cy-r*ratio,width:2*r,height:2*r*ratio)
                    c.stroke(Path(ellipseIn:box),with:.color(i==0 ? glow:.white.opacity(0.15+(1-t)*m.sound.wet/105)),lineWidth:1.2)
                }
                glyph(c,"L",cx-6,cy,glow);glyph(c,"R",cx+6,cy,glow)
                glyph(c,"STEREO   /   0\(n)",19,21,.white.opacity(0.7),11,anchor:.leading)
                glyph(c,"\(n==0 ? 0:Int(m.sound.wet))% MIX",w-18,h-19,glow,11,anchor:.trailing)
            }.frame(height:315).background(monitor,in:RoundedRectangle(cornerRadius:11))
        }
        Divider()
        Scale(name:"空间混合",value:$m.sound.wet,range:0...80,suffix:"%").disabled(m.sound.room==0)
        Text(hints[m.sound.room]+"。通过双声道反射与混响模拟空间，适合用耳机对比试听。").foregroundStyle(dim)
    }
}
struct Beats:View{
    @ObservedObject var m:Studio
    var body:some View{
        let s=m.sound
        VStack(spacing:12){
            Canvas{c,size in
                for i in 0...1 {
                    let hz=s.base+Double(i)*s.beat
                    let color=i==0 ? glow:Color.white.opacity(0.8)
                    let y=51.0+Double(i)*78
                    glyph(c,String(format:"%@  %.1f Hz",i==0 ? "L":"R",hz),22,y,color,12,anchor:.leading)
                    var path=Path()
                    for k in 0...900{
                        let v=Double(k)/900
                        let a=CGPoint(x:135+(size.width-158)*v,y:y+23*sin(v*hz*0.18))
                        if k==0{path.move(to:a)}else{path.addLine(to:a)}
                    }
                    c.stroke(path,with:.color(color),lineWidth:1.6)
                }
            }.frame(height:180).background(monitor,in:RoundedRectangle(cornerRadius:11))
            HStack{
                Toggle("叠加双耳节拍",isOn:$m.sound.beatOn).toggleStyle(.switch).controlSize(.small)
                    .disabled(m.active && m.source==3)
                Spacer()
                ForEach([2.0,6,10,18],id:\.self){v in
                    Button([2:"Delta",6:"Theta",10:"Alpha",18:"Beta"][Int(v)]!+"  \(Int(v)) Hz"){m.sound.beat=v}
                        .buttonStyle(Key(dark:v==s.beat))
                }
            }.padding(.vertical,4)
            Divider()
            Scale(name:"左右频差",value:$m.sound.beat,range:0.5...40,step:0.5,suffix:"Hz")
            Scale(name:"左耳基频",value:$m.sound.base,range:80...500,suffix:"Hz")
            Scale(name:"节拍电平",value:$m.sound.tone,range:-60 ... -22,suffix:"dB")
            Scale(name:"柔和底噪",value:$m.sound.noise,range:-80 ... -12,suffix:s.noise == -80 ? "关":"dB")
            Text("戴上立体声耳机，从低音量开始。打开开关可与音乐混合，也可以单独试听。频差只代表声音参数。")
                .font(.callout).foregroundStyle(dim).frame(maxWidth:.infinity,alignment:.leading)
            HStack{Spacer();Button("单独试听节拍"){m.change(3);m.start()}.buttonStyle(Key(dark:true))}
        }
    }
}
struct Library:View{
    @ObservedObject var m:Studio
    @State private var name=""
    @State private var deletion:Preset?
    let desc=["所有频段归零","突出中频细节","音乐厅 · 轻混响","小空间 · 暖声","低频与吉他","影院 · 宽立体声","柔和高频 · 10 Hz","音乐厅 · 6 Hz"]
    var trimmed:String{name.trimmingCharacters(in:.whitespacesAndNewlines)}
    var body:some View{
        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10){
            ForEach(factory.indices,id:\.self){i in
                let p=factory[i]
                let active=p.sound==m.sound
                Button{m.apply(p)}label:{
                    HStack{
                        VStack(alignment:.leading,spacing:7){
                            Text(p.name).font(.headline)
                            Text(desc[i]).font(.callout).foregroundStyle(active ? .white.opacity(0.8):dim)
                        }
                        Spacer()
                        HStack(alignment:.center,spacing:3){
                            ForEach(0..<8,id:\.self){b in
                                Capsule().fill(active ? glow:ink.opacity(0.6)).frame(width:4,height:15+p.sound.left[b]*3.5)
                            }
                        }
                    }.padding(.horizontal,17).frame(height:70)
                        .foregroundStyle(active ? .white:ink).background(active ? ink:rail,in:RoundedRectangle(cornerRadius:8))
                }.buttonStyle(.plain)
            }
        }
        Divider()
        HStack{
            Text("我的预设").font(.headline)
            Spacer()
            TextField("新预设名称",text:$name).textFieldStyle(.roundedBorder).frame(width:200)
            Button("保存当前设置"){m.customs.append(Preset(name:trimmed,sound:m.sound));name=""}
                .buttonStyle(Key(dark:true)).disabled(trimmed.isEmpty || trimmed.count>32 || (factory+m.customs).contains{$0.name==trimmed})
        }
        ForEach(m.customs){p in
            HStack{
                Text(p.name);Spacer()
                Button("应用"){m.apply(p)}.buttonStyle(Key(on:m.sound==p.sound))
                Button{deletion=p}label:{Image(systemName:"trash")}.buttonStyle(.plain)
            }
        }
        Text("预设只保存软件音效。前级增益、定时和耳机硬件设置保持独立。").foregroundStyle(dim)
            .alert("删除此预设？",isPresented:Binding(get:{deletion != nil},set:{if !$0{deletion=nil}})){
                Button("取消",role:.cancel){}
                Button("删除",role:.destructive){if let d=deletion{m.customs.removeAll{$0.id==d.id}}}
            }
    }
}
