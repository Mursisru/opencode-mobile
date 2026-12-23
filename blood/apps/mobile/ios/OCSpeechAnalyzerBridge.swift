import Foundation
import AVFoundation
import Speech

/// Lifecycle and callbacks run on main. Only the audio tap enters appendBuffer.
@objc(OCSpeechAnalyzerBridge)
public final class OCSpeechAnalyzerBridge: NSObject, @unchecked Sendable {
  private static let setup = SpeechSetup()
  private let lock = NSLock()
  private var input: DictationInput?
  private var generation = 0
  private var task: Task<Void, Never>?

  @objc public func prepare() {
    Task { await Self.setup.prepare() }
  }

  @objc public func start(
    onTranscript: @escaping @Sendable (String) -> Void,
    onFinish: @escaping @Sendable () -> Void,
    onError: @escaping @Sendable (String) -> Void
  ) {
    cancel()
    let id = generation
    let audio = DictationInput()
    lock.withLock { input = audio }
    task = Task(priority: .userInitiated) { [weak self, weak audio] in
      do {
        let model = try await Self.setup.takeModel()
        guard let audio, !Task.isCancelled else { return }
        try await audio.transcribe(with: model) { [weak self] text in
          await MainActor.run {
            if self?.generation == id { onTranscript(text) }
          }
        }
        await MainActor.run {
          if self?.generation == id { onFinish() }
        }
      } catch {
        await MainActor.run {
          if self?.generation == id { onError(error.localizedDescription) }
        }
      }
    }
  }

  @objc public func appendBuffer(_ buffer: AVAudioPCMBuffer) {
    lock.withLock { input }?.append(buffer)
  }

  @objc public func finish() {
    lock.withLock { input }?.end()
  }

  @objc public func cancel() {
    generation += 1
    task?.cancel()
    task = nil
    lock.withLock {
      input?.end()
      input = nil
    }
  }
}

private enum DictationError: LocalizedError {
  case audioFormatUnavailable, localeUnsupported, bufferFull

  var errorDescription: String? {
    switch self {
    case .audioFormatUnavailable: "Dictation can’t use this microphone’s audio format."
    case .localeUnsupported: "On-device dictation is unavailable for this language."
    case .bufferFull: "The dictation model took too long to load. Try again."
    }
  }
}

/// The tap only copies and enqueues. A single consumer converts in order,
/// including audio captured before installation or stopped during setup.
private final class DictationInput: @unchecked Sendable {
  private struct Chunk: @unchecked Sendable { let buffer: AVAudioPCMBuffer }
  private let audio = AsyncThrowingStream<Chunk, Error>.makeStream()
  private let lock = NSLock()
  private var frames = 0

  func append(_ buffer: AVAudioPCMBuffer) {
    guard buffer.frameLength > 0 else { return }
    let count = lock.withLock {
      frames += Int(buffer.frameLength)
      return frames
    }
    guard count <= 48_000 * 120 else {
      return audio.continuation.finish(throwing: DictationError.bufferFull)
    }
    guard let copy = buffer.copied() else {
      return audio.continuation.finish(throwing: DictationError.audioFormatUnavailable)
    }
    audio.continuation.yield(Chunk(buffer: copy))
  }

  func end() { audio.continuation.finish() }

  func transcribe(
    with model: LoadedSpeech, update: @escaping @Sendable (String) async -> Void
  ) async throws {
    let analyzer = model.analyzer
    let (sequence, input) = AsyncStream<AnalyzerInput>.makeStream()
    defer { input.finish() }
    try await withTaskCancellationHandler {
      try await analyzer.start(inputSequence: sequence)
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask {
          var finalized = ""
          for try await result in model.transcriber.results {
            let text = String(result.text.characters)
            await update(finalized + text)
            if result.isFinal { finalized += text }
          }
        }
        group.addTask { [self] in
          var converter: BufferConverter?
          for try await chunk in audio.stream {
            let buffer = chunk.buffer
            lock.withLock { frames -= Int(buffer.frameLength) }
            if converter == nil { converter = try BufferConverter(from: buffer.format, to: model.format) }
            guard let converted = converter?.convert(buffer) else {
              throw DictationError.audioFormatUnavailable
            }
            input.yield(AnalyzerInput(buffer: converted))
          }
          try Task.checkCancellation()
          input.finish()
          try await analyzer.finalizeAndFinishThroughEndOfInput()
        }
        do {
          while try await group.next() != nil {}
        } catch {
          group.cancelAll()
          await analyzer.cancelAndFinishNow()
          throw error
        }
      }
    } onCancel: {
      input.finish()
      Task { await analyzer.cancelAndFinishNow() }
    }
  }
}

// A prepared analyzer belongs to exactly one recording. Concurrent presses
// can share the asset download but must never share a results sequence.
private struct LoadedSpeech: Sendable {
  let transcriber: SpeechTranscriber
  let analyzer: SpeechAnalyzer
  let format: AVAudioFormat
}

