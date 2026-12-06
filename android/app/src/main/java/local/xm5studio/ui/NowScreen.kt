package local.xm5studio.ui

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import local.xm5studio.EngineStatus
import local.xm5studio.Studio
import local.xm5studio.UiState
import local.xm5studio.audio.LiveSpectrum
import local.xm5studio.audio.OutputInfo
import local.xm5studio.core.EqEngineKind
import local.xm5studio.headphones.Charging
import local.xm5studio.headphones.HeadphoneSession
import local.xm5studio.headphones.NoiseMode
import kotlin.math.roundToInt

private const val BANDS = 28

@Composable
fun NowScreen(ui: UiState, openSetup: () -> Unit) {
    val ctx = LocalContext.current
    var micGranted by remember {
        mutableStateOf(ContextCompat.checkSelfPermission(ctx, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED)
    }
    val askMic = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { micGranted = it }

    // Live spectrum only while this screen is composed (i.e. visible).
    var values by remember { mutableStateOf(FloatArray(BANDS)) }
    var peaks by remember { mutableStateOf(FloatArray(BANDS)) }
    var level by remember { mutableFloatStateOf(0f) }
    var spectrumError by remember { mutableStateOf<String?>(null) }
    DisposableEffect(micGranted) {
        val ls = LiveSpectrum(BANDS) { v, p, l -> values = v; peaks = p; level = l }
        if (micGranted && !ls.start()) spectrumError = ls.error
        onDispose { ls.stop() }
    }

    Column(
        Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 14.dp).padding(bottom = 14.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        StatusStrip(ui)
        OutputDevice(ui, pulse = (level * 1.8f).coerceIn(0f, 1f))
        NowPlayingPanel(ui, openSetup)

        Panel(Modifier.fillMaxWidth(), title = "Monitor", annotation = "POST-EQ · OUTPUT", padding = 14.dp) {
            if (micGranted && spectrumError == null) {
                SpectrumDisplay(values, peaks, Modifier.fillMaxWidth().height(120.dp))
                Row(Modifier.fillMaxWidth().padding(top = 4.dp)) {
                    listOf("32", "125", "500", "2k", "8k", "16k").forEach { Text(it, style = lcd(8.sp, Hw.TextFaint, glow = false), modifier = Modifier.weight(1f)) }
                }
            } else {
                SpectrumDisplay(FloatArray(BANDS), FloatArray(BANDS), Modifier.fillMaxWidth().height(70.dp))
                Spacer(Modifier.height(10.dp))
                Text(spectrumError?.let { "Spectrum unavailable: $it" }
                    ?: "The live spectrum uses Android's audio visualiser, which Android labels a microphone permission. It only reads the phone's output and runs only while this screen is open.",
                    fontSize = 12.sp, color = Hw.TextDim)
                Spacer(Modifier.height(10.dp))
                if (spectrumError == null) HwButton("ENABLE SPECTRUM", compact = true, on = false) { askMic.launch(Manifest.permission.RECORD_AUDIO) }
            }
        }

        Panel(Modifier.fillMaxWidth(), title = "Response", annotation = if (ui.settings.engine == EqEngineKind.HEADPHONES) "XM5 ONBOARD" else "10-BAND GRAPHIC", padding = 14.dp) {
            CurveView(ui.working, Modifier.fillMaxWidth().height(150.dp), rangeDB = 12f, dimmed = !ui.settings.eqEnabled)
        }

        Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            PresetSelect(ui, Modifier.weight(1f).fillMaxHeight())
            Panel(Modifier.weight(1f).fillMaxHeight(), title = "Equalizer", padding = 14.dp) {
                Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                    PowerButton(ui.settings.eqEnabled, 66.dp) { Studio.updateSettings { it.copy(eqEnabled = !it.eqEnabled) } }
                    Spacer(Modifier.height(8.dp))
                    Text(if (ui.settings.eqEnabled) "ON" else "BYPASS", style = lcd(15.sp, if (ui.settings.eqEnabled) Hw.Cyan else Hw.GraphiteLight, FontWeight.Bold))
                    Spacer(Modifier.height(14.dp))
                    HwButton("Auto EQ", Modifier.fillMaxWidth(), on = ui.settings.autoEq, compact = true) { Studio.updateSettings { it.copy(autoEq = !it.autoEq) } }
                    Spacer(Modifier.height(8.dp))
                    Readout("Preamp", fmtDb(ui.effectivePreamp), "dB", Modifier.fillMaxWidth(), 18.dp)
                }
            }
        }

        NoiseControl(ui)
    }
}

