#!/usr/bin/env swift
import Foundation
import Metal
import simd

/// Numeric integration checks against the actual production Metal function.
/// Run on macOS with: swift Apps/AmbientLight/Tools/Colorimetry/verify_candle_shader.swift
struct CandleProbe {
  var position: SIMD2<Float>
  var size: SIMD2<Float>
  var time: Float
  var kelvin: Float
  var flicker: Float
  var brightness: Float
  var headroom: Float
}

/// An unmet color or motion contract from the production shader.
enum VerificationError: Error {
  case failed(String)
}

func require(_ condition: Bool, _ message: String) throws {
  if !condition { throw VerificationError.failed(message) }
}

let sourceDirectory = URL(fileURLWithPath: #filePath)
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  .appendingPathComponent("Sources/Patterns/AmbientFog")
let colorTable = try String(contentsOf: sourceDirectory.appendingPathComponent("CandleColorTable.h"), encoding: .utf8)
let shader = try String(contentsOf: sourceDirectory.appendingPathComponent("AmbientFog.metal"), encoding: .utf8)
  .replacingOccurrences(of: "#include \"CandleColorTable.h\"", with: "")
let kernel = """
struct CandleProbe {
  float2 position;
  float2 size;
  float time;
  float kelvin;
  float flicker;
  float brightness;
  float headroom;
};
kernel void verifyCandle(
  device const CandleProbe *probes [[buffer(0)]],
  device float4 *output [[buffer(1)]],
  uint index [[thread_position_in_grid]]
) {
  CandleProbe p = probes[index];
  output[index] = float4(ambientFog(p.position, half4(0.0h), p.size,
    p.time, p.kelvin, p.flicker, p.brightness, half4(half3(half(p.headroom)), 1.0h)));
}
"""
let device = MTLCreateSystemDefaultDevice()!
let library = try device.makeLibrary(source: colorTable + "\n" + shader + "\n" + kernel, options: nil)
let descriptor = MTLComputePipelineDescriptor()
descriptor.computeFunction = library.makeFunction(name: "verifyCandle")!
let linkedFunctions = MTLLinkedFunctions()
linkedFunctions.functions = [library.makeFunction(name: "ambientFog")!]
descriptor.linkedFunctions = linkedFunctions
let pipeline = try device.makeComputePipelineState(descriptor: descriptor, options: [], reflection: nil)
try require(MemoryLayout<CandleProbe>.stride == 40, "CPU/Metal probe layout mismatch")

var probes: [CandleProbe] = []
func append(time: Float, kelvin: Float = 1900, flicker: Float = 0.5,
            brightness: Float = 0.75, headroom: Float = 1,
            point: SIMD2<Float> = [0.5, 0.5], size: SIMD2<Float> = [402, 874]) {
  probes.append(CandleProbe(position: point * size, size: size, time: time,
    kelvin: kelvin, flicker: flicker, brightness: brightness, headroom: headroom))
}

// Two minutes at 60 Hz expose both fine flutter and much slower source changes.
let temporalCount = 7201
for frame in 0..<temporalCount { append(time: Float(frame) / 60) }
let steadyStart = probes.count
for time: Float in [0, 0.01, 1, 15, 120, 3600, 43200] {
  append(time: time, flicker: 0)
}
let steadyEnd = probes.count
let blackIndex = probes.count
append(time: 42, brightness: 0, headroom: 8)
for kelvin: Float in [1600, 1900, 2200, 2800] {
  for headroom: Float in [1, 2, 8] {
    for flicker: Float in [0, 0.5, 1] {
      for frame in 0..<121 {
        for point: SIMD2<Float> in [[0, 0], [0.5, 0.5], [1, 1]] {
          append(time: Float(frame) * 0.73, kelvin: kelvin, flicker: flicker,
            brightness: 1, headroom: headroom, point: point)
        }
      }
    }
  }
}

let input = probes.withUnsafeBufferPointer { buffer in
  device.makeBuffer(bytes: buffer.baseAddress!,
    length: probes.count * MemoryLayout<CandleProbe>.stride, options: .storageModeShared)!
}
let output = device.makeBuffer(length: probes.count * MemoryLayout<SIMD4<Float>>.stride,
  options: .storageModeShared)!
let command = device.makeCommandQueue()!.makeCommandBuffer()!
let encoder = command.makeComputeCommandEncoder()!
encoder.setComputePipelineState(pipeline)
encoder.setBuffer(input, offset: 0, index: 0)
encoder.setBuffer(output, offset: 0, index: 1)
encoder.dispatchThreads(MTLSize(width: probes.count, height: 1, depth: 1),
  threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 1, depth: 1))
