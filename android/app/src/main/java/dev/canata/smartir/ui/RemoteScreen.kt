package dev.canata.smartir.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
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
import androidx.compose.material.icons.automirrored.rounded.Input
import androidx.compose.material.icons.automirrored.rounded.ListAlt
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.rounded.AcUnit
import androidx.compose.material.icons.rounded.Air
import androidx.compose.material.icons.rounded.Lightbulb
import androidx.compose.material.icons.rounded.LocalFireDepartment
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material.icons.rounded.SwapVert
import androidx.compose.material.icons.rounded.Thermostat
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Bedtime
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.FastForward
import androidx.compose.material.icons.rounded.FastRewind
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.KeyboardArrowUp
import androidx.compose.material.icons.rounded.Menu
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.PowerSettingsNew
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material.icons.rounded.SaveAlt
import androidx.compose.material.icons.rounded.SmartDisplay
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.canata.smartir.AppModel
import dev.canata.smartir.R
import dev.canata.smartir.core.IrButton
import dev.canata.smartir.core.IrFile
import dev.canata.smartir.core.IrRemote
import kotlinx.coroutines.launch

private val TOP = listOf("Power", "Source", "Mute")
private val PAD = listOf("Up", "Down", "Left", "Right", "Ok")
private val ROCKERS = listOf("Vol_up", "Vol_dn", "Ch_next", "Ch_prev")
private val NAV = listOf("Back", "Home", "Menu", "Exit", "Info", "Guide")
private val DIGITS = (0..9).map { "$it" }
private val PLAY = listOf("Rewind", "Play", "Pause", "Stop", "Forward")
private val COLORS = mapOf(
    "Red" to Color(0xFFD93636), "Green" to Color(0xFF2E9E4F), "Yellow" to Color(0xFFE0A800), "Blue" to Color(0xFF2B7DE9),
)
private val APPS = listOf("Netflix", "Youtube")
private val GROUPED = (TOP + PAD + ROCKERS + NAV + DIGITS + PLAY + COLORS.keys + APPS).toSet()

