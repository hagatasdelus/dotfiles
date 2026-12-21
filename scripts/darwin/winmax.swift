#!/usr/bin/swift

import Cocoa

// MARK: - AppKit bootstrap

// `NSScreen.visibleFrame` reports the full screen until AppKit initializes.
@discardableResult
func startAppKit() -> NSApplication {
  NSApplication.shared
}

// MARK: - Coordinate conversion

// Accessibility uses a top-left origin; AppKit screens use bottom-left.
func primaryScreenTop() -> CGFloat {
  NSScreen.screens.first?.frame.maxY ?? 0
}

extension CGPoint {
  var accessibilityFlipped: CGPoint {
    CGPoint(x: x, y: primaryScreenTop() - y)
  }
}

extension CGRect {
  var accessibilityFlipped: CGRect {
    CGRect(
      x: origin.x,
      y: primaryScreenTop() - origin.y - height,
      width: width,
      height: height)
  }
}

// MARK: - Accessibility attribute access

let enhancedInterfaceAttribute = "AXEnhancedUserInterface"

func attributeValue(of element: AXUIElement, named attribute: String) -> AnyObject? {
  var value: AnyObject?
  let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
  return status == .success ? value : nil
}

func point(of element: AXUIElement, named attribute: String) -> CGPoint? {
  guard let value = attributeValue(of: element, named: attribute),
    CFGetTypeID(value) == AXValueGetTypeID()
  else { return nil }
  var result = CGPoint.zero
  guard AXValueGetValue(value as! AXValue, .cgPoint, &result) else { return nil }
  return result
}

func size(of element: AXUIElement, named attribute: String) -> CGSize? {
  guard let value = attributeValue(of: element, named: attribute),
    CFGetTypeID(value) == AXValueGetTypeID()
  else { return nil }
  var result = CGSize.zero
  guard AXValueGetValue(value as! AXValue, .cgSize, &result) else { return nil }
  return result
}

func setPosition(of element: AXUIElement, to position: CGPoint) {
  var value = position
  guard let wrapped = AXValueCreate(.cgPoint, &value) else { return }
  AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, wrapped)
}

func setSize(of element: AXUIElement, to newSize: CGSize) {
  var value = newSize
  guard let wrapped = AXValueCreate(.cgSize, &value) else { return }
  AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, wrapped)
}

func frame(of window: AXUIElement) -> CGRect? {
  guard let origin = point(of: window, named: kAXPositionAttribute),
    let extent = size(of: window, named: kAXSizeAttribute)
  else { return nil }
  return CGRect(origin: origin, size: extent)
}

func enhancedInterfaceEnabled(for application: AXUIElement) -> Bool? {
  attributeValue(of: application, named: enhancedInterfaceAttribute) as? Bool
}

func setEnhancedInterface(for application: AXUIElement, enabled: Bool) {
  AXUIElementSetAttributeValue(
    application, enhancedInterfaceAttribute as CFString, enabled as CFBoolean)
}

func setFrame(of window: AXUIElement, in application: AXUIElement?, to frame: CGRect) {
  // Enhanced UI can make some apps jump under the menu bar on the next resize.
  if let application = application, enhancedInterfaceEnabled(for: application) == true {
    setEnhancedInterface(for: application, enabled: false)
  }
  setSize(of: window, to: frame.size)
  setPosition(of: window, to: frame.origin)
  setSize(of: window, to: frame.size)
}

// MARK: - Stable window identity

// Private system call that maps a window to its stable id.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(
  _ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>
) -> AXError

func stableWindowID(of window: AXUIElement) -> UInt32? {
  var id: CGWindowID = 0
  guard _AXUIElementGetWindow(window, &id) == .success, id != 0 else { return nil }
  return id
}

// MARK: - Screen geometry

extension NSScreen {
  var maximizableFrame: CGRect {
    // Keep the window below the notch on macOS 12+.
    var result = visibleFrame
    guard #available(macOS 12.0, *), safeAreaInsets.top > 0 else { return result }
    let allowedTop = frame.maxY - safeAreaInsets.top
    guard result.maxY > allowedTop else { return result }
    result.size.height -= result.maxY - allowedTop
    return result
  }
}

func screen(containing windowFrame: CGRect) -> NSScreen? {
  let flipped = windowFrame.accessibilityFlipped
  var best = NSScreen.main
  var bestArea: CGFloat = 0
  for candidate in NSScreen.screens {
    if candidate.frame.contains(flipped) { return candidate }
    let overlap = candidate.frame.intersection(flipped)
    guard !overlap.isNull else { continue }
    let area = overlap.width * overlap.height
    if area > bestArea {
      bestArea = area
      best = candidate
    }
  }
  return best
}

// MARK: - Window metadata

struct WindowInfo: Codable, Equatable {
  // Stable window id, independent of order and title changes.
  let windowID: UInt32
  let app: String
  let bundleID: String?
  let pid: Int32
  // Zero-based position in the application's accessibility window list.
  let windowIndex: Int
  let title: String
  let minimized: Bool

  enum CodingKeys: String, CodingKey {
    case windowID = "window_id"
    case app
    case bundleID = "bundle_id"
    case pid
    case windowIndex = "window_index"
    case title
    case minimized
  }
}

struct ApplicationInfo: Equatable {
  let name: String
  let bundleID: String?
  let executableName: String?
  let pid: Int32
  let isFrontmost: Bool
  let focusedWindowIndex: Int?
  let windows: [WindowInfo]

  var matchTokens: [String] {
    var tokens = [name]
    if let bundleID { tokens.append(bundleID) }
    if let executableName {
      tokens.append(executableName)
      tokens.append((executableName as NSString).deletingPathExtension)
    }
    return tokens.map(normalizedName).filter { !$0.isEmpty }
  }
}

struct WindowKey: Hashable {
  let pid: Int32
  let windowID: UInt32
}

enum CandidateKind: String, Encodable {
  case application
  case window
}

struct Candidate: Encodable {
  let kind: CandidateKind
  let name: String
  let bundleID: String?
  let pid: Int32
  let windowID: UInt32?
  let windowIndex: Int?
  let title: String?
  let minimized: Bool?

