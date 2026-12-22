import Foundation
import MomentumBluetooth

@main @MainActor struct ModelTests {
    static func main() throws {
        precondition(CommandLine.arguments.contains("--screens"))
        let old=try HeadsetFirmware(packet:Data([0,2,0,12,0,3]))
        let pre=try HeadsetFirmware(packet:Data([0,3,0,17,0,99]))
        let modern=try HeadsetFirmware(packet:Data([0,3,0,18,0,0]))
        precondition(old.kind == .legacyFive && pre.kind == .legacyFive && modern.kind == .sliders)
        let sample=Data([0,5,1,1,0,132,1,18,255,166,1,34,255,46,1,50,0,180,1,66,0,90])
        let (bands,boost)=try LegacyReadback.gains(sample,shift:Data([243]),knob:Data([64,0]))
        precondition(!boost && bands.map(\.gainDB)==[3.5,2,-1.5,1.5,3])
        precondition((try? LegacyReadback.gains(sample.dropLast(),shift:Data([0]),knob:Data([0,0]))) == nil)
        print("PASS firmware branch and validated first-generation readback")
        let off=MomentumHeadsetCandidate(address:"A",isConnected:false)
        let on=MomentumHeadsetCandidate(address:"B",isConnected:true)
        do { _=try HeadsetSelection.select([]);fatalError() } catch MomentumBluetoothError.headsetNotPaired {}
        do { _=try HeadsetSelection.select([off]);fatalError() } catch MomentumBluetoothError.notConnected {}
        let selected=try HeadsetSelection.select([off,on]);precondition(selected=="B")
        print("PASS unpaired vs paired-offline and connected selection")
        let studio=Studio()
        precondition(!studio.active && studio.source==0 && !studio.sound.beatOn)
        precondition(factory.count==Set(factory.map(\.id)).count)
        for f in factory {
            precondition(f.sound.valid)
            studio.apply(f)
            precondition(studio.preset==f.name && studio.sound==f.sound)
            precondition(!studio.active && !studio.bypass)
        }
        var s=Sound()
        s.left[0]=4;s.right[3] = -3;s.room=2;s.beatOn=true;s.delayL=2.5
        let saved=Saved(sound:s,custom:[Preset(name:"试听 A",sound:s)],gain:-6)
        let json=try JSONEncoder().encode(saved)
        let decoded=try JSONDecoder().decode(Saved.self,from:json)
        precondition(decoded.custom==saved.custom && decoded.sound==s && decoded.gain == -6)
        studio.apply(decoded.custom[0])
        precondition(studio.channel==1)
        studio.resetEQ()
        precondition(studio.sound.left==studio.sound.right && studio.sound.delayL==2.5)
        s.frequencies.removeLast()
        precondition(!s.valid)
        s=Sound();s.room=6;precondition(!s.valid)
        studio.change(3);precondition(studio.sound.beatOn && !studio.active)
        studio.apply(factory[0]);precondition(!studio.sound.beatOn && studio.source==0)
        print("PASS 8 presets, saved profile JSON, invalid values, stereo reset, tone source state")
        studio.change(2)
        studio.selectFile(nil)
        precondition(studio.source==2 && studio.file==nil)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("StereoLab-qa.m4a")
        studio.selectFile(url)
        precondition(studio.source==1 && studio.file==url && !studio.active)
        studio.selectFile(nil)
        precondition(studio.source==1 && studio.file==url)
        print("PASS file selection, cancellation and no autoplay")
        let fixture=FileManager.default.temporaryDirectory.appendingPathComponent("StereoLab test-\(UUID().uuidString).m4a")
        try Data().write(to:fixture,options:.withoutOverwriting)
        defer{try? FileManager.default.removeItem(at:fixture)}
        precondition(studio.selectPath(fixture.path) && studio.file==fixture && !studio.active)
        precondition(!studio.selectPath("https://example.invalid/music.m4a"))
        precondition(!studio.selectPath("local.m4a") && !studio.selectPath("/"))
        precondition(!studio.selectPath(fixture.path+".m4a") && !studio.selectPath("/etc/hosts"))
        precondition(studio.file==fixture && !studio.active)
        print("PASS local file path, spaces, missing, non-audio and remote input")
        studio.limit=5
        studio.active=true
        studio.updateTimer(elapsed:297)
        precondition(studio.remaining==3 && studio.fade==1)
        studio.updateTimer(elapsed:298.5)
        precondition(studio.remaining==2 && studio.fade==0.5)
        studio.meters.elapsed=28
        studio.meters.length=40
        studio.meters.levels[1]=0.1
        studio.meters.bins[5]=0.4
        studio.pause()
        precondition(studio.paused && studio.meters.levels.allSatisfy{$0==0} && studio.meters.bins.allSatisfy{$0==0})
        precondition(studio.meters.elapsed==28 && studio.meters.length==40)
        studio.updateTimer(elapsed:301)
        precondition(studio.active && studio.remaining==2 && studio.fade==0.5)
        studio.pause()
        studio.updateTimer(elapsed:300)
        precondition(!studio.active && studio.message=="定时结束" && studio.remaining==0 && studio.fade==1)
        print("PASS countdown, pause, final 3 s fade, stop and reset")
    }
}