/** Gercek kumanda duzeni: yalniz kumandada bulunan tus gruplari gosterilir. */
@Composable
fun RemoteScreen(model: AppModel, remote: IrRemote, suggestedName: String) {
    val keys = remember(remote) { remote.buttons.associateBy { it.name } }
    val others = remember(remote) { remote.buttons.filter { it.name !in GROUPED } }
    var naming by rememberSaveable { mutableStateOf(false) }
    var saving by rememberSaveable { mutableStateOf(false) }
    val favorite = model.favoriteFor(remote)

    @Composable
    fun K(name: String, modifier: Modifier, shape: Shape = RoundedCornerShape(16.dp), tint: Color? = null, label: Boolean = true) {
        val b = keys[name]
        if (b == null) Spacer(modifier) else RemoteKey(b, modifier, shape, tint, label) { model.press(b.signal) }
    }

    @Composable
    fun KRow(names: List<String>, height: Int, shape: Shape = RoundedCornerShape(16.dp)) {
        val have = names.filter { it in keys }
        if (have.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            have.forEach { K(it, Modifier.weight(1f).height(height.dp), shape) }
        }
    }

    Page(
        title = { PageTitle(favorite?.name ?: remoteName(remote.title)) }, onBack = model::back,
        actions = {
            IconButton({ if (favorite != null) model.removeFavorite(favorite) else naming = true }) {
                if (favorite == null) Icon(Icons.Rounded.StarBorder, stringResource(R.string.add_favorite))
                else Icon(Icons.Rounded.Star, stringResource(R.string.remove_favorite), tint = Color(0xFFF2B100))
            }
            SenderPill(model)
        },
        bottom = {
            if (model.isConnected) BottomButton {
                Button({ saving = true }, Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
                    Icon(Icons.Rounded.SaveAlt, null)
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(R.string.save_to_flipper), fontWeight = FontWeight.SemiBold)
                }
            }
        },
    ) { pad ->
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(pad).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            ConnectBanner(model)
            if (TOP.any { it in keys }) Row(
                Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically,
            ) {
                K("Power", Modifier.size(66.dp), CircleShape, Color(0xFFD93636))
                K("Source", Modifier.size(104.dp, 52.dp), CircleShape)
                K("Mute", Modifier.size(66.dp), CircleShape)
            }
            if ((PAD + ROCKERS).any { it in keys }) Row(verticalAlignment = Alignment.CenterVertically) {
                Rocker(keys["Vol_up"], keys["Vol_dn"], stringResource(R.string.vol)) { model.press(it.signal) }
                Box(Modifier.weight(1f).padding(horizontal = 14.dp), contentAlignment = Alignment.Center) {
                    if (PAD.any { it in keys }) Box(
                        Modifier.fillMaxWidth().aspectRatio(1f).background(MaterialTheme.colorScheme.surfaceContainer, CircleShape),
                    ) {
                        val bare = Modifier.size(56.dp)
                        K("Up", bare.align(Alignment.TopCenter), CircleShape)
                        K("Down", bare.align(Alignment.BottomCenter), CircleShape)
                        K("Left", bare.align(Alignment.CenterStart), CircleShape)
                        K("Right", bare.align(Alignment.CenterEnd), CircleShape)
                        K("Ok", Modifier.size(72.dp).align(Alignment.Center), CircleShape, MaterialTheme.colorScheme.primary)
                    }
                }
                Rocker(keys["Ch_next"], keys["Ch_prev"], "CH") { model.press(it.signal) }
            }
            NAV.filter { it in keys }.chunked(if (NAV.count { it in keys } > 4) 3 else 4).forEach { KRow(it, 56) }
            if (DIGITS.any { it in keys }) Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                listOf("1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "").chunked(3).forEach { r ->
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { r.forEach { K(it, Modifier.weight(1f).height(52.dp)) } }
                }
            }
            KRow(PLAY, 50, CircleShape)
            if (COLORS.keys.any { it in keys }) Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                COLORS.filterKeys { it in keys }.forEach { (n, c) -> K(n, Modifier.weight(1f).height(48.dp).padding(vertical = 8.dp), CircleShape, c, false) }
            }
            KRow(APPS, 50)
            if (others.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(stringResource(R.string.more), style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                others.chunked(3).forEach { r ->
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        r.forEach { K(it.name, Modifier.weight(1f).height(52.dp)) }
                        repeat(3 - r.size) { Spacer(Modifier.weight(1f)) }
                    }
                }
            }
        }
    }

    if (naming) NameDialog(
        stringResource(R.string.add_favorite), stringResource(R.string.favorite_text), suggestedName,
        stringResource(R.string.add), { naming = false },
    ) { model.addFavorite(remote, it) }
    if (saving) SaveDialog(model, remote, suggestedName) { saving = false }
}

@Composable
private fun Rocker(up: IrButton?, down: IrButton?, label: String, press: (IrButton) -> Unit) {
    if (up == null && down == null) return Spacer(Modifier.width(66.dp))
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        val m = Modifier.size(66.dp)
        if (up != null) RemoteKey(up, m, RoundedCornerShape(18.dp), null, false) { press(up) } else Spacer(m)
        Text(label, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.onSurfaceVariant)
        if (down != null) RemoteKey(down, m, RoundedCornerShape(18.dp), null, false) { press(down) } else Spacer(m)
    }
}