  enum CodingKeys: String, CodingKey {
    case kind
    case name
    case bundleID = "bundle_id"
    case pid
    case windowID = "window_id"
    case windowIndex = "window_index"
    case title
    case minimized
  }

  init(application: ApplicationInfo) {
    kind = .application
    name = application.name
    bundleID = application.bundleID
    pid = application.pid
    windowID = nil
    windowIndex = nil
    title = nil
    minimized = nil
  }

  init(window: WindowInfo) {
    kind = .window
    name = window.app
    bundleID = window.bundleID
    pid = window.pid
    windowID = window.windowID
    windowIndex = window.windowIndex
    title = window.title
    minimized = window.minimized
  }

  var humanDescription: String {
    switch kind {
    case .application:
      return "\(name) (pid \(pid))"
    case .window:
      let titleText = title ?? "Untitled Window"
      let minimizedText = minimized == true ? " (minimized)" : ""
      return "\(name) — \(titleText)\(minimizedText) "
        + "(window-id \(windowID ?? 0), window-index \(windowIndex ?? 0))"
    }
  }
}

struct WinmaxError: Error {
  let message: String
  let code: String
  let exitCode: Int32
  let candidates: [Candidate]

  init(
    _ message: String, code: String = "error", exitCode: Int32 = 1,
    candidates: [Candidate] = []
  ) {
    self.message = message
    self.code = code
    self.exitCode = exitCode
    self.candidates = candidates
  }
}

func humanMessage(for error: WinmaxError) -> String {
  guard !error.candidates.isEmpty else { return error.message }
  let lines = error.candidates.enumerated().map { index, candidate in
    "  \(index + 1). \(candidate.humanDescription)"
  }
  return error.message + ":\n" + lines.joined(separator: "\n")
}

func normalizedName(_ name: String) -> String {
  name
    .folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current
    )
    .trimmingCharacters(in: .whitespacesAndNewlines)
}

func sortedApplications(_ applications: [ApplicationInfo]) -> [ApplicationInfo] {
  applications.sorted { left, right in
    if left.pid == right.pid { return false }
    if left.isFrontmost != right.isFrontmost { return left.isFrontmost }
    let comparison = left.name.localizedCaseInsensitiveCompare(right.name)
    if comparison == .orderedSame { return left.pid < right.pid }
    return comparison == .orderedAscending
  }
}

// MARK: - Window backend

protocol WindowBackend {
  func applications() -> [ApplicationInfo]
  func readFrame(of window: WindowInfo) -> CGRect?
  func maximizableFrame(for window: WindowInfo, containing frame: CGRect) -> CGRect?
  func applyFrame(_ frame: CGRect, to window: WindowInfo)
}

func applicationName(of application: NSRunningApplication) -> String {
  if let name = application.localizedName, !name.isEmpty { return name }
  if let bundleIdentifier = application.bundleIdentifier, !bundleIdentifier.isEmpty {
    return bundleIdentifier
  }
  return application.executableURL?.lastPathComponent ?? "pid \(application.processIdentifier)"
}

func title(of window: AXUIElement) -> String {
  guard let title = attributeValue(of: window, named: kAXTitleAttribute) as? String else {
    return "Untitled Window"
  }
  let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
  return trimmed.isEmpty ? "Untitled Window" : trimmed
}

func isMinimized(_ window: AXUIElement) -> Bool {
  (attributeValue(of: window, named: kAXMinimizedAttribute) as? Bool) ?? false
}

func isStandardWindow(_ window: AXUIElement) -> Bool {
  // Treat unclassified windows as standard.
  guard let subrole = attributeValue(of: window, named: kAXSubroleAttribute) as? String else {
    return true
  }
  return subrole == kAXStandardWindowSubrole
}

func focusedWindow(of application: AXUIElement) -> AXUIElement? {
  guard let focused = attributeValue(of: application, named: kAXFocusedWindowAttribute),
    CFGetTypeID(focused) == AXUIElementGetTypeID()
  else { return nil }
  return (focused as! AXUIElement)
}

final class LiveBackend: WindowBackend {
  private var targets: [WindowKey: (window: AXUIElement, application: AXUIElement)] = [:]

  func applications() -> [ApplicationInfo] {
    targets.removeAll()
    let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
    let currentPID = ProcessInfo.processInfo.processIdentifier
    let running = NSWorkspace.shared.runningApplications.filter {
      guard !$0.isTerminated && $0.processIdentifier != currentPID else { return false }
      return $0.activationPolicy == .regular || $0.processIdentifier == frontmostPID
    }

    var result: [ApplicationInfo] = []
    for application in running {
      let processID = application.processIdentifier
      let applicationElement = AXUIElementCreateApplication(processID)
      let rawWindows =
        (attributeValue(of: applicationElement, named: kAXWindowsAttribute) as? [AXUIElement])
        ?? []
      let standardIndexes = rawWindows.enumerated()
        .filter { isStandardWindow($0.element) }
        .map(\.offset)
      let includedIndexes = standardIndexes.isEmpty ? Array(rawWindows.indices) : standardIndexes
      let focusedIndex = focusedWindow(of: applicationElement).flatMap { focused in
        rawWindows.firstIndex { CFEqual($0, focused) }
      }
      let appName = applicationName(of: application)

      var windows: [WindowInfo] = []
      for rawIndex in includedIndexes {
        let element = rawWindows[rawIndex]
        guard let windowID = stableWindowID(of: element) else { continue }
        let info = WindowInfo(
          windowID: windowID,
          app: appName,
          bundleID: application.bundleIdentifier,
          pid: processID,
          windowIndex: rawIndex,
          title: title(of: element),
          minimized: isMinimized(element))
        windows.append(info)
        targets[WindowKey(pid: processID, windowID: windowID)] = (element, applicationElement)
      }
      result.append(
        ApplicationInfo(
          name: appName,
          bundleID: application.bundleIdentifier,
          executableName: application.executableURL?.lastPathComponent,
          pid: processID,
          isFrontmost: processID == frontmostPID,
          focusedWindowIndex: focusedIndex,
          windows: windows))
    }
    return result
  }

  func readFrame(of window: WindowInfo) -> CGRect? {
    guard let target = targets[WindowKey(pid: window.pid, windowID: window.windowID)] else {
      return nil
    }
    return frame(of: target.window)
  }

