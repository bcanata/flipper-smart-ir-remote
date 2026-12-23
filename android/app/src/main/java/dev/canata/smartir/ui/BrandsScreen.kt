package dev.canata.smartir.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SuggestionChip
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.canata.smartir.AppModel
import dev.canata.smartir.R
import dev.canata.smartir.core.Brand
import kotlinx.coroutines.launch

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun BrandsScreen(model: AppModel) = Page(
    title = { PageTitle(stringResource(R.string.brands)) }, onBack = model::back, actions = { SenderPill(model) },
) { pad ->
    var query by rememberSaveable { mutableStateOf("") }
    val all = model.database.brands
    // En cok dosyada gecen (bilinen) markalar ustte
    val popular = remember(all) { all.sortedByDescending { it.fileCount }.take(8) }
    val groups = remember(all, query) {
        all.filter { it.name.contains(query.trim(), ignoreCase = true) }
            .groupBy { b -> b.name.first().uppercaseChar().let { if (it.isLetter()) it else '#' } }.toSortedMap()
    }
    val list = rememberLazyListState()
    val scope = rememberCoroutineScope()

    Column(Modifier.fillMaxSize().padding(pad).imePadding()) {
        OutlinedTextField(
            query, { query = it }, Modifier.fillMaxWidth().padding(horizontal = 16.dp), singleLine = true,
            placeholder = { Text(stringResource(R.string.search_brand)) },
            leadingIcon = { Icon(Icons.Rounded.Search, null) },
            trailingIcon = {
                if (query.isNotEmpty()) IconButton({ query = "" }) { Icon(Icons.Rounded.Close, stringResource(R.string.clear)) }
            },
            shape = RoundedCornerShape(16.dp),
        )
        Box(Modifier.weight(1f)) {
            LazyColumn(Modifier.fillMaxSize(), list, contentPadding = PaddingValues(bottom = 16.dp)) {
                if (query.isEmpty()) item {
                    Section(stringResource(R.string.popular))
                    LazyRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(horizontal = 16.dp),
                    ) {
                        items(popular) { b -> SuggestionChip({ model.openBrand(b) }, { Text(b.name) }) }
                    }
                }
                if (groups.isEmpty()) item { Text(stringResource(R.string.no_brand), Modifier.padding(24.dp)) }
                for ((letter, brands) in groups) {
                    stickyHeader(key = "$letter") { Section("$letter") }
                    items(brands, key = { it.id }) { BrandRow(it) { model.openBrand(it) } }
                }
            }
            if (query.isEmpty()) {
                val letters = groups.keys.toList()
                LetterIndex(letters, Modifier.align(Alignment.BottomEnd)) { l ->
                    var i = 1
                    for ((k, v) in groups) { if (k == l) break; i += v.size + 1 }
                    scope.launch { list.scrollToItem(i) }
                }
            }
        }
    }
}

@Composable
private fun Section(text: String) = Text(
    text, Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.background).padding(horizontal = 20.dp, vertical = 8.dp),
    style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
)

@Composable
private fun BrandRow(b: Brand, onClick: () -> Unit) = Row(
    Modifier.fillMaxWidth().clickable(onClick = onClick).padding(start = 16.dp, end = 40.dp, top = 9.dp, bottom = 9.dp),
    verticalAlignment = Alignment.CenterVertically,
) {
    Box(
        Modifier.size(38.dp).background(MaterialTheme.colorScheme.primaryContainer, RoundedCornerShape(11.dp)),
        contentAlignment = Alignment.Center,
    ) { Text(b.name.take(1).uppercase(), fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.onPrimaryContainer) }
    Spacer(Modifier.width(14.dp))
    Text(b.name, Modifier.weight(1f))
    Text(
        pluralStringResource(R.plurals.codes, b.codeCount, b.codeCount),
        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
}

/** Sag kenarda harf dizini; ekran okuyucu icin liste yeterli oldugundan gizli */
@Composable
private fun LetterIndex(letters: List<Char>, modifier: Modifier, jump: (Char) -> Unit) {
    var last by remember { mutableStateOf<Char?>(null) }
    fun at(y: Float, h: Int) {
        val l = letters[(y / h * letters.size).toInt().coerceIn(letters.indices)]
        if (l != last) { last = l; jump(l) }
    }
    Column(
        modifier.fillMaxHeight(0.84f).width(28.dp).clip(CircleShape).clearAndSetSemantics {}
            .pointerInput(letters) { detectTapGestures { last = null; at(it.y, size.height) } }
            .pointerInput(letters) {
                detectVerticalDragGestures(onDragStart = { last = null; at(it.y, size.height) }) { c, _ -> at(c.position.y, size.height) }
            },
        verticalArrangement = Arrangement.SpaceEvenly, horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        letters.forEach {
            Text("$it", fontSize = 10.sp, lineHeight = 11.sp, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
        }
    }
}
