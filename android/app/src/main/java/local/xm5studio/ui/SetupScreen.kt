package local.xm5studio.ui

import android.Manifest
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import local.xm5studio.Studio
import local.xm5studio.UiState
import local.xm5studio.core.AppSettings
import local.xm5studio.core.EffectScope
import local.xm5studio.core.EqEngineKind
import local.xm5studio.core.GenreCategory

@Composable
fun SetupScreen(ui: UiState) {
    val ctx = LocalContext.current
    val permLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { Studio.refreshPermissions() }
    var mappingFor by remember { mutableStateOf<GenreCategory?>(null) }
    val s = ui.settings
    fun set(f: (AppSettings) -> AppSettings) = Studio.updateSettings(f)

    Column(
        Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 14.dp).padding(bottom = 14.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Panel(Modifier.fillMaxWidth(), title = "Access") {
            Check("Now playing", "Lets auto EQ see the song in Spotify, Apple Music or any player. Only media info is read, never notifications.",
                ui.permissions.notificationAccess, "ALLOW") { ctx.startActivity(Studio.notificationAccessIntent()) }
            Check("Bluetooth", "Noise cancelling, ambient sound, battery and the XM5's onboard EQ.",
                ui.permissions.bluetooth, "ALLOW") { permLauncher.launch(arrayOf(Manifest.permission.BLUETOOTH_CONNECT)) }
            Check("Status notification", "A silent icon while the EQ runs. Android requires one to keep the EQ alive.",
                ui.permissions.notifications, "ALLOW") { permLauncher.launch(arrayOf(Manifest.permission.POST_NOTIFICATIONS)) }
        }

        Panel(Modifier.fillMaxWidth(), title = "Auto EQ") {
            Toggle("Pick a preset by genre", "Changes preset when the song changes. Choosing a preset yourself during a song remembers it for that song.",
                s.autoEq) { v -> set { it.copy(autoEq = v) } }
            Toggle("Look up genres online", "Spotify and Apple Music don't tell other apps a song's genre, so the artist and title are looked up in " +
                "Apple's public music catalogue, once per song. Nothing else leaves the phone.", s.onlineGenreLookup) { v -> set { it.copy(onlineGenreLookup = v) } }
        }

        Panel(Modifier.fillMaxWidth(), title = "EQ engine") {
            Segmented(listOf(EqEngineKind.PHONE to "Phone · 10 band", EqEngineKind.HEADPHONES to "XM5 onboard"), s.engine) { v -> set { it.copy(engine = v) } }
            Spacer(Modifier.height(8.dp))
            Text(
                if (s.engine == EqEngineKind.PHONE)
                    "Android's built-in audio effect shapes the sound before it's sent over Bluetooth. Full 10-band precision and works with " +
                        "any headphones. Battery cost is negligible because Android's audio server does the work, not this app."
                else
                    "The curve is written to the XM5's own equaliser (Clear Bass + 5 bands), so the phone does no audio work at all. " +
                        "Coarser than 10 bands, and only for the XM5.",
                fontSize = 12.sp, color = Hw.TextDim,
            )
            val hpEq = ui.headphones?.eq?.steps?.takeIf { it.size == 6 }
            if (s.engine == EqEngineKind.PHONE && hpEq != null && hpEq.any { it != 0 }) {
                Spacer(Modifier.height(10.dp))
                Text("Your XM5's own EQ is also on (Clear Bass ${"%+d".format(hpEq[0])}, bands ${hpEq.drop(1).joinToString(" ") { "%+d".format(it) }}), " +
                    "so two curves are stacked. Flatten it to hear only this app's EQ.", fontSize = 12.sp, color = Hw.Amber)
                Spacer(Modifier.height(8.dp))
                HwButton("Flatten XM5 EQ", compact = true, on = false, ledColor = Hw.Amber) { Studio.flattenHeadphoneEq() }
            }
            if (s.engine == EqEngineKind.PHONE) {
                Spacer(Modifier.height(12.dp))
                Segmented(listOf(EffectScope.GLOBAL to "All apps", EffectScope.PER_APP to "Per player"), s.scope) { v -> set { it.copy(scope = v) } }
                Spacer(Modifier.height(8.dp))
                Text(ui.engine.detail, fontSize = 12.sp, color = Hw.TextDim)
                Spacer(Modifier.height(8.dp))
                HwButton("RETRY SYSTEM-WIDE", Modifier.fillMaxWidth()) { Studio.retryGlobalEq() }
            }
        }

        Panel(Modifier.fillMaxWidth(), title = "Sound") {
            Toggle("Auto headroom", "Lowers the level by the curve's biggest boost so it can't clip.", s.autoHeadroom) { v -> set { it.copy(autoHeadroom = v) } }
            Toggle("Peak limiter", "Catches anything that would still clip.", s.limiter) { v -> set { it.copy(limiter = v) } }
        }

        Panel(Modifier.fillMaxWidth(), title = "Genre → preset", annotation = "TAP TO CHANGE", padding = 12.dp) {
            GenreCategory.entries.groupBy { it.group }.forEach { (group, cats) ->
                Text(group, color = Hw.TextFaint, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 4.dp, top = 10.dp, bottom = 2.dp))
                cats.forEach { c ->
                    val preset = ui.preset(ui.genreMapping[c.key])
                    Row(Modifier.fillMaxWidth().clickable { mappingFor = c }.padding(horizontal = 4.dp, vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(c.displayName, color = Hw.Text, fontSize = 14.sp, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(preset?.name ?: "Device preset", style = lcd(12.sp, if (preset == null) Hw.TextFaint else Hw.LcdText), maxLines = 1)
                    }
                }
            }
        }

        Text("Battery: the EQ runs inside Android's audio server, now-playing and Bluetooth are event-driven, and genre lookups " +
            "happen once per song. Nothing polls in the background.", fontSize = 11.sp, color = Hw.TextFaint, modifier = Modifier.padding(horizontal = 4.dp))
    }

    mappingFor?.let { cat ->
        AlertDialog(
            onDismissRequest = { mappingFor = null },
            containerColor = androidx.compose.ui.graphics.Color(0xFF0C2036),
            title = { Text(cat.displayName, color = Hw.Text) },
            text = {
                LazyColumn(Modifier.heightIn(max = 420.dp)) {
                    item {
                        Text("Device preset (no change)", color = Hw.TextDim, modifier = Modifier.fillMaxWidth()
                            .clickable { Studio.setGenreMapping(cat, null); mappingFor = null }.padding(vertical = 10.dp))
                    }
                    items(ui.presets, key = { it.id }) { p ->
                        val sel = ui.genreMapping[cat.key] == p.id
                        Row(Modifier.fillMaxWidth().clickable { Studio.setGenreMapping(cat, p.id); mappingFor = null }.padding(vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Led(sel, size = 6.dp); Spacer(Modifier.width(10.dp))
                            Text(p.name, color = if (sel) Hw.LcdText else Hw.Text)
                        }
                    }
                }
            },
            confirmButton = { TextButton({ mappingFor = null }) { Text("CLOSE", color = Hw.Blue) } },
        )
    }
}

@Composable
private fun Check(title: String, detail: String, ok: Boolean, action: String, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Led(ok, if (ok) Hw.Green else Hw.Amber, 8.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(title, color = Hw.Text, fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
            Text(detail, color = Hw.TextDim, fontSize = 12.sp)
        }
        Spacer(Modifier.width(10.dp))
        if (ok) Text("ON", style = lcd(12.sp, Hw.Green)) else HwButton(action, on = null, onClick = onClick)
    }
}

@Composable
private fun Toggle(title: String, detail: String, value: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().clickable { onChange(!value) }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, color = Hw.Text, fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
            Text(detail, color = Hw.TextDim, fontSize = 12.sp)
        }
        Spacer(Modifier.width(12.dp))
        Switch(value, onChange, colors = switchColors())
    }
}