@Composable
private fun RemoteKey(b: IrButton, modifier: Modifier, shape: Shape, tint: Color?, showLabel: Boolean, onClick: () -> Unit) {
    val icon = icon(b.name)
    val label = label(b.name)
    val description = description(b.name).ifEmpty { label }.ifEmpty { b.name.replace('_', ' ') }
    Key(onClick, modifier.semantics { contentDescription = description }, shape, tint) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            if (icon != null) Icon(icon, null)
            if (showLabel && label.isNotEmpty() && b.name !in COLORS) Text(
                label, Modifier.clearAndSetSemantics {}, maxLines = 1, overflow = TextOverflow.Ellipsis,
                style = if (icon == null) MaterialTheme.typography.titleMedium else MaterialTheme.typography.labelSmall,
                fontWeight = if (icon == null) FontWeight.Bold else FontWeight.Medium,
            )
        }
    }
}

private fun icon(name: String): ImageVector? = when (name) {
    "Power", "Power_on", "Power_off" -> Icons.Rounded.PowerSettingsNew
    "Mute" -> Icons.AutoMirrored.Rounded.VolumeOff
    "Vol_up" -> Icons.Rounded.Add
    "Vol_dn" -> Icons.Rounded.Remove
    "Ch_next", "Up" -> Icons.Rounded.KeyboardArrowUp
    "Ch_prev", "Down" -> Icons.Rounded.KeyboardArrowDown
    "Left" -> Icons.AutoMirrored.Rounded.KeyboardArrowLeft
    "Right" -> Icons.AutoMirrored.Rounded.KeyboardArrowRight
    "Menu" -> Icons.Rounded.Menu
    "Back" -> Icons.AutoMirrored.Rounded.Undo
    "Exit" -> Icons.Rounded.Close
    "Home" -> Icons.Rounded.Home
    "Source" -> Icons.AutoMirrored.Rounded.Input
    "Info" -> Icons.Rounded.Info
    "Guide" -> Icons.AutoMirrored.Rounded.ListAlt
    "Sleep" -> Icons.Rounded.Bedtime
    "Play" -> Icons.Rounded.PlayArrow
    "Pause" -> Icons.Rounded.Pause
    "Stop" -> Icons.Rounded.Stop
    "Rewind" -> Icons.Rounded.FastRewind
    "Forward" -> Icons.Rounded.FastForward
    "Youtube" -> Icons.Rounded.SmartDisplay
    "Swing" -> Icons.Rounded.SwapHoriz
    "Swing_v" -> Icons.Rounded.SwapVert
    "Timer" -> Icons.Rounded.Timer
    "Speed", "Speed_up", "Speed_dn" -> Icons.Rounded.Air
    "Temp", "Temp_up", "Temp_dn" -> Icons.Rounded.Thermostat
    "Heat", "Flame" -> Icons.Rounded.LocalFireDepartment
    "Cool" -> Icons.Rounded.AcUnit
    "Night" -> Icons.Rounded.Bedtime
    "Light" -> Icons.Rounded.Lightbulb
    else -> null
}

@Composable
private fun label(name: String): String = when (name) {
    "Power" -> stringResource(R.string.key_power)
    "Power_on" -> stringResource(R.string.k_on)
    "Power_off" -> stringResource(R.string.k_off)
    "Mute" -> stringResource(R.string.key_mute)
    "Ok" -> "OK"
    "Menu" -> stringResource(R.string.k_menu)
    "Back" -> stringResource(R.string.k_back)
    "Exit" -> stringResource(R.string.k_exit)
    "Home" -> stringResource(R.string.k_home)
    "Source" -> stringResource(R.string.k_source)
    "Info" -> stringResource(R.string.k_info)
    "Guide" -> stringResource(R.string.k_guide)
    "Sleep" -> stringResource(R.string.k_sleep)
    "Netflix" -> "NETFLIX"
    "Youtube" -> "YouTube"
    "Swing" -> stringResource(R.string.k_swing)
    "Swing_v" -> stringResource(R.string.k_swing_v)
    "Timer" -> stringResource(R.string.k_timer)
    "Speed" -> stringResource(R.string.k_speed)
    "Speed_up" -> stringResource(R.string.k_speed_up)
    "Speed_dn" -> stringResource(R.string.k_speed_dn)
    "Mode" -> stringResource(R.string.k_mode)
    "Temp" -> stringResource(R.string.k_temp)
    "Temp_up" -> stringResource(R.string.k_temp_up)
    "Temp_dn" -> stringResource(R.string.k_temp_dn)
    "Heat" -> stringResource(R.string.k_heat)
    "Cool" -> stringResource(R.string.k_cool)
    "Low" -> stringResource(R.string.k_low)
    "Medium" -> stringResource(R.string.k_medium)
    "High" -> stringResource(R.string.k_high)
    "Night" -> stringResource(R.string.k_night)
    "Flame" -> stringResource(R.string.k_flame)
    "Light" -> stringResource(R.string.k_light)
    "Display" -> stringResource(R.string.k_display)
    "Up", "Down", "Left", "Right", "Play", "Pause", "Stop", "Rewind", "Forward" -> ""
    else -> name.replace('_', ' ')
}

