import AVFoundation
import Foundation
// Separate source process to check the global tap without using a media library.
let file=URL(fileURLWithPath:".build/test-signal.wav")
let rate=44100.0
let format=AVAudioFormat(standardFormatWithSampleRate:rate,channels:2)!
let frames=AVAudioFrameCount(rate*12)
let pcm=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:frames)!
pcm.frameLength=frames
for i in 0..<Int(frames) {
    let t=Double(i)/rate
    let offset=t.truncatingRemainder(dividingBy:1.5)
    let value: Float = offset<0.24 ? Float(0.024*sin(2*Double.pi*t*590)*pow(sin(Double.pi*offset/0.24),2)):0
    pcm.floatChannelData![0][i]=value
    pcm.floatChannelData![1][i]=value
}
var settings=format.settings
settings[AVLinearPCMIsNonInterleaved]=false
try AVAudioFile(forWriting:file,settings:settings).write(from:pcm)
