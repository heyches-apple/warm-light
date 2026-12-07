import ScreenLightCore
import SwiftUI

/// Favorites CRUD (G13). Previews never emit the favorite's colour: they show its spectrum
/// position and intensity in the current safe palette. Saving needs no keyboard (auto-named);
/// renaming is the only keyboard path (dark keyboard via the app's dark interface style).
struct FavoritesPage: View {
    @ObservedObject var controller: LightController
    let back: () -> Void
    @Environment(\.safePalette) private var palette
    @State private var editing = false
    @State private var pendingDelete: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                PageHeader(title: "Favorites", back: back)
                if !controller.favorites.isEmpty {
                    Button(editing ? "Done" : "Edit") { editing.toggle(); pendingDelete = nil }
                        .font(.body.weight(.medium))
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("favorites.edit")
                }
            }
            SafeButton(title: "Save current light", systemImage: "plus", prominent: true,
                       identifier: "favorites.add") {
                controller.addFavoriteFromCurrent()
            }
            if controller.favorites.isEmpty {
                Text("No favorites yet. Set a light you like, then save it here.")
                    .font(.callout).foregroundStyle(Color(palette.secondaryText))
            }
            ForEach(Array(controller.favorites.enumerated()), id: \.element.id) { index, fav in
                if editing {
                    FavoriteEditRow(controller: controller, favorite: fav, index: index,
                                    count: controller.favorites.count, pendingDelete: $pendingDelete)
                } else {
                    Button {
                        controller.applyFavorite(id: fav.id)
                        controller.closeMenu()
                    } label: {
                        FavoriteSummary(favorite: fav)
                    }
                    .accessibilityLabel("\(fav.name), \(Spectrum.describe(position: fav.level.colorPosition)), \(fav.level.intensityPercent) percent")
                    .accessibilityHint("Applies this light")
                    .accessibilityIdentifier("favorite.\(index)")
                }
            }
        }
        .foregroundStyle(Color(palette.text))
    }
}

struct FavoriteSummary: View {
    @Environment(\.safePalette) private var palette
    let favorite: Favorite

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(favorite.name).font(.body)
                Spacer()
                Text("\(favorite.level.intensityPercent)%").font(.callout.monospacedDigit())
                    .foregroundStyle(Color(palette.secondaryText))
            }
            SpectrumPositionBar(position: favorite.level.colorPosition)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(palette.controlTrack)))
        .contentShape(Rectangle())
    }
}

struct FavoriteEditRow: View {
    @ObservedObject var controller: LightController
    let favorite: Favorite
    let index: Int
    let count: Int
    @Binding var pendingDelete: UUID?
    @Environment(\.safePalette) private var palette
    @State private var name: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Name", text: $name)
                .textFieldStyle(.plain)
                .font(.body)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit { controller.renameFavorite(id: favorite.id, to: name) }
                .onChange(of: focused) { isFocused in
                    if !isFocused { controller.renameFavorite(id: favorite.id, to: name) }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(palette.panel)))
                .accessibilityLabel("Favorite name")
                .accessibilityIdentifier("favorite.\(index).name")
            SpectrumPositionBar(position: favorite.level.colorPosition)
            HStack(spacing: 8) {
                iconButton("arrow.up", label: "Move up", disabled: index == 0) {
                    controller.moveFavorite(from: index, to: index - 1)
                }
                iconButton("arrow.down", label: "Move down", disabled: index == count - 1) {
                    controller.moveFavorite(from: index, to: index + 1)
                }
                iconButton("arrow.triangle.2.circlepath", label: "Update to current light", disabled: false) {
                    controller.updateFavoriteToCurrent(id: favorite.id)
                }
                Spacer()
                if pendingDelete == favorite.id {
                    Button("Confirm delete") {
                        controller.deleteFavorite(id: favorite.id)
                        pendingDelete = nil
                    }
                    .font(.callout.weight(.semibold))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("favorite.\(index).confirmDelete")
                } else {
                    iconButton("trash", label: "Delete", disabled: false) { pendingDelete = favorite.id }
                        .accessibilityIdentifier("favorite.\(index).delete")
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(palette.controlTrack)))
        .onAppear { name = favorite.name }
        // Done / scrim can remove the row while the field is focused: never lose typed text.
        .onDisappear { if name != favorite.name { controller.renameFavorite(id: favorite.id, to: name) } }
        .onChange(of: favorite.name) { new in if !focused { name = new } }
    }

    private func iconButton(_ systemImage: String, label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage).frame(minWidth: 44, minHeight: 44)
        }
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .accessibilityLabel(label)
    }
}
