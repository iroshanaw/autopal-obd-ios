import SwiftUI
import AutopalCore

/// Root navigation coordinating compact TabView and regular NavigationSplitView (UI_DESIGN-iOS §5, §6).
///
/// iPhone Duo & Resizable window rules (UI_DESIGN-iOS §6):
/// - `< 300 pt` (narrow Split View): compact TabView, gauges at 0.85×, title 28 pt
/// - `300–499 pt` (folded iPhone / Duo): compact TabView, gauges at 1.0×
/// - `500–839 pt` (unfolded Duo portrait): compact TabView structure, gauges at 1.45×
/// - `>= 840 pt` (unfolded Duo landscape / iPad): NavigationSplitView sidebar + multi-pane detail
/// - Folding/unfolding keeps the same scene, no reconnect, and preserves selected tab.
public struct MainTabView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    
    @SceneStorage("autopal.selectedTab") private var selectedTab: Int = 0
    @State private var showingSetup: Bool = false
    @State private var windowWidth: CGFloat = 393
    
    public init() {}
    
    /// Uses `NavigationSplitView` only when horizontalSizeClass is `.regular` AND container width >= 840 pt
    /// (per UI_DESIGN-iOS §6: 500–839 pt unfolded portrait keeps compact structure with 1.45× gauges).
    private var shouldUseSplitView: Bool {
        horizontalSizeClass == .regular && windowWidth >= 840
    }
    
    public var body: some View {
        Group {
            if shouldUseSplitView {
                regularSplitView
            } else {
                compactTabView
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            windowWidth = newWidth
        }
        .preferredColorScheme(appModel.settingsStore.appearance.colorScheme)
        .fullScreenCover(isPresented: $showingSetup) {
            SetupFlowView()
        }
        .onAppear {
            if !appModel.settingsStore.setupDone {
                showingSetup = true
            }
        }
        .onChange(of: appModel.requestedTab) { _, tab in
            guard let tab else { return }
            selectedTab = tab
            appModel.requestedTab = nil
        }
        .onChange(of: appModel.settingsStore.setupDone) { _, done in
            // "Delete all data" resets setup: show it again.
            if !done { showingSetup = true }
        }
    }
    
    // MARK: - Compact TabView (< 840 pt: iPhone, Folded Duo, Unfolded Duo Portrait, Split View)
    
    private var compactTabView: some View {
        TabView(selection: $selectedTab) {
            HomeView(selectedTab: $selectedTab)
                .tabItem {
                    Label("Home", systemImage: "gauge.with.needle")
                }
                .tag(0)
            
            HealthCheckView(onDetails: { selectedTab = 2 })
                .tabItem {
                    Label("Check", systemImage: "checkmark.circle")
                }
                .tag(1)
            
            FaultsView()
                .tabItem {
                    Label("Faults", systemImage: "exclamationmark.triangle")
                }
                .tag(2)
                .badge(appModel.vehicleStore.storedDtcs.count)
            
            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
                .tag(3)
        }
        .tint(AutopalTokens.primary)
        // Design tab bar uses outline symbols; iOS fills tab icons unless told not to.
        .environment(\.symbolVariants, .none)
    }
    
    // MARK: - Regular Split View (>= 840 pt: Unfolded Duo Landscape, iPad)
    
    private var regularSplitView: some View {
        NavigationSplitView {
            List {
                Button {
                    selectedTab = 0
                } label: {
                    Label("Home", systemImage: "gauge.with.needle")
                        .foregroundStyle(AutopalTokens.ink)
                }
                .listRowBackground(selectedTab == 0 ? AutopalTokens.primaryContainer : Color.clear)
                
                Button {
                    selectedTab = 1
                } label: {
                    Label("Check", systemImage: "checkmark.circle")
                        .foregroundStyle(AutopalTokens.ink)
                }
                .listRowBackground(selectedTab == 1 ? AutopalTokens.primaryContainer : Color.clear)
                
                Button {
                    selectedTab = 2
                } label: {
                    HStack {
                        Label("Faults", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(AutopalTokens.ink)
                        Spacer()
                        if !appModel.vehicleStore.storedDtcs.isEmpty {
                            Text("\(appModel.vehicleStore.storedDtcs.count)")
                                .font(.caption.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(AutopalTokens.warningContainer)
                                .foregroundStyle(AutopalTokens.warning)
                                .clipShape(Capsule())
                        }
                    }
                }
                .listRowBackground(selectedTab == 2 ? AutopalTokens.primaryContainer : Color.clear)
                
                Button {
                    selectedTab = 3
                } label: {
                    Label("Settings", systemImage: "gearshape")
                        .foregroundStyle(AutopalTokens.ink)
                }
                .listRowBackground(selectedTab == 3 ? AutopalTokens.primaryContainer : Color.clear)
            }
            .navigationTitle("Obdla")
            .listStyle(.sidebar)
        } detail: {
            switch selectedTab {
            case 0:
                HomeView(selectedTab: $selectedTab)
            case 1:
                HealthCheckView(onDetails: { selectedTab = 2 })
            case 2:
                FaultsView()
            case 3:
                SettingsView()
            default:
                HomeView(selectedTab: $selectedTab)
            }
        }
        .tint(AutopalTokens.primary)
    }
}
