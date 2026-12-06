package local.xm5studio.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import local.xm5studio.core.EqPreset
import local.xm5studio.core.Response
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/** The Mac app's palette (Theme.swift), 1:1. */
object Hw {
    val Ice = Color(0xFFB9E7FF)
    val Electric = Color(0xFF369CFF)
    val Navy = Color(0xFF07182C)
    val Chrome = Color(0xFFDCE6ED)
    val White = Color(0xFFF5FAFF)
    val Cyan = Color(0xFF51E5FF)
    val Violet = Color(0xFFA68AFF)
    val LcdGreen = Color(0xFF8CFFB4)
    val Graphite = Color(0xFF253747)
    val GraphiteLight = Color(0xFF4A6175)
    val NavyDeep = Color(0xFF041020)
    val LcdGlass = Color(0xFF03111F)
    val PanelTop = Color(0x9E173350)
    val PanelBottom = Color(0xB30A1D33)
    val Amber = Color(0xFFFFC266)
    val Red = Color(0xFFFF7A8A)

    val Text = White
    val TextDim = Ice.copy(alpha = 0.66f)
    val TextFaint = Chrome.copy(alpha = 0.38f)

    // Legacy names used by the screens.
    val Blue = Electric
    val LcdText = Cyan
    val LcdDim = Ice.copy(alpha = 0.45f)
    val Green = LcdGreen
    val Bg = Navy
    val Edge = Chrome.copy(alpha = 0.18f)

    val ChromeStroke = Brush.linearGradient(listOf(Chrome.copy(alpha = 0.55f), Chrome.copy(alpha = 0.10f), Graphite.copy(alpha = 0.6f), Chrome.copy(alpha = 0.25f)))
    val ChromeFace = Brush.verticalGradient(listOf(Color(0xFFF2F7FA), Color(0xFFBFCCD6), Color(0xFFE4ECF1), Color(0xFF8D9DAA)))
}

val Mono = FontFamily.Monospace

fun lcd(size: TextUnit, color: Color = Hw.Cyan, weight: FontWeight = FontWeight.Medium, glow: Boolean = true) = TextStyle(
    fontFamily = Mono, fontSize = size, color = color, fontWeight = weight, letterSpacing = 0.4.sp,
    shadow = if (glow) Shadow(color.copy(alpha = 0.6f), blurRadius = 10f) else null,
)

/** Small tracked instrument label, "DIGITAL SOUND PROCESSOR" style. */
fun label(size: TextUnit = 10.sp, color: Color = Hw.TextDim) =
    TextStyle(fontSize = size, letterSpacing = (size.value * 0.18f).sp, fontWeight = FontWeight.SemiBold, color = color)

val Caption = label()

@Composable
fun XM5Theme(content: @Composable () -> Unit) = MaterialTheme(
    colorScheme = darkColorScheme(
        primary = Hw.Electric, onPrimary = Hw.White, background = Hw.Navy, surface = Hw.NavyDeep,
        onSurface = Hw.White, onBackground = Hw.White, surfaceVariant = Color(0xFF10243A), secondary = Hw.Cyan,
    ),
    content = content,
)

// ------------------------------------------------------------------ Backgrounds & panels

/** Navy with two soft radial glows and a faint instrument grid (StudioBackground). */
fun Modifier.studioBackground() = this.drawBehind {
    drawRect(Hw.Navy)
    drawRect(Brush.radialGradient(listOf(Color(0x8C123A63), Color.Transparent), center = Offset(size.width * 0.75f, 0f), radius = size.maxDimension * 0.75f))
    drawRect(Brush.radialGradient(listOf(Color(0x400B4E7A), Color.Transparent), center = Offset(0f, size.height), radius = size.maxDimension * 0.6f))
    val step = 28.dp.toPx()
    val c = Hw.Ice.copy(alpha = 0.03f)
    var x = 0f; while (x < size.width) { drawLine(c, Offset(x, 0f), Offset(x, size.height), 1f); x += step }
    var y = 0f; while (y < size.height) { drawLine(c, Offset(0f, y), Offset(size.width, y), 1f); y += step }
}

private fun DrawScope.screw(c: Offset) {
    val r = 3.dp.toPx()
    drawCircle(Hw.ChromeFace, r, c, alpha = 0.55f)
    rotate(35f, c) { drawLine(Hw.Graphite, Offset(c.x - r * 0.7f, c.y), Offset(c.x + r * 0.7f, c.y), 1.2f) }
}