  func maximizableFrame(for window: WindowInfo, containing currentFrame: CGRect) -> CGRect? {
    guard let screen = screen(containing: currentFrame) else { return nil }
    return screen.maximizableFrame.accessibilityFlipped
  }

  func applyFrame(_ frame: CGRect, to window: WindowInfo) {
    guard let target = targets[WindowKey(pid: window.pid, windowID: window.windowID)] else {
      return
    }
    setFrame(of: target.window, in: target.application, to: frame)
  }
}

#if WINMAX_TEST
  // MARK: - Deterministic test backend

  private struct FixtureDocument: Decodable {
    let applications: [FixtureApplication]
  }

  private struct FixtureApplication: Decodable {
    let name: String
    let bundleID: String?
    let executableName: String?
    let pid: Int32
    let frontmost: Bool?
    let focusedWindowIndex: Int?
    let windows: [FixtureWindow]

    enum CodingKeys: String, CodingKey {
      case name
      case bundleID = "bundle_id"
      case executableName = "executable_name"
      case pid
      case frontmost
      case focusedWindowIndex = "focused_window_index"
      case windows
    }
  }

  private struct FixtureWindow: Decodable {
    let windowID: UInt32
    let title: String
    let minimized: Bool?
    let frame: [Double]
    let maximizableFrame: [Double]

    enum CodingKeys: String, CodingKey {
      case windowID = "window_id"
      case title
      case minimized
      case frame
      case maximizableFrame = "maximizable_frame"
    }
  }

  private struct ActionEvent: Encodable {
    let action: String
    let pid: Int32
    let windowID: UInt32
    let windowIndex: Int
    let title: String
    let frame: [Double]

    enum CodingKeys: String, CodingKey {
      case action
      case pid
      case windowID = "window_id"
      case windowIndex = "window_index"
      case title
      case frame
    }
  }

  private func rect(from values: [Double]) -> CGRect? {
    guard values.count == 4 else { return nil }
    return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
  }

  final class FixtureBackend: WindowBackend {
    private let applicationInfos: [ApplicationInfo]
    private let frames: [WindowKey: CGRect]
    private let maximizableFrames: [WindowKey: CGRect]
    private let actionsPath: String?

    init() throws {
      let environment = ProcessInfo.processInfo.environment
      guard let fixturePath = environment["WINMAX_TEST_FIXTURE"] else {
        throw WinmaxError("WINMAX_TEST_FIXTURE is not set")
      }
      let data = try Data(contentsOf: URL(fileURLWithPath: fixturePath))
      let document = try JSONDecoder().decode(FixtureDocument.self, from: data)

      var infos: [ApplicationInfo] = []
      var frames: [WindowKey: CGRect] = [:]
      var maximizableFrames: [WindowKey: CGRect] = [:]
      for application in document.applications {
        var windows: [WindowInfo] = []
        for (index, window) in application.windows.enumerated() {
          guard let frame = rect(from: window.frame),
            let maximizableFrame = rect(from: window.maximizableFrame)
          else {
            throw WinmaxError("invalid frame for \(application.name) window \(index)")
          }
          let info = WindowInfo(
            windowID: window.windowID,
            app: application.name,
            bundleID: application.bundleID,
            pid: application.pid,
            windowIndex: index,
            title: window.title,
            minimized: window.minimized ?? false)
          windows.append(info)
          let key = WindowKey(pid: application.pid, windowID: window.windowID)
          frames[key] = frame
          maximizableFrames[key] = maximizableFrame
        }
        infos.append(
          ApplicationInfo(
            name: application.name,
            bundleID: application.bundleID,
            executableName: application.executableName,
            pid: application.pid,
            isFrontmost: application.frontmost ?? false,
            focusedWindowIndex: application.focusedWindowIndex,
            windows: windows))
      }
      applicationInfos = infos
      self.frames = frames
      self.maximizableFrames = maximizableFrames
      actionsPath = environment["WINMAX_TEST_ACTIONS"]
    }

    func applications() -> [ApplicationInfo] { applicationInfos }

    func readFrame(of window: WindowInfo) -> CGRect? {
      frames[WindowKey(pid: window.pid, windowID: window.windowID)]
    }

    func maximizableFrame(for window: WindowInfo, containing frame: CGRect) -> CGRect? {
      maximizableFrames[WindowKey(pid: window.pid, windowID: window.windowID)]
    }

    func applyFrame(_ frame: CGRect, to window: WindowInfo) {
      guard let actionsPath else { return }
      let event = ActionEvent(
        action: "set_frame",
        pid: window.pid,
        windowID: window.windowID,
        windowIndex: window.windowIndex,
        title: window.title,
        frame: [
          Double(frame.origin.x), Double(frame.origin.y), Double(frame.size.width),
          Double(frame.size.height),
        ])
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys]
      guard var data = try? encoder.encode(event) else { return }
      data.append(0x0A)
      let url = URL(fileURLWithPath: actionsPath)
      if !FileManager.default.fileExists(atPath: actionsPath) {
        FileManager.default.createFile(atPath: actionsPath, contents: nil)
      }
      guard let handle = try? FileHandle(forWritingTo: url) else { return }
      _ = try? handle.seekToEnd()
      try? handle.write(contentsOf: data)
      try? handle.close()
    }
  }
#endif

// MARK: - Window search

struct WindowChoice {
  let window: WindowInfo
  let label: String
}

func sanitized(_ text: String) -> String {
  text
    .replacingOccurrences(of: "\t", with: " ")
    .replacingOccurrences(of: "\n", with: " ")
    .replacingOccurrences(of: "\r", with: " ")
}

func windowChoices(from applications: [ApplicationInfo]) -> [WindowChoice] {
  var choices: [WindowChoice] = []
  for application in applications {
    let windows = application.windows
    for (index, window) in windows.enumerated() {
      var label = application.name
      if windows.count > 1 {
        label += " (\(index + 1)/\(windows.count))"
      }
      label += " — \(window.title)"
      if window.minimized {
        label += " (minimized)"
      }
      choices.append(WindowChoice(window: window, label: sanitized(label)))
    }
  }
  return choices
}

