package local.xm5studio.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import local.xm5studio.Studio
import local.xm5studio.UiState
import local.xm5studio.core.BuiltInPresets
import local.xm5studio.core.EqEngineKind
import local.xm5studio.core.EqPreset
import local.xm5studio.core.HeadphoneEqMapping

@Composable
fun EqScreen(ui: UiState) {
    val p = ui.working
    var saving by remember { mutableStateOf(false) }
    Column(
        Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 14.dp).padding(bottom = 14.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            LcdGlass(Modifier.weight(1f), PaddingValues(horizontal = 12.dp, vertical = 8.dp)) {
                Text(if (p.isBuiltIn) "FACTORY" else "USER", style = label(7.sp, Hw.TextFaint))
                Text(p.name, style = lcd(14.sp, Hw.Cyan, FontWeight.Bold), maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            HwButton("Save as…", compact = true, on = null) { saving = true }
            HwButton("Reset", compact = true) { Studio.resetCurve() }
        }

        Panel(Modifier.fillMaxWidth(), title = "Frequency response", annotation = "ANALYTIC · PREAMP ${fmtDb(ui.effectivePreamp)} dB", padding = 12.dp) {
            CurveView(p, Modifier.fillMaxWidth().height(170.dp), rangeDB = 15f, nodes = true, dimmed = !ui.settings.eqEnabled)
        }

        Panel(Modifier.fillMaxWidth(), title = "10-band graphic", annotation = "Q 1.41 · ±12 dB · 2×TAP = 0", padding = 10.dp) {
            if (p.isBuiltIn) {
                Text("Factory preset: moving a fader starts an editable Custom copy.", fontSize = 11.sp, color = Hw.TextFaint,
                    modifier = Modifier.padding(start = 4.dp, bottom = 8.dp))
            }
            Row(Modifier.fillMaxWidth().height(290.dp)) {
                EqPreset.BAND_LABELS.forEachIndexed { i, lbl ->
                    Fader(
                        p.graphicGains[i].toFloat(), EqPreset.GAIN_MIN.toFloat(), EqPreset.GAIN_MAX.toFloat(),
                        onChange = { v -> Studio.edit { it.copy(graphicGains = it.graphicGains.toMutableList().also { g -> g[i] = v.toDouble() }) } },
                        modifier = Modifier.weight(1f), label = lbl, enabled = ui.settings.eqEnabled,
                    )
                }
            }
        }

        Panel(Modifier.fillMaxWidth(), title = "Master", screws = true, padding = 14.dp) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
                RotaryKnob(p.clearBassDB, EqPreset.CLEAR_BASS_MIN, EqPreset.CLEAR_BASS_MAX, { v -> Studio.edit { it.copy(clearBassDB = v) } }, "Clear Bass")
                RotaryKnob(p.preampDB, EqPreset.PREAMP_MIN, EqPreset.PREAMP_MAX, { v -> Studio.edit { it.copy(preampDB = v) } }, "Preamp")
            }
            Spacer(Modifier.height(14.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                HwButton("Auto headroom", Modifier.weight(1f), on = ui.settings.autoHeadroom, compact = true) { Studio.updateSettings { it.copy(autoHeadroom = !it.autoHeadroom) } }
                HwButton("Limiter −1 dB", Modifier.weight(1f), on = ui.settings.limiter, compact = true) { Studio.updateSettings { it.copy(limiter = !it.limiter) } }
            }
            Spacer(Modifier.height(10.dp))
            Readout("Applied preamp", fmtDb(ui.effectivePreamp), "dB", Modifier.fillMaxWidth())
        }

        if (ui.settings.engine == EqEngineKind.HEADPHONES) HeadphoneEqPreview(ui)
    }
    if (saving) SaveDialog(onDismiss = { saving = false }) { Studio.saveAs(it); saving = false }
}

@Composable
private fun HeadphoneEqPreview(ui: UiState) {
    val steps = HeadphoneEqMapping.steps(ui.working)
    val actual = ui.headphones?.eq?.steps?.takeIf { it.size == 6 }
    Panel(Modifier.fillMaxWidth(), title = "On the XM5", annotation = "CLEAR BASS + 5 BAND · 1 dB STEPS", padding = 14.dp) {
        Row(Modifier.fillMaxWidth().height(110.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            HeadphoneEqMapping.LABELS.forEachIndexed { i, lbl ->
                val v = (actual ?: steps)[i]
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("%+d".format(v), style = lcd(11.sp, Hw.Cyan, FontWeight.SemiBold))
                    Spacer(Modifier.height(4.dp))
                    Box(Modifier.weight(1f).width(14.dp).drawBehind {
                        val seg = 20; val sh = size.height / seg
                        for (s in 0 until seg) {
                            val sv = 10 - s - 0.5f
                            val lit = (v > 0 && sv in 0f..v.toFloat()) || (v < 0 && sv in v.toFloat()..0f)
                            drawRoundRect(if (lit) Hw.Electric else Hw.Graphite.copy(alpha = 0.6f), Offset(0f, s * sh + 1), Size(size.width, sh - 2), CornerRadius(1f))
                        }
                    })
                    Spacer(Modifier.height(4.dp))
                    Text(if (i == 0) "CB" else lbl, style = label(8.sp))
                }
            }
        }
        Spacer(Modifier.height(8.dp))
        Text(
            if (actual == null) "Connect the XM5 to apply. Your 10-band curve is approximated by the headphones' own EQ."
            else "Running on the headphones' onboard EQ: your 10-band curve, approximated in 1 dB steps.",
            fontSize = 11.sp, color = Hw.TextDim,
        )
    }
}

