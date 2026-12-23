package dev.canata.smartir.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Sensors
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.SettingsRemote
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.WifiTethering
import androidx.compose.material.icons.rounded.WifiTetheringOff
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.canata.smartir.AppModel
import dev.canata.smartir.LinkState
import dev.canata.smartir.R
import dev.canata.smartir.Screen
import dev.canata.smartir.Sender
import dev.canata.smartir.core.DbFileInfo
import dev.canata.smartir.core.DeviceCategory
import dev.canata.smartir.core.Favorite

@Composable
fun HomeScreen(model: AppModel) = Page(
    title = { BrandMark() }, onBack = null,
    actions = { IconButton({ model.go(Screen.Settings) }) { Icon(Icons.Rounded.Settings, stringResource(R.string.settings)) } },
) { pad ->
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(pad).padding(horizontal = 16.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (model.phoneIr.available && !model.demo) SenderSwitch(model)
        Hero(model)
        if (model.flipperOutdated) OutdatedNotice()

        if (model.favorites.isNotEmpty()) {
            Heading(stringResource(R.string.my_remotes))
            LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp), contentPadding = PaddingValues(0.dp)) {
                items(model.favorites, key = { it.id }) { FavoriteCard(model, it) }
            }
        }

        Heading(stringResource(R.string.device))
        for (pair in DeviceCategory.entries.chunked(2)) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                pair.forEach { CategoryTile(model, it, Modifier.weight(1f)) }
            }
        }

        model.extended[model.category]?.let { ExtendedCard(model, it) }

        Heading(stringResource(R.string.find_remote))
        ActionRow(
            Icons.Rounded.Search, Color(0xFF2B7DE9), stringResource(R.string.pick_brand),
            stringResource(R.string.pick_brand_text, model.database.brands.size),
        ) { model.go(Screen.Brands) }
        ActionRow(
            Icons.Rounded.WifiTethering, Flipper, stringResource(R.string.try_all), stringResource(R.string.try_all_text),
        ) { model.go(Screen.Scan(null)) }
        ActionRow(
            Icons.Rounded.Sensors, Color(0xFF9A3FD0), stringResource(R.string.read_remote),
            stringResource(R.string.read_remote_text),
        ) { model.go(Screen.Identify) }
        Spacer(Modifier.height(8.dp))
    }
}

/** Flipper'da paketteki surumden daha genis bir veritabani varsa indirmeyi onerir */
@Composable
private fun ExtendedCard(model: AppModel, info: DbFileInfo) = Card {
    val p = model.downloadProgress
    val view = LocalView.current
    DisposableEffect(p != null) {
        view.keepScreenOn = p != null
        onDispose { view.keepScreenOn = false }
    }
    Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(44.dp).background(Color(0xFF4B4FC4), RoundedCornerShape(13.dp)), contentAlignment = Alignment.Center) {
            Icon(Icons.Rounded.Download, null, tint = Color.White)
        }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(stringResource(R.string.extended_title, stringResource(model.category.title)), fontWeight = FontWeight.SemiBold)
            if (p != null) LinearProgressIndicator({ p }, Modifier.fillMaxWidth())
            Text(
                if (p != null) stringResource(R.string.keep_close)
                else stringResource(R.string.extended_text, (info.size / 1024).toInt()),
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        if (p == null) {
            Spacer(Modifier.width(10.dp))
            Button({ model.downloadExtended() }) { Text(stringResource(R.string.get)) }
        }
    }
}

/** Flipper'daki uygulama bu surumden eski */
@Composable
private fun OutdatedNotice() = Card {
    val open = LocalUriHandler.current
    Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 14.dp)) {
        Text(stringResource(R.string.outdated_title), fontWeight = FontWeight.SemiBold)
        Text(
            stringResource(R.string.outdated_text), style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        TextButton({ open.openUri(RELEASES) }) { Text(stringResource(R.string.welcome_download)) }
    }
}

@Composable
private fun Heading(text: String) = Text(
    text, Modifier.padding(start = 4.dp, top = 10.dp).semantics { heading() },
    style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold,
)

@Composable
private fun SenderSwitch(model: AppModel) = SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
    Sender.entries.forEachIndexed { i, s ->
        SegmentedButton(
            selected = model.sender == s, onClick = { model.choose(s) },
            shape = SegmentedButtonDefaults.itemShape(i, Sender.entries.size),
        ) { Text(if (s == Sender.PHONE) stringResource(R.string.phone_ir) else "Flipper Zero", maxLines = 1) }
    }
}

