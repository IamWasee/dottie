//
//  HomeSmartHomeView.swift
//  leanring-buddy
//
//  Home → Smart Home in the revamp's design (94-more-home.js,
//  smartHomePage): the devices already set up as tiles (a small remote to
//  try each TV, the Hue lights), then one row per kind of thing to add,
//  each opening only the steps it needs (DottieSmartHome).
//

import AppKit
import AVFoundation
import SwiftUI

struct HomeSmartHomeView: View {
    @ObservedObject var smartHome: DottieSmartHome

    @State private var newTVName = ""
    @State private var newTVAddress = ""
    @State private var pairingAddress = ""
    @State private var pairingCode = ""
    @State private var hueAddress = ""
    @State private var homeAssistantURL = ""
    @State private var homeAssistantToken = ""
    @State private var anyTVName = ""
    @State private var anyTVCaptureID = ""
    @State private var anyTVKeyboardPort = ""
    @State private var remoteTVID: UUID?
    @State private var isWorking = false

    /// Which "Add something" row is open (one at a time).
    @State private var openSetupRow: SetupRow?
    /// Which device tile's detail (remote, lights) shows under the tiles.
    @State private var openDeviceDetail: DeviceDetail?

    enum SetupRow: Hashable {
        case androidTV, roku, anyTV, hue, homeAssistant, appleHome
    }