@Composable
private fun StatusStrip(ui: UiState) {
    val e = ui.engine
    val warn = e.level == EngineStatus.Level.WARN
    LcdGlass(Modifier.fillMaxWidth()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Led(e.level == EngineStatus.Level.OK, if (warn) Hw.Amber else Hw.LcdGreen, 8.dp)
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text(e.headline, style = lcd(12.sp, if (warn) Hw.Amber else if (e.level == EngineStatus.Level.OK) Hw.Cyan else Hw.TextDim, FontWeight.Bold), maxLines = 1)
                Text(e.detail, fontSize = 10.sp, color = Hw.TextDim, maxLines = 2, overflow = TextOverflow.Ellipsis, lineHeight = 13.sp)
            }
            Spacer(Modifier.width(8.dp))
            Column(Modifier.width(112.dp), horizontalAlignment = Alignment.End) {
                Text("PRESET", style = label(7.sp, Hw.TextFaint))
                Text(ui.working.name, style = lcd(11.sp, Hw.White, FontWeight.SemiBold, glow = false), maxLines = 1, overflow = TextOverflow.Ellipsis,
                    textAlign = androidx.compose.ui.text.style.TextAlign.End)
            }
        }
    }
}

@Composable
private fun OutputDevice(ui: UiState, pulse: Float) {
    val o = ui.output
    val bt = o.kind == OutputInfo.Kind.BLUETOOTH
    val hs = ui.headphones
    val t = rememberInfiniteTransition(label = "bt")
    val phase by t.animateFloat(0f, 1f, infiniteRepeatable(tween(1400, easing = LinearEasing), RepeatMode.Restart), label = "phase")
    Panel(Modifier.fillMaxWidth(), title = "Output device",
        annotation = when (o.kind) { OutputInfo.Kind.BLUETOOTH -> "BLUETOOTH · A2DP"; OutputInfo.Kind.WIRED -> "WIRED"; OutputInfo.Kind.USB -> "USB"; else -> "SPEAKER" },
        screws = true, padding = 14.dp) {
        HeadphoneIllustration(Modifier.fillMaxWidth().height(200.dp), pulse = if (ui.settings.eqEnabled) pulse else pulse * 0.4f,
            phase = phase, bluetooth = bt, active = ui.engine.level == EngineStatus.Level.OK)
        Spacer(Modifier.height(8.dp))
        LcdGlass(Modifier.fillMaxWidth()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(if (o.isXM5) "WH-1000XM5" else o.name.uppercase(), style = lcd(17.sp, Hw.Cyan, FontWeight.Bold), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(3.dp))
                    val ready = hs?.ready == true
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Led(ready, Hw.LcdGreen, 6.dp)
                        Spacer(Modifier.width(6.dp))
                        Text(
                            when {
                                ready -> "CONTROL LINK"
                                hs?.status == HeadphoneSession.Status.CONNECTING || hs?.status == HeadphoneSession.Status.HANDSHAKING -> "LINKING…"
                                bt -> "AUDIO CONNECTED"
                                else -> o.label.uppercase()
                            }, style = lcd(9.sp, Hw.Ice, FontWeight.Bold, glow = false))
                    }
                }
                hs?.battery?.let { BatteryGauge(it.percent, it.charging == Charging.CHARGING) }
            }
        }
        val failed = hs?.status == HeadphoneSession.Status.FAILED || (hs == null && o.looksLikeSony)
        if (failed) {
            Spacer(Modifier.height(10.dp))
            hs?.message?.let { Text(it, fontSize = 12.sp, color = Hw.Amber); Spacer(Modifier.height(8.dp)) }
            HwButton("Connect control link", compact = true, on = false) { Studio.connectHeadphones() }
        }
    }
}

