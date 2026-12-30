// StatisticsWindowController.swift
//
// Window > Statistics (Command-7): your goals first, then counts of contacts
// over a date range, grouped and filtered as you choose, with export to a
// CSV or text file for a spreadsheet.
//
//   Goals: one line each, "CW this month: 14 of 25. 11 to go, 2 days left."
//   Counts: "412 contacts from 2026-07-01 to 2026-09-30, 388 excluding contests."
//
// Goals are optional and separate from the counts, but they use the same
// filter. The counting is in Statistics.swift, the goals in Goals.swift, and
// the export in StatisticsExport.swift. Nothing here writes to the log.

import AppKit

@MainActor
final class StatisticsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let logbook: Logbook
    // The goals' lines, and the table of counts.
    private var goalLines: [String] = []
    private var goals: [Goal] = []
    private var result = Statistics.Result(rows: [], contacts: 0, stations: 0)
    private var longest: [Statistics.Timed] = []
    private var longestBlock: NSStackView?
    // The filter and grouping as the last Update used them, for the export file name.
    private var counted: (filter: Statistics.Filter, groupBy: Statistics.GroupBy)?

    private let goalsTable = NSTableView()
    private let addGoal = NSButton(title: "Add Goal…", target: nil, action: nil)
    private let editGoal = NSButton(title: "Edit Goal…", target: nil, action: nil)
    private let removeGoal = NSButton(title: "Remove Goal", target: nil, action: nil)

    private let fields = StatisticsFilterFields(showDates: true)
    private let groupMenu = NSPopUpButton()
    private let modeMenu = NSPopUpButton()
    private let stationsBox = NSButton(checkboxWithTitle: "Show stations (each callsign counted once)",
                                       target: nil, action: nil)
    private let durationsBox = NSButton(checkboxWithTitle: "Show average and total time (contacts with start and end times)",
                                        target: nil, action: nil)
    private let longestBox = NSButton(checkboxWithTitle: "Show the longest contacts",
                                      target: nil, action: nil)
    private let update = NSButton(title: "Update", target: nil, action: nil)
    private let summary = NSTextField(wrappingLabelWithString: "")
    private let table = NSTableView()
    private let longestTable = NSTableView()
    private let exportCSV = NSButton(title: "Save as CSV…", target: nil, action: nil)
    private let exportText = NSButton(title: "Save as Text…", target: nil, action: nil)
    // The goal sheet while it's open, so it isn't freed before it closes.
    private var goalSheet: GoalSheet?

    // The groups in the Group by menu, in its order.
    private static let groupings: [(Statistics.GroupBy, String)] = [
        (.mode, "Mode"), (.band, "Band"), (.month, "Month"), (.year, "Year"), (.state, "State"),
        (.country, "Country"), (.continent, "Continent"), (.grid, "Grid square (first four)"), (.contest, "Contest"),
    ]

    init(logbook: Logbook) {
        self.logbook = logbook
        let window = EscapeWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 620),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Statistics"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 520, height: 360)
        super.init(window: window)
        build(in: window)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    // Shows the window, with the goals as they stand now.
    func show() {
        goals = Settings.goals
        refreshGoals()
        // The first time, count straight away, so the window opens with the months.
        if counted == nil { updateCounts(nil) }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Layout

    private func build(in window: NSWindow) {
        // Goals.
        goalsTable.addTableColumn(column("goal", "Goals", 640))
        goalsTable.headerView = nil
        goalsTable.dataSource = self
        goalsTable.delegate = self
        goalsTable.setAccessibilityLabel("Goals")
        let goalScroll = scroll(goalsTable, height: 110)
        addGoal.target = self
        addGoal.action = #selector(addNewGoal(_:))
        editGoal.target = self
        editGoal.action = #selector(editChosenGoal(_:))
        removeGoal.target = self
        removeGoal.action = #selector(removeChosenGoal(_:))
        let goalButtons = NSStackView(views: [addGoal, editGoal, removeGoal])
        goalButtons.spacing = 10
        let goalsBlock = NSStackView(views: [FieldLabel("Goals, this month or year"), goalScroll, goalButtons])
        goalsBlock.orientation = .vertical
        goalsBlock.alignment = .leading
        goalsBlock.spacing = 6

        // Counts: the filter, then Group by and stations, then Update.
        for name in Self.groupings.map(\.1) { groupMenu.addItem(withTitle: name) }
        // Month is the usual first look: one row per month, with the year in it.
        groupMenu.selectItem(at: Self.groupings.firstIndex { $0.0 == .month } ?? 0)
        groupMenu.setAccessibilityLabel("Group by")
        modeMenu.addItems(withTitles: ["As logged", "Voice, digital and CW"])
        modeMenu.setAccessibilityLabel("Modes, when grouping by mode")
        update.target = self
        update.action = #selector(updateCounts(_:))
        update.keyEquivalent = "\r"
        for field in [fields.fromField, fields.toField, fields.modeField, fields.bandField, fields.stateField,
                      fields.countryField, fields.continentField, fields.gridField] {
            field.target = self
            field.action = #selector(updateCounts(_:))
        }
        let grid = NSGridView(views: fields.rows + [
            [FieldLabel("Group by"), groupMenu],
            [FieldLabel("Modes"), modeMenu],
            [NSView(), stationsBox],
            [NSView(), durationsBox],
            [NSView(), longestBox],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8

        table.addTableColumn(column("group", "Group", 200))
        table.addTableColumn(column("contacts", "Contacts", 110))
        table.addTableColumn(column("stations", "Stations", 110))
        table.addTableColumn(column("average", "Average time", 110))
        table.addTableColumn(column("total", "Total time", 110))
        // The stations and time columns are hidden until their boxes are ticked (see the end of build).
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Counts")
        let countScroll = scroll(table, height: 180)

        longestTable.addTableColumn(column("call", "Call", 140))
        longestTable.addTableColumn(column("date", "Date (UTC)", 120))
        longestTable.addTableColumn(column("start", "Start (UTC)", 100))
        longestTable.addTableColumn(column("length", "Duration", 110))
        longestTable.addTableColumn(column("band", "Band", 80))
        longestTable.addTableColumn(column("mode", "Mode", 80))
        longestTable.dataSource = self
        longestTable.delegate = self
        longestTable.setAccessibilityLabel("Longest contacts")
        let longestScroll = scroll(longestTable, height: 130)
        let longestBlock = NSStackView(views: [FieldLabel("Longest contacts, with the filters above"), longestScroll])
        longestBlock.orientation = .vertical
        longestBlock.alignment = .leading
        longestBlock.spacing = 6
        longestBlock.isHidden = true
        self.longestBlock = longestBlock

        exportCSV.target = self
        exportCSV.action = #selector(exportAs(_:))
        exportText.target = self
        exportText.action = #selector(exportAs(_:))
        let exports = NSStackView(views: [update, exportCSV, exportText])
        exports.spacing = 12

        summary.preferredMaxLayoutWidth = 700
        summary.stringValue = "Choose the dates and filters, then choose Update. Goals above count the same way."

        let stack = NSStackView(views: [goalsBlock, grid, exports, summary, countScroll, longestBlock])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)

        // The whole page scrolls, so it fits a small screen.
        let page = NSScrollView()
        page.hasVerticalScroller = true
        page.drawsBackground = false
        let document = NSView()
        document.translatesAutoresizingMaskIntoConstraints = false
        page.documentView = document
        stack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        window.contentView = page
        NSLayoutConstraint.activate([
            document.leadingAnchor.constraint(equalTo: page.contentView.leadingAnchor),
            document.topAnchor.constraint(equalTo: page.contentView.topAnchor),
            document.widthAnchor.constraint(equalTo: page.contentView.widthAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            goalScroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            countScroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            longestScroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
        ])
        stationsBox.target = self
        stationsBox.action = #selector(stationsChanged(_:))
        stationsBox.setAccessibilityLabel("Show stations")
        durationsBox.target = self
        durationsBox.action = #selector(durationsChanged(_:))
        durationsBox.setAccessibilityLabel("Show average and total time")
        longestBox.target = self
        longestBox.action = #selector(longestChanged(_:))
        longestBox.setAccessibilityLabel("Show the longest contacts")
        stationsChanged(nil)
        durationsChanged(nil)
    }

    private func column(_ id: String, _ title: String, _ width: CGFloat) -> NSTableColumn {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
        column.title = title
        column.width = width
        return column
    }

    private func scroll(_ table: NSTableView, height: CGFloat) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: height).isActive = true
        return scroll
    }

    // MARK: - Goals

    // One line per goal, from the contacts now.
    private func refreshGoals() {
        let today = Statistics.dayText(Date())
        goalLines = goals.map { goal in
            guard let progress = Goals.progress(goal, contacts: logbook.contacts, today: today,
                                                lookup: Countries.shared.country(of:)) else {
                return "\(goal.name): can't work out this period today."
            }
            return Goals.line(goal, progress)
        }
        goalsTable.reloadData()
    }

    private func saveGoals() {
        Settings.goals = goals
        refreshGoals()
    }

    @objc private func addNewGoal(_ sender: Any?) {
        presentGoalSheet(goal: nil)
    }

    @objc private func editChosenGoal(_ sender: Any?) {
        let row = goalsTable.selectedRow
        guard goals.indices.contains(row) else { return }
        presentGoalSheet(goal: goals[row])
    }

    @objc private func removeChosenGoal(_ sender: Any?) {
        let row = goalsTable.selectedRow
        guard goals.indices.contains(row) else { return }
        goals.remove(at: row)
        saveGoals()
        Speaker.announce("Goal removed.")
    }

    private func presentGoalSheet(goal: Goal?) {
        guard let window else { return }
        let sheet = GoalSheet(goal: goal, today: Statistics.dayText(Date()))
        goalSheet = sheet
        sheet.onFinish = { [weak self] saved in
            guard let self else { return }
            self.goalSheet = nil
            guard let saved else { return }
            if let index = self.goals.firstIndex(where: { $0.id == saved.id }) {
                self.goals[index] = saved
            } else {
                self.goals.append(saved)
            }
            self.saveGoals()
            Speaker.announce("Goal saved.")
        }
        sheet.present(on: window)
    }

    // MARK: - Counts

    @objc private func updateCounts(_ sender: Any?) {
        let filter = fields.filter
        if let problem = Statistics.problem(with: filter) {
            summary.stringValue = problem
            result = Statistics.Result(rows: [], contacts: 0, stations: 0)
            longest = []
            counted = nil
            table.reloadData()
            longestTable.reloadData()
            return
        }
        let groupBy = Self.groupings[max(0, groupMenu.indexOfSelectedItem)].0
        result = Statistics.count(logbook.contacts, filter: filter, by: groupBy,
                                  modeStyle: modeMenu.indexOfSelectedItem == 1 ? .grouped : .raw,
                                  lookup: Countries.shared.country(of:))
        longest = Statistics.longest(logbook.contacts, filter: filter, limit: 20,
                                     lookup: Countries.shared.country(of:))
        counted = (filter, groupBy)
        table.reloadData()
        longestTable.reloadData()
        summary.stringValue = describe(result, filter)
        if !result.rows.isEmpty { window?.makeFirstResponder(table) }
    }

    @objc private func stationsChanged(_ sender: Any?) {
        table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("stations"))?.isHidden = stationsBox.state != .on
    }

    @objc private func durationsChanged(_ sender: Any?) {
        let shown = durationsBox.state == .on
        for id in ["average", "total"] {
            table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(id))?.isHidden = !shown
        }
    }

    @objc private func longestChanged(_ sender: Any?) {
        longestBlock?.isHidden = longestBox.state != .on
    }

    // "412 contacts from 2026-07-01 to 2026-07-31, excluding contests. 388 different stations."
    private func describe(_ result: Statistics.Result, _ filter: Statistics.Filter) -> String {
        let dates: String
        switch (filter.from.isEmpty, filter.to.isEmpty) {
        case (false, false): dates = " from \(filter.from) to \(filter.to)"
        case (false, true): dates = " from \(filter.from)"
        case (true, false): dates = " up to \(filter.to)"
        case (true, true): dates = ""
        }
        let contests: String
        switch filter.contests {
        case .all: contests = ""
        case .exclude: contests = ", excluding contests"
        case .only: contests = ", contests only"
        }
        let noun = result.contacts == 1 ? "contact" : "contacts"
        let stations = result.stations == 1 ? "1 different station" : "\(result.stations) different stations"
        if result.contacts == 0 {
            return "No contacts\(dates)\(contests). Nothing matches these choices."
        }
        return "\(result.contacts) \(noun)\(dates)\(contests). \(stations)."
    }

    // MARK: - Export

    @objc private func exportAs(_ sender: Any?) {
        guard let counted, let window else {
            summary.stringValue = "Choose Update first, so there are counts to save."
            return
        }
        let format: StatisticsExport.Format = (sender as? NSButton) === exportCSV ? .csv : .tsv
        let panel = NSSavePanel()
        panel.nameFieldStringValue = StatisticsExport.fileName(counted.filter, format: format)
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            self.write(url, format: format, counted: counted)
        }
    }

    private func write(_ url: URL, format: StatisticsExport.Format,
                       counted: (filter: Statistics.Filter, groupBy: Statistics.GroupBy)) {
        let title = Self.groupings.first { $0.0 == counted.groupBy }?.1 ?? "Group"
        let rows = StatisticsExport.table(result, groupTitle: title, stations: stationsBox.state == .on,
                                          durations: durationsBox.state == .on)
        let text = StatisticsExport.text(rows, format: format)
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            Speaker.announce("Saved \(url.lastPathComponent).")
        } catch {
            NSSound.beep()
            Speaker.announce("Couldn't save the file. \(error.localizedDescription)")
        }
    }

    // MARK: - Table data

    func numberOfRows(in tableView: NSTableView) -> Int {
        if tableView === goalsTable { return goalLines.count }
        if tableView === longestTable { return longest.count }
        return result.rows.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn else { return nil }
        let text: String
        if tableView === goalsTable {
            guard goalLines.indices.contains(row) else { return nil }
            text = goalLines[row]
        } else if tableView === longestTable {
            guard longest.indices.contains(row) else { return nil }
            let line = longest[row]
            switch column.identifier.rawValue {
            case "call": text = line.call
            case "date": text = line.date
            case "start": text = line.start
            case "length": text = Statistics.hoursMinutesSeconds(line.seconds)
            case "band": text = line.band
            default: text = line.mode
            }
        } else {
            guard result.rows.indices.contains(row) else { return nil }
            let line = result.rows[row]
            switch column.identifier.rawValue {
            case "group": text = line.group
            case "contacts": text = String(line.contacts)
            case "average":
                // Blank when no contact in the group has usable times.
                text = line.timed > 0 ? Statistics.minutesAndSeconds(line.seconds / Double(line.timed)) : "No times"
            case "total": text = line.timed > 0 ? Statistics.hoursAndMinutes(line.seconds) : "No times"
            default: text = String(line.stations)
            }
        }
        let label = NSTextField(wrappingLabelWithString: text)
        label.preferredMaxLayoutWidth = max(160, column.width - 8)
        return label
    }

}
