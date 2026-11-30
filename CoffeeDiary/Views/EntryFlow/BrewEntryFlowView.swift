import SwiftUI
import SwiftData
import UIKit

struct BrewEntryFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var beans: [Bean]
    @Query private var grinders: [Grinder]
    @Query private var machines: [Machine]
    @Query private var brewers: [Brewer]
    
    let flow: BrewFlowType
    
    @State private var stepIndex: Int = 0
    /// Hide the bottom Back/Next bar while the keyboard is up so it does not sit under
    /// the keyboard accessory (Done / Next).
    @State private var isKeyboardVisible = false
    
    // Collected answers
    @State private var shotType: ShotType = .double
    @State private var grinderSetting: Double = 2.0
    @State private var doseGrams: Double = 18.0
    @State private var yieldGrams: Double = 36.0
    @State private var brewTimeSeconds: Int = 0
    @State private var grinderTimerSeconds: Double = 0
    @State private var notes: String = ""
    @State private var rating: Int = 0
    @State private var selectedBean: Bean?
    @State private var selectedGrinder: Grinder?
    @State private var selectedMachine: Machine?
    @State private var selectedBrewer: Brewer?
    @State private var bloomWaterGrams: Double = 0
    @State private var bloomTimeSeconds: Int = 0
    @State private var totalWaterGrams: Double = 0
    @State private var waterTemperatureCelsius: Double = 0
    @State private var preInfusionTimeSeconds: Int = 0
    @State private var brewPressureBar: Double = 0
    
    @State private var isTiming = false
    @State private var timerStartDate: Date? = nil
    @State private var showingConfig = false
    @State private var showingBrewerForm = false
    @State private var showingNewBean = false
    @State private var showingNewGrinder = false
    @State private var showingNewMachine = false
    @State private var showingResumePrompt = false
    @State private var showingDiscardDraftConfirmation = false
    @State private var pendingDraft: BrewFlowDraft?
    @State private var didFinishSaving = false
    @State private var isRestoringDraft = false
    @StateObject private var weatherViewModel = WeatherCaptureViewModel()
    @State private var weatherSnapshot: WeatherSnapshot?
    
    @Query(sort: \BrewEntry.createdAt, order: .reverse) private var allEntries: [BrewEntry]
    
    @State private var flowConfig = FlowConfiguration.load()
    
    init(flow: BrewFlowType) {
        self.flow = flow
    }

    /// User has moved past the first step — keep a recoverable draft.
    private var hasProgress: Bool { stepIndex > 0 }

    private func closePreservingDraft() {
        persistDraftIfNeeded()
        dismiss()
    }
    
    private func loadLastEntryDefaults() {
        let lastEntry: BrewEntry? = {
            if flow == .espresso {
                // For espresso: find the most recent espresso entry
                guard let mostRecentEspresso = allEntries.first(where: { $0.brewStyle == .espresso }) else {
                    return allEntries.first
                }
                
                // Find the most recent entry with the same shot type
                let shotType = mostRecentEspresso.shotType
                if let matchingShotEntry = allEntries.first(where: { 
                    $0.brewStyle == .espresso && $0.shotType == shotType 
                }) {
                    return matchingShotEntry
                }
                
                // Fallback to most recent espresso entry
                return mostRecentEspresso
            } else {
                // For filter: just get the last filter entry
                return allEntries.first(where: { $0.brewStyle == .filter }) ?? allEntries.first
            }
        }()
        
        guard let lastEntry = lastEntry else { return }
        
        grinderSetting = lastEntry.grinderSetting
        shotType = lastEntry.shotType
        doseGrams = lastEntry.doseGrams
        selectedBean = lastEntry.bean
        selectedGrinder = lastEntry.grinder
        selectedMachine = lastEntry.machine
        grinderTimerSeconds = lastEntry.grinderTimerSeconds
        yieldGrams = lastEntry.yieldGrams
        brewTimeSeconds = lastEntry.brewTimeSeconds
        selectedBrewer = lastEntry.brewer
        bloomWaterGrams = lastEntry.bloomWaterGrams
        bloomTimeSeconds = lastEntry.bloomTimeSeconds
        totalWaterGrams = lastEntry.totalWaterInputGrams
        waterTemperatureCelsius = lastEntry.waterTemperatureCelsius
        preInfusionTimeSeconds = lastEntry.preInfusionTimeSeconds
        brewPressureBar = lastEntry.brewPressureBar
    }
    
    private func loadDefaultsForShotType(_ shotType: ShotType) {
        guard flow == .espresso else { return }
        
        // Find the most recent entry with this shot type
        guard let matchingEntry = allEntries.first(where: { 
            $0.brewStyle == .espresso && $0.shotType == shotType 
        }) else { return }
        
        // Update values from the matching entry
        grinderSetting = matchingEntry.grinderSetting
        doseGrams = matchingEntry.doseGrams
        selectedBean = matchingEntry.bean
        selectedGrinder = matchingEntry.grinder
        selectedMachine = matchingEntry.machine
        grinderTimerSeconds = matchingEntry.grinderTimerSeconds
        yieldGrams = matchingEntry.yieldGrams
        brewTimeSeconds = matchingEntry.brewTimeSeconds
        preInfusionTimeSeconds = matchingEntry.preInfusionTimeSeconds
        brewPressureBar = matchingEntry.brewPressureBar
    }
    
    private var steps: [Step] {
        var s: [Step] = []
        if flow == .espresso {
            if flowConfig.espressoShotType { s.append(.shotType) }
            if flowConfig.espressoGrinder {
                s.append(.grinderSetting)
                if flowConfig.espressoGrinderTimer { s.append(.grinderTimer) }
            }
            if flowConfig.espressoDose { s.append(.dose) }
            if flowConfig.espressoTime { s.append(.time) }
            if flowConfig.espressoPreInfusionTime { s.append(.preInfusionTime) }
            if flowConfig.espressoBrewPressure { s.append(.brewPressure) }
            if flowConfig.espressoYield { s.append(.yield) }
            s.append(.gear)
            if flowConfig.espressoNotes { s.append(.notes) }
        } else {
            if flowConfig.filterGrinder {
                s.append(.grinderSetting)
                if flowConfig.filterGrinderTimer { s.append(.grinderTimer) }
            }
            if flowConfig.filterDose { s.append(.dose) }
            if flowConfig.filterTime { s.append(.time) }
            if flowConfig.filterYield { s.append(.yield) }
            if flowConfig.filterBloom { s.append(.bloom) }
            if flowConfig.filterTotalWater { s.append(.totalWater) }
            if flowConfig.filterWaterTemp { s.append(.waterTemp) }
            s.append(.gear)
            if flowConfig.filterNotes { s.append(.notes) }
        }
        if flow == .espresso ? flowConfig.espressoRating : flowConfig.filterRating {
            s.append(.rating)
        }
        if flow == .espresso ? flowConfig.espressoWeather : flowConfig.filterWeather {
            s.append(.weather)
        }
        s.append(.review)
        return s
    }

    private var safeCurrentStep: Step? {
        let currentSteps = steps
        guard !currentSteps.isEmpty else { return nil }
        let index = min(max(stepIndex, 0), currentSteps.count - 1)
        return currentSteps[index]
    }

    private func clampStepIndex() {
        let count = steps.count
        guard count > 0 else {
            stepIndex = 0
            return
        }
        stepIndex = min(max(stepIndex, 0), count - 1)
    }
    
    private var generatedCoffeeName: String {
        BrewEntry.generatedCoffeeName(bean: selectedBean, style: flow)
    }
    
    private var shouldShowShotSummary: Bool {
        flow == .espresso && flowConfig.espressoShotType
    }
    
    private var doseRange: ClosedRange<Double> {
        flow == .espresso ? 5...25 : 5...60
    }
    
    private var yieldRange: ClosedRange<Double> {
        flow == .espresso ? 15...70 : 150...700
    }
    
    private var grinderTimerRange: ClosedRange<Double> {
        flow == .espresso ? 0...30 : 0...60
    }
    
    private var bloomWaterRange: ClosedRange<Double> { 0...200 }
    private var totalWaterRange: ClosedRange<Double> { 0...1000 }
    private var waterTempRange: ClosedRange<Double> { 0...100 }
    private let preInfusionTimeRange: ClosedRange<Int> = 0...30
    private let brewPressureRange: ClosedRange<Double> = 0...12
    private var preInfusionTimeDouble: Binding<Double> {
        Binding(
            get: { Double(preInfusionTimeSeconds) },
            set: { preInfusionTimeSeconds = Int($0.rounded()) }
        )
    }
    
    
    private var progressHeader: some View {
        VStack(spacing: 8) {
            HStack {
                let total = max(steps.count, 1)
                let current = min(stepIndex + 1, total)
                Text("Step %d of %d".localized(with: current, total))
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(AppTheme.cardBackground)
                        .frame(height: 6)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(AppTheme.accent)
                        .frame(width: geometry.size.width * CGFloat(min(stepIndex + 1, max(steps.count, 1))) / CGFloat(max(steps.count, 1)), height: 6)
                }
            }
            .frame(height: 6)
        }
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                progressHeader
                ScrollView {
                    Group {
                        if let currentStep = safeCurrentStep {
                            switch currentStep {
                            case .shotType: questionShotType
                            case .grinderSetting: questionGrinder
                            case .grinderTimer: questionGrinderTimer
                            case .dose: questionDose
                            case .yield: questionYield
                            case .time: questionTime
                            case .preInfusionTime: questionPreInfusionTime
                            case .brewPressure: questionBrewPressure
                            case .brewerSelection: questionBrewer
                            case .bloom: questionBloom
                            case .totalWater: questionTotalWater
                            case .waterTemp: questionWaterTemp
                            case .gear: questionGear
                            case .notes: questionNotes
                            case .rating: questionRating
                            case .weather: questionWeather
                            case .review: reviewView
                            }
                        } else {
                            reviewView
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .animation(.easeInOut, value: stepIndex)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scrollDismissesKeyboard(.interactively)
            }
            .padding()
            .background(AppTheme.subtleBackground)
            .safeAreaInset(edge: .bottom) {
                if !isKeyboardVisible {
                    controls
                        .padding(.horizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                        .background(AppTheme.subtleBackground.ignoresSafeArea(edges: .bottom))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .duoFoldSafeBottomInset()
            .duoWideContentPadding()
            .animation(.easeInOut(duration: 0.2), value: isKeyboardVisible)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                isKeyboardVisible = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                isKeyboardVisible = false
            }
            .navigationTitle(flow.title)
            // Outside taps dismiss the sheet but the draft is persisted (see onDisappear).
            .interactiveDismissDisabled(false)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(hasProgress ? "Close".localized : "Cancel".localized) {
                        closePreservingDraft()
                    }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if hasProgress || BrewFlowDraftStore.hasDraft(flow) {
                        Button(role: .destructive) {
                            showingDiscardDraftConfirmation = true
                        } label: {
                            Image(systemName: "trash")
                        }
                        .accessibilityLabel("Discard Draft".localized)
                    }
                    Button {
                        showingConfig = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Flow settings".localized)
                }
            }
            .confirmationDialog(
                "Continue unfinished entry?".localized,
                isPresented: $showingResumePrompt,
                titleVisibility: .visible
            ) {
                Button("Continue".localized) {
                    if let draft = pendingDraft {
                        applyDraft(draft)
                    }
                    pendingDraft = nil
                }
                Button("Start New".localized, role: .destructive) {
                    BrewFlowDraftStore.clear(flow)
                    pendingDraft = nil
                    loadLastEntryDefaults()
                }
                Button("Cancel".localized, role: .cancel) {
                    pendingDraft = nil
                    dismiss()
                }
            } message: {
                Text("You left an unfinished entry. Continue where you left off?".localized)
            }
            .confirmationDialog(
                "Discard draft?".localized,
                isPresented: $showingDiscardDraftConfirmation,
                titleVisibility: .visible
            ) {
                Button("Discard Draft".localized, role: .destructive) {
                    BrewFlowDraftStore.clear(flow)
                    didFinishSaving = true
                    dismiss()
                }
                Button("Keep Editing".localized, role: .cancel) {}
            } message: {
                Text("Your progress in this flow will be lost.".localized)
            }
            .sheet(isPresented: $showingConfig) {
                FlowConfigurationView(flowType: flow)
            }
            .sheet(isPresented: $showingNewBean) {
                BeanFormView { bean in
                    modelContext.insert(bean)
                    ErrorHandler.save(modelContext, errorMessage: "Failed to save bean. Please try again.".localized) {
                        selectedBean = bean
                    }
                }
            }
            .sheet(isPresented: $showingNewGrinder) {
                GrinderFormView { grinder in
                    modelContext.insert(grinder)
                    ErrorHandler.save(modelContext, errorMessage: "Failed to save grinder. Please try again.".localized) {
                        selectedGrinder = grinder
                    }
                }
            }
            .sheet(isPresented: $showingNewMachine) {
                MachineFormView { machine in
                    modelContext.insert(machine)
                    ErrorHandler.save(modelContext, errorMessage: "Failed to save machine. Please try again.".localized) {
                        selectedMachine = machine
                    }
                }
            }
            .sheet(isPresented: $showingBrewerForm) {
                BrewerFormView { brewer in
                    modelContext.insert(brewer)
                    ErrorHandler.save(modelContext, errorMessage: "Failed to save brewer. Please try again.".localized) {
                        selectedBrewer = brewer
                    }
                }
            }
            .onChange(of: showingConfig) { _, isShowing in
                if !isShowing {
                    flowConfig = FlowConfiguration.load()
                    clampStepIndex()
                }
            }
            .errorAlert()
            .onAppear {
                if let draft = BrewFlowDraftStore.load(flow) {
                    pendingDraft = draft
                    showingResumePrompt = true
                } else {
                    loadLastEntryDefaults()
                }
            }
            .onChange(of: shotType) { oldValue, newValue in
                // When shot type changes, load defaults for the new shot type
                if flow == .espresso && oldValue != newValue && !isRestoringDraft {
                    loadDefaultsForShotType(newValue)
                }
                persistDraftIfNeeded()
            }
            .onChange(of: stepIndex) { _, _ in persistDraftIfNeeded() }
            .onChange(of: grinderSetting) { _, _ in persistDraftIfNeeded() }
            .onChange(of: doseGrams) { _, _ in persistDraftIfNeeded() }
            .onChange(of: yieldGrams) { _, _ in persistDraftIfNeeded() }
            .onChange(of: brewTimeSeconds) { _, _ in persistDraftIfNeeded() }
            .onChange(of: grinderTimerSeconds) { _, _ in persistDraftIfNeeded() }
            .onChange(of: notes) { _, _ in persistDraftIfNeeded() }
            .onChange(of: rating) { _, _ in persistDraftIfNeeded() }
            .onChange(of: selectedBean?.id) { _, _ in persistDraftIfNeeded() }
            .onChange(of: selectedGrinder?.id) { _, _ in persistDraftIfNeeded() }
            .onChange(of: selectedMachine?.id) { _, _ in persistDraftIfNeeded() }
            .onChange(of: selectedBrewer?.id) { _, _ in persistDraftIfNeeded() }
            .onChange(of: bloomWaterGrams) { _, _ in persistDraftIfNeeded() }
            .onChange(of: bloomTimeSeconds) { _, _ in persistDraftIfNeeded() }
            .onChange(of: totalWaterGrams) { _, _ in persistDraftIfNeeded() }
            .onChange(of: waterTemperatureCelsius) { _, _ in persistDraftIfNeeded() }
            .onChange(of: preInfusionTimeSeconds) { _, _ in persistDraftIfNeeded() }
            .onChange(of: brewPressureBar) { _, _ in persistDraftIfNeeded() }
            .onChange(of: weatherSnapshot?.timestamp) { _, _ in persistDraftIfNeeded() }
            .onReceive(weatherViewModel.$snapshot) { snapshot in
                weatherSnapshot = snapshot
            }
            .onDisappear {
                if isTiming, let start = timerStartDate {
                    brewTimeSeconds = max(0, Int(Date().timeIntervalSince(start)))
                    isTiming = false
                    timerStartDate = nil
                }
                persistDraftIfNeeded()
            }
        }
    }

    // MARK: - Draft persistence

    private func makeDraft() -> BrewFlowDraft {
        BrewFlowDraft(
            flow: flow,
            stepIndex: stepIndex,
            shotTypeRaw: shotType.rawValue,
            grinderSetting: grinderSetting,
            doseGrams: doseGrams,
            yieldGrams: yieldGrams,
            brewTimeSeconds: brewTimeSeconds,
            grinderTimerSeconds: grinderTimerSeconds,
            notes: notes,
            rating: rating,
            beanId: selectedBean?.id,
            grinderId: selectedGrinder?.id,
            machineId: selectedMachine?.id,
            brewerId: selectedBrewer?.id,
            bloomWaterGrams: bloomWaterGrams,
            bloomTimeSeconds: bloomTimeSeconds,
            totalWaterGrams: totalWaterGrams,
            waterTemperatureCelsius: waterTemperatureCelsius,
            preInfusionTimeSeconds: preInfusionTimeSeconds,
            brewPressureBar: brewPressureBar,
            weatherLocationName: weatherSnapshot?.locationName,
            weatherTemperatureCelsius: weatherSnapshot?.temperatureCelsius,
            weatherHumidityPercent: weatherSnapshot?.humidityPercent,
            weatherCaptureDate: weatherSnapshot?.timestamp,
            updatedAt: Date()
        )
    }

    private func persistDraftIfNeeded() {
        guard !didFinishSaving, !showingResumePrompt else { return }
        guard hasProgress else {
            // Still on step 0 — don't keep an empty draft around.
            if BrewFlowDraftStore.hasDraft(flow) {
                BrewFlowDraftStore.clear(flow)
            }
            return
        }
        BrewFlowDraftStore.save(makeDraft())
    }

    private func applyDraft(_ draft: BrewFlowDraft) {
        isRestoringDraft = true
        defer { isRestoringDraft = false }

        stepIndex = max(0, draft.stepIndex)
        if let restoredShot = ShotType(rawValue: draft.shotTypeRaw) {
            shotType = restoredShot
        }
        grinderSetting = draft.grinderSetting
        doseGrams = draft.doseGrams
        yieldGrams = draft.yieldGrams
        brewTimeSeconds = draft.brewTimeSeconds
        grinderTimerSeconds = draft.grinderTimerSeconds
        notes = draft.notes
        rating = draft.rating
        bloomWaterGrams = draft.bloomWaterGrams
        bloomTimeSeconds = draft.bloomTimeSeconds
        totalWaterGrams = draft.totalWaterGrams
        waterTemperatureCelsius = draft.waterTemperatureCelsius
        preInfusionTimeSeconds = draft.preInfusionTimeSeconds
        brewPressureBar = draft.brewPressureBar
        weatherSnapshot = draft.weatherSnapshot

        if let beanId = draft.beanId {
            selectedBean = beans.first(where: { $0.id == beanId })
        }
        if let grinderId = draft.grinderId {
            selectedGrinder = grinders.first(where: { $0.id == grinderId })
        }
        if let machineId = draft.machineId {
            selectedMachine = machines.first(where: { $0.id == machineId })
        }
        if let brewerId = draft.brewerId {
            selectedBrewer = brewers.first(where: { $0.id == brewerId })
        }
        clampStepIndex()
    }
    
    // MARK: - Steps
    private var questionShotType: some View {
        VStack(spacing: 12) {
            Text("Shot size?".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            ShotTypePicker(shotType: $shotType)
        }
    }
    
    private var questionGrinder: some View {
        VStack(spacing: 12) {
            Text("Grinder setting?".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Stepper(value: $grinderSetting, in: 0...20, step: 0.1) {
                Text("\(Formatters.number.string(from: NSNumber(value: grinderSetting)) ?? String(grinderSetting))")
            }
        }
    }
    
    private var questionGrinderTimer: some View {
        VStack(spacing: 12) {
            Text("Grinder timer (seconds)?".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            flowPrecisionControl(
                value: $grinderTimerSeconds,
                step: 0.1,
                unit: "s".localized,
                suggestedRange: grinderTimerRange,
                rangeHint: "Range %.1f–%.1f s".localized(with: grinderTimerRange.lowerBound, grinderTimerRange.upperBound)
            )
        }
    }
    
    private var questionBrewer: some View {
        VStack(spacing: 12) {
            Text("Which brewer are you using?".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if brewers.isEmpty {
                Text("No brewers configured yet. Add one from the Equipment menu.".localized)
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                Button("Add Brewer".localized) {
                    showingBrewerForm = true
                }
                .buttonStyle(.borderedProminent)
            } else {
                Picker("Brewer".localized, selection: Binding(
                    get: { selectedBrewer?.id ?? PickerSelection.none },
                    set: { id in
                        selectedBrewer = id == PickerSelection.none ? nil : brewers.first(where: { $0.id == id })
                    }
                )) {
                    Text("None".localized).tag(PickerSelection.none)
                    ForEach(brewers) { brewer in
                        Text(brewer.name).tag(brewer.id)
                    }
                }
                .pickerStyle(.navigationLink)
            }
        }
    }
    
    private var questionBloom: some View {
        VStack(spacing: 12) {
            Text("Bloom details".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            flowPrecisionControl(
                value: $bloomWaterGrams,
                step: 1,
                unit: "g".localized,
                suggestedRange: bloomWaterRange,
                fractionDigits: 0
            )
            Text("Bloom time: %d s".localized(with: bloomTimeSeconds))
                .frame(maxWidth: .infinity, alignment: .leading)
            Stepper(value: $bloomTimeSeconds, in: 0...120, step: 1) {
                Text("Adjust bloom time".localized)
            }
        }
    }
    
    private var questionTotalWater: some View {
        VStack(spacing: 12) {
            Text("Total brew water".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            flowPrecisionControl(
                value: $totalWaterGrams,
                step: 5,
                unit: "g".localized,
                suggestedRange: totalWaterRange,
                fractionDigits: 0
            )
        }
    }
    
    private var questionWaterTemp: some View {
        VStack(spacing: 12) {
            Text("Water temperature".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            flowPrecisionControl(
                value: $waterTemperatureCelsius,
                step: 1,
                unit: "°C".localized,
                suggestedRange: waterTempRange,
                fractionDigits: 0
            )
        }
    }
    
    private var questionDose: some View {
        VStack(spacing: 12) {
            Text("Dose (g)?".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            flowPrecisionControl(
                value: $doseGrams,
                step: 0.1,
                unit: "g".localized,
                suggestedRange: doseRange,
                rangeHint: "\(Int(doseRange.lowerBound))–\(Int(doseRange.upperBound)) g"
            )
        }
    }
    
    private var questionYield: some View {
        VStack(spacing: 12) {
            Text(flow == .espresso ? "Yield (g)?".localized : "Brewed amount (g)?".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            flowPrecisionControl(
                value: $yieldGrams,
                step: 0.5,
                unit: "g".localized,
                suggestedRange: yieldRange
            )
            Text("Ratio".localized + " \(Formatters.ratioString(dose: doseGrams, yield: yieldGrams))")
                .foregroundStyle(AppTheme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    
    private var questionTime: some View {
        VStack(spacing: 20) {
            Text(flow == .espresso ? "Shot time".localized : "Brew duration".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if isTiming {
                    TimelineView(.periodic(from: Date(), by: 1)) { context in
                        flowTimerDisplay(contextDate: context.date)
                    }
                } else {
                    flowTimerDisplay(contextDate: Date())
                }
            }
            VStack(spacing: 16) {
                Button(isTiming ? "Stop".localized : "Start".localized) { toggleTimer() }
                    .font(.title.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 120, height: 120)
                    .background(isTiming ? Color.red : Color.accentColor)
                    .clipShape(Circle())
                    .buttonStyle(.plain)
                    .accessibilityLabel(isTiming ? "Stop timer".localized : "Start timer".localized)
                    .accessibilityValue(Formatters.secondsString(brewTimeSeconds))
                Button("Reset".localized) { resetTimer() }
                    .buttonStyle(.bordered)
                    .disabled(isTiming == false && brewTimeSeconds == 0)
                    .font(.title3.weight(.medium))
                    .frame(height: 56)
                    .frame(maxWidth: .infinity)
            }
        }
    }
    
    private var questionPreInfusionTime: some View {
        VStack(spacing: 12) {
            Text("Pre-infusion time".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            flowPrecisionControl(
                value: preInfusionTimeDouble,
                step: 1,
                unit: "s".localized,
                suggestedRange: Double(preInfusionTimeRange.lowerBound)...Double(preInfusionTimeRange.upperBound),
                rangeHint: "Range %d–%d s".localized(with: preInfusionTimeRange.lowerBound, preInfusionTimeRange.upperBound),
                fractionDigits: 0
            )
        }
    }
    
    private var questionBrewPressure: some View {
        VStack(spacing: 12) {
            Text("Brew pressure".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            flowPrecisionControl(
                value: $brewPressureBar,
                step: 0.1,
                unit: "bar".localized,
                suggestedRange: brewPressureRange,
                rangeHint: "Typical espresso bars".localized
            )
        }
    }
    
    private var questionGear: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Equipment".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            equipmentRow(
                title: "Bean".localized,
                addLabel: "Add new bean".localized,
                selection: Binding(
                    get: { selectedBean?.id ?? PickerSelection.none },
                    set: { id in
                        selectedBean = id == PickerSelection.none ? nil : beans.first(where: { $0.id == id })
                    }
                ),
                onAdd: { showingNewBean = true }
            ) {
                Text("None".localized).tag(PickerSelection.none)
                ForEach(beans.filter { !$0.isArchived }) { bean in
                    Text(bean.listTitle).tag(bean.id)
                }
            }

            equipmentRow(
                title: "Grinder".localized,
                addLabel: "Add new grinder".localized,
                selection: Binding(
                    get: { selectedGrinder?.id ?? PickerSelection.none },
                    set: { id in
                        selectedGrinder = id == PickerSelection.none ? nil : grinders.first(where: { $0.id == id })
                    }
                ),
                onAdd: { showingNewGrinder = true }
            ) {
                Text("None".localized).tag(PickerSelection.none)
                ForEach(grinders) { grinder in
                    Text(grinder.name).tag(grinder.id)
                }
            }

            if flow == .espresso {
                equipmentRow(
                    title: "Machine".localized,
                    addLabel: "Add new machine".localized,
                    selection: Binding(
                        get: { selectedMachine?.id ?? PickerSelection.none },
                        set: { id in
                            selectedMachine = id == PickerSelection.none ? nil : machines.first(where: { $0.id == id })
                        }
                    ),
                    onAdd: { showingNewMachine = true }
                ) {
                    Text("None".localized).tag(PickerSelection.none)
                    ForEach(machines) { machine in
                        Text(machine.name).tag(machine.id)
                    }
                }
            } else {
                equipmentRow(
                    title: "Brewer".localized,
                    addLabel: "Add new brewer".localized,
                    selection: Binding(
                        get: { selectedBrewer?.id ?? PickerSelection.none },
                        set: { id in
                            selectedBrewer = id == PickerSelection.none ? nil : brewers.first(where: { $0.id == id })
                        }
                    ),
                    onAdd: { showingBrewerForm = true }
                ) {
                    Text("None".localized).tag(PickerSelection.none)
                    ForEach(brewers) { brewer in
                        Text(brewer.name).tag(brewer.id)
                    }
                }
            }
        }
    }

    private func equipmentRow<Content: View>(
        title: String,
        addLabel: String,
        selection: Binding<UUID>,
        onAdd: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.textSecondary)
            HStack(spacing: 8) {
                Picker(title, selection: selection, content: content)
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                Button(action: onAdd) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(addLabel)
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(.secondarySystemFill))
            )
        }
    }
    
    private var questionNotes: some View {
        VStack(spacing: 12) {
            Text("Any notes?".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            TextField("Optional notes".localized, text: $notes, axis: .vertical)
                .textFieldStyle(.roundedBorder)
        }
    }
    
    private var questionRating: some View {
        VStack(spacing: 16) {
            Text("Rate this brew?".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            StarRatingView(rating: $rating, editable: true, size: 40)
        }
    }
    
    private var questionWeather: some View {
        VStack(spacing: 12) {
            Text("Weather".localized)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Capture weather context".localized)
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            
            weatherStatusView
            
            if let snapshot = weatherSnapshot {
                weatherSummaryView(snapshot)
            }
            
            Button {
                weatherViewModel.refresh()
            } label: {
                Label("Fetch current weather".localized, systemImage: "location.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isWeatherButtonDisabled)
        }
    }
    
    @ViewBuilder
    private var weatherStatusView: some View {
        switch weatherViewModel.phase {
        case .idle:
            weatherStatusText("Tap \"Fetch current weather\" to save temperature and humidity for this brew.".localized, color: AppTheme.textSecondary)
        case .requestingPermission:
            weatherStatusText("Requesting location permission…".localized, color: AppTheme.textSecondary)
        case .locating:
            weatherStatusText("Locating you…".localized, color: AppTheme.textSecondary)
        case .fetching:
            weatherStatusText("Fetching weather data…".localized, color: AppTheme.textSecondary)
        case .success:
            weatherStatusText("Weather data saved".localized, color: AppTheme.success)
        case .failure(let error):
            weatherStatusText(error.message, color: .red)
        }
    }
    
    private func weatherStatusText(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    private var isWeatherButtonDisabled: Bool {
        switch weatherViewModel.phase {
        case .requestingPermission, .locating, .fetching:
            return true
        default:
            return false
        }
    }
    
    @ViewBuilder
    private func weatherSummaryView(_ snapshot: WeatherSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Weather location".localized)
                Spacer()
                Text(snapshot.locationName)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            HStack {
                Text("Temperature".localized)
                Spacer()
                Text(String(format: "%.1f °C", snapshot.temperatureCelsius))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            HStack {
                Text("Humidity".localized)
                Spacer()
                Text(String(format: "%.0f %%", snapshot.humidityPercent))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            Text("Weather last updated %@".localized(with: snapshot.timestamp.formatted(date: .abbreviated, time: .shortened)))
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(AppTheme.cardBackground)
        )
    }
    
    private var reviewView: some View {
        VStack(spacing: 12) {
            Text("Review".localized)
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 8) {
                HStack { Text("Coffee".localized); Spacer(); Text(generatedCoffeeName) }
                HStack { Text("Style".localized); Spacer(); Text(flow.title) }
                if shouldShowShotSummary {
                    HStack { Text("Shot".localized); Spacer(); Text(shotType.displayName) }
                }
                HStack { Text("Grinder".localized); Spacer(); Text("\(grinderSetting, specifier: "%.1f")") }
                if grinderTimerSeconds > 0 {
                    HStack {
                        Text("Grinder timer".localized)
                        Spacer()
                        Text("\(Formatters.number.string(from: NSNumber(value: grinderTimerSeconds)) ?? String(format: "%.1f", grinderTimerSeconds)) s")
                    }
                }
                HStack { Text("Dose".localized); Spacer(); Text("\(doseGrams, specifier: "%.1f") g") }
                HStack { Text(flow == .espresso ? "Yield".localized : "Brewed".localized); Spacer(); Text("\(yieldGrams, specifier: "%.1f") g") }
                HStack { Text("Time".localized); Spacer(); Text(Formatters.secondsString(brewTimeSeconds)) }
                if flow == .espresso && flowConfig.espressoPreInfusionTime && preInfusionTimeSeconds > 0 {
                    HStack {
                        Text("Pre-infusion time".localized)
                        Spacer()
                        Text("\(preInfusionTimeSeconds) " + "s".localized)
                    }
                }
                if flow == .espresso && flowConfig.espressoBrewPressure && brewPressureBar > 0 {
                    HStack {
                        Text("Brew pressure".localized)
                        Spacer()
                        Text(String(format: "%.1f bar", brewPressureBar))
                    }
                }
                if let bean = selectedBean { HStack { Text("Bean".localized); Spacer(); Text(bean.listTitle) } }
                if let grinder = selectedGrinder { HStack { Text("Grinder".localized); Spacer(); Text(grinder.name) } }
                if flow == .espresso, let machine = selectedMachine {
                    HStack { Text("Machine".localized); Spacer(); Text(machine.name) }
                }
                if flow == .filter, let brewer = selectedBrewer {
                    HStack { Text("Brewer".localized); Spacer(); Text(brewer.name) }
                }
                if flow == .filter, flowConfig.filterBloom, bloomWaterGrams > 0 || bloomTimeSeconds > 0 {
                    HStack {
                        Text("Bloom".localized)
                        Spacer()
                        Text("\(Int(bloomWaterGrams)) g / \(bloomTimeSeconds) s")
                    }
                }
                if flow == .filter, flowConfig.filterTotalWater, totalWaterGrams > 0 {
                    HStack { Text("Total water".localized); Spacer(); Text("\(Int(totalWaterGrams)) g") }
                }
                if flow == .filter, flowConfig.filterWaterTemp, waterTemperatureCelsius > 0 {
                    HStack { Text("Water temp".localized); Spacer(); Text("\(Int(waterTemperatureCelsius)) °C") }
                }
                if let weather = weatherSnapshot {
                    Divider()
                        .background(AppTheme.textSecondary.opacity(0.2))
                    HStack {
                        Text("Weather".localized)
                        Spacer()
                        Text(weather.locationName)
                    }
                    HStack {
                        Text("Temperature".localized)
                        Spacer()
                        Text(String(format: "%.1f °C", weather.temperatureCelsius))
                    }
                    HStack {
                        Text("Humidity".localized)
                        Spacer()
                        Text(String(format: "%.0f %%", weather.humidityPercent))
                    }
                }
            }
            .padding()
            .background(RoundedRectangle(cornerRadius: 12).fill(AppTheme.cardBackground))
            if !notes.isEmpty {
                Text(notes).foregroundStyle(AppTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if rating > 0 {
                HStack {
                    Text("Rating".localized)
                    Spacer()
                    StarRatingDisplayView(rating: rating, size: 20)
                }
            }
        }
    }
    
    // MARK: - Controls
    private var controls: some View {
        HStack {
            if stepIndex > 0 {
                Button("Back".localized) { stepIndex -= 1 }
                    .buttonStyle(.bordered)
            }
            Spacer()
            if safeCurrentStep == .review {
                Button("Save".localized) { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(doseGrams <= 0)
                    .accessibilityIdentifier("flowSaveButton")
            } else if let current = safeCurrentStep {
                Button("Next".localized) { advanceStep() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canProceedFrom(step: current))
                    .accessibilityIdentifier("flowNextButton")
            }
        }
    }

    /// Numeric steps share Done + Next on the keyboard bar while the bottom footer is hidden.
    private func flowPrecisionControl(
        value: Binding<Double>,
        step: Double = 0.1,
        unit: String,
        suggestedRange: ClosedRange<Double>? = nil,
        rangeHint: String? = nil,
        fractionDigits: Int = 1
    ) -> some View {
        let canAdvance = safeCurrentStep.map(canProceedFrom) ?? false
        return PrecisionValueControl(
            value: value,
            step: step,
            unit: unit,
            suggestedRange: suggestedRange,
            rangeHint: rangeHint,
            fractionDigits: fractionDigits,
            keyboardAdvanceTitle: "Next".localized,
            onKeyboardAdvance: advanceStep,
            keyboardAdvanceDisabled: !canAdvance
        )
    }

    private func advanceStep() {
        stepIndex = min(stepIndex + 1, max(steps.count - 1, 0))
    }
    
    private func canProceedFrom(step: Step) -> Bool {
        switch step {
        case .shotType: return true
        case .grinderSetting: return true
        case .dose: return doseGrams > 0
        case .yield: return true
        case .time: return true
        case .preInfusionTime: return true
        case .brewPressure: return true
        case .grinderTimer: return true
        case .brewerSelection: return true
        case .bloom: return true
        case .totalWater: return true
        case .waterTemp: return true
        case .gear: return true
        case .notes: return true
        case .rating: return true
        case .weather: return true
        case .review: return true
        }
    }
    
    // MARK: - Timer
    @ViewBuilder
    private func flowTimerDisplay(contextDate: Date) -> some View {
        let displayed: String = {
            if isTiming, let start = timerStartDate {
                let elapsed = max(0, Int(contextDate.timeIntervalSince(start).rounded()))
                return Formatters.secondsString(elapsed)
            }
            return Formatters.secondsString(brewTimeSeconds)
        }()
        HStack {
            Spacer()
            Text(displayed)
                .font(.largeTitle.weight(.bold))
                .monospacedDigit()
            Spacer()
        }
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.secondarySystemFill))
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(flow == .espresso ? "Shot time".localized : "Brew duration".localized)
        .accessibilityValue(displayed)
    }

    private func toggleTimer() {
        if isTiming {
            if let start = timerStartDate {
                brewTimeSeconds = max(0, Int(Date().timeIntervalSince(start).rounded()))
            }
            isTiming = false
            timerStartDate = nil
        } else {
            isTiming = true
            timerStartDate = Date()
        }
    }
    private func resetTimer() {
        brewTimeSeconds = 0
        isTiming = false
        timerStartDate = nil
    }
    
    // MARK: - Save
    private func save() {
        let entry = BrewEntry(
            coffeeName: generatedCoffeeName,
            grinderSetting: grinderSetting,
            shotType: flow == .espresso ? shotType : .double,
            doseGrams: doseGrams,
            yieldGrams: yieldGrams,
            brewTimeSeconds: brewTimeSeconds,
            grinderTimerSeconds: grinderTimerSeconds,
            bloomWaterGrams: flow == .filter ? bloomWaterGrams : 0,
            bloomTimeSeconds: flow == .filter ? bloomTimeSeconds : 0,
            totalWaterInputGrams: flow == .filter ? totalWaterGrams : 0,
            waterTemperatureCelsius: flow == .filter ? waterTemperatureCelsius : 0,
            preInfusionTimeSeconds: (flow == .espresso && flowConfig.espressoPreInfusionTime) ? preInfusionTimeSeconds : 0,
            brewPressureBar: (flow == .espresso && flowConfig.espressoBrewPressure) ? brewPressureBar : 0,
            brewStyle: flow,
            rating: rating,
            weatherTemperatureCelsius: weatherSnapshot?.temperatureCelsius,
            weatherHumidityPercent: weatherSnapshot?.humidityPercent,
            weatherLocationName: weatherSnapshot?.locationName,
            weatherCaptureDate: weatherSnapshot?.timestamp,
            notes: notes.isEmpty ? nil : notes,
            bean: selectedBean,
            grinder: selectedGrinder,
            machine: flow == .espresso ? selectedMachine : nil,
            brewer: flow == .filter ? selectedBrewer : nil
        )
        modelContext.insert(entry)
        ErrorHandler.save(modelContext, errorMessage: "Failed to save brew entry. Please try again.".localized) {
            BrewFlowDraftStore.clear(flow)
            didFinishSaving = true
            dismiss()
        }
    }
    
    private enum Step {
        case shotType
        case grinderSetting
        case grinderTimer
        case dose
        case yield
        case time
        case preInfusionTime
        case brewPressure
        case brewerSelection
        case bloom
        case totalWater
        case waterTemp
        case gear
        case notes
        case rating
        case weather
        case review
    }
}