func executable(named name: String) -> URL? {
  var directories = (ProcessInfo.processInfo.environment["PATH"] ?? "")
    .split(separator: ":")
    .map(String.init)
  directories.append(contentsOf: ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"])
  for directory in directories {
    let candidate = URL(fileURLWithPath: directory).appendingPathComponent(name)
    if FileManager.default.isExecutableFile(atPath: candidate.path) {
      return candidate
    }
  }
  return nil
}

private struct PipePair {
  let read: Int32
  let write: Int32
}

private func makeCloexecPipe() throws -> PipePair {
  var descriptors: [Int32] = [-1, -1]
  guard pipe(&descriptors) == 0 else {
    throw WinmaxError("cannot create pipe: \(String(cString: strerror(errno)))")
  }
  var readFD = descriptors[0]
  var writeFD = descriptors[1]

  func moveAboveStandardDescriptors(_ descriptor: Int32) throws -> Int32 {
    guard descriptor <= STDERR_FILENO else { return descriptor }
    let moved = fcntl(descriptor, F_DUPFD_CLOEXEC, STDERR_FILENO + 1)
    guard moved >= 0 else {
      throw WinmaxError("cannot create pipe: \(String(cString: strerror(errno)))")
    }
    close(descriptor)
    return moved
  }

  do {
    readFD = try moveAboveStandardDescriptors(readFD)
    writeFD = try moveAboveStandardDescriptors(writeFD)
    guard fcntl(readFD, F_SETFD, FD_CLOEXEC) == 0,
      fcntl(writeFD, F_SETFD, FD_CLOEXEC) == 0
    else {
      throw WinmaxError("cannot create pipe: \(String(cString: strerror(errno)))")
    }
  } catch {
    close(readFD)
    close(writeFD)
    throw error
  }
  return PipePair(read: readFD, write: writeFD)
}

private final class SynchronizedData {
  private let lock = NSLock()
  private var storage = Data()

  func store(_ data: Data) {
    lock.lock()
    storage = data
    lock.unlock()
  }

  func load() -> Data {
    lock.lock()
    defer { lock.unlock() }
    return storage
  }
}

private func writeAll(_ data: Data, to descriptor: Int32) {
  data.withUnsafeBytes { rawBuffer in
    writeBuffer(rawBuffer, to: descriptor)
  }
  close(descriptor)
}

private func writeBuffer(_ buffer: UnsafeRawBufferPointer, to descriptor: Int32) {
  guard var pointer = buffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
    return
  }
  var remaining = buffer.count
  while remaining > 0 {
    let written = Darwin.write(descriptor, pointer, remaining)
    if written > 0 {
      pointer += written
      remaining -= written
    } else if written < 0 && errno == EINTR {
      continue
    } else {
      break
    }
  }
}

private func readAll(from descriptor: Int32) -> Data {
  var data = Data()
  var buffer = [UInt8](repeating: 0, count: 16 * 1024)
  while true {
    let count = buffer.withUnsafeMutableBytes { rawBuffer in
      Darwin.read(descriptor, rawBuffer.baseAddress, rawBuffer.count)
    }
    if count > 0 {
      data.append(contentsOf: buffer[0..<count])
    } else if count == 0 {
      break
    } else if errno == EINTR {
      continue
    } else {
      break
    }
  }
  close(descriptor)
  return data
}

private struct ProcessResult {
  let status: Int32
  let stdout: Data
  let stderr: Data
}

private func exitStatus(fromWaitStatus rawStatus: Int32) -> Int32 {
  let signal = rawStatus & 0x7f
  return signal == 0 ? (rawStatus >> 8) & 0xff : signal
}

private func spawnProcess(
  executable: URL, arguments: [String], inputPipe: PipePair, outputPipe: PipePair,
  errorPipe: PipePair
) throws -> pid_t {
  let command = [executable.path] + arguments
  var argv: [UnsafeMutablePointer<CChar>?] = command.map { strdup($0) }
  argv.append(nil)
  defer {
    for pointer in argv {
      free(pointer)
    }
  }
  let environment = ProcessInfo.processInfo.environment.map { "\($0.key)=\($0.value)" }
  var envp: [UnsafeMutablePointer<CChar>?] = environment.map { strdup($0) }
  envp.append(nil)
  defer {
    for pointer in envp {
      free(pointer)
    }
  }

  func launchError(_ code: Int32) -> WinmaxError {
    WinmaxError(
      "cannot run \(executable.lastPathComponent): \(String(cString: strerror(code)))")
  }

  var actions: posix_spawn_file_actions_t?
  guard posix_spawn_file_actions_init(&actions) == 0 else {
    throw launchError(errno)
  }
  defer {
    posix_spawn_file_actions_destroy(&actions)
  }

  let redirections: [(source: Int32, target: Int32)] = [
    (inputPipe.read, STDIN_FILENO),
    (outputPipe.write, STDOUT_FILENO),
    (errorPipe.write, STDERR_FILENO),
  ]
  for redirection in redirections {
    let result = posix_spawn_file_actions_adddup2(
      &actions, redirection.source, redirection.target)
    guard result == 0 else {
      throw launchError(result)
    }
  }
  let descriptors = [
    inputPipe.read, inputPipe.write,
    outputPipe.read, outputPipe.write,
    errorPipe.read, errorPipe.write,
  ]
  for descriptor in descriptors {
    let result = posix_spawn_file_actions_addclose(&actions, descriptor)
    guard result == 0 else {
      throw launchError(result)
    }
  }

  var processID: pid_t = 0
  let spawnResult = executable.path.withCString { path in
    posix_spawn(&processID, path, &actions, nil, &argv, &envp)
  }
  guard spawnResult == 0 else {
    throw launchError(spawnResult)
  }
  return processID
}

