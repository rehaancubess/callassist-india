package com.xcelaudit.callassist

import android.app.Application
import android.os.Bundle
import com.google.firebase.FirebaseApp
import com.google.firebase.auth.FirebaseAuth
import com.hiennv.flutter_callkit_incoming.CallkitEventCallback
import com.hiennv.flutter_callkit_incoming.FlutterCallkitIncomingPlugin
import org.json.JSONObject
import java.net.URL
import javax.net.ssl.HttpsURLConnection

class CallAssistApplication : Application(), CallkitEventCallback {
    override fun onCreate() {
        super.onCreate()
        FlutterCallkitIncomingPlugin.registerEventCallback(this)
    }

    override fun onCallEvent(event: CallkitEventCallback.CallEvent, callData: Bundle) {
        if (event.name !in listOf("DECLINE", "END")) return
        val id = callData.getString("EXTRA_CALLKIT_ID") ?: return
        val base = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
            .getString("flutter.account.apiUrl", null) ?: return
        if (!base.startsWith("https://") || FirebaseApp.getApps(this).isEmpty()) return
        FirebaseAuth.getInstance().currentUser?.getIdToken(false)?.addOnSuccessListener { result ->
            val token = result.token ?: return@addOnSuccessListener
            Thread {
                var connection: HttpsURLConnection? = null
                try {
                    connection = URL("$base/v1/calls/action").openConnection() as HttpsURLConnection
                    connection.requestMethod = "POST"
                    connection.connectTimeout = 10000
                    connection.readTimeout = 10000
                    connection.setRequestProperty("Authorization", "Bearer $token")
                    connection.setRequestProperty("Content-Type", "application/json")
                    connection.doOutput = true
                    connection.outputStream.use { it.write(JSONObject(mapOf("id" to id.lowercase(), "action" to "end")).toString().toByteArray()) }
                    connection.inputStream.close()
                } catch (_: Exception) {
                    // Server ring expiry still bounds the call if offline.
                } finally { connection?.disconnect() }
            }.start()
        }
    }
}
