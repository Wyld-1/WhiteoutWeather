/* SearchView.swift
 * Whiteout Weather
 *
 * Opening it is asking to type, so the keyboard comes up as soon as the screen has finished moving.
 * The resorts are listed underneath for anyone who'd rather tap.
 */

import SwiftUI
import MapKit

struct SearchView: View {
    let app: AppState
    let insets: EdgeInsets

    @State private var query = ""
    @State private var resorts: [SkiResort] = []
    @State private var nearby: [SkiResort] = []
    @State private var towns = TownSearch()
    @State private var addedTowns: [MKLocalSearchCompletion: String] = [:]
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                field
                IconButton(symbol: "xmark", label: "Close search") { isTyping = false; app.closeSearch() }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 10)
            .readableWidth()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if query.isEmpty { everything } else { results }
                }
                .padding(.horizontal, Theme.margin)
                .readableWidth()
                .padding(.bottom, insets.bottom + 40)
            }
            .scrollDismissesKeyboard(.immediately)
            .scrollIndicators(.hidden)
        }
        .padding(.top, insets.top + 8)
        .background(Theme.board)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { app.closeSearch() }
        .task {
            try? await Task.sleep(for: .milliseconds(320))
            isTyping = true
        }
        .onAppear {
            if let c = app.places.location.coordinate { nearby = ResortSearch.nearest(to: c) }
        }
        .onChange(of: query) { _, q in
            resorts = ResortSearch.matches(q)
            towns.search(q)
        }
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.muted)
            TextField("", text: $query, prompt: Text("Resort or town").foregroundStyle(Theme.muted))
                .type(19)
                .focused($isTyping)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
                .submitLabel(.done)
                .accessibilityLabel("Resort or town")
            if !query.isEmpty {
                Button { query = ""; Haptics.tap() } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 20)).foregroundStyle(Theme.muted)
                        .frame(width: 48, height: 56)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Clear")
            }
        }
        .padding(.leading, 16)
        .frame(minHeight: 56)
        .background(Theme.raised, in: .rect(cornerRadius: 16))
        .contentShape(.rect)
        .onTapGesture { isTyping = true }
    }

    // MARK: Lists

    @ViewBuilder private var everything: some View {
        if !nearby.isEmpty {
            heading("Near you")
            ForEach(nearby) { row($0) }
        }
        ForEach(ResortSearch.byState, id: \.state) { group in
            heading(group.state)
            ForEach(group.resorts) { row($0) }
        }
    }

    @ViewBuilder private var results: some View {
        if !resorts.isEmpty {
            heading("Resorts")
            ForEach(resorts) { row($0) }
        }
        if !towns.results.isEmpty {
            heading("Towns")
            ForEach(towns.results, id: \.self) { t in
                let added = app.places.place(addedTowns[t])
                PlaceRow(title: t.title, detail: t.subtitle, isAdded: added != nil, isBusy: towns.resolving == t) {
                    if let added { app.open(added) } else { Task { await addTown(t) } }
                }
            }
        }
        if let problem = towns.problem {
            Text(problem).type(17).foregroundStyle(Theme.muted).padding(.top, 20)
        } else if resorts.isEmpty, towns.results.isEmpty, towns.isSettled {
            MessageView(image: "WhiteoutSearching", title: "Nothing called that", message: "Try a nearby town instead.") {}
                .padding(.top, 40)
        }
    }

    private func heading(_ s: String) -> some View {
        Text(s).type(16, .semibold).foregroundStyle(Theme.muted)
            .padding(.top, 20).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ r: SkiResort) -> some View {
        let c = r.coordinate
        let added = app.places.isSaved(name: r.name, c.latitude, c.longitude)
        return PlaceRow(title: r.name, detail: ResortSearch.stateNames[r.state] ?? r.state, isAdded: added != nil) {
            if let added { app.open(added); return }
            Haptics.success()
            app.places.add(name: r.name, latitude: c.latitude, longitude: c.longitude, isResort: true)
        }
    }

    private func addTown(_ t: MKLocalSearchCompletion) async {
        guard let found = await towns.resolve(t) else { return }
        Haptics.success()
        addedTowns[t] = app.places.add(name: found.name, latitude: found.latitude, longitude: found.longitude, isResort: false).id
    }
}

/* The whole row is the button. Once added, the same row opens the resort. */
private struct PlaceRow: View {
    let title: String
    let detail: String
    let isAdded: Bool
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).type(19, .semibold)
                    Text(detail).type(15).foregroundStyle(Theme.muted)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if isBusy {
                    ProgressView().tint(.white).frame(width: 52, height: 48)
                } else if isAdded {
                    HStack(spacing: 6) { Text("Open"); Image(systemName: "chevron.right") }
                        .type(17, .bold).foregroundStyle(Theme.snow)
                } else {
                    Image(systemName: "plus").font(.system(size: 20, weight: .bold))
                        .frame(width: 52, height: 48)
                        .background(Theme.control, in: .rect(cornerRadius: 14))
                }
            }
            .frame(minHeight: 66)
            .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(title), \(detail)")
        .accessibilityHint(isAdded ? "Opens its forecast" : "Adds it to your list")
    }
}

// MARK: - Towns

@MainActor @Observable
final class TownSearch: NSObject, @MainActor MKLocalSearchCompleterDelegate {
    private(set) var results: [MKLocalSearchCompletion] = []
    private(set) var resolving: MKLocalSearchCompletion?
    private(set) var problem: String?
    private(set) var isSettled = false

    // Created on the first keystroke, since it is slow to set up and often never needed.
    @ObservationIgnored private var completer: MKLocalSearchCompleter?
    @ObservationIgnored private var pending: Task<Void, Never>?

    func search(_ text: String) {
        pending?.cancel()
        problem = nil
        isSettled = false
        let q = text.trimmingCharacters(in: .whitespaces)
        guard q.count > 1 else { results = []; completer?.cancel(); return }
        pending = Task {
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            if completer == nil {
                let c = MKLocalSearchCompleter()
                c.resultTypes = .address
                c.addressFilter = MKAddressFilter(including: [.locality, .subLocality])
                c.region = MKCoordinateRegion(center: .init(latitude: 39.5, longitude: -98.35),
                                              span: .init(latitudeDelta: 60, longitudeDelta: 80))
                c.delegate = self
                completer = c
            }
            completer?.queryFragment = q
        }
    }

    func resolve(_ c: MKLocalSearchCompletion) async -> (name: String, latitude: Double, longitude: Double)? {
        resolving = c
        defer { resolving = nil }
        guard let item = try? await MKLocalSearch(request: .init(completion: c)).start().mapItems.first else {
            problem = "Couldn't look that up. Check your connection and try again."
            return nil
        }
        let p = item.placemark
        guard ["US", "PR", "VI", "GU", "AS", "MP"].contains(p.isoCountryCode ?? "US") else {
            problem = "NOAA only forecasts for the United States."
            return nil
        }
        return (p.locality ?? c.title, p.coordinate.latitude, p.coordinate.longitude)
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        // A town reads "Bend, OR" over "United States". A street has its town on the second line.
        results = completer.results
            .filter { $0.subtitle == "United States" && $0.title.rangeOfCharacter(from: .decimalDigits) == nil }
        isSettled = true
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        results = []
        isSettled = true
        if (error as? MKError)?.code != .placemarkNotFound { problem = "Town search needs a connection. Resorts work without one." }
    }
}
