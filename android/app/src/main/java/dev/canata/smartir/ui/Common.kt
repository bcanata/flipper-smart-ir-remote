package dev.canata.smartir.ui

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Radio
import androidx.compose.material.icons.rounded.SettingsRemote
import androidx.compose.material.icons.rounded.Air
import androidx.compose.material.icons.rounded.SpeakerGroup
import androidx.compose.material.icons.rounded.Tv
import androidx.compose.material.icons.rounded.Videocam
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.canata.smartir.AppModel
import dev.canata.smartir.LinkState
import dev.canata.smartir.R
import dev.canata.smartir.core.DeviceCategory

val DeviceCategory.title: Int
    get() = when (this) {
        DeviceCategory.TV -> R.string.cat_tv
        DeviceCategory.AUDIO -> R.string.cat_audio
        DeviceCategory.PROJECTOR -> R.string.cat_projector
        DeviceCategory.SET_TOP_BOX -> R.string.cat_settop
        DeviceCategory.HEATER -> R.string.cat_heater
    }

val DeviceCategory.icon: ImageVector
    get() = when (this) {
        DeviceCategory.TV -> Icons.Rounded.Tv
        DeviceCategory.AUDIO -> Icons.Rounded.SpeakerGroup
        DeviceCategory.PROJECTOR -> Icons.Rounded.Videocam
        DeviceCategory.SET_TOP_BOX -> Icons.Rounded.Radio
        DeviceCategory.HEATER -> Icons.Rounded.Air
    }

@Composable
fun dev.canata.smartir.Text.resolve(): String = stringResource(id, *args)

/** Izinleri ve kapaliysa Bluetooth'u halledip baglanir. */
@Composable
fun rememberConnect(model: AppModel): () -> Unit {
    val context = LocalContext.current
    val permissions = if (Build.VERSION.SDK_INT >= 31) {
        arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
    } else {
        arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)
    }
    fun granted() = context.checkSelfPermission(permissions[0]) == PackageManager.PERMISSION_GRANTED &&
        context.checkSelfPermission(permissions[1]) == PackageManager.PERMISSION_GRANTED
    val enable = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { model.connect() }
    fun proceed() {
        val on = context.getSystemService(BluetoothManager::class.java)?.adapter?.isEnabled
        if (on == false) enable.launch(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE)) else model.connect()
    }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        if (granted()) proceed() else model.permissionDenied()
    }
    return { if (model.demo) model.connect() else if (granted()) proceed() else ask.launch(permissions) }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Page(
    title: @Composable () -> Unit,
    onBack: (() -> Unit)?,
    actions: @Composable RowScope.() -> Unit = {},
    bottom: @Composable () -> Unit = {},
    content: @Composable (PaddingValues) -> Unit,
) = Scaffold(
    topBar = {
        TopAppBar(
            title = title,
            navigationIcon = {
                if (onBack != null) IconButton(onBack) {
                    Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.back))
                }
            },
            actions = actions,
            colors = TopAppBarDefaults.topAppBarColors(
                containerColor = MaterialTheme.colorScheme.background,
                scrolledContainerColor = MaterialTheme.colorScheme.background,
            ),
        )
    },
    bottomBar = bottom,
    content = content,
)

@Composable
fun PageTitle(text: String) =
    Text(text, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)

/** Alt kenardaki tek buyuk dugme */
@Composable
fun BottomButton(content: @Composable () -> Unit) = Surface(color = MaterialTheme.colorScheme.background) {
    Box(Modifier.navigationBarsPadding().padding(horizontal = 16.dp, vertical = 10.dp)) { content() }
}

@Composable
fun Card(modifier: Modifier = Modifier, content: @Composable () -> Unit) = Surface(
    modifier = modifier.fillMaxWidth(), shape = RoundedCornerShape(20.dp),
    color = MaterialTheme.colorScheme.surfaceContainer, content = content,
)

/** Arac cubugundaki kucuk gonderici durumu */
@Composable
fun SenderPill(model: AppModel, flipper: Boolean = !model.usesPhone) {
    val connect = rememberConnect(model)
    val ok = !flipper || model.isConnected
    Row(
        Modifier.padding(end = 8.dp).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceContainer)
            .clickable(enabled = !ok, role = Role.Button) { connect() }
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(7.dp),
    ) {
        if (flipper && model.linkState == LinkState.Connecting) {
            CircularProgressIndicator(Modifier.size(10.dp), strokeWidth = 2.dp)
        } else {
            Box(Modifier.size(8.dp).background(if (ok) Good else Bad, CircleShape))
        }
        val label = if (!flipper) stringResource(R.string.phone_ir) else if (ok) "Flipper" else stringResource(R.string.connect)
        Text(label, style = MaterialTheme.typography.labelLarge)
    }
}

/** Flipper gerekli ama bagli degilken gosterilir */
@Composable
fun ConnectBanner(model: AppModel, flipper: Boolean = !model.usesPhone) {
    if (!flipper || model.isConnected) return
    val connect = rememberConnect(model)
    Surface(shape = RoundedCornerShape(16.dp), color = MaterialTheme.colorScheme.primaryContainer) {
        Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 10.dp, top = 8.dp, bottom = 8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                val s = model.linkState
                Text(
                    when {
                        model.awaitingApproval -> stringResource(R.string.allow_title)
                        s == LinkState.Connecting -> stringResource(R.string.connecting)
                        else -> stringResource(R.string.flipper_not_connected)
                    },
                    Modifier.weight(1f), fontWeight = FontWeight.Medium,
                    color = MaterialTheme.colorScheme.onPrimaryContainer,
                )
                Button(connect, enabled = s != LinkState.Connecting) { Text(stringResource(R.string.connect)) }
            }
            (model.linkState as? LinkState.Failed)?.let {
                Text(it.message.resolve(), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onPrimaryContainer)
            }
        }
    }
}

/** Kumanda tusu */
@Composable
fun Key(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    shape: Shape = RoundedCornerShape(16.dp),
    tint: Color? = null,
    enabled: Boolean = true,
    content: @Composable () -> Unit,
) {
    val haptic = LocalHapticFeedback.current
    val source = androidx.compose.runtime.remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    Surface(
        onClick = { haptic.performHapticFeedback(HapticFeedbackType.VirtualKey); onClick() },
        modifier = modifier.scale(if (pressed) 0.94f else 1f), enabled = enabled, shape = shape,
        color = tint ?: MaterialTheme.colorScheme.surfaceContainer,
        contentColor = if (tint != null) Color.White else MaterialTheme.colorScheme.onSurface,
        shadowElevation = 1.dp, interactionSource = source,
    ) { Box(contentAlignment = Alignment.Center) { content() } }
}

@Composable
fun AppLogo(size: androidx.compose.ui.unit.Dp) = Box(
    Modifier.size(size).background(Flipper, RoundedCornerShape(size * 0.24f)), contentAlignment = Alignment.Center,
) { Icon(Icons.Rounded.SettingsRemote, null, Modifier.size(size * 0.66f), tint = Color.White) }

@Composable
fun BrandMark() = Row(verticalAlignment = Alignment.CenterVertically) {
    AppLogo(28.dp)
    Spacer(Modifier.width(10.dp))
    Text("Smart IR", fontWeight = FontWeight.Bold, style = MaterialTheme.typography.titleLarge)
    Text(" Remote", color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.titleLarge)
}
