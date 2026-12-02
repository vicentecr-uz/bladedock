import CryptoKit
import Foundation

public enum ClipboardMessageType: UInt8, Sendable {
    case auth = 0x01
    case authOK = 0x02
    case ping = 0x03
    case pong = 0x04
    case text = 0x10
    case image = 0x11
    case files = 0x12
}

public struct ClipboardFileEntry: Equatable, Sendable {
    public let relativePath: String
    public let isDirectory: Bool
    public let data: Data

    public init(relativePath: String, isDirectory: Bool = false, data: Data = Data()) {
        self.relativePath = relativePath
        self.isDirectory = isDirectory
        self.data = data
    }
}

public enum ClipboardMessage: Equatable, Sendable {
    case auth(String)
    case authOK
    case ping
    case pong
    case text(String)
    case image(Data)
    case files([ClipboardFileEntry])

    public var type: ClipboardMessageType {
        switch self {
        case .auth: .auth
        case .authOK: .authOK
        case .ping: .ping
        case .pong: .pong
        case .text: .text
        case .image: .image
        case .files: .files
        }
    }
}

public enum ClipboardProtocolError: Error, Equatable, Sendable {
    case frameTooLarge(Int)
    case emptyFrame
    case unknownMessageType(UInt8)
    case invalidUTF8
    case malformedFileBundle
    case unsafeRelativePath(String)
    case payloadTooLarge(Int)
    case tooManyFiles(Int)
}

public enum ClipboardSyncProtocol {
    public static let defaultPort: UInt16 = 47999
    // Ceiling: 100 MiB per clipboard transfer (kept in memory for framing).
    // Upgrade path: stream file entries directly to disk if multi-GB clipboard copies are ever needed.
    public static let maxPayloadBytes = 100 * 1024 * 1024
    public static let maxFrameBytes = maxPayloadBytes + (16 * 1024 * 1024)
    public static let maxFileEntries = 2_000

