import UIKit
import SwiftUI

/// Root navigation: four stable sections, one of which is the No-Reboot
/// verification surface. Tabs never hide or change shape based on firmware
/// capability — if a section has nothing to show it explains why in place
/// (HIG tab-bars: don't disable or hide tab bar buttons).
final class RootTabBarController: UITabBarController {
    static let overviewIndex = 0
    static let controlsIndex = 1
    static let noRebootIndex = 2
    static let bluetoothIndex = 3
    static let settingsIndex = 4

    private let environment: AppEnvironment

    private var overviewController: UIViewController!
    private var controlsController: UIViewController!
    private var noRebootController: UIViewController!
    private var bluetoothController: UIViewController!
    private var settingsController: UIViewController!

    init(environment: AppEnvironment) {
        self.environment = environment
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    /// Only the cluster needs landscape. The main app remains portrait on
    /// phone; iPad and Mac windows are free to rotate/resize.
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        if traitCollection.userInterfaceIdiom != .phone { return .all }
        return ClusterOrientation.mask
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        let accent = UIColor(Color.p4Accent)
        view.tintColor = accent
        tabBar.tintColor = accent
        tabBar.unselectedItemTintColor = UIColor.secondaryLabel

        // Leave the system appearance alone: on iOS 26+ this gives the native
        // Liquid Glass tab bar, and older systems get their standard material.
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
        tabBar.isTranslucent = true

        overviewController = makeHosting(
            OverviewView().p4AccessGate(environment),
            title: L10n.t("总览", "Overview"),
            image: "gauge.with.dots.needle.50percent",
            accessibilityLabel: L10n.t("设备总览", "Device overview"),
            tag: Self.overviewIndex
        )
        controlsController = makeHosting(
            ControlCenterView(),
            title: L10n.t("控制", "Controls"),
            image: "slider.horizontal.3",
            accessibilityLabel: L10n.t("车辆功能控制", "Vehicle controls"),
            tag: Self.controlsIndex
        )
        noRebootController = makeHosting(
            NoRebootView(),
            title: L10n.t("免重启", "No-Reboot"),
            image: "shield.lefthalf.filled",
            accessibilityLabel: L10n.t("TLSSC 免重启诊断", "TLSSC no-reboot diagnostics"),
            tag: Self.noRebootIndex
        )
        bluetoothController = makeHosting(
            BluetoothHubView(),
            title: L10n.t("蓝牙", "Bluetooth"),
            image: "dot.radiowaves.left.and.right",
            accessibilityLabel: L10n.t("P4-CAN 蓝牙直连与控制台", "P4-CAN Bluetooth link and console"),
            tag: Self.bluetoothIndex
        )
        settingsController = makeHosting(
            SettingsHomeView(),
            title: L10n.t("设置", "Settings"),
            image: "gearshape",
            accessibilityLabel: L10n.t("设置与维护", "Settings and maintenance"),
            tag: Self.settingsIndex
        )

        viewControllers = [overviewController, controlsController, noRebootController, bluetoothController, settingsController]
        selectedIndex = Self.overviewIndex

        environment.onSelectTab = { [weak self] index in
            guard let self else { return }
            let count = self.viewControllers?.count ?? 0
            guard index >= 0, index < count else { return }
            self.selectedIndex = index
        }
        environment.onLanguageChange = { [weak self] in
            self?.refreshTitles()
        }

        #if DEBUG
        // SIMCTL_CHILD_P4CAN_TAB=2 is used by the screenshot/smoke scripts.
        if let raw = ProcessInfo.processInfo.environment["P4CAN_TAB"],
           let index = Int(raw), index >= 0, index < 5 {
            selectedIndex = index
        }
        #endif

        #if targetEnvironment(macCatalyst)
        // On Mac, offer the system sidebar conversion (Mail/Finder-like).
        if #available(macCatalyst 18.0, *) {
            mode = .tabSidebar
        }
        #endif
    }

    private func refreshTitles() {
        overviewController?.tabBarItem.title = L10n.t("总览", "Overview")
        overviewController?.tabBarItem.accessibilityLabel = L10n.t("设备总览", "Device overview")
        controlsController?.tabBarItem.title = L10n.t("控制", "Controls")
        controlsController?.tabBarItem.accessibilityLabel = L10n.t("车辆功能控制", "Vehicle controls")
        noRebootController?.tabBarItem.title = L10n.t("免重启", "No-Reboot")
        noRebootController?.tabBarItem.accessibilityLabel = L10n.t("TLSSC 免重启诊断", "TLSSC no-reboot diagnostics")
        bluetoothController?.tabBarItem.title = L10n.t("蓝牙", "Bluetooth")
        bluetoothController?.tabBarItem.accessibilityLabel = L10n.t("P4-CAN 蓝牙直连与控制台", "P4-CAN Bluetooth link and console")
        settingsController?.tabBarItem.title = L10n.t("设置", "Settings")
        settingsController?.tabBarItem.accessibilityLabel = L10n.t("设置与维护", "Settings and maintenance")
        setNeedsStatusBarAppearanceUpdate()
    }

    private func makeHosting<Content: View>(
        _ rootView: Content,
        title: String,
        image: String,
        accessibilityLabel: String,
        tag: Int
    ) -> UIViewController {
        let controller = UIHostingController(rootView: rootView.environment(environment))
        controller.view.backgroundColor = .systemGroupedBackground
        let item = UITabBarItem(
            title: title,
            image: UIImage(systemName: image),
            tag: tag
        )
        item.accessibilityLabel = accessibilityLabel
        controller.tabBarItem = item
        return controller
    }
}
