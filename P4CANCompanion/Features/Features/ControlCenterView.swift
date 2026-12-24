import SwiftUI

/// Refreshed controls tab.
///
/// The old two-column card grid made every setting look equally urgent and
/// forced summaries into two-line truncation. This version uses a standard
/// grouped list: a short quick-control panel, then scannable, self-describing
/// rows grouped by the area of the car they affect. Search is a first-class
/// toolbar field instead of a scrolling list header.
struct ControlCenterView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var query = ""

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool { !trimmedQuery.isEmpty }

    private var modules: [FeatureModule] {
        FeatureCatalog.modules.filter { module in
            guard module.id != "profile" else { return false }
            guard FeatureSupport.supports(module.id, family: environment.deviceFamily) else { return false }
            if module.id == "headlight" || module.id == "rearFog" {
                return environment.strobeSupported != false
            }
            if module.id == "lighting" {
                return environment.lightingSupported == true || environment.newFeaturesSupported == true
            }
            if ["devTest", "summonVersion"].contains(module.id) {
                return environment.v356Supported == true
            }
            if module.id == "preheat" { return environment.newFeaturesSupported == true }
            if module.id == "seat" {
                return environment.feifanSupported == true || environment.seatSupported == true
            }
            if module.id == "unlimitedSummon" {
                return environment.feifanSupported == true || environment.sruSupported == true
            }
            if module.id == "experimental" {
                return environment.doorHazardSupported == true || environment.beltMuteSupported == true
                    || environment.fsdHideSupported == true || environment.wheelHeatSupported == true
            }
            if module.id == "smartShift" {
                return environment.newFeaturesSupported == true && environment.smartShiftSupported != false
            }
            if module.id == "fsd" {
                return environment.newFeaturesSupported == true && environment.fsdSupported != false
            }
            if module.id == "r79Timing" {
                return environment.newFeaturesSupported == true && environment.r79TimingSupported != false
            }
            return true
        }
    }

    private var results: [FeatureModule] {
        let needle = trimmedQuery.lowercased()
        guard !needle.isEmpty else { return modules }
        return modules.filter { module in
            module.title.lowercased().contains(needle)
                || module.summary.lowercased().contains(needle)
                || module.titleEN.lowercased().contains(needle)
                || module.summaryEN.lowercased().contains(needle)
                || module.id.lowercased().contains(needle)
        }
    }

    private struct Group: Identifiable {
        let section: FeatureModule.Section
        let modules: [FeatureModule]
        var id: String { section.rawValue }
    }

    private var groups: [Group] {
        FeatureModule.Section.allCases.compactMap { section in
            let items = results.filter { $0.section == section }
            return items.isEmpty ? nil : Group(section: section, modules: items)
        }
    }

    var body: some View {
        _ = environment.language
        return NavigationStack {
            List {
                if !isSearching {
                    Section {
                        NRQuickControlsPanel(showsHeader: false)
                            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    } header: {
                        Text(L10n.t("常用", "Frequently used"))
                    } footer: {
                        Text(L10n.t("开关会写入设备并回读；下方功能行进入各自的详细设置。",
                                    "Switches are written to the device and read back. Rows below open full settings."))
                    }
                }

                if isSearching && results.isEmpty {
                    Section {
                        ContentUnavailableView.search(text: trimmedQuery)
                            .listRowBackground(Color.clear)
                    }
                } else {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.modules) { module in
                                NavigationLink {
                                    FeatureDetailView(module: module)
                                } label: {
                                    ControlFeatureRow(module: module)
                                }
                            }
                        } header: {
                            HStack {
                                Text(isSearching
                                     ? L10n.t("结果", "Results")
                                     : L10n.t(group.section.rawValue, group.section.englishName))
                                Spacer()
                                Text("\(group.modules.count)")
                                    .monospacedDigit()
                                    .foregroundStyle(Color.nrSecondaryText)
                            }
                        }
                    }
                }

                Section {
                    EmptyView()
                } footer: {
                    Text(L10n.t("涉及 CAN 注入或灯光的功能只应在驻车或封闭场地使用。固件不支持的功能不会出现在此列表。",
                                "Features that inject CAN frames or change lighting are for parked or closed-course use only. Unsupported firmware modules are hidden."))
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.p4Background.ignoresSafeArea())
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: dynamicTypeSize.isAccessibilitySize ? .always : .automatic),
                prompt: L10n.t("搜索功能", "Search controls")
            )
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .refreshable { await environment.refreshOnce() }
            .p4RootPage(L10n.t("控制", "Controls"))
        }
        .id(environment.language)
    }
}

private struct ControlFeatureRow: View {
    let module: FeatureModule
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            SettingsIcon(systemImage: module.icon, tint: module.section.tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(module.localizedTitle)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(module.localizedSummary)
                    .font(.footnote)
                    .foregroundStyle(Color.nrSecondaryText)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(module.localizedTitle). \(module.localizedSummary)")
    }
}