// Spawns in the caller's process group so fzf can use /dev/tty.
private func runProcess(
  executable: URL, arguments: [String], input: Data
) throws -> ProcessResult {
  let inputPipe = try makeCloexecPipe()
  let outputPipe = try makeCloexecPipe()
  let errorPipe = try makeCloexecPipe()
  let descriptors = [
    inputPipe.read, inputPipe.write,
    outputPipe.read, outputPipe.write,
    errorPipe.read, errorPipe.write,
  ]
  var ownsDescriptors = true
  defer {
    if ownsDescriptors {
      for descriptor in descriptors {
        close(descriptor)
      }
    }
  }

  let processID = try spawnProcess(
    executable: executable, arguments: arguments, inputPipe: inputPipe,
    outputPipe: outputPipe, errorPipe: errorPipe)
  ownsDescriptors = false
  close(inputPipe.read)
  close(outputPipe.write)
  close(errorPipe.write)

  // Let fzf clean up on Ctrl-C and ignore broken pipes if it exits early.
  let previousSIGPIPE = signal(SIGPIPE, SIG_IGN)
  let previousSIGINT = signal(SIGINT, SIG_IGN)
  defer {
    signal(SIGPIPE, previousSIGPIPE)
    signal(SIGINT, previousSIGINT)
  }

  let output = SynchronizedData()
  let errorOutput = SynchronizedData()
  let group = DispatchGroup()

  group.enter()
  DispatchQueue.global(qos: .userInitiated).async {
    writeAll(input, to: inputPipe.write)
    group.leave()
  }
  group.enter()
  DispatchQueue.global(qos: .userInitiated).async {
    output.store(readAll(from: outputPipe.read))
    group.leave()
  }
  group.enter()
  DispatchQueue.global(qos: .userInitiated).async {
    errorOutput.store(readAll(from: errorPipe.read))
    group.leave()
  }

  var rawStatus: Int32 = 0
  var waitedPID: pid_t
  repeat {
    waitedPID = waitpid(processID, &rawStatus, 0)
  } while waitedPID == -1 && errno == EINTR
  let waitError = waitedPID == -1 ? errno : 0
  group.wait()
  guard waitedPID == processID else {
    throw WinmaxError(
      "cannot wait for \(executable.lastPathComponent): \(String(cString: strerror(waitError)))")
  }

  let status = exitStatus(fromWaitStatus: rawStatus)
  return ProcessResult(status: status, stdout: output.load(), stderr: errorOutput.load())
}

func searchWindow(applications: [ApplicationInfo], command: Command) throws -> WindowInfo? {
  let choices = windowChoices(from: applications)
  guard !choices.isEmpty else {
    throw WinmaxError("no windows found", code: "window_not_found")
  }
  guard let fzf = executable(named: "fzf") else {
    throw WinmaxError("fzf is required for --search", code: "fzf_not_found", exitCode: 127)
  }

  let input =
    choices.enumerated()
    .map { "\($0.offset)\t\($0.element.label)" }
    .joined(separator: "\n") + "\n"

  let result = try runProcess(
    executable: fzf,
    arguments: [
      "--delimiter=\t",
      "--with-nth=2..",
      "--prompt=\(command.searchPrompt)",
      "--height=40%",
      "--layout=reverse",
    ],
    input: Data(input.utf8))

  switch result.status {
  case 0:
    break
  case 1, 130:
    // No match or cancelled.
    return nil
  default:
    let message =
      String(data: result.stderr, encoding: .utf8)?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    throw WinmaxError(
      message.isEmpty ? "fzf exited with status \(result.status)" : message)
  }

  guard let outputText = String(data: result.stdout, encoding: .utf8),
    let selectedLine = outputText.split(separator: "\n").first,
    let indexText = selectedLine.split(separator: "\t", maxSplits: 1).first,
    let index = Int(indexText),
    choices.indices.contains(index)
  else {
    throw WinmaxError("cannot parse fzf selection")
  }
  return choices[index].window
}

// MARK: - Selection

enum AppSelector {
  case query(String)
  case pid(Int32)
}

func ambiguousApplicationsError(
  _ candidates: [ApplicationInfo], query: String
) -> WinmaxError {
  let sorted = candidates.sorted { left, right in
    let comparison = left.name.localizedCaseInsensitiveCompare(right.name)
    if comparison == .orderedSame { return left.pid < right.pid }
    return comparison == .orderedAscending
  }
  return WinmaxError(
    "multiple applications match \"\(query)\"",
    code: "ambiguous_application",
    candidates: sorted.map { Candidate(application: $0) })
}

func selectApplication(
  _ selector: AppSelector?, from applications: [ApplicationInfo]
) throws -> ApplicationInfo {
  guard let selector else {
    guard let frontmost = applications.first(where: \.isFrontmost) else {
      throw WinmaxError("no frontmost application", code: "application_not_found")
    }
    return frontmost
  }

  switch selector {
  case .pid(let pid):
    guard let application = applications.first(where: { $0.pid == pid }) else {
      throw WinmaxError(
        "no running application with pid \(pid)", code: "application_not_found")
    }
    return application
  case .query(let name):
    let query = normalizedName(name)
    guard !query.isEmpty else {
      throw WinmaxError(
        "no running application matching \"\(name)\"", code: "application_not_found")
    }
    let exact = applications.filter { $0.matchTokens.contains(query) }
    if exact.count == 1 { return exact[0] }
    if exact.count > 1 { throw ambiguousApplicationsError(exact, query: name) }

    let partial = applications.filter { application in
      application.matchTokens.contains { $0.contains(query) }
    }
    if partial.count == 1 { return partial[0] }
    if partial.isEmpty {
      throw WinmaxError(
        "no running application matching \"\(name)\"", code: "application_not_found")
    }
    throw ambiguousApplicationsError(partial, query: name)
  }
}

func ambiguousWindowsError(
  _ matches: [(application: ApplicationInfo, window: WindowInfo)], query: String
) -> WinmaxError {
  let applicationNames = Set(matches.map { $0.application.name })
  let message: String
  if applicationNames.count == 1, let application = matches.first?.application {
    message = "multiple windows match \"\(query)\" in \(application.name)"
  } else {
    message = "multiple windows match \"\(query)\""
  }
  return WinmaxError(
    message,
    code: "ambiguous_window",
    candidates: matches.map { Candidate(window: $0.window) })
}

func scopedApplications(
  for options: Options, from applications: [ApplicationInfo]
) throws -> [ApplicationInfo] {
  if let selector = options.app {
    return [try selectApplication(selector, from: applications)]
  }
  return applications
}

