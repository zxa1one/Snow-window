import SwiftUI

/// 任务提醒面板：
/// 第一阶段使用明确标注的模拟事件演示交互（不编造进度百分比、不自动批准）。
struct NotificationsSheet: View {
    @ObservedObject var store: SessionStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "flask.fill")
                            .foregroundStyle(.orange)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("模拟任务提醒（界面预览）")
                                .font(.subheadline.bold())
                            Text("以下事件为本地模拟数据，并非真实的后台推送或官方事件。点击任意提醒将切换到对应窗口，由你确认画面后自行决定是否批准。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("事件列表") {
                    ForEach(store.simulatedEvents) { event in
                        Button {
                            store.openSimulatedEvent(event)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(event.appName)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text("模拟")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.18), in: Capsule())
                                        .foregroundStyle(.orange)
                                    Spacer()
                                    statusPill(event.status)
                                }
                                Text(event.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                                HStack {
                                    Text(event.timestamp.formatted(date: .omitted, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                    Spacer()
                                    Text("点击进入窗口 →")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("任务提醒")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func statusPill(_ status: TaskEventStatus) -> some View {
        let color: Color = switch status {
        case .needsApproval: .orange
        case .runningUnknown: .blue
        case .completed: .green
        case .failed: .red
        }
        return Text(status.rawValue)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
    }
}

/// 性能测量与连接诊断面板：用于量化当前截图轮询模式的延迟与吞吐，为是否引入视频流提供实测依据。
struct DiagnosticsSheet: View {
    @ObservedObject var store: SessionStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("连接信息") {
                    row("电脑名称", store.hostName.isEmpty ? "未知" : store.hostName)
                    row("主机地址", store.target?.hostDisplay ?? "未连接")
                    row("协议版本", "Proto v\(store.protoVersion)")
                    row("控制权限", store.canControl ? "允许查看与操控" : "仅只读查看")
                    row("刷新策略", store.refreshInterval.label)
                }

                Section("实测性能（当前会话）") {
                    row("已接收帧数", "\(store.metrics.frameCount) 帧")
                    row("画面拉取平均耗时", "\(store.metrics.avgFrameMs) ms")
                    row("画面拉取 P95 耗时", "\(store.metrics.p95FrameMs) ms")
                    row("最近单帧体积", String(format: "%.1f KB", Double(store.metrics.lastFrameBytes) / 1024.0))
                    row("已发送操作次数", "\(store.metrics.actionCount) 次")
                    row("操作往返平均耗时", "\(store.metrics.avgActionMs) ms")
                    row("操作往返 P95 耗时", "\(store.metrics.p95ActionMs) ms")
                }

                Section("说明") {
                    Text("当前采用 JPEG 截图轮询 + 一次性票据链方案。截图模式将始终保留作为弱网降级方案，后续根据实测延迟决定是否叠加低延迟视频流。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("刷新与延迟测量")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func row(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key)
            Spacer()
            Text(value)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}
