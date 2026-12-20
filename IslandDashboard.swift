//
//  IslandDashboard.swift
//  ISLANDCORE — 设备信息、布局方案与本地配置备份。
//

import SwiftUI
import UIKit
import CryptoKit

private enum IslandProfile: String, CaseIterable, Identifiable, Codable {
    case current = "保持当前布局"
    case iphone14Pro = "iPhone 14 Pro"
    case iphone14ProMax = "iPhone 14 Pro Max"
    case iphone16Pro = "iPhone 16 Pro"
    case iphone16ProMax = "iPhone 16 Pro Max"
    case iphoneAir = "iPhone Air"
    var id: String { rawValue }
    var note: String {
        switch self {
        case .current: return "保留当前方案"
        case .iphone14Pro: return "布局参考方案"
        case .iphone14ProMax: return "布局参考方案"
        case .iphone16Pro: return "布局参考方案"
        case .iphone16ProMax: return "布局参考方案"
        case .iphoneAir: return "布局参考方案"
        }
    }
}

private struct IslandConfiguration: Codable {
    var selectedProfile: IslandProfile
}

private struct IslandBackupRecord: Identifiable, Codable {
    var id: String
    var createdAt: Date
    var fileCount: Int
    var digest: String
    var displayDate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: createdAt)
    }
}

private enum IslandBackupError: LocalizedError {
    case missingBackup, invalidManifest
    var errorDescription: String? {
        switch self {
        case .missingBackup: return "找不到所选备份。"
        case .invalidManifest: return "备份清单校验失败。"
        }
    }
}

// 只处理本应用自己的 Documents 与 ISLANDCORE/Configuration。
// 不访问其他 App 容器、系统目录或系统标识符。
private enum SystemAccessError: Error {
    case implementationNotProvided
}

private struct SystemAccessReport {
    let title: String
    let detail: String
}

private protocol SystemAccessProviding {
    func inspect() -> SystemAccessReport
    func apply(_ profile: IslandProfile) throws
}

// Explicit placeholder: no system-level read/write and no false success state.
private struct UnavailableSystemAccessProvider: SystemAccessProviding {
    func inspect() -> SystemAccessReport {
        SystemAccessReport(title: "系统级接口未接入",
                           detail: "当前只支持保存应用内布局偏好；未执行系统配置修改。")
    }

    func apply(_ profile: IslandProfile) throws {
        throw SystemAccessError.implementationNotProvided
    }
}

