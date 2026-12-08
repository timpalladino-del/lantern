import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query private var items: [SupplyItem]
    @Query private var tasks: [MaintenanceTask]
    @Query private var medications: [Medication]
    @Query private var equipment: [Equipment]
    @Query private var households: [Household]

    @AppStorage(AppSettings.notificationsEnabled) private var notificationsEnabled = false
    @AppStorage(AppSettings.digestWeekday) private var digestWeekday = 1
    @AppStorage(AppSettings.digestHour) private var digestHour = 9
    @AppStorage(AppSettings.onlineLookupEnabled) private var onlineLookup = true
    @AppStorage(AppSettings.refillRemindersOff) private var refillRemindersOff = false
    @AppStorage(AppSettings.appLockEnabled) private var appLockEnabled = false
    @State private var showImport = false

    @State private var exportFile: ShareableFile?
    @State private var weather = WeatherAlertStore.shared
    @State private var exportError: String?
    @State private var authDenied = false

    private let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    var body: some View {
        Form {
                Section {
                    Toggle("Weekly digest and due-date reminders", isOn: $notificationsEnabled)
                        .onChange(of: notificationsEnabled) { _, on in
                            Task { await toggleNotifications(on) }
                        }
                    if notificationsEnabled {
                        Picker("Digest day", selection: $digestWeekday) {
                            ForEach(1...7, id: \.self) { Text(weekdays[$0 - 1]).tag($0) }
                        }
                        Picker("Time", selection: $digestHour) {
                            ForEach(6...21, id: \.self) { h in Text(hourLabel(h)).tag(h) }
                        }
                        NavigationLink("Which supplies get reminders") {
                            ReminderCategoriesView { Task { await reschedule() } }
                        }
                        Toggle("Medication refill reminders", isOn: Binding(get: { !refillRemindersOff }, set: { refillRemindersOff = !$0 }))
                            .onChange(of: refillRemindersOff) { _, _ in Task { await reschedule() } }
                        Button("Refresh reminders now") { Task { await reschedule() } }
                    }
                    if authDenied {
                        Text("Notifications are off in iOS Settings. Turn them on there to get the digest.").font(.footnote).foregroundStyle(Color.ember)
                    }
                } header: { Text("Reminders") } footer: {
                    Text("One digest a week, a reminder the morning something is about to expire, and a refill reminder about a week before a medication runs out. Several on the same day arrive as one. Scheduled on this phone, no server.")
                }

                Section {
                    NavigationLink { WeatherAlertsView() } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Weather alerts")
                                Text(weather.hasPlaces ? (weather.places.count == 1 ? "1 place saved" : "\(weather.places.count) places saved") : "Save a ZIP code or your location")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "cloud.bolt.rain.fill").foregroundStyle(Color.ink) }
                    }
                } header: { Text("Weather") } footer: {
                    Text("Watches and warnings from the National Weather Service for the places you save, checked when the app opens and now and then in the background. Only coordinates are sent.")
                }

                Section {
                    Toggle("Look up barcodes online", isOn: $onlineLookup)
                } header: { Text("Scanning") } footer: {
                    Text("When on, the barcode digits (and nothing else) are sent to Open Food Facts to fetch a product name. \(OpenFoodFactsClient.attribution)")
                }

                if AppLock.isAvailable {
                    Section {
                        Toggle("Lock with \(AppLock.methodName)", isOn: Binding(get: { appLockEnabled }, set: { on in
                            Task {
                                // Check the owner before the lock changes either way.
                                if await AppLock.authenticate(reason: on ? "Turn on the lock for Lantern" : "Turn off the lock for Lantern") { appLockEnabled = on }
                            }
                        }))
                    } header: { Text("Privacy") } footer: {
                        Text("Asks for \(AppLock.methodName) when Lantern opens. With the lock on, someone helping you cannot open the medication card on this phone, so print the card or share it ahead of time.")
                    }
                }

                PlanSettingsSection()

                Section("Household") {
                    if let h = households.first {
                        NavigationLink("People, pets and medications") { HouseholdView(household: h) }
                    }
                    NavigationLink("Storage locations") { LocationsEditView() }
                }

                Section {
                    Button("Export supplies (CSV)") { export(ExportService.suppliesCSV(items), name: "supplies.csv") }
                    Button("Export equipment (CSV)") { export(ExportService.equipmentCSV(equipment), name: "equipment.csv") }
                    if let err = exportError { Text(err).font(.footnote).foregroundStyle(Color.ember) }
                    Button("Import supplies (CSV)") { showImport = true }
                } header: { Text("Export and import") } footer: {
                    Text("Your data is yours. Print the CSV for the binder, open it in Numbers or Excel, or bring a spreadsheet you already keep into Supplies.")
                }

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1")
                    NavigationLink("Sources and shelf-life table") { SourcesView() }
                    Text("Everything you enter stays on this phone. No account, no cloud, no analytics. Dates are guidelines from public sources and manufacturers, not medical or safety advice. For medicine, follow the printed date and your pharmacist.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $exportFile) { file in
            FileShareSheet(file: file, title: "Export")
        }
        .sheet(isPresented: $showImport) { ImportSuppliesView().tint(Color.ink) }
    }

    private func hourLabel(_ h: Int) -> String {
        var comps = DateComponents()
        comps.hour = h
        let d = Calendar.current.date(from: comps) ?? Date()
        return d.formatted(.dateTime.hour())
    }

    private func export(_ csv: String, name: String) {
        do {
            exportFile = ShareableFile(url: try ExportService.writeTemp(csv, filename: name))
            exportError = nil
        } catch {
            exportError = "Could not write the file: \(error.localizedDescription)"
        }
    }

    private func toggleNotifications(_ on: Bool) async {
        if on {
            let granted = await NotificationScheduler.shared.requestAuthorization()
            authDenied = !granted
            if granted { await reschedule() } else { notificationsEnabled = false }
        } else {
            NotificationScheduler.shared.cancelAll()
        }
    }

    private func reschedule() async {
        await NotificationScheduler.shared.reschedule(items: items, tasks: tasks, medications: medications, digestWeekday: digestWeekday, digestHour: digestHour,
                                                       weeklyStep: WeeklyStep.digestLine(items: items, tasks: tasks, household: households.first))
    }
}

