package dev.canata.smartir.core

import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

/** Telefonda saklanan kumanda: butun tuslar dahil, veritabanindan bagimsiz. */
data class Favorite(
    val name: String, val category: DeviceCategory, val remote: IrRemote,
    val id: String = UUID.randomUUID().toString(),
)

object FavoritesJson {
    fun write(list: List<Favorite>): String = JSONArray().apply {
        for (f in list) put(
            JSONObject().put("id", f.id).put("name", f.name).put("category", f.category.id)
                .put("title", f.remote.title)
                .put("buttons", JSONArray().apply { f.remote.buttons.forEach { put(button(it)) } }),
        )
    }.toString()

    fun read(s: String): List<Favorite> {
        val a = JSONArray(s)
        return List(a.length()) { i ->
            val o = a.getJSONObject(i)
            val b = o.getJSONArray("buttons")
            Favorite(
                o.getString("name"), DeviceCategory.of(o.getString("category")),
                IrRemote(o.getString("title"), List(b.length()) { button(b.getJSONObject(it)) }), o.getString("id"),
            )
        }
    }

    private fun button(b: IrButton) = JSONObject().put("name", b.name).apply {
        when (val s = b.signal) {
            is IrSignal.Parsed -> put("protocol", s.protocol).put("address", s.address).put("command", s.command)
            is IrSignal.Raw -> put("frequency", s.frequency).put("duty", s.duty.toDouble())
                .put("timings", JSONArray(s.timings))
        }
    }

    private fun button(o: JSONObject): IrButton {
        val s = if (o.has("protocol")) {
            IrSignal.Parsed(o.getString("protocol"), o.getLong("address"), o.getLong("command"))
        } else {
            val t = o.getJSONArray("timings")
            IrSignal.Raw(o.getInt("frequency"), o.getDouble("duty").toFloat(), List(t.length()) { t.getInt(it) })
        }
        return IrButton(o.getString("name"), s)
    }
}
