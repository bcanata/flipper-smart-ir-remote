package dev.canata.smartir.ui

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Sensors
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import dev.canata.smartir.AppModel
import dev.canata.smartir.R
import dev.canata.smartir.Screen
import dev.canata.smartir.core.IrEvent

private val Purple = Color(0xFF9A3FD0)

/** Gonderici telefon olsa bile okuma Flipper'dan yapilir. */
@Composable
fun IdentifyScreen(model: AppModel) {
    DisposableEffect(model.isConnected) {
        model.listen(true)
        onDispose { model.listen(false) }
    }
    Page(
        title = { PageTitle(stringResource(R.string.identify)) }, onBack = model::back,
        actions = { SenderPill(model, flipper = true) },
    ) { pad ->
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(pad).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp), horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            ConnectBanner(model, flipper = true)
            Pulse(model.isConnected)
            Text(
                stringResource(R.string.identify_text), style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center,
            )
            if (!model.isConnected) Text(
                stringResource(R.string.read_needs_flipper), textAlign = TextAlign.Center,
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            model.lastEvent?.let { Result(model, it) }
        }
    }
}

@Composable
private fun Pulse(active: Boolean) = Box(Modifier.size(210.dp), contentAlignment = Alignment.Center) {
    if (active) {
        val t by rememberInfiniteTransition(label = "dalga").animateFloat(
            0f, 1f, infiniteRepeatable(tween(2000, easing = LinearEasing)), label = "dalga",
        )
        Canvas(Modifier.fillMaxSize()) {
            for (i in 0..2) {
                val p = (t + i / 3f) % 1f
                drawCircle(Purple.copy(alpha = 0.5f * (1 - p)), size.minDimension / 2 * (0.4f + 0.6f * p), style = Stroke(2.dp.toPx()))
            }
        }
    }
    Box(Modifier.size(104.dp).background(Purple, CircleShape), contentAlignment = Alignment.Center) {
        Icon(Icons.Rounded.Sensors, null, Modifier.size(50.dp), tint = Color.White)
    }
}

@Composable
private fun Result(model: AppModel, e: IrEvent) = Card {
    Column(
        Modifier.fillMaxWidth().padding(18.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        val s = e.signal
        if (s == null) {
            Text(stringResource(R.string.unknown_raw, e.rawCount), textAlign = TextAlign.Center)
            return@Column
        }
        Text(
            "${s.protocol} · addr ${s.address.toString(16).uppercase()} · cmd ${s.command.toString(16).uppercase()}",
            fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        val code = model.database.family(s.protocol, s.address, s.command)
        if (code != null) {
            val name = model.database.title(code)
            Text(name, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            Button({ model.go(Screen.Remote(model.database.remote(code), name)) }, Modifier.fillMaxWidth()) {
                Text(stringResource(R.string.open_remote))
            }
        } else {
            Text(stringResource(R.string.not_in_db, stringResource(model.category.title)), fontWeight = FontWeight.SemiBold)
            Text(stringResource(R.string.try_other_type), style = MaterialTheme.typography.bodyMedium, textAlign = TextAlign.Center)
        }
    }
}
