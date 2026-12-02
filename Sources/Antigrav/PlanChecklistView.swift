import SwiftUI

private final class PlanExpandState: ObservableObject {
    @Published var isExpanded: Bool = true
}

struct PlanChecklistView: View {
    let entries: [PlanEntry]
    @StateObject private var ui = PlanExpandState()

    private var completedCount: Int {
        entries.filter { $0.status == "completed" }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    ui.isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checklist")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text("任务计划")
                        .font(.system(size: 12, weight: .semibold))
                    Text("\(completedCount)/\(entries.count)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                    Spacer()
                    Image(systemName: ui.isExpanded ? "chevron.down" : "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if ui.isExpanded {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(entries) { entry in
                        HStack(alignment: .top, spacing: 7) {
                            statusIcon(for: entry.status)
                                .frame(width: 14, height: 14)
                                .padding(.top, 1)
                            Text(entry.content)
                                .font(.system(size: 12))
                                .foregroundStyle(entry.status == "completed" ? .secondary : .primary)
                                .strikethrough(entry.status == "completed", color: .secondary.opacity(0.6))
                                .lineLimit(2)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .liquidGlassSurface(cornerRadius: 14)
        .shadow(color: .black.opacity(0.08), radius: 10, y: 3)
    }

    @ViewBuilder
    private func statusIcon(for status: String) -> some View {
        switch status {
        case "completed":
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.green)
        case "in_progress":
            ProgressView()
                .controlSize(.mini)
                .scaleEffect(0.7)
        default:
            Image(systemName: "circle")
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)
        }
    }
}