func selectWindows(
  options: Options, applications: [ApplicationInfo]
) throws -> [WindowInfo] {
  if let windowID = options.windowID {
    let scope = try scopedApplications(for: options, from: applications)
    for application in scope {
      if let match = application.windows.first(where: { $0.windowID == windowID }) {
        return [match]
      }
    }
    throw WinmaxError("no window with id \(windowID)", code: "window_not_found")
  }

  if let titleQuery = options.windowTitle {
    let scope = try scopedApplications(for: options, from: applications)
    let query = normalizedName(titleQuery)
    let pairs = scope.flatMap { application in
      application.windows.map { (application: application, window: $0) }
    }
    let exact = pairs.filter { normalizedName($0.window.title) == query }
    let matches =
      exact.isEmpty
      ? pairs.filter { normalizedName($0.window.title).contains(query) }
      : exact
    if matches.isEmpty {
      let suffix = scope.count == 1 ? " in \(scope[0].name)" : ""
      throw WinmaxError(
        "no window title matching \"\(titleQuery)\"\(suffix)", code: "window_not_found")
    }
    if matches.count > 1 && !options.allWindows {
      throw ambiguousWindowsError(matches, query: titleQuery)
    }
    return matches.map(\.window)
  }

  let application = try selectApplication(options.app, from: applications)

  if let index = options.windowIndex {
    guard let match = application.windows.first(where: { $0.windowIndex == index }) else {
      let available = application.windows.map { String($0.windowIndex) }.joined(separator: ", ")
      throw WinmaxError(
        "no window with index \(index) for \(application.name) (available: \(available))",
        code: "window_not_found")
    }
    return [match]
  }

  guard !application.windows.isEmpty else {
    throw WinmaxError("no window found for \(application.name)", code: "window_not_found")
  }

  if options.allWindows {
    return application.windows
  }
  if let focusedIndex = application.focusedWindowIndex,
    let focused = application.windows.first(where: { $0.windowIndex == focusedIndex })
  {
    return [focused]
  }
  return [application.windows[0]]
}

// MARK: - Saved-frame store

struct FrameStore {
  let directory: URL

  init(directory: URL = URL(fileURLWithPath: NSTemporaryDirectory())) {
    self.directory = directory
  }

  func key(for window: WindowInfo) -> String {
    "winmax_\(window.pid)_\(window.windowID)"
  }

  func url(for window: WindowInfo) -> URL {
    directory.appendingPathComponent("\(key(for: window)).frame")
  }

  func save(_ frame: CGRect, for window: WindowInfo) {
    let line = "\(frame.origin.x) \(frame.origin.y) \(frame.width) \(frame.height)"
    try? line.write(to: url(for: window), atomically: true, encoding: .utf8)
  }

  func load(for window: WindowInfo) -> CGRect? {
    guard let line = try? String(contentsOf: url(for: window), encoding: .utf8) else {
      return nil
    }
    let values = line.split(separator: " ").compactMap { Double($0) }
    guard values.count == 4 else { return nil }
    return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
  }

  func clear(for window: WindowInfo) {
    try? FileManager.default.removeItem(at: url(for: window))
  }
}

// MARK: - Command results

struct RectJSON: Encodable {
  let x: Double
  let y: Double
  let width: Double
  let height: Double

  init(_ rect: CGRect) {
    x = Double(rect.origin.x)
    y = Double(rect.origin.y)
    width = Double(rect.size.width)
    height = Double(rect.size.height)
  }
}

struct ActionResult: Encodable {
  let window: WindowInfo
  let action: String
  let reason: String?
  let from: RectJSON?
  let to: RectJSON?
}

struct ListWindowsResponse: Encodable {
  let ok: Bool
  let command: String
  let windows: [WindowInfo]
}

struct ActionsResponse: Encodable {
  let ok: Bool
  let command: String
  let dryRun: Bool
  let results: [ActionResult]

  enum CodingKeys: String, CodingKey {
    case ok
    case command
    case dryRun = "dry_run"
    case results
  }
}

struct ErrorBody: Encodable {
  let code: String
  let message: String
  let candidates: [Candidate]?
}

struct ErrorResponse: Encodable {
  let ok: Bool
  let command: String
  let error: ErrorBody
}

func writeJSON<T: Encodable>(_ value: T) throws {
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
  var data = try encoder.encode(value)
  data.append(0x0A)
  FileHandle.standardOutput.write(data)
}

func reportError(_ error: WinmaxError, command: String, asJSON: Bool) {
  if asJSON {
    let body = ErrorBody(
      code: error.code,
      message: error.message,
      candidates: error.candidates.isEmpty ? nil : error.candidates)
    try? writeJSON(ErrorResponse(ok: false, command: command, error: body))
  } else {
    FileHandle.standardError.write(Data("winmax: \(humanMessage(for: error))\n".utf8))
  }
}

func formatRect(_ rect: RectJSON) -> String {
  "(\(rect.x),\(rect.y) \(rect.width)x\(rect.height))"
}

func printDryRun(_ results: [ActionResult]) {
  for result in results {
    let label = "\(result.window.app) — \(result.window.title)"
    if result.action == "none" {
      print("none  \(result.window.windowID)  \(label)  \(result.reason ?? "")")
    } else {
      let from = result.from.map(formatRect) ?? "?"
      let to = result.to.map(formatRect) ?? "?"
      print("\(result.action)  \(result.window.windowID)  \(label)  \(from) -> \(to)")
    }
  }
}

// MARK: - Commands

func isMaximized(_ windowFrame: CGRect, target: CGRect) -> Bool {
  let tolerance: CGFloat = 4
  return abs(windowFrame.origin.x - target.origin.x) < tolerance
    && abs(windowFrame.origin.y - target.origin.y) < tolerance
    && abs(windowFrame.width - target.width) < tolerance
    && abs(windowFrame.height - target.height) < tolerance
}