private final class IslandBackupStore {
    private let fm = FileManager.default
    private var support: URL {
        fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
    private var appRoot: URL { support.appendingPathComponent("ISLANDCORE", isDirectory: true) }
    private var config: URL { appRoot.appendingPathComponent("Configuration", isDirectory: true) }
    private var backups: URL { appRoot.appendingPathComponent("Backups", isDirectory: true) }
    private var documents: URL { fm.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    func loadConfiguration() -> IslandConfiguration {
        try? fm.createDirectory(at: config, withIntermediateDirectories: true)
        let url = config.appendingPathComponent("layout.json")
        if let data = try? Data(contentsOf: url),
           let value = try? JSONDecoder().decode(IslandConfiguration.self, from: data) { return value }
        return IslandConfiguration(selectedProfile: .current)
    }

    func saveConfiguration(_ value: IslandConfiguration) throws {
        try fm.createDirectory(at: config, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(value)
        try data.write(to: config.appendingPathComponent("layout.json"), options: .atomic)
    }

    func list() -> [IslandBackupRecord] {
        guard let urls = try? fm.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil) else { return [] }
        return urls.compactMap { url in
            guard let data = try? Data(contentsOf: url.appendingPathComponent("record.json")),
                  let record = try? JSONDecoder().decode(IslandBackupRecord.self, from: data) else { return nil }
            return record
        }.sorted { $0.createdAt > $1.createdAt }
    }

    func create() throws -> IslandBackupRecord {
        try fm.createDirectory(at: backups, withIntermediateDirectories: true)
        try fm.createDirectory(at: config, withIntermediateDirectories: true)
        let id = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            + "-" + String(UUID().uuidString.prefix(8))
        let folder = backups.appendingPathComponent(id, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let docsCopy = folder.appendingPathComponent("Documents", isDirectory: true)
        let configCopy = folder.appendingPathComponent("Configuration", isDirectory: true)
        try fm.copyItem(at: documents, to: docsCopy)
        try fm.copyItem(at: config, to: configCopy)
        let files = (try? fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]))?
            .compactMap { $0 as? URL }
            .filter { $0.lastPathComponent != "record.json" && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true } ?? []
        var entries: [String] = []
        for file in files.sorted(by: { $0.path < $1.path }) {
            let data = try Data(contentsOf: file)
            entries.append("\(file.lastPathComponent):\(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())")
        }
        let digest = SHA256.hash(data: Data(entries.joined(separator: "\n").utf8))
            .map { String(format: "%02x", $0) }.joined()
        let record = IslandBackupRecord(id: id, createdAt: Date(), fileCount: files.count, digest: digest)
        try JSONEncoder().encode(record).write(to: folder.appendingPathComponent("record.json"), options: .atomic)
        return record
    }

    func restore(_ record: IslandBackupRecord) throws {
        let folder = backups.appendingPathComponent(record.id, isDirectory: true)
        guard fm.fileExists(atPath: folder.appendingPathComponent("record.json").path) else {
            throw IslandBackupError.missingBackup
        }
        let docsSource = folder.appendingPathComponent("Documents", isDirectory: true)
        let configSource = folder.appendingPathComponent("Configuration", isDirectory: true)
        guard fm.fileExists(atPath: docsSource.path), fm.fileExists(atPath: configSource.path) else {
            throw IslandBackupError.invalidManifest
        }
        let files = (try? fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]))?
            .compactMap { $0 as? URL }
            .filter { $0.lastPathComponent != "record.json" && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true } ?? []
        var entries: [String] = []
        for file in files.sorted(by: { $0.path < $1.path }) {
            let data = try Data(contentsOf: file)
            entries.append("\(file.lastPathComponent):\(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())")
        }
        let actualDigest = SHA256.hash(data: Data(entries.joined(separator: "\n").utf8))
            .map { String(format: "%02x", $0) }.joined()
        guard actualDigest == record.digest, files.count == record.fileCount else {
            throw IslandBackupError.invalidManifest
        }
        let stage = appRoot.appendingPathComponent("RestoreStage-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        let stagedDocs = stage.appendingPathComponent("Documents", isDirectory: true)
        let stagedConfig = stage.appendingPathComponent("Configuration", isDirectory: true)
        try fm.copyItem(at: docsSource, to: stagedDocs)
        try fm.copyItem(at: configSource, to: stagedConfig)
        let rollback = stage.appendingPathComponent("PreviousState", isDirectory: true)
        try fm.createDirectory(at: rollback, withIntermediateDirectories: true)
        let oldDocs = rollback.appendingPathComponent("Documents", isDirectory: true)
        let oldConfig = rollback.appendingPathComponent("Configuration", isDirectory: true)
        do {
            try fm.moveItem(at: documents, to: oldDocs)
            try fm.moveItem(at: config, to: oldConfig)
            try fm.moveItem(at: stagedDocs, to: documents)
            try fm.moveItem(at: stagedConfig, to: config)
        } catch {
            if fm.fileExists(atPath: oldDocs.path) {
                if fm.fileExists(atPath: documents.path) { try? fm.removeItem(at: documents) }
                try? fm.moveItem(at: oldDocs, to: documents)
            }
            if fm.fileExists(atPath: oldConfig.path) {
                if fm.fileExists(atPath: config.path) { try? fm.removeItem(at: config) }
                try? fm.moveItem(at: oldConfig, to: config)
            }
            throw error
        }
    }
}

@MainActor
private final class IslandDashboardModel: ObservableObject {
    @Published var deviceName = "正在识别…"
    @Published var deviceIdentifier = ""
    @Published var systemVersion = UIDevice.current.systemVersion
    @Published var resolution = "—"
    @Published var accessStatus = "尚未检查"
    @Published var accessDetail = "检测范围仅限 ISLANDCORE 自身沙盒。"
    @Published var selectedProfile: IslandProfile
    @Published var backups: [IslandBackupRecord] = []
    @Published var selectedBackupID: String?
    @Published var showProfilePicker = false
    @Published var showRestoreConfirmation = false
    @Published var noticeTitle = ""
    @Published var noticeMessage = ""
    @Published var showNotice = false
    private let backupStore = IslandBackupStore()
    private let systemAccessProvider: SystemAccessProviding = UnavailableSystemAccessProvider()
    var systemAccessReport: SystemAccessReport { systemAccessProvider.inspect() }

    init() {
        selectedProfile = backupStore.loadConfiguration().selectedProfile
        refreshDevice()
        refreshBackups()
    }