private actor SpeechSetup {
  private var warm: Task<LoadedSpeech, Error>?
  private var installTask: Task<Void, Error>?
  private var locale: Locale?
  private var format: AVAudioFormat?

  func prepare() async {
    guard warm == nil else { return }
    let task = Task { try await load() }
    warm = task
    do { _ = try await task.value } catch {
      if warm == task { warm = nil }
    }
  }

  func takeModel() async throws -> LoadedSpeech {
    guard let task = warm else { return try await load() }
    warm = nil
    return try await task.value
  }

  private func load() async throws -> LoadedSpeech {
    if locale == nil {
      let supported = await SpeechTranscriber.supportedLocales
      let current = Locale.current
      locale = supported.first { $0.identifier(.bcp47) == current.identifier(.bcp47) }
        ?? supported.first { $0.language.languageCode == current.language.languageCode }
        ?? supported.first { $0.identifier(.bcp47) == "en-US" }
    }
    guard let locale else { throw DictationError.localeUnsupported }
    let transcriber = SpeechTranscriber(
      locale: locale, transcriptionOptions: [],
      reportingOptions: [.volatileResults, .fastResults], attributeOptions: []
    )
    try await installIfNeeded(for: transcriber)
    try Task.checkCancellation()
    if format == nil {
      format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
    }
    guard let format else { throw DictationError.audioFormatUnavailable }
    let analyzer = SpeechAnalyzer(modules: [transcriber])
    try await analyzer.prepareToAnalyze(in: format)
    return LoadedSpeech(transcriber: transcriber, analyzer: analyzer, format: format)
  }

  private func installIfNeeded(for transcriber: SpeechTranscriber) async throws {
    let task = installTask ?? Task {
      let reserved = await AssetInventory.reservedLocales
      if reserved.count >= AssetInventory.maximumReservedLocales {
        let needed = Set(transcriber.selectedLocales.map { $0.identifier(.bcp47) })
        for locale in reserved where !needed.contains(locale.identifier(.bcp47)) {
          _ = await AssetInventory.release(reservedLocale: locale)
        }
      }
      if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
        try await request.downloadAndInstall()
      }
    }
    installTask = task
    do { try await task.value } catch {
      if installTask == task { installTask = nil }
      throw error
    }
  }
}

nonisolated private extension AVAudioPCMBuffer {
  /// The tap's buffers are only valid during the callback; keep a copy.
  func copied() -> AVAudioPCMBuffer? {
    guard let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameLength) else { return nil }
    copy.frameLength = frameLength
    let source = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: audioBufferList))
    let destination = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
    for (from, to) in zip(source, destination) {
      guard let fromData = from.mData, let toData = to.mData else { return nil }
      memcpy(toData, fromData, Int(min(from.mDataByteSize, to.mDataByteSize)))
    }
    return copy
  }
}

// AnalyzerInput requires mono Int16 PCM on iOS 27. A route change can
// replace the source format mid-tap; never feed that to the old converter.
private struct BufferConverter {
  private let converter: AVAudioConverter?
  private let source: AVAudioFormat
  private let target: AVAudioFormat

  init(from source: AVAudioFormat, to target: AVAudioFormat) throws {
    guard source.channelCount > 0, source.sampleRate.isFinite, source.sampleRate > 0,
          target.sampleRate.isFinite, target.sampleRate > 0 else { throw DictationError.audioFormatUnavailable }
    self.source = source
    if target.commonFormat == .pcmFormatInt16 && target.channelCount == 1 {
      self.target = target
    } else {
      guard let mono = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: target.sampleRate, channels: 1, interleaved: true
      ) else { throw DictationError.audioFormatUnavailable }
      self.target = mono
    }
    converter = source == self.target ? nil : AVAudioConverter(from: source, to: self.target)
    converter?.primeMethod = .none
  }

  // AVAudioConverter may request input repeatedly. Transfer the copied
  // buffer once, even on SDKs that import the callback as @Sendable.
  private final class Input: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer: AVAudioPCMBuffer?

    init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }

    func take() -> AVAudioPCMBuffer? {
      lock.withLock {
        defer { buffer = nil }
        return buffer
      }
    }
  }

  func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    guard buffer.format == source, buffer.frameLength > 0 else { return nil }
    if source == target { return buffer }
    guard let converter else { return nil }
    let frames = Double(buffer.frameLength) * target.sampleRate / source.sampleRate
    let capacity = AVAudioFrameCount(frames.rounded(.up)) + 16
    guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
    let input = Input(buffer)
    var error: NSError?
    converter.convert(to: output, error: &error) { @Sendable _, status in
      let next = input.take()
      status.pointee = next == nil ? .noDataNow : .haveData
      return next
    }
    return error == nil && output.frameLength > 0 ? output : nil
  }
}