/** Translucent acrylic panel with chrome bezel, sheen, optional corner screws and a titled header. */
@Composable
fun Panel(
    modifier: Modifier = Modifier,
    title: String? = null,
    annotation: String? = null,
    screws: Boolean = false,
    padding: Dp = 16.dp,
    content: @Composable ColumnScope.() -> Unit,
) {
    val shape = RoundedCornerShape(18.dp)
    Column(
        modifier
            .drawBehind {
                val cr = CornerRadius(18.dp.toPx())
                drawRoundRect(Color.Black.copy(alpha = 0.25f), topLeft = Offset(0f, 6.dp.toPx()), cornerRadius = cr)
                drawRoundRect(Brush.verticalGradient(listOf(Hw.PanelTop, Hw.PanelBottom)), cornerRadius = cr)
                drawRoundRect(Brush.linearGradient(listOf(Color.White.copy(alpha = 0.06f), Color.Transparent),
                    start = Offset.Zero, end = Offset(size.width * 0.55f, size.height * 0.45f)), cornerRadius = cr)
                if (screws) {
                    val d = 10.dp.toPx()
                    listOf(Offset(d, d), Offset(size.width - d, d), Offset(d, size.height - d), Offset(size.width - d, size.height - d)).forEach { screw(it) }
                }
            }
            .border(1.dp, Hw.ChromeStroke, shape)
            .padding(padding),
    ) {
        if (title != null || annotation != null) {
            Row(Modifier.fillMaxWidth().padding(bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                if (title != null) {
                    Box(Modifier.size(3.dp, 11.dp).drawBehind {
                        drawRoundRect(Hw.Electric.copy(alpha = 0.4f), topLeft = Offset(-2f, -2f), size = Size(size.width + 4f, size.height + 4f), cornerRadius = CornerRadius(4f))
                        drawRoundRect(Hw.Electric, cornerRadius = CornerRadius(2f))
                    })
                    Spacer(Modifier.width(8.dp))
                    Text(title.uppercase(), style = label(10.sp, Hw.Ice.copy(alpha = 0.85f)), maxLines = 1)
                }
                Spacer(Modifier.weight(1f).width(8.dp))
                if (annotation != null) Text(annotation, style = lcd(9.sp, Hw.TextFaint, glow = false), maxLines = 1)
            }
        }
        content()
    }
}

/** Recessed blue-backlit LCD glass with scan lines. */
@Composable
fun LcdGlass(modifier: Modifier = Modifier, padding: PaddingValues = PaddingValues(horizontal = 12.dp, vertical = 9.dp), content: @Composable ColumnScope.() -> Unit) {
    val shape = RoundedCornerShape(9.dp)
    Column(
        modifier
            .clip(shape)
            .drawBehind {
                drawRect(Hw.LcdGlass)
                drawRect(Brush.radialGradient(listOf(Hw.Electric.copy(alpha = 0.16f), Color.Transparent), radius = 220.dp.toPx()))
                var y = 0f
                while (y < size.height) { drawRect(Color.Black.copy(alpha = 0.09f), Offset(0f, y), Size(size.width, 1f)); y += 3f }
            }
            .border(1.dp, Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.8f), Hw.Chrome.copy(alpha = 0.22f))), shape)
            .padding(padding),
        content = content,
    )
}

// Kept for older call sites.
@Composable fun MetalCard(modifier: Modifier = Modifier, padding: Dp = 16.dp, content: @Composable ColumnScope.() -> Unit) =
    Panel(modifier, padding = padding, content = content)

@Composable fun LcdPanel(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) =
    LcdGlass(modifier, PaddingValues(14.dp), content)

// ------------------------------------------------------------------ LED, buttons

@Composable
fun Led(on: Boolean, color: Color = Hw.Electric, size: Dp = 7.dp) {
    Box(Modifier.size(size).drawBehind {
        val r = this.size.minDimension / 2
        if (on) {
            drawCircle(color.copy(alpha = 0.35f), r * 2.2f)
            drawCircle(Brush.radialGradient(listOf(Hw.White, color, color.copy(alpha = 0.7f)), center = Offset(r * 0.7f, r * 0.7f), radius = r * 2))
        } else drawCircle(Hw.Graphite)
        drawCircle(Color.Black.copy(alpha = 0.5f), r, style = Stroke(1f))
    })
}

/** Industrial push button (HardwareButtonStyle). Lit = latched on. */
@Composable
fun HwButton(
    label: String,
    modifier: Modifier = Modifier,
    on: Boolean? = null,
    ledColor: Color = Hw.Cyan,
    enabled: Boolean = true,
    compact: Boolean = false,
    onClick: () -> Unit,
) {
    val lit = on == true
    val src = remember { MutableInteractionSource() }
    val pressed by src.collectIsPressedAsState()
    val shape = RoundedCornerShape(if (compact) 9.dp else 11.dp)
    Row(
        modifier
            .scale(if (pressed) 0.97f else 1f)
            .drawBehind {
                val cr = CornerRadius((if (compact) 9 else 11).dp.toPx())
                if (lit) drawRoundRect(Hw.Electric.copy(alpha = 0.28f), topLeft = Offset(-4f, -2f), size = Size(size.width + 8f, size.height + 8f), cornerRadius = cr)
                drawRoundRect(Brush.verticalGradient(if (lit) listOf(Hw.Electric.copy(alpha = 0.55f), Hw.Electric.copy(alpha = 0.28f))
                    else listOf(Color(0xD923405E), Color(0xE610243A))), cornerRadius = cr)
                if (pressed) drawRoundRect(Color.Black.copy(alpha = 0.25f), cornerRadius = cr)
            }
            .border(1.dp, Brush.verticalGradient(listOf(Hw.Chrome.copy(alpha = if (lit) 0.7f else 0.38f), Color.Black.copy(alpha = 0.5f))), shape)
            .clip(shape)
            .clickable(src, indication = null, enabled = enabled, onClick = onClick)
            .padding(horizontal = if (compact) 11.dp else 14.dp, vertical = if (compact) 7.dp else 11.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
    ) {
        if (on != null) { Led(on, ledColor, 6.dp); Spacer(Modifier.width(7.dp)) }
        Text(label, fontSize = if (compact) 12.sp else 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1,
            color = if (!enabled) Hw.TextFaint else if (lit) Hw.White else Hw.Ice.copy(alpha = 0.85f))
    }
}

/** Row of latching hardware buttons. */
@Composable
fun <T> Segmented(options: List<Pair<T, String>>, selected: T?, enabled: Boolean = true, onSelect: (T) -> Unit) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        options.forEach { (v, t) -> HwButton(t, Modifier.weight(1f), on = v == selected, enabled = enabled, compact = true) { onSelect(v) } }
    }
}