    func refreshDevice() {
        var value = utsname()
        uname(&value)
        let identifier = withUnsafePointer(to: &value.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        deviceIdentifier = identifier
        deviceName = Self.name(for: identifier)
        let bounds = UIScreen.main.nativeBounds
        resolution = "\(Int(max(bounds.width, bounds.height))) × \(Int(min(bounds.width, bounds.height)))"
        systemVersion = UIDevice.current.systemVersion
    }

    func choose(_ profile: IslandProfile) {
        selectedProfile = profile
        do {
            try backupStore.saveConfiguration(IslandConfiguration(selectedProfile: profile))
        } catch {
            present("保存失败", error.localizedDescription)
        }
    }

    var previewCapsuleWidth: CGFloat {
        switch selectedProfile {
        case .current: return 132
        case .iphone14Pro, .iphone14ProMax: return 126
        case .iphone16Pro, .iphone16ProMax: return 132
        case .iphoneAir: return 124
        }
    }

    func checkLocalAccess() {
        let folder = FileManager.default.temporaryDirectory
        let file = folder.appendingPathComponent("islandcore-check-\(UUID().uuidString)")
        let expected = Data("ISLANDCORE local access check".utf8)
        do {
            try expected.write(to: file, options: .atomic)
            let actual = try Data(contentsOf: file)
            try FileManager.default.removeItem(at: file)
            guard actual == expected else {
                accessStatus = "校验失败"
                accessDetail = "临时文件回读内容不一致。"
                return
            }
            accessStatus = "应用沙盒可读写"
            accessDetail = "临时文件写入、回读和删除均成功；不代表拥有系统级访问权限。"
        } catch {
            accessStatus = "应用沙盒检测失败"
            accessDetail = error.localizedDescription
        }
    }

    func createBackup() {
        do {
            let record = try backupStore.create()
            refreshBackups()
            selectedBackupID = record.id
            present("备份完成", "已备份本应用 Documents 与 ISLANDCORE 配置目录，共 \(record.fileCount) 个文件。")
        } catch {
            present("备份失败", error.localizedDescription)
        }
    }

    func restoreSelectedBackup() {
        guard let id = selectedBackupID, let record = backups.first(where: { $0.id == id }) else {
            present("尚未选择备份", "请先选择一份备份记录。")
            return
        }
        do {
            // 恢复前先生成当前状态备份，便于撤回本次恢复。
            _ = try backupStore.create()
            try backupStore.restore(record)
            selectedProfile = backupStore.loadConfiguration().selectedProfile
            refreshBackups()
            present("恢复完成", "已恢复所选的应用沙盒数据。没有修改 iOS 系统文件或设备标识符。")
        } catch {
            present("恢复失败", error.localizedDescription)
        }
    }

    func refreshBackups() { backups = backupStore.list() }

    func present(_ title: String, _ message: String) {
        noticeTitle = title
        noticeMessage = message
        showNotice = true
    }

    private static func name(for id: String) -> String {
        let names: [String: String] = [
            "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12",
            "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
            "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
            "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
            "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max"
        ]
        return names[id] ?? id
    }

    var hasNativeIsland: Bool {
        let parts = deviceIdentifier.split(separator: ",")
        guard parts.count == 2, let generation = Int(parts[0].dropFirst("iPhone".count)) else { return false }
        return generation >= 15
    }
}

struct IslandDashboardView: View {
    @StateObject private var model = IslandDashboardModel()
    @State private var selectedPage = 0
    @State private var previewExpanded = false
    private let accent = Color(red: 0.48, green: 0.30, blue: 0.95)

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            VStack(spacing: 0) {
                TabView(selection: $selectedPage) {
                    changePage.tag(0)
                    backupPage.tag(1)
                    settingsPage.tag(2)
                }
                .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
                navigationCapsule
            }
            if model.showProfilePicker { profilePopup }
        }
        .tint(accent)
        .alert(model.noticeTitle, isPresented: $model.showNotice) {
            Button("好", role: .cancel) {}
        } message: { Text(model.noticeMessage) }
        .confirmationDialog("确认恢复备份？", isPresented: $model.showRestoreConfirmation, titleVisibility: .visible) {
            Button("恢复所选备份", role: .destructive) { model.restoreSelectedBackup() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("恢复前会自动备份当前应用数据，恢复范围仅限本应用沙盒。")
        }
    }

