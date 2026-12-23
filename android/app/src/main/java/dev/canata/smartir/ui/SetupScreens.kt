package dev.canata.smartir.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import dev.canata.smartir.AppModel
import dev.canata.smartir.BuildConfig
import dev.canata.smartir.R
import dev.canata.smartir.Sender
import dev.canata.smartir.core.DeviceCategory

const val RELEASES = "https://github.com/bcanata/flipper-smart-ir-remote/releases/latest"
private const val PRIVACY = "https://smartir.canata.dev/privacy"
private const val SUPPORT = "https://smartir.canata.dev/support"

/** Ilk acilis. Bluetooth izni ancak kullanici Flipper'i secince istenir. */
@Composable
fun OnboardingScreen(model: AppModel) {
    val connect = rememberConnect(model)
    val open = LocalUriHandler.current
    Column(
        Modifier.fillMaxSize().safeDrawingPadding().verticalScroll(rememberScrollState()).padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Spacer(Modifier.height(24.dp))
        AppLogo(84.dp)
        Text(
            "Smart IR Remote", style = MaterialTheme.typography.headlineLarge, fontWeight = FontWeight.Bold,
            color = MaterialTheme.colorScheme.onBackground,
        )
        Text(
            stringResource(R.string.welcome_text), style = MaterialTheme.typography.titleMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        if (model.phoneIr.available) Choice(R.string.welcome_phone_text) {
            Button({ model.finishOnboarding(Sender.PHONE) }, Modifier.fillMaxWidth().heightIn(min = 50.dp)) {
                Text(stringResource(R.string.welcome_phone))
            }
        }
        Choice(R.string.welcome_flipper_text) {
            val m = Modifier.fillMaxWidth().heightIn(min = 50.dp)
            val go = { model.finishOnboarding(Sender.FLIPPER); connect() }
            if (model.phoneIr.available) OutlinedButton(go, m) { Text(stringResource(R.string.welcome_flipper)) }
            else Button(go, m) { Text(stringResource(R.string.welcome_flipper)) }
            TextButton({ open.openUri(RELEASES) }) { Text(stringResource(R.string.welcome_download)) }
        }
        TextButton({ model.finishOnboarding(null, demoMode = true) }, Modifier.align(Alignment.CenterHorizontally)) {
            Text(stringResource(R.string.welcome_demo))
        }
    }
}

@Composable
private fun Choice(text: Int, buttons: @Composable () -> Unit) = Card {
    Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(stringResource(text))
        buttons()
    }
}

@Composable
fun SettingsScreen(model: AppModel) = Page(
    title = { PageTitle(stringResource(R.string.settings)) }, onBack = model::back,
) { pad ->
    val open = LocalUriHandler.current
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(pad).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Card {
            Row(
                Modifier.toggleable(model.demo, role = Role.Switch) { model.chooseDemo(it) }.padding(18.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) {
                    Text(stringResource(R.string.demo_mode), fontWeight = FontWeight.SemiBold)
                    Text(
                        stringResource(R.string.demo_text), style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                Switch(model.demo, null)
            }
        }
        Card {
            Column(Modifier.padding(18.dp)) {
                Text(stringResource(R.string.phone_ir_title), fontWeight = FontWeight.SemiBold)
                val ranges = model.phoneIr.ranges.joinToString(", ") { "${it.first / 1000}–${it.last / 1000}" }
                Text(
                    when {
                        !model.phoneIr.available -> stringResource(R.string.phone_ir_missing)
                        ranges.isEmpty() -> stringResource(R.string.phone_ir_present)
                        else -> stringResource(R.string.phone_ir_range, ranges)
                    },
                    style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Card {
            Column(Modifier.padding(horizontal = 18.dp, vertical = 8.dp)) {
                Text(stringResource(R.string.code_database), Modifier.padding(vertical = 8.dp), fontWeight = FontWeight.SemiBold)
                for (c in DeviceCategory.entries) {
                    val ext = c in model.usingExtended
                    Row(Modifier.fillMaxWidth().heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(stringResource(c.title), Modifier.weight(1f))
                        Text(
                            stringResource(if (ext) R.string.db_extended else R.string.db_builtin),
                            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        if (ext) TextButton({ model.removeExtended(c) }) { Text(stringResource(R.string.remove)) }
                    }
                }
            }
        }
        Card {
            Column {
                listOf(R.string.flipper_app to RELEASES, R.string.privacy to PRIVACY, R.string.support to SUPPORT).forEach { (t, u) ->
                    Text(
                        stringResource(t),
                        Modifier.fillMaxWidth().clickable(role = Role.Button) { open.openUri(u) }.padding(18.dp),
                        color = MaterialTheme.colorScheme.primary,
                    )
                }
            }
        }
        Text(
            stringResource(R.string.about, BuildConfig.VERSION_NAME), Modifier.padding(horizontal = 6.dp),
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}
