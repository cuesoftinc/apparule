package io.cuesoft.apparule

import android.content.Context
import android.os.SystemClock
import com.google.android.gms.tasks.Task
import com.google.android.play.core.integrity.IntegrityManagerFactory
import com.google.android.play.core.integrity.StandardIntegrityException
import com.google.android.play.core.integrity.StandardIntegrityManager
import com.google.android.play.core.integrity.StandardIntegrityManager.PrepareIntegrityTokenRequest
import com.google.android.play.core.integrity.StandardIntegrityManager.StandardIntegrityTokenProvider
import com.google.android.play.core.integrity.StandardIntegrityManager.StandardIntegrityTokenRequest
import com.google.android.play.core.integrity.model.StandardIntegrityErrorCode
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs

// Play Integrity standard tokens for lib/src/features/auth/data/play_integrity.dart.
class PlayIntegrityChannel(context: Context) : MethodChannel.MethodCallHandler {
    private val manager: StandardIntegrityManager =
        IntegrityManagerFactory.createStandard(context.applicationContext)
    private var provider: Task<StandardIntegrityTokenProvider>? = null
    private var providerProject = 0L
    private var preparedAt = 0L

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val project = call.argument<Number>("cloudProjectNumber")?.toLong()
        if (project == null || project <= 0L) {
            result.error(NOT_CONFIGURED, null, null)
            return
        }
        when (call.method) {
            "prepare" -> prepare(project).addOnCompleteListener { result.success(null) }
            "request" -> {
                val hash = call.argument<String>("requestHash")
                if (hash.isNullOrEmpty()) {
                    result.error("REQUEST_HASH_MISSING", null, null)
                } else {
                    request(project, hash, result, retry = true)
                }
            }
            else -> result.notImplemented()
        }
    }

    // Reuses the provider; a failed one is prepared again at most every 15 s (Play allows 5 a minute).
    private fun prepare(project: Long): Task<StandardIntegrityTokenProvider> {
        val current = provider
        val now = SystemClock.elapsedRealtime()
        if (current != null && project == providerProject) {
            val usable = !current.isComplete || current.isSuccessful
            if (usable || now - preparedAt < MIN_PREPARE_GAP_MS) return current
        }
        preparedAt = now
        providerProject = project
        val request = PrepareIntegrityTokenRequest.builder().setCloudProjectNumber(project).build()
        return manager.prepareIntegrityToken(request).also { provider = it }
    }

    private fun request(project: Long, hash: String, result: MethodChannel.Result, retry: Boolean) {
        val prepared = prepare(project)
        prepared.addOnCompleteListener { done ->
            if (!done.isSuccessful) {
                result.error(errorName(done.exception), null, null)
                return@addOnCompleteListener
            }
            val request = StandardIntegrityTokenRequest.builder().setRequestHash(hash).build()
            done.result.request(request)
                .addOnSuccessListener { token -> result.success(token.token()) }
                .addOnFailureListener { error ->
                    val expired = (error as? StandardIntegrityException)?.errorCode ==
                        StandardIntegrityErrorCode.INTEGRITY_TOKEN_PROVIDER_INVALID
                    if (expired && provider === prepared) provider = null
                    if (expired && retry) {
                        request(project, hash, result, retry = false)
                    } else {
                        result.error(errorName(error), null, null)
                    }
                }
        }
    }

    private fun errorName(error: Exception?): String {
        val code = (error as? StandardIntegrityException)?.errorCode ?: return "UNKNOWN_ERROR"
        return when (code) {
            StandardIntegrityErrorCode.API_NOT_AVAILABLE -> "API_NOT_AVAILABLE"
            StandardIntegrityErrorCode.PLAY_STORE_NOT_FOUND -> "PLAY_STORE_NOT_FOUND"
            StandardIntegrityErrorCode.NETWORK_ERROR -> "NETWORK_ERROR"
            StandardIntegrityErrorCode.APP_NOT_INSTALLED -> "APP_NOT_INSTALLED"
            StandardIntegrityErrorCode.PLAY_SERVICES_NOT_FOUND -> "PLAY_SERVICES_NOT_FOUND"
            StandardIntegrityErrorCode.APP_UID_MISMATCH -> "APP_UID_MISMATCH"
            StandardIntegrityErrorCode.TOO_MANY_REQUESTS -> "TOO_MANY_REQUESTS"
            StandardIntegrityErrorCode.CANNOT_BIND_TO_SERVICE -> "CANNOT_BIND_TO_SERVICE"
            StandardIntegrityErrorCode.GOOGLE_SERVER_UNAVAILABLE -> "GOOGLE_SERVER_UNAVAILABLE"
            StandardIntegrityErrorCode.PLAY_STORE_VERSION_OUTDATED -> "PLAY_STORE_VERSION_OUTDATED"
            StandardIntegrityErrorCode.PLAY_SERVICES_VERSION_OUTDATED -> "PLAY_SERVICES_VERSION_OUTDATED"
            StandardIntegrityErrorCode.CLOUD_PROJECT_NUMBER_IS_INVALID -> "CLOUD_PROJECT_NUMBER_IS_INVALID"
            StandardIntegrityErrorCode.REQUEST_HASH_TOO_LONG -> "REQUEST_HASH_TOO_LONG"
            StandardIntegrityErrorCode.CLIENT_TRANSIENT_ERROR -> "CLIENT_TRANSIENT_ERROR"
            StandardIntegrityErrorCode.INTEGRITY_TOKEN_PROVIDER_INVALID -> "INTEGRITY_TOKEN_PROVIDER_INVALID"
            StandardIntegrityErrorCode.INTERNAL_ERROR -> "INTERNAL_ERROR"
            else -> "ERROR_CODE_${abs(code)}"
        }
    }

    companion object {
        const val CHANNEL = "io.cuesoft.apparule/play_integrity"
        private const val NOT_CONFIGURED = "NOT_CONFIGURED"
        private const val MIN_PREPARE_GAP_MS = 15_000L
    }
}