/** Large chrome power button with an LED ring: the master EQ switch. */
@Composable
fun PowerButton(on: Boolean, size: Dp = 62.dp, onClick: () -> Unit) {
    val haptic = LocalHapticFeedback.current
    Canvas(Modifier.size(size).clip(RoundedCornerShape(50)).clickable { haptic.performHapticFeedback(HapticFeedbackType.LongPress); onClick() }) {
        val r = this.size.minDimension / 2
        val c = center
        if (on) drawCircle(Hw.Cyan.copy(alpha = 0.25f), r)
        drawCircle(if (on) Hw.Cyan else Hw.Graphite, r - 2.dp.toPx(), style = Stroke(2.5.dp.toPx()))
        drawCircle(Color.Black.copy(alpha = 0.5f), r - 6.dp.toPx(), c + Offset(0f, 3f))
        drawCircle(Hw.ChromeFace, r - 7.dp.toPx())
        drawCircle(Brush.radialGradient(listOf(Color.White.copy(alpha = 0.5f), Color.Transparent), center = Offset(c.x * 0.8f, c.y * 0.6f), radius = r * 0.8f), r - 7.dp.toPx())
        // power glyph
        val gr = r * 0.32f
        val col = if (on) Hw.Electric else Hw.GraphiteLight
        drawArc(col, -60f, 300f, false, topLeft = c - Offset(gr, gr), size = Size(gr * 2, gr * 2), style = Stroke(r * 0.09f, cap = StrokeCap.Round))
        drawLine(col, c - Offset(0f, gr * 1.15f), c - Offset(0f, gr * 0.15f), r * 0.09f, StrokeCap.Round)
    }
}

// ------------------------------------------------------------------ Seven-segment digits

private val SegMap = mapOf(
    '0' to 0b1111110, '1' to 0b0110000, '2' to 0b1101101, '3' to 0b1111001, '4' to 0b0110011,
    '5' to 0b1011011, '6' to 0b1011111, '7' to 0b1110000, '8' to 0b1111111, '9' to 0b1111011,
    '-' to 0b0000001, ' ' to 0, 'A' to 0b1110111, 'b' to 0b0011111, 'C' to 0b1001110, 'd' to 0b0111101,
    'E' to 0b1001111, 'F' to 0b1000111, 'H' to 0b0110111, 'L' to 0b0001110, 'P' to 0b1100111,
    'r' to 0b0000101, 'o' to 0b0011101, 'n' to 0b0010101, 'U' to 0b0111110, 't' to 0b0001111,
)

/** Slanted seven-segment LCD digits with unlit ghost segments, MiniDisc-deck style. */
@Composable
fun SevenSegment(text: String, height: Dp = 26.dp, color: Color = Hw.Cyan, ghost: Boolean = true) {
    val cells = remember(text) {
        val out = mutableListOf<Pair<Char, Boolean>>()
        for (ch in text) {
            if (ch == '+') continue
            if (ch == '.' || ch == ':') { if (out.isNotEmpty()) out[out.lastIndex] = out.last().first to true else out += ' ' to true }
            else out += ch to false
        }
        out
    }
    val w = height * 0.56f; val gap = height * 0.16f
    Canvas(Modifier.width((w + gap) * cells.size).height(height)) {
        val h = size.height; val cw = w.toPx(); val g = gap.toPx()
        val t = max(2f, h * 0.11f); val skew = h * 0.1f
        cells.forEachIndexed { i, (ch, dot) ->
            val ox = i * (cw + g)
            fun pt(x: Float, y: Float) = Offset(ox + x + skew * (1 - y / h), y)
            fun hseg(y: Float) = Path().apply {
                moveTo(pt(t * 0.6f, y)); lineTo(pt(t * 1.1f, y - t / 2)); lineTo(pt(cw - t * 1.1f, y - t / 2))
                lineTo(pt(cw - t * 0.6f, y)); lineTo(pt(cw - t * 1.1f, y + t / 2)); lineTo(pt(t * 1.1f, y + t / 2)); close()
            }
            fun vseg(x: Float, y0: Float, y1: Float) = Path().apply {
                moveTo(pt(x, y0 + t * 0.6f)); lineTo(pt(x + t / 2, y0 + t * 1.1f)); lineTo(pt(x + t / 2, y1 - t * 1.1f))
                lineTo(pt(x, y1 - t * 0.6f)); lineTo(pt(x - t / 2, y1 - t * 1.1f)); lineTo(pt(x - t / 2, y0 + t * 1.1f)); close()
            }
            val mid = h / 2
            val segs = listOf(hseg(t / 2), vseg(cw - t / 2, t / 2, mid), vseg(cw - t / 2, mid, h - t / 2),
                hseg(h - t / 2), vseg(t / 2, mid, h - t / 2), vseg(t / 2, t / 2, mid), hseg(mid))
            val bits = SegMap[ch] ?: 0
            segs.forEachIndexed { s, p ->
                val lit = bits and (1 shl (6 - s)) != 0
                if (lit) { drawPath(p, color.copy(alpha = 0.35f), style = Stroke(t * 0.9f)); drawPath(p, color) }
                else if (ghost) drawPath(p, color.copy(alpha = 0.07f))
            }
            if (dot) { val r = h * 0.12f; drawCircle(color.copy(alpha = 0.35f), r * 1.6f, Offset(ox + cw + g * 0.45f, h - r)); drawCircle(color, r, Offset(ox + cw + g * 0.45f, h - r)) }
        }
    }
}

private fun Path.moveTo(o: Offset) = moveTo(o.x, o.y)
private fun Path.lineTo(o: Offset) = lineTo(o.x, o.y)

/** An LCD readout tile: label, seven-segment value and unit. */
@Composable
fun Readout(label: String, digits: String, unit: String, modifier: Modifier = Modifier, height: Dp = 22.dp, color: Color = Hw.Cyan) {
    LcdGlass(modifier, PaddingValues(horizontal = 10.dp, vertical = 8.dp)) {
        Text(label.uppercase(), style = label(8.sp, Hw.TextFaint), maxLines = 1)
        Spacer(Modifier.height(6.dp))
        Row(verticalAlignment = Alignment.Bottom) {
            SevenSegment(digits, height, color)
            Spacer(Modifier.width(5.dp))
            Text(unit, style = lcd(9.sp, Hw.TextDim, glow = false))
        }
    }
}