/// Wrapper so a URL can drive `.sheet(item:)` without a retroactive Identifiable conformance.


private struct SourcesView: View {
    private let library = ShelfLifeLibrary.shared

    var body: some View {
        List {
            Section("Where the numbers come from") {
                Text("USDA FoodKeeper (public domain), USDA FSIS shelf-stable and power-outage guidance, CDC emergency water guidance, Ready.gov and the American Red Cross kit lists, NFPA alarm and extinguisher intervals via state fire marshals, CPSC generator safety, and manufacturer specifications where noted. Deep-storage figures follow LDS Home Storage and BYU research and assume cool, dry, oxygen-free packaging.")
                    .font(.footnote)
                Text(OpenFoodFactsClient.attribution).font(.footnote)
            }
            Section("Shelf-life table (\(library.entries.count) entries)") {
                ForEach(library.entries.sorted { $0.name < $1.name }) { e in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.name).font(.subheadline)
                        Text(e.summary).font(.caption).foregroundStyle(.secondary)
                        Text(e.source).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .navigationTitle("Sources")
        .navigationBarTitleDisplayMode(.inline)
    }
}


/// Per-category switches for the morning expiry reminders. All on by default; the digest is unaffected.
struct ReminderCategoriesView: View {
    let onChange: () -> Void
    @State private var muted: Set<SupplyCategory> = NotificationScheduler.mutedCategories()

    var body: some View {
        Form {
            Section {
                ForEach(SupplyCategory.allCases) { c in
                    Toggle(isOn: Binding(get: { !muted.contains(c) }, set: { on in
                        if on { muted.remove(c) } else { muted.insert(c) }
                        NotificationScheduler.setMutedCategories(muted)
                        onChange()
                    })) {
                        Label(c.title, systemImage: c.symbol)
                    }
                }
            } footer: {
                Text("Water reminders come a week before a rotation is due; everything else two weeks before it expires. Medication doses are set under each person and are not affected here.")
            }
        }
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
    }
}
