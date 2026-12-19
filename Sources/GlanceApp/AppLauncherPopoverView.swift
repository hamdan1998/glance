import SwiftUI
import GlanceCore

struct AppLauncherPopoverView: View {
    @Bindable var store: MirrorStore
    @ViewState private var searchQuery: String = ""

    private var filteredApps: [AndroidInstalledApp] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return store.installedApps }
        return store.installedApps.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.packageName.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label(store.tr("Launch App"), systemImage: "square.grid.2x2.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    Task { await store.loadInstalledApps(forceRefresh: true) }
                } label: {
                    if store.isLoadingApps {
                        ProgressView().controlSize(.mini).scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
                .buttonStyle(.plain)
                .help(store.tr("Refresh Installed Apps"))
            }

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.45))
                TextField(store.tr("Filter apps on {0}…", store.activeDevice?.displayName ?? store.tr("Android Device")), text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .onSubmit {
                        if let first = filteredApps.first {
                            launch(first)
                        }
                    }
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))

            Divider().overlay(Color.white.opacity(0.08))

            if store.isLoadingApps && store.installedApps.isEmpty {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(store.tr("Loading apps from device…"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 180)
            } else if filteredApps.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "app.dashed")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.35))
                    Text(searchQuery.isEmpty ? store.tr("No launchable apps found") : store.tr("No apps matching \"{0}\"", searchQuery))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 140)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(filteredApps) { app in
                            AppRowButton(app: app) {
                                launch(app)
                            }
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
        }
        .padding(14)
        .frame(width: 286)
        .environment(\.layoutDirection, store.layoutDirection)
        .preferredColorScheme(.dark)
        .onAppear {
            Task { await store.loadInstalledApps(forceRefresh: false) }
        }
    }

    private func launch(_ app: AndroidInstalledApp) {
        store.isShowingAppLauncherPopover = false
        store.launchApp(app)
    }
}

private struct AppRowButton: View {
    let app: AndroidInstalledApp
    let action: () -> Void

    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(app.isSystem ? Color.white.opacity(0.08) : Color(red: 0.22, green: 0.50, blue: 0.96).opacity(0.24))
                        .frame(width: 24, height: 24)
                    Text(String(app.name.prefix(1)).uppercased())
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(app.isSystem ? .white.opacity(0.72) : Color(red: 0.55, green: 0.84, blue: 1.0))
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(app.packageName)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.42))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(isHovered ? Color.white.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