fun fmtDb(v: Double): String {
    val r = (v * 10).roundToInt() / 10.0
    return when { r > 0 -> "+%.1f".format(r); r < 0 -> "-%.1f".format(abs(r)); else -> "0.0" }
}

// ------------------------------------------------------------------ Response curve

private fun xOf(f: Double, w: Float) = ((log10(f) - log10(20.0)) / (log10(20000.0) - log10(20.0))).toFloat() * w
private val CurveFreqs = Response.logFrequencies(200)
private val GridFreqs = listOf(20.0 to "20", 50.0 to "50", 100.0 to "100", 200.0 to "200", 500.0 to "500",
    1000.0 to "1k", 2000.0 to "2k", 5000.0 to "5k", 10000.0 to "10k", 20000.0 to "20k")

/** Analytic response: white trace with cyan glow, grid, dB/Hz labels and optional band nodes (ResponseCurveView). */
@Composable
fun CurveView(
    preset: EqPreset,
    modifier: Modifier = Modifier,
    grid: Boolean = true,
    color: Color = Hw.Cyan,
    rangeDB: Float = 15f,
    dimmed: Boolean = false,
    nodes: Boolean = false,
    labels: Boolean = grid,
) {
    val curve = remember(preset.graphicGains, preset.clearBassDB) { Response.curve(preset, CurveFreqs) }
    val textPaint = remember {
        android.graphics.Paint().apply { isAntiAlias = true; typeface = android.graphics.Typeface.MONOSPACE; this.color = 0x61DCE6ED }
    }
    Canvas(modifier) {
        val w = size.width
        val labelH = if (labels) 14.dp.toPx() else 0f
        val h = size.height - labelH
        val pad = if (labels) 8.dp.toPx() else 2.dp.toPx()
        fun y(db: Double) = (h / 2 - db.toFloat() / rangeDB * (h / 2 - pad))
        textPaint.textSize = 8.sp.toPx()
        if (grid) {
            GridFreqs.forEach { (f, _) -> drawLine(Hw.Ice.copy(alpha = if (f == 1000.0) 0.10f else 0.06f), Offset(xOf(f, w), 0f), Offset(xOf(f, w), h), 1f) }
            var db = -rangeDB.toDouble()
            val step = if (rangeDB >= 12) 6.0 else 3.0
            while (db <= rangeDB + 0.01) {
                val yy = y(db)
                drawLine(Hw.Ice.copy(alpha = if (db == 0.0) 0.2f else 0.06f), Offset(0f, yy), Offset(w, yy), if (db == 0.0) 1.4f else 1f,
                    pathEffect = if (db == 0.0) null else PathEffect.dashPathEffect(floatArrayOf(4f, 8f)))
                if (labels && db != -rangeDB.toDouble()) drawContext.canvas.nativeCanvas.drawText(
                    if (db > 0) "+${db.toInt()}" else "${db.toInt()}", 2.dp.toPx(), yy - 3.dp.toPx(), textPaint)
                db += step
            }
            if (labels) GridFreqs.forEach { (f, t) ->
                val tw = textPaint.measureText(t)
                drawContext.canvas.nativeCanvas.drawText(t, (xOf(f, w) - tw / 2).coerceIn(0f, w - tw), size.height - 2.dp.toPx(), textPaint)
            }
        }
        val path = Path()
        curve.forEachIndexed { i, db ->
            val x = i.toFloat() / (curve.size - 1) * w
            val yy = y(db.coerceIn(-rangeDB.toDouble(), rangeDB.toDouble()))
            if (i == 0) path.moveTo(x, yy) else path.lineTo(x, yy)
        }
        val tint = if (dimmed) Hw.GraphiteLight else color
        val fill = Path().apply { addPath(path); lineTo(w, y(0.0)); lineTo(0f, y(0.0)); close() }
        drawPath(fill, Brush.verticalGradient(listOf(tint.copy(alpha = 0.24f), tint.copy(alpha = 0.02f)), endY = h))
        drawPath(path, tint.copy(alpha = 0.18f), style = Stroke(10.dp.toPx(), cap = StrokeCap.Round))
        drawPath(path, tint.copy(alpha = 0.45f), style = Stroke(4.dp.toPx(), cap = StrokeCap.Round))
        drawPath(path, if (dimmed) Hw.GraphiteLight else if (grid) Hw.White else tint, style = Stroke(if (grid) 1.8.dp.toPx() else 1.5.dp.toPx(), cap = StrokeCap.Round))
        if (nodes) EqPreset.FREQUENCIES.forEachIndexed { i, f ->
            val c = Offset(xOf(f, w), y(preset.graphicGains[i].coerceIn(-rangeDB.toDouble(), rangeDB.toDouble())))
            drawCircle(Hw.Electric.copy(alpha = 0.55f), 7.dp.toPx(), c)
            drawCircle(Hw.White, 7.dp.toPx(), c, style = Stroke(1.dp.toPx()))
        }
    }
}

// ------------------------------------------------------------------ Fader

