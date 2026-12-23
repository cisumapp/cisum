package aaravgupta.cisum.ui.screens.discover

import aaravgupta.cisum.data.remote.swift.toTrack
import aaravgupta.cisum.ui.components.CisumButton
import aaravgupta.cisum.ui.components.ContentUnavailable
import aaravgupta.cisum.ui.components.FormRow
import aaravgupta.cisum.ui.components.FormSection
import aaravgupta.cisum.ui.components.LoadingView
import aaravgupta.cisum.ui.components.NavigationBarView
import aaravgupta.cisum.ui.components.ProfileMenuAction
import aaravgupta.cisum.ui.components.CisumSheet
import aaravgupta.cisum.ui.components.Refreshable
import aaravgupta.cisum.ui.components.ToolbarButton
import aaravgupta.cisum.ui.components.TrackListItem
import aaravgupta.cisum.ui.components.TrackMenuRow
import aaravgupta.cisum.ui.screens.album.CatalogRoutes
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.CisumIcons
import aaravgupta.cisum.ui.theme.IOSFont
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.util.Locale

/** DiscoverView.swift: ranked chart sections for the chosen region. */
@Composable
fun DiscoverScreen(onProfile: (ProfileMenuAction) -> Unit, onOpen: (String) -> Unit, viewModel: DiscoverViewModel = hiltViewModel()) {
    val ui by viewModel.uiState.collectAsStateWithLifecycle()
    val region by viewModel.regionOverride.collectAsStateWithLifecycle()
    var picking by remember { mutableStateOf(false) }
    val c = Cisum.colors

    Refreshable(ui.isLoading && ui.sections.isNotEmpty(), viewModel::refresh) {
        NavigationBarView(title = "Discover", onProfile = onProfile, customActions = listOf("Change Region" to { picking = true })) {
            if (ui.sections.isEmpty()) {
                if (ui.isLoading) item { LoadingView("Loading Charts...") }
                ui.errorMessage?.let { message ->
                    item {
                        Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(24.dp)) {
                            ContentUnavailable("Unable to Load Discover", CisumIcons.Waveform, message, Modifier.fillMaxWidth())
                            CisumButton("Retry", viewModel::refresh)
                        }
                    }
                }
            }
            ui.sections.forEachIndexed { i, section ->
                item(key = "h-${section.id}") {
                    Column(
                        Modifier.padding(start = 16.dp, end = 16.dp, top = if (i == 0) 0.dp else 24.dp, bottom = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        Text(section.title, style = IOSFont.title3, fontWeight = FontWeight.SemiBold, color = c.textPrimary)
                        Text(section.subtitle, style = IOSFont.caption, color = c.systemSecondary)
                    }
                }
                itemsIndexed(section.items, key = { _, it -> "${section.id}-${it.id}" }) { index, item ->
                    Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            "#${index + 1}", style = IOSFont.caption, fontWeight = FontWeight.Bold, color = c.systemSecondary,
                            modifier = Modifier.padding(start = 16.dp).width(34.dp),
                        )
                        if (item.type == "song" || item.type == "video") {
                            val track = remember(item) { item.toTrack() }
                            TrackMenuRow(track, subtitle = item.subtitle, duration = "") { viewModel.play(item) }
                        } else TrackListItem(
                            item.title, item.subtitle, item.thumbnailUrl,
                            Modifier.clickable(remember { MutableInteractionSource() }, null) { onOpen(CatalogRoutes.artist(item.title, item.id)) },
                        )
                    }
                }
            }
        }
    }
    if (picking) RegionPicker(region, viewModel.deviceRegion, onDismiss = { picking = false }) { viewModel.setRegion(it); picking = false }
}

/** Charts country list. "" means follow the device region; the rest are the codes YouTube Music offers. */
@Composable
private fun RegionPicker(selection: String, resolved: String, onDismiss: () -> Unit, onSelect: (String) -> Unit) {
    fun name(code: String) = if (code == "ZZ") "Global" else Locale("", code).displayCountry
    val countries = remember { listOf("ZZ") + chartCountries.sortedBy(::name) }
    CisumSheet("Region", onDismiss, trailing = { ToolbarButton("Done", onClick = onDismiss) }) {
        FormSection {
            RegionRow("", "Automatic", name(resolved), selection, false, onSelect)
            countries.forEach { RegionRow(it, name(it), null, selection, true, onSelect) }
        }
    }
}

@Composable
private fun RegionRow(code: String, name: String, detail: String?, selection: String, separator: Boolean, onSelect: (String) -> Unit) {
    val c = Cisum.colors
    val flag = if (code.length != 2 || code == "ZZ") "🌐" else code.map { String(Character.toChars(127_397 + it.code)) }.joinToString("")
    FormRow(separator = separator, onClick = { onSelect(code) }) {
        Text("$flag $name", style = IOSFont.body, color = c.textPrimary, modifier = Modifier.weight(1f))
        if (detail != null) Text(detail, style = IOSFont.body, color = c.systemSecondary)
        if (selection == code) Icon(CisumIcons.Check, "Selected", tint = c.textLink, modifier = Modifier.size(20.dp))
    }
}

/** YouTubeChartsClient.supportedCountryCodes, less Global. */
private val chartCountries = ("AR AU AT BE BO BR CA CL CO CR CZ DK DO EC EG SV EE FI FR DE GT HN HK HU IS IN ID IE IL IT JP KE LU MY MX NL NZ NI NG NO PA PY PE PH PL PT RO RU SA RS SG ZA KR ES SE CH TW TZ TH TR UG UA AE GB US UY VN ZW").split(" ")