@Composable
fun SaveDialog(onDismiss: () -> Unit, onSave: (String) -> Unit) {
    var name by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = Color(0xFF0C2036),
        title = { Text("Save preset as", color = Hw.White) },
        text = { OutlinedTextField(name, { name = it }, singleLine = true, placeholder = { Text("Name") }) },
        confirmButton = { TextButton({ onSave(name) }) { Text("SAVE", color = Hw.Cyan) } },
        dismissButton = { TextButton(onDismiss) { Text("CANCEL", color = Hw.TextDim) } },
    )
}

@Composable
fun PresetsScreen(ui: UiState, onPicked: () -> Unit) {
    var deleting by remember { mutableStateOf<EqPreset?>(null) }
    val mine = ui.presets.filter { !it.isBuiltIn }
    val factory = ui.presets.filter { it.isBuiltIn }
    LazyColumn(contentPadding = PaddingValues(start = 14.dp, end = 14.dp, bottom = 14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        item { Header("Yours", "LONG-PRESS TO DELETE") }
        items(mine, key = { it.id }) { p -> PresetRow(p, p.id == ui.selectedId, onLong = { if (p.id != BuiltInPresets.CUSTOM) deleting = p }) { Studio.selectPreset(p.id); onPicked() } }
        item { Spacer(Modifier.height(6.dp)); Header("Factory", "${factory.size} PRESETS") }
        items(factory, key = { it.id }) { p -> PresetRow(p, p.id == ui.selectedId) { Studio.selectPreset(p.id); onPicked() } }
    }
    deleting?.let { p ->
        AlertDialog(
            onDismissRequest = { deleting = null },
            containerColor = Color(0xFF0C2036),
            title = { Text("Delete “${p.name}”?", color = Hw.White) },
            confirmButton = { TextButton({ Studio.deletePreset(p.id); deleting = null }) { Text("DELETE", color = Hw.Red) } },
            dismissButton = { TextButton({ deleting = null }) { Text("CANCEL", color = Hw.TextDim) } },
        )
    }
}

@Composable
private fun Header(title: String, note: String) {
    Row(Modifier.fillMaxWidth().padding(top = 4.dp, bottom = 2.dp, start = 2.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.width(3.dp).height(11.dp).drawBehind { drawRoundRect(Hw.Electric, cornerRadius = CornerRadius(2f)) })
        Spacer(Modifier.width(8.dp))
        Text(title.uppercase(), style = label(10.sp, Hw.Ice.copy(alpha = 0.85f)), modifier = Modifier.weight(1f))
        Text(note, style = lcd(9.sp, Hw.TextFaint, glow = false))
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun PresetRow(p: EqPreset, selected: Boolean, onLong: (() -> Unit)? = null, onClick: () -> Unit) {
    val shape = RoundedCornerShape(14.dp)
    Row(
        Modifier.fillMaxWidth().clip(shape)
            .drawBehind {
                val cr = CornerRadius(14.dp.toPx())
                drawRoundRect(if (selected) Hw.Electric.copy(alpha = 0.22f) else Hw.PanelBottom, cornerRadius = cr)
                drawRoundRect(if (selected) Hw.Cyan.copy(alpha = 0.5f) else Hw.Chrome.copy(alpha = 0.12f), cornerRadius = cr, style = androidx.compose.ui.graphics.drawscope.Stroke(1.dp.toPx()))
            }
            .combinedClickable(onClick = onClick, onLongClick = onLong)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Led(selected, Hw.Cyan, 7.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(p.name, color = if (selected) Hw.Cyan else Hw.White, fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
            if (p.notes.isNotBlank()) Text(p.notes, color = Hw.TextDim, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Spacer(Modifier.width(10.dp))
        LcdGlass(Modifier.width(84.dp).height(38.dp), PaddingValues(4.dp)) {
            CurveView(p, Modifier.fillMaxWidth().fillMaxHeight(), grid = false, labels = false, color = if (selected) Hw.Cyan else Hw.Electric, rangeDB = 12f)
        }
    }
}