/** Studio fader: chrome cap with grip lines, LED ladder, centre-detent fill. Relative drag; double-tap = 0. */
@Composable
fun Fader(
    value: Float, min: Float, max: Float, onChange: (Float) -> Unit,
    modifier: Modifier = Modifier, label: String, snap: Float = 0.5f, enabled: Boolean = true,
) {
    val current by rememberUpdatedState(value)
    val change by rememberUpdatedState(onChange)
    var active by remember { mutableStateOf(false) }
    val haptic = LocalHapticFeedback.current
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.clip(RoundedCornerShape(5.dp)).background(Color.Black.copy(alpha = 0.35f))
            .border(1.dp, Hw.Chrome.copy(alpha = 0.12f), RoundedCornerShape(5.dp)).padding(horizontal = 4.dp, vertical = 2.dp)) {
            Text(fmtDb(value.toDouble()), style = lcd(9.sp, if (value == 0f) Hw.TextDim else Hw.Cyan, FontWeight.SemiBold), maxLines = 1)
        }
        Spacer(Modifier.height(8.dp))
        Canvas(
            Modifier.width(34.dp).weight(1f)
                .pointerInput(enabled, min, max) {
                    if (!enabled) return@pointerInput
                    var acc = 0f
                    detectVerticalDragGestures(
                        onDragStart = { acc = current; active = true },
                        onDragEnd = { active = false },
                        onDragCancel = { active = false },
                        onVerticalDrag = { c, dy ->
                            c.consume()
                            acc = (acc - dy / (size.height - 26.dp.toPx()) * (max - min)).coerceIn(min, max)
                            val snapped = (acc / snap).roundToInt() * snap
                            if (snapped != current) {
                                if (snapped == 0f) haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                change(snapped)
                            }
                        },
                    )
                }
                .pointerInput(enabled) { if (enabled) detectTapGestures(onDoubleTap = { change(0f) }) },
        ) {
            val capH = 24.dp.toPx(); val capW = 30.dp.toPx()
            val travel = size.height - capH
            val cx = size.width / 2
            fun yOf(v: Float) = capH / 2 + travel * (1 - (v - min) / (max - min))
            // LED ladder
            val count = 25
            for (i in 0 until count) {
                val yy = capH / 2 + travel * i / (count - 1)
                val v = max - (max - min) * i / (count - 1)
                val lit = (value >= 0 && v <= value && v >= 0) || (value < 0 && v >= value && v <= 0)
                val col = if (lit) Hw.Electric else Hw.Graphite.copy(alpha = 0.9f)
                drawRoundRect(col, Offset(cx - 16.dp.toPx(), yy - 1.dp.toPx()), Size(4.dp.toPx(), 2.dp.toPx()), CornerRadius(1f))
                drawRoundRect(col, Offset(cx + 12.dp.toPx(), yy - 1.dp.toPx()), Size(4.dp.toPx(), 2.dp.toPx()), CornerRadius(1f))
            }
            // slot
            drawRoundRect(Color.Black.copy(alpha = 0.55f), Offset(cx - 3.dp.toPx(), capH / 2), Size(6.dp.toPx(), travel), CornerRadius(3.dp.toPx()))
            drawRoundRect(Hw.Chrome.copy(alpha = 0.15f), Offset(cx - 3.dp.toPx(), capH / 2), Size(6.dp.toPx(), travel), CornerRadius(3.dp.toPx()), style = Stroke(1f))
            // fill from 0 dB
            val y0 = yOf(0f); val yv = yOf(value)
            if (value != 0f) {
                val top = min(y0, yv); val bot = max(y0, yv)
                drawRoundRect(Hw.Electric.copy(alpha = 0.35f), Offset(cx - 4.dp.toPx(), top), Size(8.dp.toPx(), bot - top), CornerRadius(4f))
                drawRoundRect(Brush.verticalGradient(listOf(Hw.Cyan, Hw.Electric), top, bot), Offset(cx - 2.dp.toPx(), top), Size(4.dp.toPx(), bot - top), CornerRadius(2f))
            }
            // cap
            val s = if (active) 1.06f else 1f
            val cw = capW * s; val ch = capH * s
            val tl = Offset(cx - cw / 2, yv - ch / 2)
            drawRoundRect(Color.Black.copy(alpha = 0.55f), tl + Offset(0f, 2.dp.toPx()), Size(cw, ch), CornerRadius(5.dp.toPx()))
            drawRoundRect(Brush.verticalGradient(listOf(Color(0xFFF2F7FA), Color(0xFFBFCCD6), Color(0xFFE4ECF1), Color(0xFF8D9DAA)), tl.y, tl.y + ch),
                tl, Size(cw, ch), CornerRadius(5.dp.toPx()))
            drawRoundRect(Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.9f), Color.Black.copy(alpha = 0.45f)), tl.y, tl.y + ch),
                tl, Size(cw, ch), CornerRadius(5.dp.toPx()), style = Stroke(1f))
            for (k in listOf(-6, -3, 3, 6)) drawLine(Color.Black.copy(alpha = 0.18f), Offset(tl.x + 6.dp.toPx(), yv + k.dp.toPx() * 0.8f), Offset(tl.x + cw - 6.dp.toPx(), yv + k.dp.toPx() * 0.8f), 1.2f)
            val ind = if (active) Hw.Cyan else if (enabled) Hw.Electric else Hw.GraphiteLight
            drawLine(ind.copy(alpha = 0.5f), Offset(tl.x + 3.dp.toPx(), yv), Offset(tl.x + cw - 3.dp.toPx(), yv), 5f)
            drawLine(ind, Offset(tl.x + 3.dp.toPx(), yv), Offset(tl.x + cw - 3.dp.toPx(), yv), 2.dp.toPx())
        }
        Spacer(Modifier.height(8.dp))
        Text(label, fontSize = 12.sp, color = Hw.Ice, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center, maxLines = 1)
        Text("HZ", style = label(7.sp, Hw.TextFaint))
    }
}

// ------------------------------------------------------------------ Rotary knob