    public static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        for index in bytes.indices {
            bytes[index] = UInt8.random(in: 0...255)
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    public static func fingerprint(type: ClipboardMessageType, payload: Data) -> String {
        var hasher = SHA256()
        hasher.update(data: Data([type.rawValue]))
        hasher.update(data: payload)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func sanitizeRelativePath(_ rawPath: String) throws -> String {
        let normalized = rawPath.replacingOccurrences(of: "\\", with: "/")
        guard !normalized.isEmpty,
              !normalized.hasPrefix("/"),
              !normalized.contains("\0"),
              !normalized.contains(":")
        else {
            throw ClipboardProtocolError.unsafeRelativePath(rawPath)
        }

        let parts = normalized.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty else {
            throw ClipboardProtocolError.unsafeRelativePath(rawPath)
        }

        for part in parts {
            if part.isEmpty || part == "." || part == ".." {
                throw ClipboardProtocolError.unsafeRelativePath(rawPath)
            }
        }

        return parts.joined(separator: "/")
    }

    public static func encodeFrame(_ message: ClipboardMessage) throws -> Data {
        let payload: Data
        switch message {
        case let .auth(token):
            payload = Data(token.utf8)
        case .authOK, .ping, .pong:
            payload = Data()
        case let .text(text):
            payload = Data(text.utf8)
        case let .image(pngData):
            payload = pngData
        case let .files(entries):
            payload = try encodeFileBundle(entries)
        }

        let bodyLength = 1 + payload.count
        guard bodyLength <= maxFrameBytes else {
            throw ClipboardProtocolError.frameTooLarge(bodyLength)
        }

        var frame = Data(capacity: 4 + bodyLength)
        var bigEndianLength = UInt32(bodyLength).bigEndian
        withUnsafeBytes(of: &bigEndianLength) { frame.append(contentsOf: $0) }
        frame.append(message.type.rawValue)
        frame.append(payload)
        return frame
    }

    public static func decodeFrameBody(_ body: Data) throws -> ClipboardMessage {
        guard let rawType = body.first else {
            throw ClipboardProtocolError.emptyFrame
        }
        guard let messageType = ClipboardMessageType(rawValue: rawType) else {
            throw ClipboardProtocolError.unknownMessageType(rawType)
        }

        let payload = body.dropFirst()
        switch messageType {
        case .auth:
            guard let token = String(data: payload, encoding: .utf8) else {
                throw ClipboardProtocolError.invalidUTF8
            }
            return .auth(token)
        case .authOK:
            return .authOK
        case .ping:
            return .ping
        case .pong:
            return .pong
        case .text:
            guard let text = String(data: payload, encoding: .utf8) else {
                throw ClipboardProtocolError.invalidUTF8
            }
            return .text(text)
        case .image:
            return .image(Data(payload))
        case .files:
            return .files(try decodeFileBundle(Data(payload)))
        }
    }

    public static func encodeFileBundle(_ entries: [ClipboardFileEntry]) throws -> Data {
        guard entries.count <= maxFileEntries else {
            throw ClipboardProtocolError.tooManyFiles(entries.count)
        }

        var totalBytes = 4
        var normalizedEntries: [(pathData: Data, isDirectory: Bool, data: Data)] = []
        normalizedEntries.reserveCapacity(entries.count)

        for entry in entries {
            let safePath = try sanitizeRelativePath(entry.relativePath)
            let pathData = Data(safePath.utf8)
            guard pathData.count <= Int(UInt16.max) else {
                throw ClipboardProtocolError.unsafeRelativePath(entry.relativePath)
            }
            totalBytes += 1 + 2 + pathData.count + (entry.isDirectory ? 0 : 8 + entry.data.count)
            guard totalBytes <= maxPayloadBytes else {
                throw ClipboardProtocolError.payloadTooLarge(totalBytes)
            }
            normalizedEntries.append((pathData, entry.isDirectory, entry.isDirectory ? Data() : entry.data))
        }

        var output = Data(capacity: totalBytes)
        var countBE = UInt32(normalizedEntries.count).bigEndian
        withUnsafeBytes(of: &countBE) { output.append(contentsOf: $0) }

        for entry in normalizedEntries {
            output.append(entry.isDirectory ? 1 : 0)
            var pathLenBE = UInt16(entry.pathData.count).bigEndian
            withUnsafeBytes(of: &pathLenBE) { output.append(contentsOf: $0) }
            output.append(entry.pathData)

            if !entry.isDirectory {
                var dataLenBE = UInt64(entry.data.count).bigEndian
                withUnsafeBytes(of: &dataLenBE) { output.append(contentsOf: $0) }
                output.append(entry.data)
            }
        }

        return output
    }

    public static func decodeFileBundle(_ data: Data) throws -> [ClipboardFileEntry] {
        var cursor = data.startIndex

        func readUInt8() throws -> UInt8 {
            guard cursor < data.endIndex else { throw ClipboardProtocolError.malformedFileBundle }
            let value = data[cursor]
            cursor = data.index(after: cursor)
            return value
        }

        func readUInt16BE() throws -> UInt16 {
            guard data.distance(from: cursor, to: data.endIndex) >= 2 else {
                throw ClipboardProtocolError.malformedFileBundle
            }
            let b0 = UInt16(data[cursor])
            let b1 = UInt16(data[data.index(after: cursor)])
            cursor = data.index(cursor, offsetBy: 2)
            return (b0 << 8) | b1
        }

        func readUInt32BE() throws -> UInt32 {
            guard data.distance(from: cursor, to: data.endIndex) >= 4 else {
                throw ClipboardProtocolError.malformedFileBundle
            }
            var value: UInt32 = 0
            for _ in 0..<4 {
                value = (value << 8) | UInt32(data[cursor])
                cursor = data.index(after: cursor)
            }
            return value
        }

        func readUInt64BE() throws -> UInt64 {
            guard data.distance(from: cursor, to: data.endIndex) >= 8 else {
                throw ClipboardProtocolError.malformedFileBundle
            }
            var value: UInt64 = 0
            for _ in 0..<8 {
                value = (value << 8) | UInt64(data[cursor])
                cursor = data.index(after: cursor)
            }
            return value
        }

        func readBytes(_ count: Int) throws -> Data {
            guard count >= 0, data.distance(from: cursor, to: data.endIndex) >= count else {
                throw ClipboardProtocolError.malformedFileBundle
            }
            let end = data.index(cursor, offsetBy: count)
            let slice = data[cursor..<end]
            cursor = end
            return Data(slice)
        }

        let count = Int(try readUInt32BE())
        guard count <= maxFileEntries else {
            throw ClipboardProtocolError.tooManyFiles(count)
        }

        var entries: [ClipboardFileEntry] = []
        entries.reserveCapacity(count)

        for _ in 0..<count {
            let kind = try readUInt8()
            guard kind == 0 || kind == 1 else {
                throw ClipboardProtocolError.malformedFileBundle
            }
            let pathLen = Int(try readUInt16BE())
            let pathBytes = try readBytes(pathLen)
            guard let rawPath = String(data: pathBytes, encoding: .utf8) else {
                throw ClipboardProtocolError.invalidUTF8
            }
            let safePath = try sanitizeRelativePath(rawPath)

            if kind == 1 {
                entries.append(ClipboardFileEntry(relativePath: safePath, isDirectory: true))
            } else {
                let fileLen64 = try readUInt64BE()
                guard fileLen64 <= UInt64(maxPayloadBytes) else {
                    throw ClipboardProtocolError.payloadTooLarge(Int(min(fileLen64, UInt64(Int.max))))
                }
                let fileData = try readBytes(Int(fileLen64))
                entries.append(ClipboardFileEntry(relativePath: safePath, isDirectory: false, data: fileData))
            }
        }

        guard cursor == data.endIndex else {
            throw ClipboardProtocolError.malformedFileBundle
        }

        return entries
    }

    public static func packURLs(
        _ urls: [URL],
        maxBytes: Int = maxPayloadBytes,
        maxEntries: Int = maxFileEntries
    ) throws -> [ClipboardFileEntry] {
        let fm = FileManager.default
        var entries: [ClipboardFileEntry] = []
        var totalBytes = 0
        var usedRootNames: Set<String> = []

        func uniqueRootName(for url: URL) -> String {
            let base = url.lastPathComponent.isEmpty ? "item" : url.lastPathComponent
            if !usedRootNames.contains(base) {
                usedRootNames.insert(base)
                return base
            }
            let ext = url.pathExtension
            let stem = ext.isEmpty ? base : String(base.dropLast(ext.count + 1))
            var counter = 2
            while true {
                let candidate = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
                if !usedRootNames.contains(candidate) {
                    usedRootNames.insert(candidate)
                    return candidate
                }
                counter += 1
            }
        }

        for url in urls {
            guard url.isFileURL else { continue }
            let resourceValues = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey])
            if resourceValues?.isSymbolicLink == true { continue }

            let rootName = uniqueRootName(for: url)
            if resourceValues?.isDirectory == true {
                var addedAny = false
                let resolvedRoot = url.resolvingSymlinksInPath()
                let rootPrefix = resolvedRoot.path.hasSuffix("/") ? resolvedRoot.path : resolvedRoot.path + "/"
                if let enumerator = fm.enumerator(
                    at: resolvedRoot,
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey],
                    options: []
                ) {
                    while let child = enumerator.nextObject() as? URL {
                        let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey])
                        if values?.isSymbolicLink == true {
                            enumerator.skipDescendants()
                            continue
                        }
                        let childPath = child.resolvingSymlinksInPath().path
                        guard childPath.hasPrefix(rootPrefix) else { continue }
                        let relativeSuffix = String(childPath.dropFirst(rootPrefix.count))
                        let relPath = try sanitizeRelativePath("\(rootName)/\(relativeSuffix)")

                        if values?.isDirectory == true {
                            guard entries.count + 1 <= maxEntries else {
                                throw ClipboardProtocolError.tooManyFiles(entries.count + 1)
                            }
                            entries.append(ClipboardFileEntry(relativePath: relPath, isDirectory: true))
                            addedAny = true
                        } else if values?.isRegularFile == true {
                            let fileData = try Data(contentsOf: child)
                            totalBytes += fileData.count
                            guard totalBytes <= maxBytes else {
                                throw ClipboardProtocolError.payloadTooLarge(totalBytes)
                            }
                            guard entries.count + 1 <= maxEntries else {
                                throw ClipboardProtocolError.tooManyFiles(entries.count + 1)
                            }
                            entries.append(ClipboardFileEntry(relativePath: relPath, isDirectory: false, data: fileData))
                            addedAny = true
                        }
                    }
                }
                if !addedAny {
                    guard entries.count + 1 <= maxEntries else {
                        throw ClipboardProtocolError.tooManyFiles(entries.count + 1)
                    }
                    entries.append(ClipboardFileEntry(relativePath: try sanitizeRelativePath(rootName), isDirectory: true))
                }
            } else if resourceValues?.isRegularFile == true {
                let fileData = try Data(contentsOf: url)
                totalBytes += fileData.count
                guard totalBytes <= maxBytes else {
                    throw ClipboardProtocolError.payloadTooLarge(totalBytes)
                }
                guard entries.count + 1 <= maxEntries else {
                    throw ClipboardProtocolError.tooManyFiles(entries.count + 1)
                }
                entries.append(ClipboardFileEntry(relativePath: try sanitizeRelativePath(rootName), isDirectory: false, data: fileData))
            }
        }

        return entries
    }

    public static func unpackEntries(_ entries: [ClipboardFileEntry], into batchDirectory: URL) throws -> [URL] {
        let fm = FileManager.default
        try fm.createDirectory(at: batchDirectory, withIntermediateDirectories: true)

        var topLevelNames: [String] = []
        var seenTopLevel: Set<String> = []

        for entry in entries {
            let safePath = try sanitizeRelativePath(entry.relativePath)
            if let firstComponent = safePath.split(separator: "/").first {
                let name = String(firstComponent)
                if seenTopLevel.insert(name).inserted {
                    topLevelNames.append(name)
                }
            }

            let destination = batchDirectory.appendingPathComponent(safePath)
            if entry.isDirectory {
                try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            } else {
                try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try entry.data.write(to: destination, options: .atomic)
            }
        }

        return topLevelNames.map { batchDirectory.appendingPathComponent($0) }
    }

    public static func shouldPreferImageOverText(_ text: String?) -> Bool {
        guard let text else { return true }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        if !trimmed.contains(where: \.isNewline),
           let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"),
           url.host != nil
        {
            return true
        }
        return false
    }

    public static func windowsClipboardInstallerPowerShell(for config: AppConfig) -> String? {
        let macIP = config.macCableIP.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = config.clipboardSyncToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard NetworkDiagnostics.isValidIPv4(macIP), !token.isEmpty else { return nil }
        let port = config.clipboardSyncPort

        let escapedToken = token.replacingOccurrences(of: "\"", with: "")
        let csSource = windowsCompanionCSharpSource(macIP: macIP, port: port, token: escapedToken)

        return """
        # Run in PowerShell on your Windows PC (no Administrator required)
        $ErrorActionPreference = 'Stop'
        $installDir = Join-Path $env:LOCALAPPDATA 'BladeDock'
        New-Item -ItemType Directory -Path $installDir -Force | Out-Null
        $sourcePath = Join-Path $installDir 'BladeDockClipboard.cs'
        $exePath = Join-Path $installDir 'BladeDockClipboard.exe'

        Get-Process -Name 'BladeDockClipboard' -ErrorAction SilentlyContinue | Stop-Process -Force

        @'
        \(csSource)
        '@ | Set-Content -Path $sourcePath -Encoding UTF8

        $csc = Join-Path $env:WINDIR 'Microsoft.NET\\Framework64\\v4.0.30319\\csc.exe'
        if (-not (Test-Path $csc)) {
            $csc = Join-Path $env:WINDIR 'Microsoft.NET\\Framework\\v4.0.30319\\csc.exe'
        }
        if (-not (Test-Path $csc)) {
            throw "Built-in .NET C# compiler (csc.exe) not found."
        }

        & $csc /nologo /target:winexe /optimize+ /out:$exePath /r:System.Windows.Forms.dll /r:System.Drawing.dll $sourcePath
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to compile BladeDockClipboard.exe (exit code $LASTEXITCODE)."
        }

        Set-ItemProperty -Path 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run' -Name 'BladeDockClipboard' -Value ('"' + $exePath + '"')
        Start-Process -FilePath $exePath
        Write-Host "BladeDock Clipboard Sync installed and running (target \(macIP):\(port))."
        """
    }

    private static func windowsCompanionCSharpSource(macIP: String, port: UInt16, token: String) -> String {
        """
        using System;
        using System.Collections.Concurrent;
        using System.Collections.Generic;
        using System.Collections.Specialized;
        using System.Drawing;
        using System.Drawing.Imaging;
        using System.IO;
        using System.Linq;
        using System.Net.Sockets;
        using System.Runtime.InteropServices;
        using System.Security.Cryptography;
        using System.Text;
        using System.Threading;
        using System.Windows.Forms;

        namespace BladeDockClipboard
        {
            internal static class Program
            {
                private const string TargetHost = "\(macIP)";
                private const int TargetPort = \(port);
                private const string AuthToken = "\(token)";
                private const int MaxPayloadBytes = \(maxPayloadBytes);
                private const int MaxFrameBytes = \(maxFrameBytes);
                private const int MaxFileEntries = \(maxFileEntries);

                private const byte MsgAuth = 0x01;
                private const byte MsgAuthOK = 0x02;
                private const byte MsgPing = 0x03;
                private const byte MsgPong = 0x04;
                private const byte MsgText = 0x10;
                private const byte MsgImage = 0x11;
                private const byte MsgFiles = 0x12;

                [STAThread]
                private static void Main()
                {
                    bool createdNew;
                    using (var mutex = new Mutex(true, "Local\\\\BladeDockClipboardSync", out createdNew))
                    {
                        if (!createdNew) return;
                        Application.EnableVisualStyles();
                        Application.Run(new ClipboardSyncForm());
                    }
                }

                private sealed class ClipboardSyncForm : Form
                {
                    private const int WM_CLIPBOARDUPDATE = 0x031D;

                    [DllImport("user32.dll", SetLastError = true)]
                    private static extern bool AddClipboardFormatListener(IntPtr hwnd);

                    [DllImport("user32.dll", SetLastError = true)]
                    private static extern bool RemoveClipboardFormatListener(IntPtr hwnd);

                    private readonly BlockingCollection<byte[]> _outbound = new BlockingCollection<byte[]>(32);
                    private readonly string _stagingRoot = Path.Combine(Path.GetTempPath(), "BladeDockClipboard");
                    private volatile bool _isWritingClipboard;
                    private string _lastRemoteHash = string.Empty;
                    private DateTime _lastRemoteTimeUtc = DateTime.MinValue;
                    private string _lastSentHash = string.Empty;
                    private volatile bool _connected;
                    private readonly Thread _networkThread;

                    public ClipboardSyncForm()
                    {
                        ShowInTaskbar = false;
                        FormBorderStyle = FormBorderStyle.FixedToolWindow;
                        WindowState = FormWindowState.Minimized;
                        Opacity = 0;
                        Size = new Size(1, 1);

                        _networkThread = new Thread(NetworkLoop) { IsBackground = true };
                        _networkThread.Start();
                    }

                    protected override void SetVisibleCore(bool value)
                    {
                        if (!IsHandleCreated)
                        {
                            CreateHandle();
                        }
                        base.SetVisibleCore(false);
                    }

                    protected override void OnHandleCreated(EventArgs e)
                    {
                        base.OnHandleCreated(e);
                        AddClipboardFormatListener(Handle);
                    }

                    protected override void OnHandleDestroyed(EventArgs e)
                    {
                        RemoveClipboardFormatListener(Handle);
                        base.OnHandleDestroyed(e);
                    }

                    protected override void WndProc(ref Message m)
                    {
                        if (m.Msg == WM_CLIPBOARDUPDATE && !_isWritingClipboard && _connected)
                        {
                            HandleLocalClipboardChanged();
                        }
                        base.WndProc(ref m);
                    }

                    private void HandleLocalClipboardChanged()
                    {
                        try
                        {
                            byte type;
                            byte[] payload;
                            if (!TryReadLocalClipboard(out type, out payload)) return;

                            var hash = ComputeFingerprint(type, payload);
                            if (hash == _lastRemoteHash && (DateTime.UtcNow - _lastRemoteTimeUtc).TotalSeconds < 4.0)
                            {
                                return;
                            }
                            if (hash == _lastSentHash)
                            {
                                return;
                            }

                            _lastSentHash = hash;
                            EnqueueFrame(BuildFrame(type, payload));
                        }
                        catch
                        {
                        }
                    }

                    private bool TryReadLocalClipboard(out byte type, out byte[] payload)
                    {
                        type = 0;
                        payload = null;

                        for (int attempt = 0; attempt < 6; attempt++)
                        {
                            try
                            {
                                if (Clipboard.ContainsFileDropList())
                                {
                                    var files = Clipboard.GetFileDropList();
                                    if (files != null && files.Count > 0)
                                    {
                                        var paths = new List<string>();
                                        foreach (string p in files) paths.Add(p);
                                        var bundle = PackFilePaths(paths);
                                        if (bundle != null)
                                        {
                                            type = MsgFiles;
                                            payload = bundle;
                                            return true;
                                        }
                                    }
                                    return false;
                                }

                                bool hasImage = Clipboard.ContainsImage() || Clipboard.ContainsData("PNG");
                                bool hasText = Clipboard.ContainsText();
                                string text = hasText ? Clipboard.GetText(TextDataFormat.UnicodeText) : null;

                                if (hasImage && ShouldPreferImageOverText(text))
                                {
                                    var png = ReadClipboardPng();
                                    if (png != null && png.Length > 0 && png.Length <= MaxPayloadBytes)
                                    {
                                        type = MsgImage;
                                        payload = png;
                                        return true;
                                    }
                                }

                                if (hasText && !string.IsNullOrEmpty(text))
                                {
                                    var bytes = Encoding.UTF8.GetBytes(text);
                                    if (bytes.Length <= MaxPayloadBytes)
                                    {
                                        type = MsgText;
                                        payload = bytes;
                                        return true;
                                    }
                                }
                                return false;
                            }
                            catch (ExternalException)
                            {
                                Thread.Sleep(25);
                            }
                        }
                        return false;
                    }

                    private static bool ShouldPreferImageOverText(string text)
                    {
                        if (string.IsNullOrWhiteSpace(text)) return true;
                        var trimmed = text.Trim();
                        if (trimmed.Contains("\\n") || trimmed.Contains("\\r")) return false;
                        Uri uri;
                        return Uri.TryCreate(trimmed, UriKind.Absolute, out uri)
                            && (uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps);
                    }

                    private static byte[] ReadClipboardPng()
                    {
                        if (Clipboard.ContainsData("PNG"))
                        {
                            var pngStream = Clipboard.GetData("PNG") as MemoryStream;
                            if (pngStream != null)
                            {
                                return pngStream.ToArray();
                            }
                        }
                        using (var image = Clipboard.GetImage())
                        {
                            if (image == null) return null;
                            using (var ms = new MemoryStream())
                            {
                                image.Save(ms, ImageFormat.Png);
                                return ms.ToArray();
                            }
                        }
                    }

                    private void ApplyRemoteMessage(byte type, byte[] payload)
                    {
                        if (InvokeRequired)
                        {
                            BeginInvoke(new Action(() => ApplyRemoteMessage(type, payload)));
                            return;
                        }

                        var hash = ComputeFingerprint(type, payload);
                        _lastRemoteHash = hash;
                        _lastRemoteTimeUtc = DateTime.UtcNow;
                        _lastSentHash = hash;
                        _isWritingClipboard = true;

                        try
                        {
                            for (int attempt = 0; attempt < 6; attempt++)
                            {
                                try
                                {
                                    if (type == MsgText)
                                    {
                                        var text = Encoding.UTF8.GetString(payload);
                                        if (text.Length > 0)
                                        {
                                            Clipboard.SetText(text, TextDataFormat.UnicodeText);
                                        }
                                    }
                                    else if (type == MsgImage)
                                    {
                                        using (var ms = new MemoryStream(payload))
                                        using (var img = Image.FromStream(ms))
                                        {
                                            var bmp = new Bitmap(img);
                                            var dataObj = new DataObject();
                                            dataObj.SetData(DataFormats.Bitmap, true, bmp);
                                            dataObj.SetData("PNG", false, new MemoryStream(payload));
                                            Clipboard.SetDataObject(dataObj, true);
                                        }
                                    }
                                    else if (type == MsgFiles)
                                    {
                                        var unpacked = UnpackFileBundle(payload);
                                        if (unpacked.Count > 0)
                                        {
                                            Clipboard.SetFileDropList(unpacked);
                                        }
                                    }
                                    return;
                                }
                                catch (ExternalException)
                                {
                                    Thread.Sleep(25);
                                }
                            }
                        }
                        catch
                        {
                        }
                        finally
                        {
                            _isWritingClipboard = false;
                        }
                    }

                    private void NetworkLoop()
                    {
                        while (true)
                        {
                            TcpClient client = null;
                            try
                            {
                                client = new TcpClient();
                                client.NoDelay = true;
                                var connectTask = client.ConnectAsync(TargetHost, TargetPort);
                                if (!connectTask.Wait(2000) || !client.Connected)
                                {
                                    client.Close();
                                    Thread.Sleep(2000);
                                    continue;
                                }

                                using (var stream = client.GetStream())
                                {
                                    stream.ReadTimeout = 15000;
                                    stream.WriteTimeout = 10000;

                                    var authFrame = BuildFrame(MsgAuth, Encoding.UTF8.GetBytes(AuthToken));
                                    stream.Write(authFrame, 0, authFrame.Length);
                                    stream.Flush();

                                    byte replyType;
                                    byte[] replyPayload;
                                    if (!ReadFrame(stream, out replyType, out replyPayload) || replyType != MsgAuthOK)
                                    {
                                        client.Close();
                                        Thread.Sleep(3000);
                                        continue;
                                    }

                                    // Drain stale queued items from before reconnect
                                    byte[] discarded;
                                    while (_outbound.TryTake(out discarded)) { }

                                    _connected = true;
                                    using (var cts = new CancellationTokenSource())
                                    {
                                        var writerThread = new Thread(() => WriteLoop(stream, cts.Token)) { IsBackground = true };
                                        writerThread.Start();

                                        while (true)
                                        {
                                            byte msgType;
                                            byte[] msgPayload;
                                            if (!ReadFrame(stream, out msgType, out msgPayload)) break;

                                            if (msgType == MsgPing)
                                            {
                                                EnqueueFrame(BuildFrame(MsgPong, new byte[0]));
                                            }
                                            else if (msgType == MsgText || msgType == MsgImage || msgType == MsgFiles)
                                            {
                                                ApplyRemoteMessage(msgType, msgPayload);
                                            }
                                        }

                                        cts.Cancel();
                                    }
                                }
                            }
                            catch
                            {
                            }
                            finally
                            {
                                _connected = false;
                                if (client != null)
                                {
                                    try { client.Close(); } catch { }
                                }
                            }

                            Thread.Sleep(2000);
                        }
                    }

                    private void WriteLoop(NetworkStream stream, CancellationToken token)
                    {
                        try
                        {
                            while (!token.IsCancellationRequested)
                            {
                                byte[] frame;
                                if (_outbound.TryTake(out frame, 5000, token))
                                {
                                    stream.Write(frame, 0, frame.Length);
                                    stream.Flush();
                                }
                                else
                                {
                                    var ping = BuildFrame(MsgPing, new byte[0]);
                                    stream.Write(ping, 0, ping.Length);
                                    stream.Flush();
                                }
                            }
                        }
                        catch
                        {
                            try { stream.Close(); } catch { }
                        }
                    }

                    private void EnqueueFrame(byte[] frame)
                    {
                        if (_outbound.Count >= 30)
                        {
                            byte[] dropped;
                            _outbound.TryTake(out dropped);
                        }
                        _outbound.TryAdd(frame);
                    }

                    private static byte[] BuildFrame(byte type, byte[] payload)
                    {
                        int bodyLen = 1 + payload.Length;
                        var frame = new byte[4 + bodyLen];
                        frame[0] = (byte)((bodyLen >> 24) & 0xFF);
                        frame[1] = (byte)((bodyLen >> 16) & 0xFF);
                        frame[2] = (byte)((bodyLen >> 8) & 0xFF);
                        frame[3] = (byte)(bodyLen & 0xFF);
                        frame[4] = type;
                        if (payload.Length > 0)
                        {
                            Buffer.BlockCopy(payload, 0, frame, 5, payload.Length);
                        }
                        return frame;
                    }

                    private static bool ReadExact(Stream stream, byte[] buffer, int count)
                    {
                        int offset = 0;
                        while (offset < count)
                        {
                            int read = stream.Read(buffer, offset, count - offset);
                            if (read <= 0) return false;
                            offset += read;
                        }
                        return true;
                    }

                    private static bool ReadFrame(Stream stream, out byte type, out byte[] payload)
                    {
                        type = 0;
                        payload = null;
                        var lenBuf = new byte[4];
                        if (!ReadExact(stream, lenBuf, 4)) return false;

                        uint bodyLen = ((uint)lenBuf[0] << 24) | ((uint)lenBuf[1] << 16) | ((uint)lenBuf[2] << 8) | lenBuf[3];
                        if (bodyLen < 1 || bodyLen > MaxFrameBytes) return false;

                        var body = new byte[bodyLen];
                        if (!ReadExact(stream, body, (int)bodyLen)) return false;

                        type = body[0];
                        payload = new byte[bodyLen - 1];
                        if (payload.Length > 0)
                        {
                            Buffer.BlockCopy(body, 1, payload, 0, payload.Length);
                        }
                        return true;
                    }

                    private static string ComputeFingerprint(byte type, byte[] payload)
                    {
                        using (var sha = SHA256.Create())
                        {
                            var input = new byte[1 + payload.Length];
                            input[0] = type;
                            Buffer.BlockCopy(payload, 0, input, 1, payload.Length);
                            return BitConverter.ToString(sha.ComputeHash(input));
                        }
                    }

                    private static string SanitizeRelativePath(string rawPath)
                    {
                        if (string.IsNullOrEmpty(rawPath)) return null;
                        var normalized = rawPath.Replace('\\\\', '/');
                        if (normalized.StartsWith("/") || normalized.Contains("\\0") || normalized.Contains(":")) return null;
                        var parts = normalized.Split('/');
                        if (parts.Length == 0) return null;
                        foreach (var part in parts)
                        {
                            if (string.IsNullOrEmpty(part) || part == "." || part == "..") return null;
                        }
                        return string.Join("/", parts);
                    }

                    private static byte[] PackFilePaths(List<string> paths)
                    {
                        var entries = new List<Tuple<string, bool, byte[]>>();
                        long totalBytes = 4;
                        var usedRoots = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

                        foreach (var rawPath in paths)
                        {
                            if (File.Exists(rawPath))
                            {
                                var attr = File.GetAttributes(rawPath);
                                if ((attr & FileAttributes.ReparsePoint) != 0) continue;
                                var name = MakeUniqueName(Path.GetFileName(rawPath), usedRoots);
                                var data = File.ReadAllBytes(rawPath);
                                totalBytes += 1 + 2 + Encoding.UTF8.GetByteCount(name) + 8 + data.Length;
                                if (totalBytes > MaxPayloadBytes || entries.Count + 1 > MaxFileEntries) return null;
                                entries.Add(Tuple.Create(name, false, data));
                            }
                            else if (Directory.Exists(rawPath))
                            {
                                var attr = File.GetAttributes(rawPath);
                                if ((attr & FileAttributes.ReparsePoint) != 0) continue;
                                var rootName = MakeUniqueName(Path.GetFileName(rawPath.TrimEnd('\\\\', '/')), usedRoots);
                                var rootFull = Path.GetFullPath(rawPath).TrimEnd('\\\\', '/');
                                bool addedAny = false;

                                foreach (var dir in Directory.GetDirectories(rootFull, "*", SearchOption.AllDirectories))
                                {
                                    if ((File.GetAttributes(dir) & FileAttributes.ReparsePoint) != 0) continue;
                                    var rel = rootName + "/" + dir.Substring(rootFull.Length + 1).Replace('\\\\', '/');
                                    totalBytes += 1 + 2 + Encoding.UTF8.GetByteCount(rel);
                                    if (totalBytes > MaxPayloadBytes || entries.Count + 1 > MaxFileEntries) return null;
                                    entries.Add(Tuple.Create(rel, true, new byte[0]));
                                    addedAny = true;
                                }

                                foreach (var file in Directory.GetFiles(rootFull, "*", SearchOption.AllDirectories))
                                {
                                    if ((File.GetAttributes(file) & FileAttributes.ReparsePoint) != 0) continue;
                                    var rel = rootName + "/" + file.Substring(rootFull.Length + 1).Replace('\\\\', '/');
                                    var data = File.ReadAllBytes(file);
                                    totalBytes += 1 + 2 + Encoding.UTF8.GetByteCount(rel) + 8 + data.Length;
                                    if (totalBytes > MaxPayloadBytes || entries.Count + 1 > MaxFileEntries) return null;
                                    entries.Add(Tuple.Create(rel, false, data));
                                    addedAny = true;
                                }

                                if (!addedAny)
                                {
                                    if (entries.Count + 1 > MaxFileEntries) return null;
                                    entries.Add(Tuple.Create(rootName, true, new byte[0]));
                                }
                            }
                        }

                        if (entries.Count == 0) return null;

                        using (var ms = new MemoryStream((int)Math.Min(totalBytes, int.MaxValue)))
                        {
                            WriteUInt32BE(ms, (uint)entries.Count);
                            foreach (var entry in entries)
                            {
                                var pathBytes = Encoding.UTF8.GetBytes(entry.Item1);
                                ms.WriteByte(entry.Item2 ? (byte)1 : (byte)0);
                                WriteUInt16BE(ms, (ushort)pathBytes.Length);
                                ms.Write(pathBytes, 0, pathBytes.Length);
                                if (!entry.Item2)
                                {
                                    WriteUInt64BE(ms, (ulong)entry.Item3.Length);
                                    ms.Write(entry.Item3, 0, entry.Item3.Length);
                                }
                            }
                            return ms.ToArray();
                        }
                    }

                    private static string MakeUniqueName(string baseName, HashSet<string> used)
                    {
                        if (string.IsNullOrEmpty(baseName)) baseName = "item";
                        if (used.Add(baseName)) return baseName;
                        var stem = Path.GetFileNameWithoutExtension(baseName);
                        var ext = Path.GetExtension(baseName);
                        int n = 2;
                        while (true)
                        {
                            var candidate = stem + " (" + n + ")" + ext;
                            if (used.Add(candidate)) return candidate;
                            n++;
                        }
                    }

                    private StringCollection UnpackFileBundle(byte[] payload)
                    {
                        var result = new StringCollection();
                        var batchDir = Path.Combine(_stagingRoot, Guid.NewGuid().ToString("N"));
                        Directory.CreateDirectory(batchDir);

                        var topLevel = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                        int offset = 0;
                        uint count = ReadUInt32BE(payload, ref offset);
                        if (count > MaxFileEntries) return result;

                        for (uint i = 0; i < count; i++)
                        {
                            byte kind = payload[offset++];
                            ushort pathLen = ReadUInt16BE(payload, ref offset);
                            var rawPath = Encoding.UTF8.GetString(payload, offset, pathLen);
                            offset += pathLen;

                            var safePath = SanitizeRelativePath(rawPath);
                            if (safePath == null) return new StringCollection();

                            var firstPart = safePath.Split('/')[0];
                            if (topLevel.Add(firstPart))
                            {
                                result.Add(Path.Combine(batchDir, firstPart));
                            }

                            var dest = Path.Combine(batchDir, safePath.Replace('/', Path.DirectorySeparatorChar));
                            if (kind == 1)
                            {
                                Directory.CreateDirectory(dest);
                            }
                            else
                            {
                                ulong fileLen = ReadUInt64BE(payload, ref offset);
                                if (fileLen > (ulong)MaxPayloadBytes) return new StringCollection();
                                Directory.CreateDirectory(Path.GetDirectoryName(dest));
                                using (var fs = new FileStream(dest, FileMode.Create, FileAccess.Write))
                                {
                                    fs.Write(payload, offset, (int)fileLen);
                                }
                                offset += (int)fileLen;
                            }
                        }

                        PruneOldStagingBatches(batchDir);
                        return result;
                    }

                    private void PruneOldStagingBatches(string keepBatchDir)
                    {
                        try
                        {
                            if (!Directory.Exists(_stagingRoot)) return;
                            var dirs = Directory.GetDirectories(_stagingRoot)
                                .Select(d => new DirectoryInfo(d))
                                .OrderByDescending(d => d.CreationTimeUtc)
                                .ToList();

                            int kept = 0;
                            foreach (var dir in dirs)
                            {
                                if (string.Equals(dir.FullName, keepBatchDir, StringComparison.OrdinalIgnoreCase))
                                {
                                    kept++;
                                    continue;
                                }
                                if (kept < 3)
                                {
                                    kept++;
                                    continue;
                                }
                                try { dir.Delete(true); } catch { }
                            }
                        }
                        catch
                        {
                        }
                    }

                    private static void WriteUInt16BE(Stream s, ushort v)
                    {
                        s.WriteByte((byte)((v >> 8) & 0xFF));
                        s.WriteByte((byte)(v & 0xFF));
                    }

                    private static void WriteUInt32BE(Stream s, uint v)
                    {
                        s.WriteByte((byte)((v >> 24) & 0xFF));
                        s.WriteByte((byte)((v >> 16) & 0xFF));
                        s.WriteByte((byte)((v >> 8) & 0xFF));
                        s.WriteByte((byte)(v & 0xFF));
                    }

                    private static void WriteUInt64BE(Stream s, ulong v)
                    {
                        for (int shift = 56; shift >= 0; shift -= 8)
                        {
                            s.WriteByte((byte)((v >> shift) & 0xFF));
                        }
                    }

                    private static ushort ReadUInt16BE(byte[] buf, ref int offset)
                    {
                        ushort v = (ushort)((buf[offset] << 8) | buf[offset + 1]);
                        offset += 2;
                        return v;
                    }

                    private static uint ReadUInt32BE(byte[] buf, ref int offset)
                    {
                        uint v = ((uint)buf[offset] << 24) | ((uint)buf[offset + 1] << 16) | ((uint)buf[offset + 2] << 8) | buf[offset + 3];
                        offset += 4;
                        return v;
                    }

                    private static ulong ReadUInt64BE(byte[] buf, ref int offset)
                    {
                        ulong v = 0;
                        for (int i = 0; i < 8; i++)
                        {
                            v = (v << 8) | buf[offset + i];
                        }
                        offset += 8;
                        return v;
                    }
                }
            }
        }
        """
    }
}