func maximize(
  _ window: WindowInfo, force: Bool, dryRun: Bool, backend: WindowBackend, store: FrameStore
) throws -> ActionResult {
  guard let current = backend.readFrame(of: window) else {
    throw WinmaxError("cannot read window frame", code: "frame_unavailable")
  }
  guard let target = backend.maximizableFrame(for: window, containing: current) else {
    throw WinmaxError("cannot determine screen", code: "screen_unavailable")
  }
  let alreadyMaximized = isMaximized(current, target: target)
  if dryRun && !force && alreadyMaximized {
    return ActionResult(
      window: window,
      action: "none",
      reason: "already maximized",
      from: RectJSON(current),
      to: RectJSON(target))
  }

  if !dryRun {
    // Re-applying corrects drift without overwriting the frame saved for restore.
    if !alreadyMaximized {
      store.save(current, for: window)
    }
    backend.applyFrame(target, to: window)
  }
  return ActionResult(
    window: window,
    action: "maximize",
    reason: nil,
    from: RectJSON(current),
    to: RectJSON(target))
}

func restore(
  _ window: WindowInfo, dryRun: Bool, backend: WindowBackend, store: FrameStore
) throws -> ActionResult {
  guard let saved = store.load(for: window) else {
    throw WinmaxError("no saved frame to restore", code: "no_saved_frame")
  }
  let current = backend.readFrame(of: window)
  if !dryRun {
    backend.applyFrame(saved, to: window)
    store.clear(for: window)
  }
  return ActionResult(
    window: window,
    action: "restore",
    reason: nil,
    from: current.map { RectJSON($0) },
    to: RectJSON(saved))
}

func toggle(
  _ window: WindowInfo, dryRun: Bool, backend: WindowBackend, store: FrameStore
) throws -> ActionResult {
  guard let current = backend.readFrame(of: window) else {
    throw WinmaxError("cannot read window frame", code: "frame_unavailable")
  }
  guard let target = backend.maximizableFrame(for: window, containing: current) else {
    throw WinmaxError("cannot determine screen", code: "screen_unavailable")
  }

  if isMaximized(current, target: target), store.load(for: window) != nil {
    return try restore(window, dryRun: dryRun, backend: backend, store: store)
  }
  return try maximize(window, force: false, dryRun: dryRun, backend: backend, store: store)
}

func listWindows(options: Options, applications: [ApplicationInfo]) throws -> [WindowInfo] {
  if let selector = options.app {
    return try selectApplication(selector, from: applications).windows
  }
  return applications.flatMap(\.windows)
}

func execute(options: Options, backend: WindowBackend, store: FrameStore) throws -> [ActionResult] {
  let applications = sortedApplications(backend.applications())

  let targets: [WindowInfo]
  if options.search {
    guard let selected = try searchWindow(applications: applications, command: options.command)
    else { return [] }
    targets = [selected]
  } else {
    targets = try selectWindows(options: options, applications: applications)
  }

  var results: [ActionResult] = []
  for target in targets {
    switch options.command {
    case .maximize:
      results.append(
        try maximize(
          target, force: options.force, dryRun: options.dryRun, backend: backend, store: store))
    case .restore:
      results.append(
        try restore(target, dryRun: options.dryRun, backend: backend, store: store))
    case .toggle:
      results.append(
        try toggle(target, dryRun: options.dryRun, backend: backend, store: store))
    case .listWindows:
      break
    }
  }
  return results
}

func requireAccessibility() throws {
  guard AXIsProcessTrusted() else {
    throw WinmaxError(
      "Accessibility permission not granted. Grant it to the app running this script in "
        + "System Settings › Privacy & Security › Accessibility.",
      code: "accessibility_denied",
      exitCode: 2)
  }
}

// MARK: - Command line options

enum Command: String {
  case maximize
  case restore
  case toggle
  case listWindows = "list-windows"

  var searchPrompt: String {
    switch self {
    case .maximize:
      return "Maximize Window > "
    case .restore:
      return "Restore Window > "
    case .toggle:
      return "Toggle Window > "
    case .listWindows:
      return "Window > "
    }
  }
}

struct Options {
  let command: Command
  let app: AppSelector?
  let search: Bool
  let force: Bool
  let windowID: UInt32?
  let windowIndex: Int?
  let windowTitle: String?
  let allWindows: Bool
  let dryRun: Bool
  let json: Bool
}

let usage = """
usage: winmax.swift <maximize|restore|toggle|list-windows> [options]

application selection:
  --app <name|bundle-id|pid>  Target a running application (defaults to frontmost).
  --app-pid <pid>             Target a running application by process id.

window selection:
  --window-id <id>            Target a stable window id from list-windows.
  --window-index <n>          Target n in the application's current AX window order.
  --window-title <text>       Target a unique title match (all apps when --app is omitted).
  -a, --all-windows           Target every window in scope, or every title match.

other options:
  -s, --search                Pick a window interactively with fzf.
  --force                     Maximize even if already maximized (maximize only).
  --dry-run                   Report planned changes without applying them.
  --json                      Print machine-readable JSON.
  -h, --help                  Show this help.
"""

func usageError(_ message: String) -> WinmaxError {
  WinmaxError("\(message)\n\(usage)", code: "usage", exitCode: 64)
}

func splitOption(_ argument: String) -> (name: String, inlineValue: String?) {
  guard argument.hasPrefix("--"), let equals = argument.firstIndex(of: "=") else {
    return (argument, nil)
  }
  return (
    String(argument[..<equals]),
    String(argument[argument.index(after: equals)...])
  )
}

func optionValue(
  _ option: String, inline: String?, arguments: [String], index: inout Int
) throws -> String {
  if let inline { return inline }
  let next = index + 1
  guard next < arguments.count else {
    throw usageError("\(option) requires a value")
  }
  index = next
  return arguments[next]
}

func rejectInlineValue(_ name: String, _ inlineValue: String?) throws {
  guard inlineValue == nil else {
    throw usageError("\(name) does not take a value")
  }
}

func parseAppSelector(_ value: String) throws -> AppSelector {
  if let pid = Int32(value) {
    guard pid > 0 else {
      throw usageError("--app pid must be a positive integer: \(value)")
    }
    return .pid(pid)
  }
  guard !normalizedName(value).isEmpty else {
    throw usageError("--app must not be empty")
  }
  return .query(value)
}

func parseAppPID(_ value: String) throws -> Int32 {
  guard let pid = Int32(value), pid > 0 else {
    throw usageError("--app-pid must be a positive integer: \(value)")
  }
  return pid
}