/** Chrome knob with a 270° LED ring. Vertical/horizontal drag; double-tap resets. */
@Composable
fun RotaryKnob(
    value: Double, min: Double, max: Double, onChange: (Double) -> Unit, label: String,
    modifier: Modifier = Modifier, size: Dp = 84.dp, default: Double = 0.0, unit: String = "dB",
) {
    val current by rememberUpdatedState(value)
    val change by rememberUpdatedState(onChange)
    val norm = ((value - min) / (max - min)).toFloat()
    val zeroN = ((default - min) / (max - min)).toFloat()
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally) {
        Canvas(Modifier.size(size)
            .pointerInput(min, max) {
                var acc = 0.0
                detectDragGestures(onDragStart = { acc = current }) { c, d ->
                    c.consume()
                    acc = (acc + (-d.y + d.x * 0.5f) / 160.dp.toPx() * (max - min)).coerceIn(min, max)
                    val v = (acc * 2).roundToInt() / 2.0
                    if (v != current) change(v)
                }
            }
            .pointerInput(default) { detectTapGestures(onDoubleTap = { change(default) }) }) {
            val r = this.size.minDimension / 2 - 4.dp.toPx()
            val c = center
            val count = 31
            for (i in 0 until count) {
                val n = i / (count - 1f)
                val ang = Math.toRadians(135.0 + 270 * n)
                val p = Offset(c.x + cos(ang).toFloat() * r, c.y + sin(ang).toFloat() * r)
                val lit = n >= min(zeroN, norm) - 0.001f && n <= max(zeroN, norm) + 0.001f
                if (lit) { drawCircle(Hw.Electric.copy(alpha = 0.35f), 4.dp.toPx(), p); drawCircle(Hw.Electric, 1.9.dp.toPx(), p) }
                else drawCircle(Hw.Graphite, 1.8.dp.toPx(), p)
            }
            val kr = this.size.minDimension / 2 * 0.66f
            drawCircle(Color.Black.copy(alpha = 0.6f), kr, c + Offset(0f, 4.dp.toPx()))
            drawCircle(Brush.sweepGradient(listOf(Color(0xFFE9F0F5), Color(0xFF8C9BA8), Color(0xFFF5F9FB), Color(0xFF7D8C99), Color(0xFFE9F0F5)), c), kr, c)
            drawCircle(Brush.radialGradient(listOf(Color.White.copy(alpha = 0.35f), Color.Transparent), Offset(c.x - kr * 0.3f, c.y - kr * 0.4f), kr * 0.9f), kr, c)
            drawCircle(Color.Black.copy(alpha = 0.45f), kr, c, style = Stroke(1f))
            rotate(-135f + 270f * norm, c) {
                drawLine(Hw.Electric.copy(alpha = 0.5f), Offset(c.x, c.y - kr * 0.85f), Offset(c.x, c.y - kr * 0.45f), 6.dp.toPx(), StrokeCap.Round)
                drawLine(Hw.Electric, Offset(c.x, c.y - kr * 0.85f), Offset(c.x, c.y - kr * 0.45f), 3.dp.toPx(), StrokeCap.Round)
            }
        }
        Spacer(Modifier.height(6.dp))
        Text("${fmtDb(value)} $unit", style = lcd(13.sp, Hw.Cyan, FontWeight.SemiBold))
        Text(label.uppercase(), style = label(8.sp))
    }
}

// ------------------------------------------------------------------ Jog dial

/** The jog dial from 2000s Sony handhelds: drag around to step through presets, tap the centre to load. */
@Composable
fun JogDial(count: Int, index: Int, onIndex: (Int) -> Unit, onCommit: () -> Unit, size: Dp = 118.dp) {
    val haptic = LocalHapticFeedback.current
    var rotation by remember { mutableFloatStateOf(0f) }
    val shown by animateFloatAsState(rotation, spring(dampingRatio = 0.7f, stiffness = 500f), label = "jog")
    val idx by rememberUpdatedState(index)
    Canvas(Modifier.size(size)
        .pointerInput(count) {
            var accum = 0f
            detectDragGestures(onDragEnd = { accum = 0f }) { c, d ->
                c.consume()
                // Angular motion around the centre: tangential component of the drag.
                val p = c.position - Offset(this.size.width / 2f, this.size.height / 2f)
                val len = max(1f, p.getDistance())
                val tangential = (p.x * d.y - p.y * d.x) / len
                accum += tangential
                val stepPx = 22.dp.toPx()
                val steps = (accum / stepPx).toInt()
                if (steps != 0 && count > 0) {
                    accum -= steps * stepPx
                    rotation += steps * 18f
                    onIndex(((idx + steps) % count + count) % count)
                    haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                }
            }
        }
        .pointerInput(Unit) { detectTapGestures { haptic.performHapticFeedback(HapticFeedbackType.Confirm); onCommit() } }) {
        val r = this.size.minDimension / 2
        val c = center
        drawCircle(Color.Black.copy(alpha = 0.5f), r)
        drawCircle(Hw.ChromeStroke, r, style = Stroke(1.dp.toPx()))
        val r0 = r - 4.dp.toPx(); val r1 = r - 13.dp.toPx()
        for (i in 0 until 60) {
            val a = (i / 60.0 * 2 * PI + shown * PI / 180).toFloat()
            drawLine(Hw.Chrome.copy(alpha = if (i % 5 == 0) 0.55f else 0.22f),
                Offset(c.x + cos(a) * r1, c.y + sin(a) * r1), Offset(c.x + cos(a) * r0, c.y + sin(a) * r0), 1.2f)
        }
        val wr = r - 16.dp.toPx()
        drawCircle(Color.Black.copy(alpha = 0.5f), wr, c + Offset(0f, 3.dp.toPx()))
        rotate(shown, c) {
            drawCircle(Brush.sweepGradient(listOf(Color(0xFFC9D5DE), Color(0xFF6F7F8D), Color(0xFFE8EFF4), Color(0xFF6F7F8D), Color(0xFFC9D5DE)), c), wr, c)
        }
        val ir = r * 0.34f
        drawCircle(Hw.Cyan.copy(alpha = 0.2f), ir + 3.dp.toPx(), c)
        drawCircle(Hw.NavyDeep, ir, c)
        drawCircle(Hw.Cyan.copy(alpha = 0.6f), ir, c, style = Stroke(1.dp.toPx()))
        val k = ir * 0.4f
        val check = Path().apply { moveTo(c.x - k, c.y); lineTo(c.x - k * 0.25f, c.y + k * 0.7f); lineTo(c.x + k, c.y - k * 0.6f) }
        drawPath(check, Hw.Cyan, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round))
    }
}

