import BladeDockCore
import Foundation
import Testing

@Suite("ClipboardSyncProtocol")
struct ClipboardSyncProtocolTests {
    @Test("Roundtrips control, text, image, and file frames")
    func roundtripsAllFrameTypes() throws {
        let messages: [ClipboardMessage] = [
            .auth("secret-token-123"),
            .authOK,
            .ping,
            .pong,
            .text("Hello from Mac 🚀\nLine 2"),
            .image(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])),
            .files([
                ClipboardFileEntry(relativePath: "notes.txt", data: Data("hi".utf8)),
                ClipboardFileEntry(relativePath: "Folder/empty", isDirectory: true),
                ClipboardFileEntry(relativePath: "Folder/sub/data.bin", data: Data([1, 2, 3, 4]))
            ])
        ]

        for message in messages {
            let frame = try ClipboardSyncProtocol.encodeFrame(message)
            #expect(frame.count >= 5)
            let length = Int(frame[0]) << 24 | Int(frame[1]) << 16 | Int(frame[2]) << 8 | Int(frame[3])
            #expect(length == frame.count - 4)

            let decoded = try ClipboardSyncProtocol.decodeFrameBody(Data(frame.dropFirst(4)))
            #expect(decoded == message)
        }
    }

    @Test("Rejects unsafe relative paths and normalizes Windows separators")
    func sanitizesRelativePaths() throws {
        #expect(try ClipboardSyncProtocol.sanitizeRelativePath("Folder\\sub\\file.txt") == "Folder/sub/file.txt")

        let badPaths = ["", "/etc/passwd", "../secret", "a/../b", "a/./b", "C:/Windows/win.ini", "a//b", "bad\0name"]
        for bad in badPaths {
            #expect(throws: ClipboardProtocolError.self) {
                _ = try ClipboardSyncProtocol.sanitizeRelativePath(bad)
            }
        }
    }

    @Test("Packs and unpacks files, nested directories, and duplicate filenames")
    func packsAndUnpacksFilesAndFolders() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("BladeDockClipTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let srcA = tempRoot.appendingPathComponent("srcA", isDirectory: true)
        let srcB = tempRoot.appendingPathComponent("srcB", isDirectory: true)
        let folder = tempRoot.appendingPathComponent("Project", isDirectory: true)
        let nested = folder.appendingPathComponent("Sub", isDirectory: true)
        let emptyDir = tempRoot.appendingPathComponent("EmptyDir", isDirectory: true)

        try fm.createDirectory(at: srcA, withIntermediateDirectories: true)
        try fm.createDirectory(at: srcB, withIntermediateDirectories: true)
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        try fm.createDirectory(at: emptyDir, withIntermediateDirectories: true)

        let file1 = srcA.appendingPathComponent("readme.txt")
        let file2 = srcB.appendingPathComponent("readme.txt")
        let nestedFile = nested.appendingPathComponent("mesh.3dm")

        try Data("first".utf8).write(to: file1)
        try Data("second".utf8).write(to: file2)
        try Data([0xDE, 0xAD, 0xBE, 0xEF]).write(to: nestedFile)

        let entries = try ClipboardSyncProtocol.packURLs([file1, file2, folder, emptyDir])
        let bundle = try ClipboardSyncProtocol.encodeFileBundle(entries)
        let decodedEntries = try ClipboardSyncProtocol.decodeFileBundle(bundle)

        let destDir = tempRoot.appendingPathComponent("unpacked", isDirectory: true)
        let topLevelURLs = try ClipboardSyncProtocol.unpackEntries(decodedEntries, into: destDir)
        let topNames = topLevelURLs.map(\.lastPathComponent)

        #expect(topNames == ["readme.txt", "readme (2).txt", "Project", "EmptyDir"])
        #expect(try Data(contentsOf: destDir.appendingPathComponent("readme.txt")) == Data("first".utf8))
        #expect(try Data(contentsOf: destDir.appendingPathComponent("readme (2).txt")) == Data("second".utf8))
        #expect(try Data(contentsOf: destDir.appendingPathComponent("Project/Sub/mesh.3dm")) == Data([0xDE, 0xAD, 0xBE, 0xEF]))

        var isDir: ObjCBool = false
        #expect(fm.fileExists(atPath: destDir.appendingPathComponent("EmptyDir").path, isDirectory: &isDir))
        #expect(isDir.boolValue)
    }

    @Test("Prefers image over empty or URL text, but keeps real text")
    func imageVsTextHeuristic() {
        #expect(ClipboardSyncProtocol.shouldPreferImageOverText(nil))
        #expect(ClipboardSyncProtocol.shouldPreferImageOverText("   \n"))
        #expect(ClipboardSyncProtocol.shouldPreferImageOverText("https://example.com/image.png"))
        #expect(!ClipboardSyncProtocol.shouldPreferImageOverText("Cell1\tCell2\nCell3\tCell4"))
        #expect(!ClipboardSyncProtocol.shouldPreferImageOverText("Regular copied text"))
    }

    @Test("Decodes legacy AppConfig JSON missing clipboard fields")
    func decodesLegacyAppConfig() throws {
        let legacyJSON = """
        {
            "macCableIP": "10.0.0.1",
            "cableHostIP": "10.0.0.2",
            "cableSubnetMask": "255.255.255.0",
            "cableMTU": 1500,
            "remoteHost": "",
            "hostAppName": "Desktop",
            "transportPreference": "auto",
            "autoLaunchOnCable": true,
            "smbSharePath": "Blade2TB",
            "displayMode": "windowed",
            "displayPreset": "automatic",
            "customWidth": 2560,
            "customHeight": 1600,
            "fps": 120,
            "cableBitrateKbps": 80000,
            "remoteBitrateKbps": 35000,
            "yuv444": true,
            "hdr": false,
            "vsync": true,
            "framePacing": true,
            "absoluteMouse": true,
            "reverseScrollDirection": false,
            "muteOnFocusLoss": false,
            "keepAwake": true,
            "videoCodec": "HEVC",
            "captureSystemKeys": "always",
            "keymap": {
                "enabled": true,
                "profile": "razerPhysical",
                "snapOutShortcut": "controlOptionEscape",
                "useStandardFunctionKeys": true,
                "guardCmdQ": true,
                "customOverrides": []
            }
        }
        """

        let decoded = try JSONDecoder().decode(AppConfig.self, from: Data(legacyJSON.utf8))
        #expect(decoded.clipboardSyncEnabled == true)
        #expect(decoded.clipboardSyncPort == ClipboardSyncProtocol.defaultPort)
        #expect(!decoded.clipboardSyncToken.isEmpty)
    }

    @Test("Generates Windows clipboard installer script with configured IP, port, and token")
    func generatesWindowsInstallerScript() {
        var config = AppConfig(macCableIP: "10.0.0.1", clipboardSyncPort: 47999, clipboardSyncToken: "abc123token")
        let script = ClipboardSyncProtocol.windowsClipboardInstallerPowerShell(for: config)
        #expect(script != nil)
        #expect(script?.contains("TargetHost = \"10.0.0.1\"") == true)
        #expect(script?.contains("TargetPort = 47999") == true)
        #expect(script?.contains("AuthToken = \"abc123token\"") == true)
        #expect(script?.contains("csc.exe") == true)

        config.macCableIP = "not-an-ip"
        #expect(ClipboardSyncProtocol.windowsClipboardInstallerPowerShell(for: config) == nil)
    }
}