/** Yalniz simgeyle gosterilen tuslarin ekran okuyucu adi */
@Composable
private fun description(name: String): String = when (name) {
    "Vol_up" -> stringResource(R.string.d_vol_up)
    "Vol_dn" -> stringResource(R.string.d_vol_dn)
    "Ch_next" -> stringResource(R.string.d_ch_next)
    "Ch_prev" -> stringResource(R.string.d_ch_prev)
    "Up" -> stringResource(R.string.d_up)
    "Down" -> stringResource(R.string.d_down)
    "Left" -> stringResource(R.string.d_left)
    "Right" -> stringResource(R.string.d_right)
    "Play" -> stringResource(R.string.d_play)
    "Pause" -> stringResource(R.string.d_pause)
    "Stop" -> stringResource(R.string.d_stop)
    "Rewind" -> stringResource(R.string.d_rewind)
    "Forward" -> stringResource(R.string.d_forward)
    "Red" -> stringResource(R.string.d_red)
    "Green" -> stringResource(R.string.d_green)
    "Yellow" -> stringResource(R.string.d_yellow)
    "Blue" -> stringResource(R.string.d_blue)
    else -> ""
}

@Composable
fun NameDialog(title: String, text: String?, initial: String, confirm: String, close: () -> Unit, done: (String) -> Unit) {
    var name by rememberSaveable { mutableStateOf(initial) }
    AlertDialog(
        onDismissRequest = close, title = { Text(title) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                if (text != null) Text(text)
                OutlinedTextField(name, { name = it }, label = { Text(stringResource(R.string.name)) }, singleLine = true)
            }
        },
        confirmButton = { TextButton({ done(name); close() }, enabled = name.isNotBlank()) { Text(confirm) } },
        dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
private fun SaveDialog(model: AppModel, remote: IrRemote, suggested: String, close: () -> Unit) {
    var name by rememberSaveable { mutableStateOf(IrFile.safeName(suggested.replace(' ', '_'))) }
    var favorite by rememberSaveable { mutableStateOf(true) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    AlertDialog(
        onDismissRequest = { if (!busy) close() }, title = { Text(stringResource(R.string.save_to_flipper)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                OutlinedTextField(
                    name, { name = it }, label = { Text(stringResource(R.string.name)) }, singleLine = true,
                    supportingText = { Text("/ext/infrared/${IrFile.safeName(name)}.ir") },
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(R.string.flipper_favorite), Modifier.weight(1f))
                    Switch(favorite, { favorite = it })
                }
                Text(stringResource(R.string.flipper_favorite_text), style = MaterialTheme.typography.bodySmall)
            }
        },
        confirmButton = {
            if (busy) CircularProgressIndicator(Modifier.size(24.dp)) else TextButton(
                { busy = true; scope.launch { model.saveToFlipper(remote, name, favorite); close() } },
                enabled = IrFile.safeName(name).isNotEmpty(),
            ) { Text(stringResource(R.string.save)) }
        },
        dismissButton = { TextButton(close, enabled = !busy) { Text(stringResource(R.string.cancel)) } },
    )
}
