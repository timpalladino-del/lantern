import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var items: [SupplyItem]
    @Query private var tasks: [MaintenanceTask]
    @Query private var medications: [Medication]
    @Query private var households: [Household]
    @State private var plan = PlanStore.shared
    @State private var paywallReason: PaywallReason?

    @AppStorage(AppSettings.notificationsEnabled) private var notificationsEnabled = false
    @AppStorage(AppSettings.digestWeekday) private var digestWeekday = 1
    @AppStorage(AppSettings.digestHour) private var digestHour = 9
    @AppStorage(AppSettings.hasSeenWelcome) private var hasSeenWelcome = false
    @State private var showOnboarding = false
    @State private var incomingRoute: IncomingRoute?
    @State private var showOutage = false
    @State private var screenshotMedication: Medication?
    @State private var screenshotSheet: ScreenshotSheet?

    enum ScreenshotSheet: String, Identifiable {
        case outage, kit, medcard, plan, household, person, item, games, texts, settings, scan, locations, locationedit, weather, weatheradd, light, pet, reminders
        case headsup, trivia, hangman, fourinarow, tictactoe, draw, wyr, twenty, story, hunt, puppets, memory, simon, first, rps, rps2, number, dice
        var id: String { rawValue }
    }
    @State private var screenshotScrollTarget: String?

    enum IncomingRoute: Identifiable, Equatable {
        case newProfile(String, String, String), importProfile(ProfileCard)
        var id: String {
            switch self {
            case .newProfile(let s, let f, let h): return "new-\(s)-\(f)-\(h)"
            case .importProfile(let c): return "import-\(c.name)-\(c.createdAt.timeIntervalSince1970)"
            }
        }
    }
    /// Launch argument `-tab <name>` opens a tab directly (used for screenshots: `xcrun simctl launch ... -tab Toolkit`).
    @State private var selectedTab: String = {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-tab"), i + 1 < args.count { return args[i + 1] }
        return "Home"
    }()

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Home", systemImage: "house.fill", value: "Home") { HomeView().tint(Color.ink) }
            Tab("Supplies", systemImage: "shippingbox.fill", value: "Supplies") { SuppliesListView().tint(Color.ink) }
            Tab("Gear", systemImage: "wrench.and.screwdriver.fill", value: "Equipment") { EquipmentListView().tint(Color.ink) }
            Tab("Ready", systemImage: "checkmark.shield.fill", value: "Ready") { ReadinessView().tint(Color.ink) }
            Tab("Toolkit", systemImage: "flashlight.on.fill", value: "Toolkit") { ToolkitView().tint(Color.ink) }
        }
        .tint(Color.glow)
        .wideWindowSizeClass()
        .task {
            PlanStore.shared.start()
            SeedData.ensureDefaults(in: context)
            Medication.startCountdowns(in: context)
            if !hasSeenWelcome { showOnboarding = true }
            AppLock.shared.lockIfEnabled()
            await AppLock.shared.unlock()
            WidgetBridge.publish(items: items, tasks: tasks, household: households.first)
        }
        .onChange(of: plan.pendingPaywall) { _, _ in presentPendingPaywall() }
        .onChange(of: showOnboarding) { _, shown in if !shown { presentPendingPaywall() } }
        .onChange(of: incomingRoute) { _, route in if route == nil { presentPendingPaywall() } }
        .sheet(item: $paywallReason) { PaywallView(reason: $0).tint(Color.ink) }
        .sheet(isPresented: $showOnboarding, onDismiss: { hasSeenWelcome = true }) {
            OnboardingView()
        }
        .onOpenURL { url in
            // Taps on the widget and the Lock Screen clocks.
            if url.scheme == "lantern", url.host == "home" { selectedTab = "Home"; return }
            if url.scheme == "lantern", url.host == "outage" { showOutage = true; return }
            guard let route = ProfileExchange.route(for: url) else { return }
            showOnboarding = false
            switch route {
            case .newProfile(let by, let f, let h): incomingRoute = .newProfile(by, f, h)
            case .importProfile(let card): incomingRoute = .importProfile(card)
            }
        }
        .sheet(isPresented: $showOutage) {
            NavigationStack {
                OutageView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showOutage = false } } }
            }
            .tint(Color.ink)
        }
        .sheet(item: $incomingRoute) { route in
            switch route {
            case .newProfile(let by, let f, let h): ProfileBuilderView(requestedBy: by, forName: f, householdToken: h).tint(Color.ink)
            case .importProfile(let card): ProfileImportView(card: card).tint(Color.ink)
            }
        }
        .fullScreenCover(item: $screenshotSheet) { which in
            NavigationStack {
                switch which {
                case .outage: OutageView()
                case .kit: if let k = try? context.fetch(FetchDescriptor<Kit>()).first { KitDetailView(kit: k) }
                case .medcard: MedicationCardView()
                case .plan: PlanView()
                case .household: if let h = households.first { HouseholdView(household: h).navigationTitle("Household") }
                case .person:
                    if let h = households.first, let p = h.sortedPeople.first(where: { $0.name == "Maria" }) ?? h.sortedPeople.first {
                        PersonEditView(household: h, person: p)
                    }
                case .item:
                    if let it = (try? context.fetch(FetchDescriptor<SupplyItem>()))?.first(where: { $0.name == "Black beans" }) ?? items.first {
                        ItemDetailView(item: it)
                    }
                case .settings: SettingsView()
                case .scan: ScanSheet()
                case .locations: LocationsEditView()
                case .locationedit:
                    if let loc = (try? context.fetch(FetchDescriptor<StorageLocation>()))?.first(where: { $0.name == "Mom's garage" }) { LocationEditView(location: loc) }
                case .games: GamesView()
                case .weather: WeatherAlertsView()
                case .weatheradd: AddAlertPlaceView()
                case .light: LightToolsView()
                case .pet:
                    if let h = households.first, let pet = h.petList.first { PetEditView(household: h, pet: pet) }
                case .reminders: ReminderCategoriesView {}
                case .texts: StatusTextsView()
                case .headsup: WordRoundView(mode: .headsUp)
                case .trivia: TriviaView()
                case .hangman: HangmanView()
                case .fourinarow: FourInARowView()
                case .tictactoe: TicTacToeView()
                case .draw: DrawGuessView()
                case .wyr: WouldYouRatherView()
                case .twenty: TwentyQuestionsView()
                case .story: StoryChainView()
                case .hunt: ScavengerHuntView()
                case .puppets: ShadowPuppetsView()
                case .memory: MemoryMatchView()
                case .simon: SimonView()
                case .first: WhoGoesFirstView()
                case .rps: RockPaperScissorsView()
                case .rps2: HeadToHeadRPS().navigationTitle("Rock, paper, scissors").navigationBarTitleDisplayMode(.inline)
                case .number: NumberGuessView()
                case .dice: DiceCardsView()
                }
            }
            .tint(Color.ink)
        }
        .sheet(item: $screenshotMedication) { m in
            if let p = m.person { MedicationEditView(person: p, medication: m, scrollTarget: screenshotScrollTarget).tint(Color.ink) }
        }
        .task { openScreenshotRoute() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { AppLock.shared.lockIfEnabled() }
            if phase == .active, AppLock.shared.isLocked { Task { await AppLock.shared.unlock() } }
            if phase == .background { WeatherRefreshTask.schedule() }
            if phase == .background { WidgetBridge.publish(items: items, tasks: tasks, household: households.first) }
            guard phase == .background, notificationsEnabled else { return }
            let snapshotItems = items
            let snapshotTasks = tasks
            let snapshotMeds = medications
            let step = WeeklyStep.digestLine(items: snapshotItems, tasks: snapshotTasks, household: households.first)
            Task { @MainActor in
                await NotificationScheduler.shared.reschedule(items: snapshotItems, tasks: snapshotTasks, medications: snapshotMeds,
                                                               digestWeekday: digestWeekday, digestHour: digestHour, weeklyStep: step)
            }
        }
    }

    /// A sheet that is dismissing cannot present the paywall, so views leave a reason on the store and we
    /// present it once nothing else is on screen.
    private func presentPendingPaywall() {
        guard let reason = plan.pendingPaywall, !showOnboarding, incomingRoute == nil, paywallReason == nil else { return }
        var enriched = reason
        if case .secondPerson(nil) = reason, let h = households.first {
            let report = ReadinessCalculator.compute(items: items, tasks: tasks, household: h, now: Date())
            enriched = .secondPerson(coveredDays: min(report.foodDays, report.waterDays))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            plan.pendingPaywall = nil
            paywallReason = enriched
        }
    }

    /// Launch argument `-screenshot medication` opens the medication editor on a sample record so the
    /// screen can be captured without tapping through. Debug builds only.
    private func openScreenshotRoute() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-demo") { SeedData.demo(in: context) }
        // `-open lantern://...` routes a link without the simulator's "Open in Lantern?" dialog.
        if let o = args.firstIndex(of: "-open"), o + 1 < args.count, let url = URL(string: args[o + 1]), let route = ProfileExchange.route(for: url) {
            showOnboarding = false
            switch route {
            case .newProfile(let by, let f, let h): incomingRoute = .newProfile(by, f, h)
            case .importProfile(let card): incomingRoute = .importProfile(card)
            }
        }
        guard let i = args.firstIndex(of: "-screenshot"), i + 1 < args.count else { return }
        switch args[i + 1] {
        case let name where ScreenshotSheet(rawValue: name) != nil:
            screenshotSheet = ScreenshotSheet(rawValue: name)
        case "paywall":
            paywallReason = .secondPerson(coveredDays: 4)
        case "paywall-items":
            paywallReason = .itemLimit
        case "paywall-three":
            paywallReason = .moreThanTwo
        case "paywall-plans":
            paywallReason = .plans
        case "medication", "medication-middle", "medication-bottom":
            screenshotScrollTarget = ["medication-middle": "instructions", "medication-bottom": "notes"][args[i + 1]]
            if let demoMed = (try? context.fetch(FetchDescriptor<Medication>()))?.first(where: { $0.name == "Metformin" && $0.person?.name == "Maria" }) {
                screenshotMedication = demoMed
                return
            }
            let household = (try? context.fetch(FetchDescriptor<Household>()))?.first ?? Household()
            let person = Person(name: "Maria", age: 42, weightKg: 68, heightCm: 165, sex: .female, activity: .light)
            person.allergies = "Penicillin"
            person.household = household
            context.insert(person)
            let m = Medication(name: "Metformin", dose: "500 mg", dosesPerDay: 2, unitsPerDose: 1, unitsOnHand: 48, isCritical: false)
            m.purpose = "Type 2 diabetes"
            m.scheduleMinutes = [8 * 60, 20 * 60]
            m.instructionKeys = [MedicationInstruction.withFood.rawValue, MedicationInstruction.noAlcohol.rawValue, MedicationInstruction.lowSugar.rawValue]
            m.prescriber = "Dr. Alvarez"
            m.prescriberPhone = "(305) 555-0142"
            m.pharmacy = "CVS, Main St"
            m.pharmacyPhone = "(305) 555-0199"
            m.rxNumber = "7731904"
            m.remindersEnabled = true
            m.person = person
            context.insert(m)
            try? context.save()
            screenshotMedication = m
        default: break
        }
        #endif
    }
}