// ------------------------------------------------------------------ Headphone illustration

/**
 * Original vector headphones in the WH-1000XM5 silhouette, as translucent acrylic (port of the Mac
 * HeadphoneIllustration). `pulse` (0…1) lights the drivers with the live level; `phase` drives the Bluetooth arcs.
 */
@Composable
fun HeadphoneIllustration(modifier: Modifier, pulse: Float, phase: Float, bluetooth: Boolean, active: Boolean) {
    val paint = remember {
        android.graphics.Paint().apply { isAntiAlias = true; typeface = android.graphics.Typeface.create(android.graphics.Typeface.MONOSPACE, android.graphics.Typeface.BOLD); textAlign = android.graphics.Paint.Align.CENTER; color = 0xBFB9E7FF.toInt() }
    }
    Canvas(modifier) {
        val s = min(size.width / 320f, size.height / 280f)
        val ox = (size.width - 320 * s) / 2; val oy = (size.height - 280 * s) / 2
        translate(ox, oy) {
            fun P(x: Float, y: Float) = Offset(x * s, y * s)
            val cx = 160f
            drawOval(Brush.radialGradient(listOf(Hw.Electric.copy(alpha = 0.10f + 0.25f * pulse), Color.Transparent), P(cx, 160f), 150 * s),
                P(cx - 140, 30f), Size(280 * s, 240 * s))
            drawLine(Brush.horizontalGradient(listOf(Color.Transparent, Hw.Ice.copy(alpha = 0.25f), Color.Transparent), P(cx - 120, 0f).x, P(cx + 120, 0f).x),
                P(cx - 120, 262f), P(cx + 120, 262f), 1f)
            val band = Path().apply { moveTo(P(cx - 100, 116f)); cubicTo((cx - 112) * s, 6 * s, (cx + 112) * s, 6 * s, (cx + 100) * s, 116 * s) }
            drawPath(band, Brush.verticalGradient(listOf(Hw.Chrome.copy(alpha = 0.85f), Color(0xFF5E7385), Hw.Graphite), 20 * s, 120 * s), style = Stroke(13 * s, cap = StrokeCap.Round))
            val cushion = Path().apply { moveTo(P(cx - 84, 92f)); cubicTo((cx - 92) * s, 30 * s, (cx + 92) * s, 30 * s, (cx + 84) * s, 92 * s) }
            drawPath(cushion, Color(0xFF0E1E2E), style = Stroke(9 * s, cap = StrokeCap.Round))
            drawPath(band, Color.White.copy(alpha = 0.35f), style = Stroke(1f, cap = StrokeCap.Round))
            for (side in listOf(-1f, 1f)) {
                drawLine(Hw.Chrome.copy(alpha = 0.8f), P(cx + side * 101, 112f), P(cx + side * 104, 132f), 3 * s, StrokeCap.Round)
                val shell = Rect(P(cx + side * 106 - 24, 128f), Size(48 * s, 124 * s))
                drawRoundRect(Brush.linearGradient(listOf(Color(0xF22B4660), Color(0xF210233A)), shell.topLeft, shell.bottomRight), shell.topLeft, shell.size, CornerRadius(24 * s))
                drawRoundRect(Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.16f), Color.Transparent), shell.top, shell.center.y),
                    Offset(shell.left + 6 * s - side * 4 * s, shell.top + 8 * s), Size(shell.width - 12 * s, shell.height - 16 * s), CornerRadius(18 * s))
                drawRoundRect(Brush.verticalGradient(listOf(Hw.Chrome.copy(alpha = 0.9f), Hw.Chrome.copy(alpha = 0.15f)), shell.top, shell.bottom),
                    shell.topLeft, shell.size, CornerRadius(24 * s), style = Stroke(1.2f * s))
                val pad = Rect(P(cx + side * 80 - 11, 138f), Size(22 * s, 104 * s))
                drawRoundRect(Color(0xFF09131E), pad.topLeft, pad.size, CornerRadius(11 * s))
                drawRoundRect(Hw.Ice.copy(alpha = 0.12f), pad.topLeft, pad.size, CornerRadius(11 * s), style = Stroke(0.8f * s))
                val dTL = Offset(shell.center.x - 14 * s, shell.center.y - 22 * s); val dSz = Size(28 * s, 44 * s)
                if (pulse > 0.02f) drawOval(Hw.Cyan.copy(alpha = 0.35f * pulse), dTL - Offset(3 * s, 3 * s), Size(dSz.width + 6 * s, dSz.height + 6 * s), style = Stroke(5 * s))
                drawOval(Hw.Cyan.copy(alpha = 0.18f + 0.6f * pulse), dTL, dSz, style = Stroke(1.2f * s))
                paint.textSize = 10 * s
                drawContext.canvas.nativeCanvas.drawText(if (side < 0) "L" else "R", shell.center.x, shell.top + 20 * s, paint)
            }
            val ledOn = active
            drawCircle(if (ledOn) Hw.Electric else Hw.Graphite, 2.5f * s, P(cx - 109.5f, 234.5f))
            if (ledOn) drawCircle(Hw.Electric.copy(alpha = 0.35f), 6 * s, P(cx - 109.5f, 234.5f))
            if (bluetooth) for (i in 0 until 3) {
                val r = (10 + i * 7) * s
                val ph = ((phase * 1.5f - i * 0.3f) % 1f + 1f) % 1f
                val a = if (active) 0.25f + 0.6f * max(0f, sin(ph * PI.toFloat())) else 0.2f
                val c = P(cx + 136, 150f)
                drawArc(Hw.Cyan.copy(alpha = a), -40f, 80f, false, Offset(c.x - r, c.y - r), Size(2 * r, 2 * r), style = Stroke(1.4f * s, cap = StrokeCap.Round))
            }
        }
    }
}


