package com.blubberandbyte.waddlewars.revenuecat

import android.content.pm.ApplicationInfo
import com.revenuecat.purchases.Purchases
import com.revenuecat.purchases.PurchasesConfiguration
import com.revenuecat.purchases.PurchaseParams
import com.revenuecat.purchases.getOfferingsWith
import com.revenuecat.purchases.getCustomerInfoWith
import com.revenuecat.purchases.logInWith
import com.revenuecat.purchases.purchaseWith
import com.revenuecat.purchases.restorePurchasesWith
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import org.json.JSONObject

/** Official SDK transport. Shared Godot client reconciles grants server-side. */
class WaddleRevenueCat(godot: Godot) : GodotPlugin(godot) {
    private var configuredKey: String? = null
    private var account = ""
    private var offeringID = ""
    private var products = emptyMap<String, String>()
    private val packages = mutableMapOf<String, com.revenuecat.purchases.Package>()
    private var busy = false

    override fun getPluginName() = "WaddleRevenueCat"
    override fun getPluginSignals() = setOf(SignalInfo("completed", String::class.java))

    @UsedByGodot
    fun dispatch(serialized: String) {
        val request = try { JSONObject(serialized) } catch (_: Exception) { return }
        val id = request.optString("request_id")
        if (id.isEmpty()) return
        val currentActivity = activity
        if (currentActivity == null) { reply(id, false, "activity_unavailable"); return }
        currentActivity.runOnUiThread {
            if (busy) { reply(id, false, "sdk_busy", release = false); return@runOnUiThread }
            busy = true
            try {
                when (request.optString("operation")) {
                    "configure" -> {
                        val config = request.getJSONObject("config")
                        val key = config.getString("api_key")
                        val user = config.getString("app_user_id")
                        val offering = config.getString("offering_id")
                        val mapping = config.getJSONObject("products")
                        val isDebug = currentActivity.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
                        if (user.isEmpty() || offering.isEmpty() || mapping.length() == 0 ||
                            !(key.startsWith("goog_") || key.startsWith("test_"))) {
                            reply(id, false, "invalid_configuration"); return@runOnUiThread
                        }
                        if (key.startsWith("test_") && !isDebug) {
                            reply(id, false, "test_store_requires_debug"); return@runOnUiThread
                        }
                        if (configuredKey != null && configuredKey != key) {
                            reply(id, false, "sdk_key_change_requires_restart"); return@runOnUiThread
                        }
                        packages.clear()
                        fun configured() {
                            if (Purchases.sharedInstance.appUserID != user) { reply(id, false, "account_mismatch"); return }
                            account = user
                            offeringID = offering
                            products = mapping.keys().asSequence().associateWith { mapping.getString(it) }
                            reply(id, true)
                        }
                        if (configuredKey == null) {
                            Purchases.configure(PurchasesConfiguration.Builder(currentActivity, key).appUserID(user).build())
                            configuredKey = key
                            configured()
                        } else if (Purchases.sharedInstance.appUserID != user) {
                            Purchases.sharedInstance.logInWith(user,
                                onError = { reply(id, false, "sdk_error") },
                                onSuccess = { _, _ -> configured() })
                        } else configured()
                    }
                    "offerings" -> {
                        if (!ready()) { reply(id, false, "not_configured"); return@runOnUiThread }
                        Purchases.sharedInstance.getOfferingsWith(
                            onError = { reply(id, false, "sdk_error") },
                            onSuccess = { offerings ->
                                val offering = offerings.all[offeringID]
                                if (offering == null) reply(id, false, "offering_unavailable")
                                else {
                                    packages.clear()
                                    val prices = JSONObject()
                                    for ((catalogID, productID) in products) {
                                        val item = offering.availablePackages.firstOrNull {
                                            it.identifier == catalogID && it.product.id == productID
                                        } ?: continue
                                        packages[catalogID] = item
                                        prices.put(catalogID, item.product.price.formatted)
                                    }
                                    reply(id, true, fields = JSONObject().put("prices", prices))
                                }
                            })
                    }
                    "purchase" -> {
                        val item = packages[request.optString("product_id")]
                        if (!ready() || item == null) { reply(id, false, "package_unavailable"); return@runOnUiThread }
                        Purchases.sharedInstance.purchaseWith(PurchaseParams.Builder(currentActivity, item).build(),
                            onError = { _, cancelled -> reply(id, false, "sdk_error", JSONObject().put("cancelled", cancelled)) },
                            onSuccess = { _, _ -> reply(id, true) })
                    }
                    "restore" -> {
                        if (!ready()) { reply(id, false, "not_configured"); return@runOnUiThread }
                        Purchases.sharedInstance.restorePurchasesWith(
                            onError = { reply(id, false, "sdk_error") }, onSuccess = { reply(id, true) })
                    }
                    "customer_info" -> {
                        if (!ready()) { reply(id, false, "not_configured"); return@runOnUiThread }
                        Purchases.sharedInstance.getCustomerInfoWith(
                            onError = { reply(id, false, "sdk_error") }, onSuccess = { reply(id, true) })
                    }
                    else -> reply(id, false, "invalid_operation")
                }
            } catch (_: Exception) { reply(id, false, "sdk_error") }
        }
    }

    private fun ready() = configuredKey != null && account.isNotEmpty() && Purchases.sharedInstance.appUserID == account

    private fun reply(id: String, ok: Boolean, error: String? = null,
                      fields: JSONObject = JSONObject(), release: Boolean = true) {
        if (release) busy = false
        fields.put("request_id", id).put("ok", ok)
        if (error != null) fields.put("error", error)
        emitSignal("completed", fields.toString())
    }
}
