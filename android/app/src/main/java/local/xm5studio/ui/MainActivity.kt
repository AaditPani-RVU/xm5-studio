package local.xm5studio.ui

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.Crossfade
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import local.xm5studio.EqService
import local.xm5studio.Studio

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(SystemBarStyle.dark(android.graphics.Color.TRANSPARENT), SystemBarStyle.dark(android.graphics.Color.TRANSPARENT))
        Studio.init(applicationContext)
        setContent { XM5Theme { AppRoot() } }
    }

    override fun onStart() {
        super.onStart()
        Studio.setUiVisible(true)
        EqService.sync(this)
    }

    override fun onResume() {
        super.onResume()
        Studio.refreshPermissions()
    }

    override fun onStop() {
        Studio.setUiVisible(false)
        super.onStop()
    }
}

private val Tabs = listOf("DECK", "EQ", "PRESETS", "SETUP")

@Composable
fun AppRoot() {
    val ui by Studio.ui.collectAsStateWithLifecycle()
    var tab by rememberSaveable { mutableIntStateOf(0) }
    val needsSetup = !ui.permissions.notificationAccess || !ui.permissions.bluetooth
    Column(Modifier.fillMaxSize().studioBackground().statusBarsPadding()) {
        Header(ui.output.label, ui.engine.level)
        Box(Modifier.weight(1f)) {
            Crossfade(tab, label = "tab") { t ->
                when (t) {
                    0 -> NowScreen(ui, openSetup = { tab = 3 })
                    1 -> EqScreen(ui)
                    2 -> PresetsScreen(ui, onPicked = { tab = 0 })
                    else -> SetupScreen(ui)
                }
            }
        }
        TabBar(tab, needsSetup) { tab = it }
    }
}

@Composable
private fun Header(output: String, level: local.xm5studio.EngineStatus.Level) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.Bottom) {
                Text("XM5", fontSize = 26.sp, fontWeight = FontWeight.Black, letterSpacing = 1.sp,
                    style = androidx.compose.ui.text.TextStyle(brush = Brush.verticalGradient(listOf(Color.White, Hw.Chrome, Color(0xFF8D9DAA)))))
                Spacer(Modifier.width(6.dp))
                Text("STUDIO", style = label(11.sp, Hw.Cyan).copy(fontWeight = FontWeight.Bold), modifier = Modifier.padding(bottom = 4.dp))
            }
            Text("DIGITAL SOUND PROCESSOR · ${output.uppercase()}", style = label(8.sp, Hw.TextFaint), maxLines = 1)
        }
        Led(level == local.xm5studio.EngineStatus.Level.OK,
            if (level == local.xm5studio.EngineStatus.Level.WARN) Hw.Amber else Hw.LcdGreen, 10.dp)
    }
}

@Composable
private fun TabBar(selected: Int, setupBadge: Boolean, onSelect: (Int) -> Unit) {
    val shape = RoundedCornerShape(20.dp)
    Row(
        Modifier.navigationBarsPadding().padding(horizontal = 14.dp, vertical = 10.dp).fillMaxWidth()
            .clip(shape)
            .background(Brush.verticalGradient(listOf(Color(0xE6122A44), Color(0xF2081A2C))))
            .border(1.dp, Hw.ChromeStroke, shape)
            .padding(6.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Tabs.forEachIndexed { i, label ->
            val sel = i == selected
            Column(
                Modifier.weight(1f).clip(RoundedCornerShape(14.dp))
                    .background(if (sel) Brush.verticalGradient(listOf(Hw.Electric.copy(alpha = 0.45f), Hw.Electric.copy(alpha = 0.2f)))
                        else Brush.verticalGradient(listOf(Color.Transparent, Color.Transparent)))
                    .clickable { onSelect(i) }.padding(vertical = 10.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Led(sel, Hw.Cyan, 5.dp)
                    Spacer(Modifier.width(6.dp))
                    Text(label, style = label(10.sp, if (sel) Hw.White else Hw.Ice.copy(alpha = 0.7f)).copy(fontWeight = FontWeight.Bold))
                    if (i == 3 && setupBadge) { Spacer(Modifier.width(5.dp)); Led(true, Hw.Amber, 6.dp) }
                }
            }
        }
    }
}
