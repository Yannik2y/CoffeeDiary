import SwiftUI
import SwiftData

/// Sheets + lifecycle hooks extracted so `BrewEntryFlowView` stays type-checkable.
struct BrewFlowDraftChrome: ViewModifier {
    let flow: BrewFlowType
    @Binding var showingConfig: Bool
    @Binding var showingNewBean: Bool
    @Binding var showingNewGrinder: Bool
    @Binding var showingNewMachine: Bool
    @Binding var showingBrewerForm: Bool
    @Binding var selectedBean: Bean?
    @Binding var selectedGrinder: Grinder?
    @Binding var selectedMachine: Machine?
    @Binding var selectedBrewer: Brewer?
    @Binding var shotType: ShotType
    let isRestoringDraft: Bool
    let onConfigDismissed: () -> Void
    let onAppearFlow: () -> Void
    let onShotTypeChange: (ShotType, ShotType) -> Void
    let onStepIndexChange: () -> Void
    let onWeatherSnapshot: (WeatherSnapshot?) -> Void
    let onDisappearFlow: () -> Void
    let weatherViewModel: WeatherCaptureViewModel
    @Binding var stepIndex: Int
    let modelContext: ModelContext

    func body(content: Content) -> some View {
        content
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
                if !isShowing { onConfigDismissed() }
            }
            .errorAlert()
            .onAppear(perform: onAppearFlow)
            .onChange(of: shotType) { oldValue, newValue in
                onShotTypeChange(oldValue, newValue)
            }
            .onChange(of: stepIndex) { _, _ in
                onStepIndexChange()
            }
            .onReceive(weatherViewModel.$snapshot, perform: onWeatherSnapshot)
            .onDisappear(perform: onDisappearFlow)
    }
}
