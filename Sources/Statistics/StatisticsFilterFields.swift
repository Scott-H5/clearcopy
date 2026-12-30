// StatisticsFilterFields.swift
//
// The filter controls shared by the Statistics window and the goal sheet:
// the date range (for the window only), contests, and the mode, band, state,
// country, continent and grid. A goal uses the same filter, without dates,
// because its period is the month or year.
//
// Each field is a text field, and empty means "all". Typing a bad date is
// caught when the filter is used (Statistics.problem), with a message in words.

import AppKit

@MainActor
final class StatisticsFilterFields: NSObject {
    let presetMenu = NSPopUpButton()
    let fromField = NSTextField(string: "")
    let toField = NSTextField(string: "")
    let contestsMenu = NSPopUpButton()
    let modeField = NSTextField(string: "")
    let bandField = NSTextField(string: "")
    let stateField = NSTextField(string: "")
    let countryField = NSTextField(string: "")
    let continentField = NSTextField(string: "")
    let gridField = NSTextField(string: "")
    let minMinutesField = NSTextField(string: "")
    let maxMinutesField = NSTextField(string: "")

    // Today in UTC, as the presets are worked out from it.
    var today: () -> String = { Statistics.dayText(Date()) }

    // The grid rows, labels and controls, ready for an NSGridView. The date
    // rows are left out when `showDates` is false.
    let showDates: Bool
    var rows: [[NSView]] {
        var rows: [[NSView]] = []
        if showDates {
            rows.append([FieldLabel("Dates"), presetMenu])
            rows.append([FieldLabel("From"), fromField])
            rows.append([FieldLabel("To"), toField])
        }
        rows.append([FieldLabel("Contests"), contestsMenu])
        rows.append([FieldLabel("Mode"), modeField])
        rows.append([FieldLabel("Band"), bandField])
        rows.append([FieldLabel("State"), stateField])
        rows.append([FieldLabel("Country"), countryField])
        rows.append([FieldLabel("Continent"), continentField])
        rows.append([FieldLabel("Grid square starts with"), gridField])
        rows.append([FieldLabel("Length at least, minutes"), minMinutesField])
        rows.append([FieldLabel("Length at most, minutes"), maxMinutesField])
        return rows
    }

    init(showDates: Bool) {
        self.showDates = showDates
        super.init()
        presetMenu.addItems(withTitles: Statistics.Preset.allCases.map(\.rawValue))
        presetMenu.setAccessibilityLabel("Dates")
        presetMenu.target = self
        presetMenu.action = #selector(presetChosen(_:))
        fromField.placeholderString = "2026-07-01"
        toField.placeholderString = "2026-07-31"
        fromField.setAccessibilityLabel("From, year-month-day")
        toField.setAccessibilityLabel("To, year-month-day")
        contestsMenu.addItems(withTitles: ["Include contests", "Exclude contests", "Only contests"])
        contestsMenu.setAccessibilityLabel("Contests")
        modeField.placeholderString = "any mode"
        bandField.placeholderString = "any band"
        stateField.placeholderString = "any state"
        countryField.placeholderString = "any country"
        continentField.placeholderString = "any continent, such as Europe"
        gridField.placeholderString = "any grid"
        for field in [modeField, bandField, stateField, countryField, continentField, gridField] {
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
        }
        fromField.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
        toField.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
        modeField.setAccessibilityLabel("Mode")
        bandField.setAccessibilityLabel("Band")
        stateField.setAccessibilityLabel("State")
        countryField.setAccessibilityLabel("Country")
        continentField.setAccessibilityLabel("Continent")
        gridField.setAccessibilityLabel("Grid square starts with")
        // Contact length needs both start and end times in the log; see Statistics.duration.
        minMinutesField.placeholderString = "any length"
        maxMinutesField.placeholderString = "any length"
        minMinutesField.setAccessibilityLabel("Length at least, minutes")
        maxMinutesField.setAccessibilityLabel("Length at most, minutes")
        for field in [minMinutesField, maxMinutesField] {
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true
        }
    }

    // A preset fills the dates. Choosing "All dates" clears them.
    @objc private func presetChosen(_ sender: Any?) {
        let preset = Statistics.Preset.allCases[max(0, presetMenu.indexOfSelectedItem)]
        guard let range = Statistics.range(for: preset, today: today()) else { return }
        fromField.stringValue = range.from
        toField.stringValue = range.to
    }

    // The filter as typed. Dates are left empty when the window doesn't show them.
    var filter: Statistics.Filter {
        get {
            let contests: Statistics.ContestChoice = [.all, .exclude, .only][max(0, contestsMenu.indexOfSelectedItem)]
            return Statistics.Filter(
                from: showDates ? fromField.stringValue.trimmingCharacters(in: .whitespaces) : "",
                to: showDates ? toField.stringValue.trimmingCharacters(in: .whitespaces) : "",
                contests: contests,
                mode: modeField.stringValue.trimmingCharacters(in: .whitespaces),
                band: bandField.stringValue.trimmingCharacters(in: .whitespaces),
                state: stateField.stringValue.trimmingCharacters(in: .whitespaces),
                country: countryField.stringValue.trimmingCharacters(in: .whitespaces),
                continent: continentField.stringValue.trimmingCharacters(in: .whitespaces),
                grid: gridField.stringValue.trimmingCharacters(in: .whitespaces),
                minMinutes: minMinutesField.stringValue.trimmingCharacters(in: .whitespaces),
                maxMinutes: maxMinutesField.stringValue.trimmingCharacters(in: .whitespaces))
        }
        set {
            if showDates {
                fromField.stringValue = newValue.from
                toField.stringValue = newValue.to
            }
            contestsMenu.selectItem(at: [.all, .exclude, .only].firstIndex(of: newValue.contests) ?? 0)
            modeField.stringValue = newValue.mode
            bandField.stringValue = newValue.band
            stateField.stringValue = newValue.state
            countryField.stringValue = newValue.country
            continentField.stringValue = newValue.continent
            gridField.stringValue = newValue.grid
            minMinutesField.stringValue = newValue.minMinutes
            maxMinutesField.stringValue = newValue.maxMinutes
        }
    }
}
