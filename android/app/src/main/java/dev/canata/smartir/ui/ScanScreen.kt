package dev.canata.smartir.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.PowerSettingsNew
import androidx.compose.material.icons.rounded.Replay
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import dev.canata.smartir.AppModel
import dev.canata.smartir.R
import dev.canata.smartir.Screen
import dev.canata.smartir.core.Brand
import dev.canata.smartir.core.TestKey
import java.util.Locale
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Composable
fun ScanScreen(model: AppModel, brand: Brand?) {
    val title = brand?.name ?: stringResource(R.string.try_all)
    val db = model.database
    var key by rememberSaveable { mutableStateOf(TestKey.VOLUME_UP) }
    var index by rememberSaveable { mutableIntStateOf(-1) }
    var interval by rememberSaveable { mutableFloatStateOf(0.8f) }
    var running by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val (codes, skipped) = remember(db, brand, key, model.usesPhone) { model.scanList(brand, key) }
    val current = codes.getOrNull(index)

    suspend fun fire(i: Int): Boolean {
        val s = codes.getOrNull(i)?.let { db.testSignal(it, key) } ?: return false
        index = i
        return model.send(s)
    }

    fun step(d: Int) {
        running = false
        scope.launch { fire((index + d).coerceIn(0, codes.lastIndex)) }
    }

    LaunchedEffect(running) {
        if (!running) return@LaunchedEffect
        var i = if (index >= codes.lastIndex) 0 else index + 1
        while (i <= codes.lastIndex) {
            if (!fire(i)) break
            delay((interval * 1000).toLong())
            i++
        }
        running = false
    }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { running = false }
    val view = LocalView.current
    DisposableEffect(running) {
        view.keepScreenOn = running
        onDispose { view.keepScreenOn = false }
    }

    Page(
        title = { PageTitle(title) }, onBack = model::back, actions = { SenderPill(model) },
        bottom = {
            BottomButton {
                Button(
                    onClick = { running = false; current?.let { model.go(Screen.Remote(db.remote(it), brand?.name ?: db.title(it))) } },
                    modifier = Modifier.fillMaxWidth().heightIn(min = 54.dp), enabled = current != null,
                    colors = ButtonDefaults.buttonColors(containerColor = Color(0xFF1F8A43), contentColor = Color.White),
                ) {
                    Icon(Icons.Rounded.CheckCircle, null)
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(R.string.it_reacted), fontWeight = FontWeight.SemiBold)
                }
            }
        },
    ) { pad ->
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(pad).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            ConnectBanner(model)
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                listOf(TestKey.VOLUME_UP, TestKey.MUTE, TestKey.POWER).forEach { k ->
                    TestKeyTile(k, k == key, !running, Modifier.weight(1f)) { if (k != key) { key = k; index = -1 } }
                }
            }
            Card {
                Column(Modifier.padding(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    val progress by animateFloatAsState(if (codes.isEmpty()) 0f else (index + 1f) / codes.size, label = "ilerleme")
                    Box(contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(
                            { progress }, Modifier.size(150.dp), strokeWidth = 10.dp, color = Flipper,
                            trackColor = MaterialTheme.colorScheme.surfaceVariant, strokeCap = StrokeCap.Round, gapSize = 0.dp,
                        )
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            Text("${index + 1}", style = MaterialTheme.typography.displaySmall, fontWeight = FontWeight.Bold)
                            Text("/ ${codes.size}", color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                    Spacer(Modifier.height(14.dp))
                    Text(
                        when {
                            codes.isEmpty() -> stringResource(R.string.no_codes)
                            current == null -> stringResource(R.string.press_play)
                            else -> db.title(current)
                        },
                        style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center,
                    )
                    Text(
                        current?.let { db.describe(it) } ?: " ", fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                val on = codes.isNotEmpty()
                Control(Icons.Rounded.SkipPrevious, stringResource(R.string.previous), on, Modifier.weight(1f)) { step(-1) }
                Control(Icons.Rounded.Replay, stringResource(R.string.resend), on, Modifier.weight(1f)) { step(0) }
                Key(
                    { if (model.canSend) running = !running else model.toast = dev.canata.smartir.Text(R.string.connect_first) },
                    Modifier.size(72.dp), CircleShape, MaterialTheme.colorScheme.primary, on,
                ) {
                    Icon(
                        if (running) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                        stringResource(if (running) R.string.pause else R.string.start), Modifier.size(38.dp),
                    )
                }
                Control(Icons.Rounded.SkipNext, stringResource(R.string.next), on, Modifier.weight(1f)) { step(1) }
                Box(Modifier.weight(1f)) {
                    var menu by remember { mutableStateOf(false) }
                    Control(Icons.Rounded.Timer, seconds(interval), true, Modifier.fillMaxWidth(), stringResource(R.string.interval)) { menu = true }
                    DropdownMenu(menu, { menu = false }) {
                        for (v in listOf(0.4f, 0.6f, 0.8f, 1.2f, 1.6f, 2f)) {
                            DropdownMenuItem({ Text(seconds(v)) }, { interval = v; menu = false })
                        }
                    }
                }
            }
            Text(
                stringResource(if (model.usesPhone) R.string.scan_hint_phone else R.string.scan_hint_flipper),
                Modifier.fillMaxWidth(), textAlign = TextAlign.Center,
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            if (skipped > 0) Text(
                stringResource(R.string.scan_skipped, skipped), Modifier.fillMaxWidth(), textAlign = TextAlign.Center,
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

private fun seconds(v: Float) = String.format(Locale.getDefault(), "%.1f s", v)

@Composable
private fun TestKeyTile(k: TestKey, selected: Boolean, enabled: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val c = MaterialTheme.colorScheme
    Surface(
        onClick, modifier.semantics { this.selected = selected; role = Role.RadioButton }, enabled,
        shape = RoundedCornerShape(18.dp), color = if (selected) c.primary else c.surfaceContainer,
        contentColor = if (selected) c.onPrimary else c.onSurface,
    ) {
        Column(Modifier.padding(vertical = 12.dp, horizontal = 4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Icon(
                when (k) {
                    TestKey.POWER -> Icons.Rounded.PowerSettingsNew
                    TestKey.MUTE -> Icons.AutoMirrored.Rounded.VolumeOff
                    TestKey.VOLUME_UP -> Icons.AutoMirrored.Rounded.VolumeUp
                }, null,
            )
            Text(
                stringResource(
                    when (k) {
                        TestKey.POWER -> R.string.key_power
                        TestKey.MUTE -> R.string.key_mute
                        TestKey.VOLUME_UP -> R.string.key_vol_up
                    },
                ), fontWeight = FontWeight.SemiBold,
            )
            Text(
                stringResource(if (k == TestKey.POWER) R.string.device_off else R.string.device_on),
                style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center,
            )
        }
    }
}

@Composable
private fun Control(
    icon: ImageVector, label: String, enabled: Boolean, modifier: Modifier, description: String? = null, onClick: () -> Unit,
) = Key(onClick, modifier.height(60.dp), enabled = enabled) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Icon(icon, description)
        Text(label, style = MaterialTheme.typography.labelSmall, maxLines = 1)
    }
}