// ------------------------------------------------------------------ Spectrum

/** Segmented spectrum display (SpectrumView): blue → cyan → white segments, violet peak caps, reflection. */
@Composable
fun SpectrumDisplay(values: FloatArray, peaks: FloatArray, modifier: Modifier, segments: Int = 18) {
    Canvas(modifier) {
        val bands = values.size
        val reflH = size.height * 0.16f
        val h = size.height - reflH
        val colW = size.width / bands
        val barW = max(2f, colW * 0.72f)
        val segH = h / segments
        val cyanFrom = (segments * 0.6f).toInt(); val whiteFrom = (segments * 0.86f).toInt() + 1
        for (b in 0 until bands) {
            val x = b * colW + (colW - barW) / 2
            val lit = (values[b].coerceIn(0f, 1f) * segments).roundToInt()
            for (sg in 0 until segments) {
                val top = h - (sg + 1) * segH + 1
                val col = when {
                    sg >= lit -> Hw.Graphite.copy(alpha = 0.35f)
                    sg >= whiteFrom -> Hw.White
                    sg >= cyanFrom -> Hw.Cyan
                    else -> Hw.Electric
                }
                drawRect(col, Offset(x, top), Size(barW, segH - 2))
            }
            if (lit > 0) drawRect(Brush.verticalGradient(listOf(Hw.Electric.copy(alpha = 0.16f), Color.Transparent), h, h + reflH),
                Offset(x, h + 2), Size(barW, min(lit, cyanFrom) * segH * 0.18f))
            val pv = peaks[b]
            if (pv > 0.02f) {
                val ps = min(segments - 1, (pv.coerceIn(0f, 1f) * segments).toInt())
                drawRect(Hw.Violet, Offset(x, h - (ps + 1) * segH + 1), Size(barW, max(1.5f, segH * 0.35f)))
            }
        }
    }
}

// ------------------------------------------------------------------ Misc

@Composable
fun HwSlider(
    value: Float, range: ClosedFloatingPointRange<Float>, onChange: (Float) -> Unit,
    modifier: Modifier = Modifier, onDone: () -> Unit = {}, steps: Int = 0, enabled: Boolean = true,
) = Slider(
    value = value, onValueChange = onChange, valueRange = range, steps = steps, enabled = enabled,
    onValueChangeFinished = onDone, modifier = modifier,
    colors = SliderDefaults.colors(
        thumbColor = Hw.Chrome, activeTrackColor = Hw.Electric, inactiveTrackColor = Color.Black.copy(alpha = 0.45f),
        activeTickColor = Color.Transparent, inactiveTickColor = Color.Transparent,
    ),
)

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier, trailing: @Composable () -> Unit = {}) {
    Row(modifier.fillMaxWidth().padding(bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(text.uppercase(), style = label(10.sp, Hw.Ice.copy(alpha = 0.85f)), modifier = Modifier.weight(1f))
        trailing()
    }
}

@Composable
fun Chip(text: String, color: Color = Hw.Cyan, modifier: Modifier = Modifier, onClick: (() -> Unit)? = null) {
    val shape = RoundedCornerShape(50)
    Text(
        text, style = lcd(10.sp, color, FontWeight.SemiBold), maxLines = 1,
        modifier = modifier.clip(shape).background(color.copy(alpha = 0.10f)).border(1.dp, color.copy(alpha = 0.35f), shape)
            .let { if (onClick != null) it.clickable(onClick = onClick) else it }
            .padding(horizontal = 10.dp, vertical = 5.dp),
    )
}

@Composable
fun BatteryGauge(percent: Int, charging: Boolean) {
    val c = when { charging -> Hw.LcdGreen; percent <= 20 -> Hw.Red; percent <= 40 -> Hw.Amber; else -> Hw.Cyan }
    Column(horizontalAlignment = Alignment.End) {
        Text(if (charging) "CHARGING" else "BATTERY", style = label(8.sp, Hw.TextFaint))
        Spacer(Modifier.height(4.dp))
        Row(verticalAlignment = Alignment.Bottom) {
            SevenSegment("$percent", 22.dp, c)
            Text("%", style = lcd(11.sp, c))
        }
    }
}

@Composable
fun Dots(modifier: Modifier = Modifier) {
    Canvas(modifier.fillMaxWidth().height(1.dp)) {
        var x = 0f
        while (x < size.width) { drawCircle(Hw.Ice.copy(alpha = 0.25f), 0.8f, Offset(x, 0f)); x += 5f }
    }
}

@Composable
fun switchColors() = SwitchDefaults.colors(
    checkedThumbColor = Hw.White, checkedTrackColor = Hw.Electric, uncheckedThumbColor = Hw.GraphiteLight,
    uncheckedTrackColor = Color.Black.copy(alpha = 0.4f), uncheckedBorderColor = Hw.Chrome.copy(alpha = 0.2f),
)

@Composable
fun BoxFill(content: @Composable BoxScope.() -> Unit) = Box(Modifier.fillMaxSize(), content = content)
