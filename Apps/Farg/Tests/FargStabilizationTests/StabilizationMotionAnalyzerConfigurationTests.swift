//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Testing

@testable import FargStabilization

@Suite("Stabilization motion-analyzer configuration")
struct StabilizationMotionAnalyzerConfigurationTests {

  @Test
  func standardAndDefaultInitializerEnableMultiPassSearch() {
    #expect(StabilizationMotionAnalyzerConfiguration.standard.usesMultiPassSearch)
    #expect(StabilizationMotionAnalyzerConfiguration().usesMultiPassSearch)
  }
}
