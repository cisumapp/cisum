package aaravgupta.cisum.ui.theme

import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color

/** cisum's palette, 1:1 with Aesthetics/UI/Extensions/Color+Extension.swift (light / dark). */
@Immutable
data class CisumColors(
    val primary: Color,
    val bg: Color,
    val surface: Color,
    val elevatedSurface: Color,
    val accent: Color,
    val yellow: Color,
    val dark: Color,
    val primaryText: Color,
    val secondaryText: Color,
    val isDark: Boolean,
) {
    // DesignTokens.swift roles. Views name the role, never a value.
    val surfaceBackground get() = bg
    val surfaceRaised get() = surface
    val surfaceElevated get() = elevatedSurface
    val textPrimary get() = primaryText
    val textSecondary get() = secondaryText
    /** SwiftUI's own `.secondary` / `.tertiary`, where iOS uses those rather than a token. */
    val systemSecondary get() = if (isDark) Color(0x99EBEBF5) else Color(0x993C3C43)
    val systemTertiary get() = if (isDark) Color(0x4DEBEBF5) else Color(0x4D3C3C43)
    /** UIKit's `systemGray`, the same in both schemes. */
    val systemGray get() = Color(0xFF8E8E93)
    /** Captions, placeholders and hints: never body text. */
    val textTertiary get() = if (isDark) Color(0xFF8F897F) else Color(0xFF7D776D)
    /** Text and icons on `accentFill`. Dark in both modes. */
    val textOnAccent get() = Color(0xFF151515)
    val textDestructive get() = if (isDark) Color(0xFFFF7A70) else Color(0xFFB3261E)
    val textLink get() = if (isDark) Color(0xFFE6B84B) else Color(0xFF7A5C00)
    val textWarning get() = if (isDark) Color(0xFFFFB45E) else Color(0xFF9A4F00)
    val fillSubtle get() = (if (isDark) Color.White else Color.Black).copy(alpha = 0.06f)
    val fillStrong get() = (if (isDark) Color.White else Color.Black).copy(alpha = 0.12f)
    val separatorLine get() = (if (isDark) Color.White else Color.Black).copy(alpha = 0.1f)
    val accentFill get() = accent
    val onMedia get() = Color.White
    /** Share cards are pictures: the same in light and dark. */
    val cardPaper get() = Color(0xFFFDF6E3)
    val cardInk get() = Color(0xFF101014)
    val onMediaSecondary get() = Color.White.copy(alpha = 0.72f)

    // iOS's chrome tokens adapt: ink on the cream page, white in dark (white in both vanished).
    val chromeSubtle get() = (if (isDark) Color.White else Color.Black).copy(alpha = 0.1f)
    val chromeBorder get() = (if (isDark) Color.White else Color.Black).copy(alpha = 0.16f)
    val chromeStrong get() = (if (isDark) Color.White else Color.Black).copy(alpha = 0.22f)
    val trackActive get() = Color.White.copy(alpha = 0.9f)
    val trackInactive get() = Color.White.copy(alpha = 0.22f)
    val trackSecondary get() = Color.White.copy(alpha = 0.5f)
}

val LightCisum = CisumColors(
    primary = Color(0xFFFFFFFF),
    bg = Color(0xFFFDF6E3),
    surface = Color(0xFFEEE8D5),
    elevatedSurface = Color(0xFFFFF9EA),
    accent = Color(0xFFCBC2A5),
    yellow = Color(0xFFB58900),
    dark = Color(0xFF2B221B),
    primaryText = Color(0xFF151515),
    secondaryText = Color(0xFF68635B),
    isDark = false,
)

val DarkCisum = CisumColors(
    primary = Color(0xFF000000),
    bg = Color(0xFF101014),
    surface = Color(0xFF1C1C22),
    elevatedSurface = Color(0xFF272731),
    accent = Color(0xFFB8A879),
    yellow = Color(0xFFE6B84B),
    dark = Color(0xFFF2EBDC),
    primaryText = Color(0xFFF7F4EC),
    secondaryText = Color(0xFFB7B1A6),
    isDark = true,
)

val LocalCisumColors = staticCompositionLocalOf { LightCisum }