@Composable
private fun NowPlayingPanel(ui: UiState, openSetup: () -> Unit) {
    val np = ui.nowPlaying
    Panel(Modifier.fillMaxWidth(), title = "Now playing", annotation = np?.appName?.uppercase(), padding = 14.dp) {
        if (!ui.permissions.notificationAccess) {
            Text("Auto EQ needs to see what's playing in Spotify or Apple Music.", fontSize = 13.sp, color = Hw.TextDim)
            Spacer(Modifier.height(10.dp))
            HwButton("Open setup", compact = true, on = false, ledColor = Hw.Amber, onClick = openSetup)
            return@Panel
        }
        LcdGlass(Modifier.fillMaxWidth()) {
            if (np == null) {
                Text("NO DISC", style = lcd(16.sp, Hw.TextDim, FontWeight.Bold))
                Text("Play something in Spotify, Apple Music or any app.", fontSize = 11.sp, color = Hw.TextDim)
                return@LcdGlass
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(58.dp).clip(RoundedCornerShape(8.dp)).background(Hw.NavyDeep).border(1.dp, Hw.Chrome.copy(alpha = 0.2f), RoundedCornerShape(8.dp)),
                    contentAlignment = Alignment.Center) {
                    val art = np.art
                    if (art != null) Image(art.asImageBitmap(), null, Modifier.size(58.dp), contentScale = ContentScale.Crop)
                    else Text("♪", style = lcd(22.sp))
                }
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text(np.title, style = lcd(14.sp, Hw.Cyan, FontWeight.Bold), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(np.artist, style = lcd(11.sp, Hw.Ice, glow = false), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(3.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Led(np.playing, Hw.LcdGreen, 5.dp)
                        Spacer(Modifier.width(5.dp))
                        Text(if (np.playing) "PLAY" else "PAUSE", style = lcd(9.sp, Hw.TextDim, FontWeight.Bold, glow = false))
                    }
                }
            }
        }
        Spacer(Modifier.height(10.dp))
        if (np != null) {
            val g = ui.genre?.takeIf { it.trackKey == np.trackKey }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                when {
                    ui.resolvingGenre -> Chip("LOOKING UP GENRE…", Hw.TextDim)
                    g != null -> Chip(g.category.displayName.uppercase())
                }
                if (ui.trackOverride) Chip("FORGET MY PICK", Hw.Amber) { Studio.forgetTrackOverride() }
            }
            ui.autoReason?.let {
                Spacer(Modifier.height(6.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Led(ui.autoChosen || ui.trackOverride, Hw.Cyan, 5.dp)
                    Spacer(Modifier.width(6.dp))
                    Text(if (ui.settings.autoEq) "AUTO EQ · $it" else it, style = lcd(10.sp, Hw.TextDim, glow = false), maxLines = 2)
                }
            }
        }
    }
}

@Composable
private fun PresetSelect(ui: UiState, modifier: Modifier) {
    val selectedIndex = ui.presets.indexOfFirst { it.id == ui.selectedId }.coerceAtLeast(0)
    var dial by remember { mutableIntStateOf(selectedIndex) }
    LaunchedEffect(selectedIndex) { dial = selectedIndex }
    Panel(modifier, title = "Preset", annotation = "JOG", padding = 14.dp) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            LcdGlass(Modifier.fillMaxWidth(), androidx.compose.foundation.layout.PaddingValues(horizontal = 8.dp, vertical = 6.dp)) {
                Text("%02d / %02d".format(dial + 1, ui.presets.size), style = lcd(9.sp, Hw.TextFaint, glow = false),
                    modifier = Modifier.align(Alignment.CenterHorizontally))
                Text(ui.presets.getOrNull(dial)?.name ?: "—", style = lcd(12.sp, if (dial == selectedIndex) Hw.Cyan else Hw.White, FontWeight.Bold),
                    maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.align(Alignment.CenterHorizontally))
            }
            Spacer(Modifier.height(12.dp))
            JogDial(ui.presets.size, dial, { dial = it }, { ui.presets.getOrNull(dial)?.let { Studio.selectPreset(it.id) } }, 120.dp)
            Spacer(Modifier.height(8.dp))
            Text("Turn · tap to load", fontSize = 10.sp, color = Hw.TextFaint)
        }
    }
}

