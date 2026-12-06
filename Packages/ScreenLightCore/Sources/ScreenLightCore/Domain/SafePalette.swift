import Foundation

/// Illumination-safe interface colours (DECISIONS D-06). Every app-controlled surface —
/// meters, menu, settings, favorites, timer, About, confirmations — must draw with these.
///
/// Invariant (tested): every colour is the reference light scaled in linear light by a factor
/// ≤ 1, so it is never brighter per channel and never cooler (same chromaticity) than the
/// light. The only exception is `readableMenus`, an explicit user opt-in that may lift text to a
/// floor — still the same hue, never cooler.
public struct SafePalette: Equatable, Sendable {
    /// The colour the screen is actually emitting (or the dimmest light of the selected hue
    /// when the light is off, so the menu is visible but no brighter than minimum light).
    public let reference: RGB

    public let text: RGB
    public let secondaryText: RGB
    public let panel: RGB
    public let panelBorder: RGB
    public let controlFill: RGB
    public let controlTrack: RGB
    /// Marks drawn directly on the illuminated surface (meters): darker than the light.
    public let markOnLight: RGB
    public let markOnLightStrong: RGB

    public init(reference: RGB, readableMenus: Bool = false, hue: RGB? = nil) {
        self.reference = reference
        var textColor = reference
        if readableMenus, let hue {
            // Opt-in only: lift text to at least 35% linear light of the selected hue.
            let floorColor = hue.scaledLight(0.35)
            if floorColor.relativeLuminance > reference.relativeLuminance { textColor = floorColor }
        }
        text = textColor
        secondaryText = textColor.scaledLight(0.55)
        panel = reference.scaledLight(0.035)
        panelBorder = reference.scaledLight(0.18)
        controlFill = textColor.scaledLight(0.7)
        controlTrack = reference.scaledLight(0.12)
        markOnLight = reference.scaledLight(0.10)
        markOnLightStrong = reference.scaledLight(0.025)
    }

    /// Colours that must satisfy the never-brighter invariant when `readableMenus` is off.
    public var allColors: [RGB] {
        [text, secondaryText, panel, panelBorder, controlFill, controlTrack, markOnLight, markOnLightStrong]
    }
}
