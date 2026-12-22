import Foundation
import MomentumCore

/// StereoLab additions. Public protocol notes:
/// https://github.com/xndbogdan/sennheiser-control/blob/main/PROTOCOL.md
/// Never send a Gen2 gain query to a Gen1 headset: 0x1002 is a write there.
public struct HeadsetFirmware: Equatable, Sendable {
    public let major:Int
    public let minor:Int
    public let patch:Int
    public enum EQKind {case older, legacyFive, sliders}
    public var kind:EQKind {
        if (major,minor) >= (3,18) {return .sliders}
        if (major,minor) >= (2,12) {return .legacyFive}
        return .older
    }
    public var version:String {"\(major).\(minor).\(patch)"}
    public init(packet:Data) throws {
        let p=[UInt8](packet)
        guard p.count >= 6 else{throw MomentumProtocolError.malformedControlPayload(command:0x1201)}
        func word(_ i:Int)->Int{Int(p[i])<<8 | Int(p[i+1])}
        major=word(0);minor=word(2);patch=word(4)
        guard (1...9).contains(major),minor<256 else{throw MomentumProtocolError.malformedControlPayload(command:0x1201)}
    }
}
public enum LegacyReadback {
    static let keys:[UInt16]=[0x101,0x112,0x122,0x132,0x142]
    static var request:Data {
        var data=Data([0,5])
        for key in keys {data.append(contentsOf:[UInt8(key>>8),UInt8(key&255),0,0])}
        return data
    }
    public static func gains(_ payload:Data,shift:Data,knob:Data) throws -> ([MomentumEqBand],Bool) {
        let fail=MomentumProtocolError.malformedControlPayload(command:0x1003)
        let bytes=[UInt8](payload),k=[UInt8](knob)
        guard bytes.count>=22,shift.count==1,k.count==2 || k.count==4 else{throw fail}
        func word(_ i:Int)->UInt16{UInt16(bytes[i])<<8 | UInt16(bytes[i+1])}
        guard word(0)==5 else{throw fail}
        let boost=k[k.count-2]&0x10 != 0
        let offset=Double(Int8(bitPattern:shift.first!))/10
        var cumulative=0.0
        var result:[MomentumEqBand]=[]
        for (index,key) in keys.enumerated(){
            guard word(2+index*4)==key else{throw fail}
            cumulative+=Double(Int16(bitPattern:word(4+index*4)))/60
            let value=((cumulative-offset-(boost && index<2 ? 5:0))*10).rounded()/10
            guard abs(value)<=6 else{throw fail}
            result.append(MomentumEqBand(index:UInt8(index),gainDB:value))
        }
        return (result,boost)
    }
}