    private var navigationCapsule: some View {
        HStack(spacing: 4) {
            pageButton("更改", index: 0)
            pageButton("备份", index: 1)
            pageButton("应用设置", index: 2)
        }
        .padding(5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.26), lineWidth: 1))
        .padding(.horizontal, 26)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private var changePage: some View {
        ScrollView {
            VStack(spacing: 15) {
                header("设备与布局", subtitle: "设备信息 · 布局方案 · 本地访问检测")
                deviceCard
                layoutCard
                islandPreviewCard
                accessCard
            }
            .padding(16)
            .padding(.top, 12)
        }
    }

    private var backupPage: some View {
        ScrollView {
            VStack(spacing: 15) {
                header("备份中心", subtitle: "仅备份与恢复 ISLANDCORE 自身沙盒数据")
                VStack(alignment: .leading, spacing: 12) {
                    Text("本地备份").font(.headline)
                    Text("备份范围：应用 Documents 目录与 ISLANDCORE/Configuration。不会读取其他应用容器或 iOS 系统文件。")
                        .font(.caption).foregroundStyle(.secondary)
                    Button { model.createBackup() } label: {
                        Label("立即创建备份", systemImage: "plus.circle.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .islandCard()
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("备份记录").font(.headline)
                        Spacer()
                        Button("刷新") { model.refreshBackups() }.font(.subheadline)
                    }
                    if model.backups.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "externaldrive").font(.largeTitle).foregroundStyle(.secondary)
                            Text("暂无备份").font(.subheadline.weight(.medium))
                            Text("创建备份后会显示在这里。").font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } else {
                        ForEach(model.backups) { item in
                            Button { model.selectedBackupID = item.id } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: model.selectedBackupID == item.id ? "largecircle.fill.circle" : "circle")
                                        .foregroundStyle(accent)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.displayDate).font(.subheadline.weight(.semibold))
                                        Text("\(item.fileCount) 个文件 · SHA-256 \(item.digest.prefix(12))…")
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if item.id != model.backups.last?.id { Divider() }
                        }
                    }
                    Button(role: .destructive) { model.showRestoreConfirmation = true } label: {
                        Label("恢复所选备份", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.selectedBackupID == nil)
                }
                .islandCard()
            }
            .padding(16)
            .padding(.top, 12)
        }
    }

    private var settingsPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                header("ISLANDCORE", subtitle: "应用设置")
                VStack(alignment: .leading, spacing: 12) {
                    Text("设备信息").font(.headline)
                    Button { model.refreshDevice() } label: {
                        Label("重新识别设备", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    Text("设备型号与系统版本通过公开系统接口读取；屏幕分辨率为当前屏幕报告值，不代表已修改分辨率。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .islandCard()
                VStack(alignment: .leading, spacing: 8) {
                    Text("访问范围").font(.headline)
                    Text("本应用只报告实际完成的沙盒读写测试。系统级文件、系统标识符和原生灵动岛渲染机制不在此功能范围内。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .islandCard()
                VStack(alignment: .leading, spacing: 8) {
                    Text("版本").font(.headline)
                    Text("ISLANDCORE").font(.subheadline).foregroundStyle(.secondary)
                }
                .islandCard()
            }
            .padding(16)
            .padding(.top, 12)
        }
    }

    private var deviceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("设备信息", icon: "iphone")
            infoRow("设备型号", model.deviceName)
            infoRow("设备标识", model.deviceIdentifier)
            infoRow("iOS 版本", model.systemVersion)
            infoRow("屏幕分辨率", model.resolution)
            infoRow("原生灵动岛", model.hasNativeIsland ? "支持" : "不支持")
        }
        .islandCard()
    }

    private var layoutCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("布局方案", icon: "rectangle.inset.filled")
            Button { withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { model.showProfilePicker = true } } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.selectedProfile.rawValue).font(.headline).foregroundStyle(.primary)
                        Text(model.selectedProfile.note).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.down").foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text("此选择只保存为 ISLANDCORE 内的布局方案，不会修改系统显示配置。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .islandCard()
    }

    private var islandPreviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionTitle("满血灵动岛预览", icon: "capsule")
                Spacer()
                Text("交互演示").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.025, green: 0.035, blue: 0.10), Color(red: 0.10, green: 0.035, blue: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing))
                VStack(spacing: 0) {
                    HStack {
                        Text("9:41").font(.system(size: 11, weight: .semibold, design: .rounded))
                        Spacer()
                        Image(systemName: "cellularbars")
                        Image(systemName: "wifi")
                        Image(systemName: "battery.100")
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 18)
                    .padding(.top, 13)
                    Spacer().frame(height: 12)
                    Button {
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { previewExpanded.toggle() }
                    } label: {
                        HStack(spacing: 10) {
                            if previewExpanded {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8).fill(Color.purple.gradient)
                                    Image(systemName: "music.note").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                                }.frame(width: 28, height: 28)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("正在播放").font(.system(size: 10, weight: .semibold))
                                    Text("ISLANDCORE · 灵动岛演示").font(.system(size: 9)).foregroundStyle(.white.opacity(0.65))
                                }
                                Spacer(minLength: 4)
                                HStack(spacing: 12) {
                                    Image(systemName: "backward.fill")
                                    Image(systemName: "pause.fill")
                                    Image(systemName: "forward.fill")
                                }.font(.system(size: 11, weight: .semibold))
                            } else {
                                Circle().fill(Color.green).frame(width: 7, height: 7)
                                Text("正在播放").font(.system(size: 10, weight: .semibold))
                                Spacer(minLength: 3)
                                Image(systemName: "waveform").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.green)
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, previewExpanded ? 13 : 14)
                        .frame(width: previewExpanded ? 282 : model.previewCapsuleWidth, height: previewExpanded ? 62 : 35)
                        .background(Color.black, in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
                        .shadow(color: Color.blue.opacity(0.28), radius: 12, y: 3)
                    }.buttonStyle(.plain)
                    Spacer()
                    Text(previewExpanded ? "点按胶囊可收起" : "点按胶囊可展开")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.bottom, 12)
                }
            }
            .frame(height: 156)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            Text("当前预览：\(model.selectedProfile.rawValue)。点击黑色胶囊体验展开与收起；这是应用内模拟，不会改变 iOS 状态栏或其他应用。")
                .font(.caption).foregroundStyle(.secondary)
            Button {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { previewExpanded.toggle() }
            } label: {
                Label(previewExpanded ? "收起灵动岛" : "展开灵动岛", systemImage: previewExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(.bordered)
        }
        .islandCard()
    }

    private var accessCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("本地访问检测", icon: "lock.shield")
            HStack {
                Text("应用沙盒")
                Spacer()
                Text(model.accessStatus).font(.subheadline.weight(.semibold))
                    .foregroundStyle(model.accessStatus == "应用沙盒可读写" ? .green : .secondary)
            }
            Text(model.accessDetail).font(.caption).foregroundStyle(.secondary)
            Divider()
            Text(model.systemAccessReport.title).font(.subheadline.weight(.semibold))
            Text(model.systemAccessReport.detail).font(.caption).foregroundStyle(.secondary)
            Button { model.checkLocalAccess() } label: {
                Label("检测应用沙盒读写", systemImage: "checkmark.shield").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .islandCard()
    }

    private var profilePopup: some View {
        ZStack {
            Color.black.opacity(0.28).ignoresSafeArea()
                .onTapGesture { withAnimation { model.showProfilePicker = false } }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("选择布局方案").font(.headline)
                    Spacer()
                    Button { withAnimation { model.showProfilePicker = false } } label: {
                        Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
                    }
                }
                ForEach(IslandProfile.allCases) { profile in
                    Button {
                        model.choose(profile)
                        withAnimation { model.showProfilePicker = false }
                    } label: {
                        HStack {
                            Text(profile.rawValue).foregroundStyle(.primary)
                            Spacer()
                            if model.selectedProfile == profile {
                                Image(systemName: "checkmark").foregroundStyle(accent)
                            }
                        }
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if profile != IslandProfile.allCases.last { Divider() }
                }
            }
            .padding(18)
            .frame(maxWidth: 330)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.35), lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 24, y: 10)
            .padding(28)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
        .zIndex(2)
    }

    private func header(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 27, weight: .bold, design: .rounded))
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .padding(.bottom, 2)
    }

    private func pageButton(_ title: String, index: Int) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.22)) { selectedPage = index }
        } label: {
            Text(title)
                .font(.system(size: 14, weight: selectedPage == index ? .semibold : .medium))
                .foregroundStyle(selectedPage == index ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background {
                    if selectedPage == index {
                        Capsule().fill(.ultraThinMaterial)
                            .overlay(Capsule().stroke(Color.white.opacity(0.34), lineWidth: 1))
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func sectionTitle(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon).font(.headline)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing).lineLimit(2)
        }
        .font(.subheadline)
    }
}

private extension View {
    func islandCard() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.18), lineWidth: 1))
    }
}

@objc(IslandDashboardController)
final class IslandDashboardController: UIHostingController<IslandDashboardView> {
    @objc init() { super.init(rootView: IslandDashboardView()) }
    @objc required dynamic init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder, rootView: IslandDashboardView())
    }
}
