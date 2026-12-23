package dev.canata.smartir.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

val Flipper = Color(0xFFFF8200)
val Good = Color(0xFF2E9E4F)
val Bad = Color(0xFFD93636)

private val light = lightColorScheme(
    primary = Color(0xFFC25E00), onPrimary = Color.White,
    primaryContainer = Color(0xFFFFE3CC), onPrimaryContainer = Color(0xFF5A2B00),
    secondaryContainer = Color(0xFFFFE3CC), onSecondaryContainer = Color(0xFF5A2B00),
    background = Color(0xFFF3F2F7), surface = Color(0xFFF3F2F7),
    surfaceContainer = Color.White, surfaceContainerLow = Color.White, surfaceContainerHigh = Color.White,
    surfaceContainerHighest = Color(0xFFE6E5EB), surfaceVariant = Color(0xFFE6E5EB),
    onSurface = Color(0xFF1B1B1F), onSurfaceVariant = Color(0xFF5E5D66), outlineVariant = Color(0xFFD5D4DB),
)

private val dark = darkColorScheme(
    primary = Color(0xFFFF9A33), onPrimary = Color(0xFF3A1C00),
    primaryContainer = Color(0xFF5A2F05), onPrimaryContainer = Color(0xFFFFDCC0),
    secondaryContainer = Color(0xFF5A2F05), onSecondaryContainer = Color(0xFFFFDCC0),
    background = Color(0xFF0F0F12), surface = Color(0xFF0F0F12),
    surfaceContainer = Color(0xFF1D1D21), surfaceContainerLow = Color(0xFF1D1D21),
    surfaceContainerHigh = Color(0xFF26262B), surfaceContainerHighest = Color(0xFF303036),
    surfaceVariant = Color(0xFF303036), onSurface = Color(0xFFECEBF0), onSurfaceVariant = Color(0xFFA9A8B1),
    outlineVariant = Color(0xFF3A3A41),
)

@Composable
fun SmartIrTheme(content: @Composable () -> Unit) =
    MaterialTheme(colorScheme = if (isSystemInDarkTheme()) dark else light, content = content)