/** Secili gondericinin durumu; Flipper secili ve bagli degilse dokununca baglanir */
@Composable
private fun Hero(model: AppModel) {
    val connect = rememberConnect(model)
    val s = model.linkState
    val ok = model.canSend
    val busy = !model.usesPhone && s == LinkState.Connecting
    val title = when {
        model.usesPhone -> stringResource(R.string.phone_ir_title)
        s is LinkState.Connected -> s.name
        busy && model.awaitingApproval -> stringResource(R.string.allow_title)
        busy -> stringResource(R.string.connecting)
        else -> stringResource(R.string.tap_to_connect)
    }
    val text = when {
        model.usesPhone -> stringResource(R.string.phone_ready)
        s is LinkState.Connected -> stringResource(if (model.demo) R.string.demo_ready else R.string.flipper_ready)
        s is LinkState.Failed -> s.message.resolve()
        busy && model.awaitingApproval -> stringResource(R.string.allow_text)
        busy -> stringResource(R.string.looking)
        else -> stringResource(R.string.flipper_hint)
    }
    val colors = if (ok) listOf(Color(0xFF1F8A43), Color(0xFF117E86)) else listOf(Color(0xFFC85F00), Color(0xFFB93A14))
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(Brush.linearGradient(colors))
            .clickable(enabled = !ok && !busy, role = Role.Button) { connect() }.padding(18.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(56.dp).background(Color.White.copy(alpha = 0.18f), CircleShape), contentAlignment = Alignment.Center) {
                if (busy) CircularProgressIndicator(Modifier.size(28.dp), color = Color.White, strokeWidth = 3.dp)
                else Icon(if (ok) Icons.Rounded.WifiTethering else Icons.Rounded.WifiTetheringOff, null, Modifier.size(28.dp), tint = Color.White)
            }
            Spacer(Modifier.width(16.dp))
            Column {
                Text(title, color = Color.White, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                Text(text, color = Color.White, style = MaterialTheme.typography.bodyMedium)
            }
        }
        if (!model.usesPhone && !model.demo && s is LinkState.Connected) {
            TextButton({ model.disconnect() }, Modifier.align(Alignment.End)) {
                Text(stringResource(R.string.disconnect), color = Color.White)
            }
        }
    }
}

@Composable
private fun CategoryTile(model: AppModel, c: DeviceCategory, modifier: Modifier) {
    val selected = model.category == c
    val fg = if (selected) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurface
    Column(
        modifier.clip(RoundedCornerShape(20.dp))
            .background(if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceContainer)
            .selectable(selected, role = Role.RadioButton) { model.choose(c) }.padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(c.icon, null, tint = if (selected) fg else MaterialTheme.colorScheme.primary)
        Text(stringResource(c.title), color = fg, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun ActionRow(icon: ImageVector, color: Color, title: String, text: String, onClick: () -> Unit) = Card {
    Row(Modifier.clickable(role = Role.Button, onClick = onClick).padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(44.dp).background(color, RoundedCornerShape(13.dp)), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = Color.White)
        }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(title, fontWeight = FontWeight.SemiBold)
            Text(text, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun FavoriteCard(model: AppModel, f: Favorite) {
    var menu by remember { mutableStateOf(false) }
    var renaming by remember { mutableStateOf(false) }
    Box {
        Column(
            Modifier.width(156.dp).height(118.dp).clip(RoundedCornerShape(20.dp))
                .background(MaterialTheme.colorScheme.surfaceContainer)
                .combinedClickable(
                    onLongClickLabel = stringResource(R.string.rename), onLongClick = { menu = true },
                ) { model.go(Screen.Remote(f.remote, f.name)) }.padding(14.dp),
        ) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Icon(f.category.icon, null, tint = MaterialTheme.colorScheme.primary)
                Icon(Icons.Rounded.Star, null, Modifier.size(18.dp), tint = Color(0xFFF2B100))
            }
            Spacer(Modifier.weight(1f))
            Text(f.name, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(
                pluralStringResource(R.plurals.keys, f.remote.buttons.size, f.remote.buttons.size),
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        DropdownMenu(menu, { menu = false }) {
            DropdownMenuItem({ Text(stringResource(R.string.rename)) }, { menu = false; renaming = true })
            DropdownMenuItem({ Text(stringResource(R.string.remove)) }, { menu = false; model.removeFavorite(f) })
        }
    }
    if (renaming) NameDialog(stringResource(R.string.rename), null, f.name, stringResource(R.string.save), { renaming = false }) {
        model.renameFavorite(f, it)
    }
}