func parseWindowID(_ value: String) throws -> UInt32 {
  guard let id = UInt32(value), id > 0 else {
    throw usageError("--window-id must be a positive integer: \(value)")
  }
  return id
}

func parseWindowIndex(_ value: String) throws -> Int {
  guard let index = Int(value), index >= 0 else {
    throw usageError("--window-index must be a non-negative integer: \(value)")
  }
  return index
}

private func validateOptions(_ options: Options) throws {
  if options.command == .listWindows {
    let unsupported = options.search || options.force || options.allWindows || options.dryRun
      || options.windowID != nil || options.windowIndex != nil || options.windowTitle != nil
    guard !unsupported else {
      throw usageError("list-windows only accepts --app, --app-pid, and --json")
    }
    return
  }

  if options.search
    && (options.app != nil || options.allWindows || options.windowID != nil
      || options.windowIndex != nil || options.windowTitle != nil)
  {
    throw usageError("cannot combine --search with an application or window selector")
  }
  let selectorCount = [
    options.windowID != nil, options.windowIndex != nil, options.windowTitle != nil,
  ].filter { $0 }.count
  if selectorCount > 1 {
    throw usageError("cannot combine --window-id, --window-index, and --window-title")
  }
  if options.allWindows && (options.windowID != nil || options.windowIndex != nil) {
    throw usageError("cannot combine --all-windows with --window-id or --window-index")
  }
  if options.force && options.command != .maximize {
    throw usageError("--force is only valid with maximize")
  }
  if let windowTitle = options.windowTitle, normalizedName(windowTitle).isEmpty {
    throw usageError("--window-title must not be empty")
  }
}

func parseOptions(_ arguments: [String]) throws -> Options {
  guard let first = arguments.first else {
    return Options(
      command: .toggle, app: nil, search: false, force: false, windowID: nil,
      windowIndex: nil, windowTitle: nil, allWindows: false, dryRun: false, json: false)
  }
  guard let command = Command(rawValue: first) else {
    throw usageError("unknown command: \(first)")
  }

  var app: AppSelector?
  var appOption: String?
  var search = false
  var force = false
  var allWindows = false
  var dryRun = false
  var json = false
  var windowID: UInt32?
  var windowIndex: Int?
  var windowTitle: String?
  var parsesOptions = true
  var index = 1

  while index < arguments.count {
    let argument = arguments[index]
    if parsesOptions && argument == "--" {
      parsesOptions = false
      index += 1
      continue
    }
    if parsesOptions && argument.hasPrefix("-") && argument != "-" {
      let (name, inlineValue) = splitOption(argument)
      switch name {
      case "-s", "--search":
        try rejectInlineValue(name, inlineValue)
        search = true
      case "-a", "--all-windows":
        try rejectInlineValue(name, inlineValue)
        allWindows = true
      case "--force":
        try rejectInlineValue(name, inlineValue)
        force = true
      case "--dry-run":
        try rejectInlineValue(name, inlineValue)
        dryRun = true
      case "--json":
        try rejectInlineValue(name, inlineValue)
        json = true
      case "--app", "--app-pid":
        if let appOption {
          throw usageError("cannot combine \(appOption) with \(name)")
        }
        appOption = name
        let value = try optionValue(
          name, inline: inlineValue, arguments: arguments, index: &index)
        if name == "--app" {
          app = try parseAppSelector(value)
        } else {
          app = .pid(try parseAppPID(value))
        }
      case "--window-id":
        let value = try optionValue(
          name, inline: inlineValue, arguments: arguments, index: &index)
        windowID = try parseWindowID(value)
      case "--window-index":
        let value = try optionValue(
          name, inline: inlineValue, arguments: arguments, index: &index)
        windowIndex = try parseWindowIndex(value)
      case "--window-title":
        windowTitle = try optionValue(
          name, inline: inlineValue, arguments: arguments, index: &index)
      default:
        throw usageError("unknown option: \(argument)")
      }
      index += 1
      continue
    }
    throw usageError("unexpected argument: \(argument)")
  }

  let options = Options(
    command: command, app: app, search: search, force: force, windowID: windowID,
    windowIndex: windowIndex, windowTitle: windowTitle, allWindows: allWindows,
    dryRun: dryRun, json: json)
  try validateOptions(options)
  return options
}

func flagPresent(_ flag: String, in arguments: [String]) -> Bool {
  for argument in arguments {
    if argument == "--" { return false }
    if argument == flag { return true }
  }
  return false
}

func commandName(in arguments: [String]) -> String {
  guard let first = arguments.first, let command = Command(rawValue: first) else {
    return ""
  }
  return command.rawValue
}

// MARK: - Entry point

let arguments = Array(CommandLine.arguments.dropFirst())
let wantsJSON = flagPresent("--json", in: arguments)
let requestedCommand = commandName(in: arguments)

do {
  if flagPresent("--help", in: arguments) || flagPresent("-h", in: arguments) {
    print(usage)
    exit(0)
  }

  let options = try parseOptions(arguments)

  #if WINMAX_TEST
  let backend: WindowBackend = try FixtureBackend()
  let storagePath = ProcessInfo.processInfo.environment["WINMAX_TEST_STORAGE"]
    ?? NSTemporaryDirectory()
  let store = FrameStore(directory: URL(fileURLWithPath: storagePath))
  #else
  startAppKit()
  try requireAccessibility()
  let backend: WindowBackend = LiveBackend()
  let store = FrameStore()
  #endif

  if options.command == .listWindows {
    let applications = sortedApplications(backend.applications())
    let windows = try listWindows(options: options, applications: applications)
    try writeJSON(
      ListWindowsResponse(ok: true, command: options.command.rawValue, windows: windows))
    exit(0)
  }

  let results = try execute(options: options, backend: backend, store: store)
  if options.json {
    try writeJSON(
      ActionsResponse(
        ok: true, command: options.command.rawValue, dryRun: options.dryRun, results: results))
  } else if options.dryRun {
    printDryRun(results)
  }
} catch let error as WinmaxError {
  reportError(error, command: requestedCommand, asJSON: wantsJSON)
  exit(error.exitCode)
} catch {
  reportError(
    WinmaxError("\(error)", code: "internal_error"),
    command: requestedCommand, asJSON: wantsJSON)
  exit(1)
}