@Composable
private fun NoiseControl(ui: UiState) {
    val hs = ui.headphones
    val n = hs?.noise
    val enabled = hs?.canControlNoise == true
    Panel(Modifier.fillMaxWidth(), title = "Noise control", annotation = if (enabled) "LIVE · APPLIES TO THE HEADPHONES" else "NOT CONNECTED", padding = 14.dp) {
        if (hs?.ready == true && (hs.noiseUnsupported || n == null)) {
            Text("These headphones don't offer noise control.", fontSize = 13.sp, color = Hw.TextDim)
            return@Panel
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(NoiseMode.NOISE_CANCELLING to "Noise cancel", NoiseMode.AMBIENT to "Ambient", NoiseMode.OFF to "Off").forEach { (m, t) ->
                NoiseTile(m, t, selected = n?.mode == m, enabled = enabled, modifier = Modifier.weight(1f)) { Studio.setNoiseMode(m) }
            }
        }
        if (n != null && n.mode == NoiseMode.AMBIENT) {
            Spacer(Modifier.height(14.dp))
            var dragging by remember { mutableStateOf(false) }
            var local by remember { mutableFloatStateOf(n.ambientLevel.toFloat()) }
            val shown = if (dragging) local else n.ambientLevel.toFloat()
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("AMBIENT LEVEL", style = label(9.sp), modifier = Modifier.weight(1f))
                SevenSegment("%02d".format(shown.roundToInt()), 18.dp)
                Text(" / 20", style = lcd(10.sp, Hw.TextFaint, glow = false))
            }
            HwSlider(shown, 1f..20f, {
                dragging = true; local = it
                Studio.setAmbientLevel(it.roundToInt(), changing = true)
            }, onDone = { dragging = false; Studio.setAmbientLevel(local.roundToInt(), changing = false) }, steps = 18)
            Row(Modifier.fillMaxWidth()) {
                Text("QUIET", style = label(8.sp, Hw.TextFaint), modifier = Modifier.weight(1f))
                Text("FULL AWARENESS", style = label(8.sp, Hw.TextFaint))
            }
            Spacer(Modifier.height(6.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Focus on voice", color = Hw.Ice, fontSize = 14.sp, modifier = Modifier.weight(1f))
                Switch(n.voiceFocus, { Studio.setVoiceFocus(it) }, colors = switchColors())
            }
        }
    }
}

@Composable
private fun NoiseTile(mode: NoiseMode, title: String, selected: Boolean, enabled: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val shape = RoundedCornerShape(12.dp)
    Column(
        modifier.height(92.dp).clip(shape)
            .drawBehind {
                drawRect(Brush.verticalGradient(if (selected) listOf(Hw.Electric.copy(alpha = 0.75f), Hw.Electric.copy(alpha = 0.42f))
                    else listOf(Color(0xD923405E), Color(0xE610243A))))
            }
            .border(1.dp, Brush.verticalGradient(listOf(Hw.Chrome.copy(alpha = if (selected) 0.7f else 0.3f), Color.Black.copy(alpha = 0.5f))), shape)
            .clickable(enabled = enabled, onClick = onClick)
            .padding(10.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
    ) {
        val c = if (!enabled) Hw.GraphiteLight else if (selected) Hw.White else Hw.Ice.copy(alpha = 0.8f)
        Canvas(Modifier.size(26.dp)) {
            val w = size.width; val h = size.height; val sw = 1.8.dp.toPx()
            when (mode) {
                NoiseMode.NOISE_CANCELLING -> {
                    listOf(0.25f to 0.35f, 0.4f to 0.6f, 0.55f to 0.8f, 0.7f to 0.5f, 0.85f to 0.3f).forEach { (x, hh) ->
                        drawLine(c, Offset(w * x - w * 0.1f, h * (0.5f - hh / 2)), Offset(w * x - w * 0.1f, h * (0.5f + hh / 2)), sw, StrokeCap.Round)
                    }
                    drawLine(c, Offset(w * 0.1f, h * 0.1f), Offset(w * 0.9f, h * 0.9f), sw, StrokeCap.Round)
                }
                NoiseMode.AMBIENT -> {
                    val ear = Path().apply {
                        moveTo(w * 0.3f, h * 0.4f); cubicTo(w * 0.3f, h * 0.05f, w * 0.8f, h * 0.05f, w * 0.78f, h * 0.42f)
                        cubicTo(w * 0.76f, h * 0.62f, w * 0.55f, h * 0.62f, w * 0.55f, h * 0.8f); cubicTo(w * 0.55f, h * 0.95f, w * 0.35f, h * 0.95f, w * 0.32f, h * 0.82f)
                    }
                    drawPath(ear, c, style = Stroke(sw, cap = StrokeCap.Round))
                    drawArc(c, 200f, 140f, false, Offset(w * 0.42f, h * 0.25f), Size(w * 0.22f, h * 0.25f), style = Stroke(sw, cap = StrokeCap.Round))
                }
                NoiseMode.OFF -> {
                    drawCircle(c, w * 0.38f, style = Stroke(sw))
                    drawLine(c, Offset(w * 0.2f, h * 0.2f), Offset(w * 0.8f, h * 0.8f), sw, StrokeCap.Round)
                }
            }
        }
        Spacer(Modifier.height(8.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Led(selected, Hw.Cyan, 5.dp)
            Spacer(Modifier.width(5.dp))
            Text(title, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = c, maxLines = 2, lineHeight = 13.sp,
                textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        }
    }
}