encoder.endEncoding()
command.commit()
command.waitUntilCompleted()
try require(command.status == .completed, "GPU execution failed: \(String(describing: command.error))")
let pixels = output.contents().assumingMemoryBound(to: SIMD4<Float>.self)

// Derive the P3 transform from its D65 primaries rather than clipping the
// extended-sRGB working color. W3C CSS Color 4, sections 10.4 and 10.5.
func xyzPrimary(_ x: Double, _ y: Double) -> SIMD3<Double> {
  SIMD3(x / y, 1, (1 - x - y) / y)
}
let primaries = simd_double3x3(columns: (
  xyzPrimary(0.680, 0.320), xyzPrimary(0.265, 0.690), xyzPrimary(0.150, 0.060)
))
let scale = primaries.inverse * xyzPrimary(0.3127, 0.3290)
let p3ToXYZ = primaries * simd_double3x3(diagonal: scale)
let rgbToXYZ = simd_double3x3(rows: [
  SIMD3(0.4124, 0.3576, 0.1805),
  SIMD3(0.2126, 0.7152, 0.0722),
  SIMD3(0.0193, 0.1192, 0.9505),
])
func xyz(_ color: SIMD4<Float>) -> SIMD3<Double> {
  rgbToXYZ * SIMD3(Double(color.x), Double(color.y), Double(color.z))
}

for index in probes.indices {
  let pixel = pixels[index]
  let p3 = p3ToXYZ.inverse * xyz(pixel)
  try require((0..<4).allSatisfy { pixel[$0].isFinite }, "Nonfinite pixel \(index)")
  try require(pixel.w == 1, "Nonopaque pixel \(index)")
  try require((0..<3).allSatisfy { p3[$0] >= -0.002 }, "Outside P3 gamut at \(index): \(p3)")
  try require((0..<3).allSatisfy { pixel[$0] <= probes[index].headroom + 0.002 },
    "Exceeded EDR headroom at \(index)")
}
for index in steadyStart..<steadyEnd {
  try require(pixels[index] == pixels[steadyStart], "Zero flicker must be independent of time")
}
try require(pixels[blackIndex] == SIMD4(0, 0, 0, 1), "Zero brightness must be black")
let steadyXYZ = xyz(pixels[steadyStart])
let sumXYZ = steadyXYZ.x + steadyXYZ.y + steadyXYZ.z
let chromaticity = SIMD2(steadyXYZ.x / sumXYZ, steadyXYZ.y / sumXYZ)
try require(simd_distance(chromaticity, SIMD2(0.5377773, 0.4112022)) < 0.00015,
  "1900 K shader color no longer matches spectral integration: \(chromaticity)")

let luminance = (0..<temporalCount).map { xyz(pixels[$0]).y }
let mean = luminance.reduce(0, +) / Double(luminance.count)
let variance = luminance.reduce(0) { $0 + pow($1 - mean, 2) } / Double(luminance.count)
let variation = sqrt(variance) / mean
let largestFrameStep = zip(luminance, luminance.dropFirst()).map { abs($1 - $0) / mean }.max()!
try require(variation > 0.015 && variation < 0.12, "Unexpected default flicker contrast: \(variation)")
try require(largestFrameStep < 0.03, "A frame-to-frame flash appeared: \(largestFrameStep)")
print("\(probes.count) actual Metal samples passed; 1900 K xy = \(chromaticity)")
print(String(format: "Default light: RMS variation %.2f%%; largest 60 Hz frame step %.2f%%",
  variation * 100, largestFrameStep * 100))
