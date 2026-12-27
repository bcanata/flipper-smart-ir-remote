package dev.canata.smartir.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import dev.canata.smartir.AppModel
import dev.canata.smartir.Screen
import kotlinx.coroutines.delay

@Composable
fun App(model: AppModel) = SmartIrTheme {
    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
        if (!model.onboarded) {
            OnboardingScreen(model)
        } else {
            val holder = rememberSaveableStateHolder()
            val depth = model.stack.size
            BackHandler(depth > 1) { model.back() }
            // Kapanan ekranlarin sakli durumu yeni acilanlara gecmesin
            LaunchedEffect(depth) { for (i in depth..MAX_DEPTH) holder.removeState(i) }
            holder.SaveableStateProvider(depth - 1) {
                when (val s = model.stack.last()) {
                    Screen.Home -> HomeScreen(model)
                    Screen.Brands -> BrandsScreen(model)
                    is Screen.Scan -> ScanScreen(model, s.brand)
                    Screen.Identify -> IdentifyScreen(model)
                    is Screen.SameCode -> SameCodeScreen(model, s.codes)
                    is Screen.Remote -> RemoteScreen(model, s.remote, s.suggestedName)
                    Screen.Settings -> SettingsScreen(model)
                }
            }
        }
        model.toast?.let { t ->
            LaunchedEffect(t) { delay(3500); if (model.toast === t) model.toast = null }
            Surface(
                Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(start = 24.dp, end = 24.dp, bottom = 84.dp)
                    .semantics { liveRegion = LiveRegionMode.Polite },
                shape = RoundedCornerShape(16.dp), color = MaterialTheme.colorScheme.inverseSurface, shadowElevation = 6.dp,
            ) { Text(t.resolve(), Modifier.padding(horizontal = 18.dp, vertical = 12.dp), textAlign = TextAlign.Center) }
        }
    }
}

private const val MAX_DEPTH = 6