    enum DeviceDetail: Hashable {
        case tvRemote(UUID)
        case hueLights
    }

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Smart Home") {
                if smartHome.isSearching { ProgressView().controlSize(.small) }
                DottieKitButton(title: smartHome.isSearching ? "Looking\u{2026}" : "Find on Wi-Fi", systemImageName: "wifi", kind: .primary) {
                    smartHome.searchNetwork()
                }
                .disabled(smartHome.isSearching)
            }
            HomeMorePageColumn(contentWidth: 720) {
                HomeMoreIntro(text: "Dottie runs your house. Try saying:")
                HStack(spacing: 6) {
                    ForEach(["put YouTube on the TV", "dim the living room to 30", "next episode of Bluey"], id: \.self) { example in
                        DottieChip(title: "\u{201C}\(example)\u{201D}", isSelected: false) {}
                            .allowsHitTesting(false)
                    }
                }

                if let statusMessage = smartHome.statusMessage {
                    DottieBanner(kind: .info, messageText: statusMessage)
                }

                if !smartHome.foundDevices.isEmpty {
                    foundDevicesGroup
                }

                yourDevices

                addSomethingGroup
            }
        }
        .task { await smartHome.refresh() }
    }

    // MARK: - Finding

    private var foundDevicesGroup: some View {
        HomeMoreGroup(title: "Found on your Wi-Fi") {
            ForEach(Array(smartHome.foundDevices.enumerated()), id: \.element.id) { deviceIndex, device in
                if deviceIndex > 0 { HomeMoreRowDivider() }
                HomeMoreRow(
                    title: device.name,
                    subtitle: "\(label(for: device.kind)) · \(device.host)",
                    leading: { HomeMoreIconTile(systemImageName: symbolName(for: device.kind), size: 32, colourFamily: colourFamily(for: device.kind)) },
                    trailing: {
                        DottieKitButton(title: "Add", kind: .secondary) { add(device) }
                            .disabled(isWorking)
                    }
                )
            }
        }
    }

    private func symbolName(for kind: DottieSmartHome.FoundDevice.Kind) -> String {
        switch kind {
        case .androidTV, .roku: return "tv"
        case .hueBridge: return "lightbulb"
        case .homeAssistant: return "house"
        }
    }

    private func colourFamily(for kind: DottieSmartHome.FoundDevice.Kind) -> [Color] {
        switch kind {
        case .androidTV: return DotPalette.indigo
        case .roku: return DotPalette.violet
        case .hueBridge: return DotPalette.amber
        case .homeAssistant: return DotPalette.sky
        }
    }

    private func label(for kind: DottieSmartHome.FoundDevice.Kind) -> String {
        switch kind {
        case .androidTV: return "Android / Google TV"
        case .roku: return "Roku"
        case .hueBridge: return "Hue bridge"
        case .homeAssistant: return "Home Assistant"
        }
    }

    private func add(_ device: DottieSmartHome.FoundDevice) {
        switch device.kind {
        case .androidTV:
            newTVName = device.name
            newTVAddress = device.host
            run { await smartHome.addAndroidTV(name: device.name, address: device.host) }
        case .roku:
            run { await smartHome.addRoku(name: device.name, host: device.host) }
        case .hueBridge:
            hueAddress = device.host
            run { await smartHome.connectHue(bridgeAddress: device.host) }
        case .homeAssistant:
            homeAssistantURL = device.url ?? "http://\(device.host):8123"
            smartHome.statusMessage = "Paste a long-lived access token for Home Assistant below (your profile in Home Assistant → Security → Create token)."
        }
    }

    // MARK: - Your devices

    /// Devices already set up as tiles, three a row (smartHomePage's
    /// "Your devices"), with the picked one's remote or lights underneath.
    @ViewBuilder
    private var yourDevices: some View {
        let hasAnyDevice = !smartHome.setup.tvs.isEmpty || smartHome.isHueConnected || smartHome.isHomeAssistantConnected
        VStack(alignment: .leading, spacing: 8) {
            Text("Your devices")
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
            if hasAnyDevice {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 12) {
                    ForEach(smartHome.setup.tvs) { tv in
                        deviceTile(
                            name: tv.name,
                            kindText: kindLabel(tv.kind),
                            systemImageName: "tv",
                            colourFamily: DotPalette.indigo,
                            statusText: smartHome.tvStatus[tv.id] ?? "Ready",
                            status: smartHome.tvStatus[tv.id] == nil ? .idle : .done,
                            actionTitle: openDeviceDetail == .tvRemote(tv.id) ? "Hide remote" : "Remote",
                            action: { toggleDetail(.tvRemote(tv.id)) },
                            menuItems: {
                                if tv.kind == .android {
                                    Button("Show on Mac") {
                                        smartHome.statusMessage = smartHome.mirror(tv) ?? "\(tv.name) is open in a window."
                                    }
                                }
                                Button("Remove", role: .destructive) { smartHome.removeTV(tv) }
                            }
                        )
                    }
                    if smartHome.isHueConnected {
                        let lightsOnCount = smartHome.lights.filter { $0.isOn && !$0.isRoom }.count
                        deviceTile(
                            name: "Philips Hue",
                            kindText: "\(smartHome.lights.filter { !$0.isRoom }.count) lights",
                            systemImageName: "lightbulb",
                            colourFamily: DotPalette.amber,
                            statusText: lightsOnCount == 0 ? "All off" : "\(lightsOnCount) on",
                            status: lightsOnCount == 0 ? .idle : .done,
                            actionTitle: openDeviceDetail == .hueLights ? "Hide lights" : "Lights",
                            action: { toggleDetail(.hueLights) },
                            menuItems: {
                                Button("Disconnect Hue", role: .destructive) { smartHome.disconnectHue() }
                            }
                        )
                    }
                    if smartHome.isHomeAssistantConnected {
                        deviceTile(
                            name: "Home Assistant",
                            kindText: "\(smartHome.homeAssistantEntities.count) devices",
                            systemImageName: "house",
                            colourFamily: DotPalette.teal,
                            statusText: homeAssistantDomainsText,
                            status: .done,
                            actionTitle: nil,
                            action: {},
                            menuItems: {
                                Button("Disconnect Home Assistant", role: .destructive) { smartHome.disconnectHomeAssistant() }
                            }
                        )
                    }
                }
                if case .tvRemote(let tvID) = openDeviceDetail, let tv = smartHome.setup.tvs.first(where: { $0.id == tvID }) {
                    HomeMoreCard { remote(for: tv) }
                }
                if openDeviceDetail == .hueLights && smartHome.isHueConnected {
                    hueLightsGroup
                }
            } else {
                Text("Nothing set up yet. Press Find on Wi-Fi, or pick what you have below.")
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
            }
        }
    }

    /// "light 4 · switch 2 · scene 3": what kinds of things Home Assistant has.
    private var homeAssistantDomainsText: String {
        let domainCounts = Dictionary(grouping: smartHome.homeAssistantEntities, by: \.domain).mapValues(\.count)
        return domainCounts.sorted { $0.value > $1.value }.prefix(3).map { "\($0.key) \($0.value)" }.joined(separator: " · ")
    }

    private func toggleDetail(_ detail: DeviceDetail) {
        withAnimation(.easeOut(duration: 0.2)) {
            openDeviceDetail = openDeviceDetail == detail ? nil : detail
        }
    }

    private func deviceTile<MenuItems: View>(
        name: String,
        kindText: String,
        systemImageName: String,
        colourFamily: [Color],
        statusText: String,
        status: DottieStatusDot.Status,
        actionTitle: String?,
        action: @escaping () -> Void,
        @ViewBuilder menuItems: () -> MenuItems
    ) -> some View {
        // Built once here: the card's content closure escapes, and a
        // non-escaping view builder can't be called from inside it.
        let builtMenuItems = menuItems()
        return HomeMoreCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    HomeMoreIconTile(systemImageName: systemImageName, size: 32, colourFamily: colourFamily)
                    Spacer()
                    Menu { builtMenuItems } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(DS.Colors.textTertiary)
                            .frame(width: 22, height: 22)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .pointerCursor()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                        .lineLimit(1)
                    Text(kindText)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    DottieStatusDot(status: status, diameter: 6)
                    Text(statusText)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let actionTitle {
                        DottieKitButton(title: actionTitle, kind: .plain, action: action)
                    }
                }
            }
        }
    }

    private var hueLightsGroup: some View {
        HomeMoreGroup(title: "Hue lights") {
            ForEach(Array(smartHome.lights.enumerated()), id: \.element.id) { lightIndex, light in
                if lightIndex > 0 { HomeMoreRowDivider() }
                HomeMoreRow(
                    title: light.isRoom ? "\(light.name) (room)" : light.name,
                    subtitle: light.isOn ? light.brightnessPercent.map { "\($0)%" } : "Off",
                    trailing: {
                        DottieToggle(
                            isOn: Binding(
                                get: { light.isOn },
                                set: { newValue in Task { _ = await smartHome.setHue(light, isOn: newValue) } }
                            ),
                            accessibilityTitle: light.name
                        )
                    }
                )
            }
        }
    }

    private func kindLabel(_ kind: DottieSmartHome.TV.Kind) -> String {
        switch kind {
        case .android: return "Android / Google / Fire TV"
        case .roku: return "Roku"
        case .anyTV: return "Capture card and keyboard adapter"
        }
    }

    private func remote(for tv: DottieSmartHome.TV) -> some View {
        let button: (String, String) -> AnyView = { title, key in
            AnyView(DottieKitButton(title: title, kind: .secondary) { Task { _ = await smartHome.press(key, on: tv) } }.frame(minWidth: 56))
        }
        // Arrows and play/pause are SF Symbols, with a spoken name for VoiceOver.
        let symbolButton: (String, String, String) -> AnyView = { symbolName, accessibilityName, key in
            AnyView(
                DottieKitButton(title: "", systemImageName: symbolName, kind: .secondary) { Task { _ = await smartHome.press(key, on: tv) } }
                .frame(minWidth: 56)
                .accessibilityLabel(accessibilityName)
            )
        }
        return VStack(spacing: 6) {
            HStack(spacing: 6) { button("Home", "home"); symbolButton("chevron.up", "Up", "up"); button("Back", "back") }
            HStack(spacing: 6) { symbolButton("chevron.left", "Left", "left"); button("OK", "ok"); symbolButton("chevron.right", "Right", "right") }
            HStack(spacing: 6) { button("Vol −", "volume_down"); symbolButton("chevron.down", "Down", "down"); button("Vol +", "volume_up") }
            HStack(spacing: 6) { symbolButton("playpause.fill", "Play or pause", "play_pause"); button("Mute", "mute"); button("Power", "power") }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Adding a TV by hand

    /// "Add something": one row per kind, each opening only the steps it
    /// needs (smartHomePage's "Add something").
    private var addSomethingGroup: some View {
        HomeMoreGroup(title: "Add something", subtitle: "Pick what you have. Each one shows only the steps it needs.") {
            setupRow(.androidTV, title: "Android, Google or Fire TV",
                     subtitle: "Turn on network debugging on the TV, then type its address. Needs adb, which Dottie installs.",
                     systemImageName: "tv", colourFamily: DotPalette.indigo, buttonTitle: "Set up")
            if openSetupRow == .androidTV { setupForm { androidTVForm } }
            HomeMoreRowDivider()
            setupRow(.roku, title: "Roku", subtitle: "Works over Wi-Fi with nothing to install.",
                     systemImageName: "tv", colourFamily: DotPalette.violet, buttonTitle: "Set up")
            if openSetupRow == .roku { setupForm { rokuForm } }
            HomeMoreRowDivider()
            setupRow(.anyTV, title: "Any other TV",
                     subtitle: "A USB capture card lets Dottie see it, a keyboard adapter lets her press keys.",
                     systemImageName: "tv", colourFamily: DotPalette.sky, buttonTitle: "Set up")
            if openSetupRow == .anyTV { setupForm { anyTVForm } }
            HomeMoreRowDivider()
            setupRow(.hue, title: "Philips Hue", subtitle: smartHome.isHueConnected ? "Connected." : "Press the round button on the bridge, then Connect.",
                     systemImageName: "lightbulb", colourFamily: DotPalette.amber, buttonTitle: smartHome.isHueConnected ? nil : "Connect")
            if openSetupRow == .hue && !smartHome.isHueConnected { setupForm { hueForm } }
            HomeMoreRowDivider()
            setupRow(.homeAssistant, title: "Home Assistant",
                     subtitle: smartHome.isHomeAssistantConnected ? "Connected · token \(HomeMorePagesPlan.hiddenSecretText(isSet: true))" : "Connects almost any smart device, HomeKit and Matter ones too.",
                     systemImageName: "house", colourFamily: DotPalette.sky, buttonTitle: nil)
            if openSetupRow == .homeAssistant && !smartHome.isHomeAssistantConnected { setupForm { homeAssistantForm } }
            HomeMoreRowDivider()
            HomeMoreRow(
                title: "Apple Home",
                subtitle: "Make a Shortcut for each scene (\u{201C}Movie night\u{201D}) and Dottie runs it by name.",
                leading: { HomeMoreIconTile(systemImageName: "house", size: 32, colourFamily: DotPalette.coral) },
                trailing: {
                    DottieKitButton(title: "Open Shortcuts", systemImageName: "arrow.up.right.square", kind: .plain) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app"))
                    }
                }
            )
        }
    }

    /// One kind in "Add something": its button opens its steps, or a
    /// chevron when it has no button.
    private func setupRow(_ row: SetupRow, title: String, subtitle: String, systemImageName: String, colourFamily: [Color], buttonTitle: String?) -> some View {
        let isOpen = openSetupRow == row
        return HomeMoreRow(
            title: title,
            subtitle: subtitle,
            leading: { HomeMoreIconTile(systemImageName: systemImageName, size: 32, colourFamily: colourFamily) },
            trailing: {
                if let buttonTitle, !isOpen {
                    DottieKitButton(title: buttonTitle, kind: .secondary) { toggleSetupRow(row) }
                } else {
                    DottieIconButton(systemImageName: isOpen ? "chevron.down" : "chevron.right", helpText: isOpen ? "Close" : "Open") {
                        toggleSetupRow(row)
                    }
                }
            }
        )
    }

    private func toggleSetupRow(_ row: SetupRow) {
        withAnimation(.easeOut(duration: 0.2)) {
            openSetupRow = openSetupRow == row ? nil : row
        }
    }

    /// An open row's steps, lined up under its title.
    private func setupForm<Form: View>(@ViewBuilder _ form: () -> Form) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            form()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 56)
        .padding(.trailing, 12)
        .padding(.bottom, 12)
    }

    private func formHint(_ text: String) -> some View {
        Text(text)
            .dottieTextStyle(.caption)
            .foregroundColor(DS.Colors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var tvToolsLine: some View {
        if !(DottieTV.isADBInstalled && DottieTV.isScrcpyInstalled) {
            HStack(spacing: 8) {
                formHint("Android TVs need adb and scrcpy (free). Dottie installs them for you.")
                DottieKitButton(title: smartHome.isInstallingTVTools ? "Installing\u{2026}" : "Install", kind: .secondary) {
                    Task { await smartHome.installTVTools() }
                }
                .disabled(smartHome.isInstallingTVTools)
            }
        }
    }

    private var androidTVForm: some View {
        Group {
            tvToolsLine
            formHint("On the TV, open Settings → About and click Build 7 times, then turn on Network debugging (or Wireless debugging) in Developer options. Type its address (Settings → Network), press Connect and pick Allow on the TV.")
            HStack(spacing: 8) {
                TextField("Name, like Living room TV", text: $newTVName).textFieldStyle(HomeMoreFieldStyle())
                TextField("Address, like 192.168.1.40", text: $newTVAddress).textFieldStyle(HomeMoreFieldStyle())
            }
            DottieKitButton(title: "Connect", kind: .primary) {
                let name = newTVName, address = newTVAddress.trimmingCharacters(in: .whitespaces)
                run { await smartHome.addAndroidTV(name: name, address: address) }
            }
            .disabled(newTVAddress.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
            formHint("Wireless debugging asks to pair once: on the TV choose Pair device with pairing code, type the address and code it shows here, then Connect with the address under Wireless debugging.")
            HStack(spacing: 8) {
                TextField("Pairing address (ip:port)", text: $pairingAddress).textFieldStyle(HomeMoreFieldStyle())
                TextField("Code", text: $pairingCode).textFieldStyle(HomeMoreFieldStyle()).frame(width: 90)
                DottieKitButton(title: "Pair", kind: .secondary) {
                    let address = pairingAddress.trimmingCharacters(in: .whitespaces), code = pairingCode
                    run {
                        let problem = await smartHome.pairAndroidTV(pairingAddress: address, code: code)
                        return problem ?? "Paired. Now connect with the address shown under Wireless debugging."
                    }
                }
                .disabled(pairingAddress.isEmpty || pairingCode.isEmpty || isWorking)
            }
        }
    }

    private var rokuForm: some View {
        Group {
            formHint("Press Find on Wi-Fi, or type the Roku's address (Settings → Network → About).")
            HStack(spacing: 8) {
                TextField("Name, like Bedroom TV", text: $newTVName).textFieldStyle(HomeMoreFieldStyle())
                TextField("Address, like 192.168.1.41", text: $newTVAddress).textFieldStyle(HomeMoreFieldStyle())
            }
            DottieKitButton(title: "Add Roku", kind: .primary) {
                let name = newTVName, address = newTVAddress.trimmingCharacters(in: .whitespaces)
                run { await smartHome.addRoku(name: name, host: address) }
            }
            .disabled(newTVAddress.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
        }
    }

    private var anyTVForm: some View {
        Group {
            formHint("Plug the TV's HDMI out into a USB capture card so Dottie can see it, and a CH9329 USB keyboard adapter into the TV so she can press keys. Either works alone: a Roku plus a capture card is a good pair.")
            TextField("Name", text: $anyTVName).textFieldStyle(HomeMoreFieldStyle())
            Picker("Capture card", selection: $anyTVCaptureID) {
                Text("None").tag("")
                ForEach(DottieTV.captureDevices(), id: \.uniqueID) { device in
                    Text(device.localizedName).tag(device.uniqueID)
                }
            }
            Picker("Keyboard adapter", selection: $anyTVKeyboardPort) {
                Text("None").tag("")
                ForEach(DottieTV.keyboardAdapterPorts(), id: \.self) { port in
                    Text(port).tag(port)
                }
            }
            HStack(spacing: 8) {
                DottieKitButton(title: "Add this TV", kind: .primary) {
                    smartHome.addAnyTV(
                        name: anyTVName,
                        captureDeviceID: anyTVCaptureID.isEmpty ? nil : anyTVCaptureID,
                        keyboardPort: anyTVKeyboardPort.isEmpty ? nil : anyTVKeyboardPort
                    )
                    anyTVName = ""
                }
                .disabled(anyTVCaptureID.isEmpty && anyTVKeyboardPort.isEmpty)
                if let roku = smartHome.setup.tvs.first(where: { $0.kind == .roku && $0.captureDeviceID == nil }), !anyTVCaptureID.isEmpty {
                    DottieKitButton(title: "Use this card to see \(roku.name)", kind: .secondary) {
                        var updatedRoku = roku
                        updatedRoku.captureDeviceID = anyTVCaptureID
                        smartHome.updateTV(updatedRoku)
                    }
                }
            }
        }
    }

    private var hueForm: some View {
        Group {
            formHint("Press Find on Wi-Fi, or type the bridge's address. Press the round button on top of the bridge, then Connect.")
            HStack(spacing: 8) {
                TextField("Bridge address", text: $hueAddress).textFieldStyle(HomeMoreFieldStyle())
                DottieKitButton(title: "Connect", kind: .primary) {
                    let address = hueAddress.trimmingCharacters(in: .whitespaces)
                    run { await smartHome.connectHue(bridgeAddress: address) }
                }
                .disabled(hueAddress.isEmpty || isWorking)
            }
        }
    }

    /// The token is typed into a secure field and never shown again: once
    /// connected the row only says it's set (it lives in the Keychain).
    private var homeAssistantForm: some View {
        Group {
            TextField("http://homeassistant.local:8123", text: $homeAssistantURL).textFieldStyle(HomeMoreFieldStyle())
            SecureField("Access token (kept in the Keychain)", text: $homeAssistantToken).textFieldStyle(HomeMoreFieldStyle())
            formHint("Make a long-lived access token in Home Assistant: your profile → Security → Create token.")
            DottieKitButton(title: "Connect", kind: .primary) {
                let url = homeAssistantURL
                let token = homeAssistantToken
                homeAssistantToken = ""
                run { await smartHome.connectHomeAssistant(url: url, token: token) }
            }
            .disabled(homeAssistantURL.isEmpty || homeAssistantToken.isEmpty || isWorking)
        }
    }

    // MARK: - Helpers

    /// Runs a setup step; a returned message is shown, nil means it worked.
    private func run(_ step: @escaping () async -> String?) {
        isWorking = true
        smartHome.statusMessage = "Working on it…"
        Task {
            let message = await step()
            isWorking = false
            smartHome.statusMessage = message ?? "Done."
            await smartHome.refresh()
        }
    }
}
