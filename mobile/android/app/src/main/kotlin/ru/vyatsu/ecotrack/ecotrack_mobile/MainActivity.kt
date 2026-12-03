package ru.vyatsu.ecotrack.ecotrack_mobile

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var pendingActivityPermissionResult: MethodChannel.Result? = null
    private var pendingOAuthResult: MethodChannel.Result? = null
    private var pendingExpectedRedirectUri: String? = null
    private var pendingExpectedState: String? = null
    private var browserLaunchedAndPaused: Boolean = false

    private val activityRecognitionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        pendingActivityPermissionResult?.success(granted)
        pendingActivityPermissionResult = null
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleOAuthCallbackIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleOAuthCallbackIntent(intent)
    }

    override fun onPause() {
        super.onPause()
        if (pendingOAuthResult != null) {
            browserLaunchedAndPaused = true
        }
    }

    override fun onResume() {
        super.onResume()
        if (browserLaunchedAndPaused && pendingOAuthResult != null) {
            val pending = pendingOAuthResult
            clearPendingOAuth()
            pending?.error("OAUTH_CANCELLED", "OAuth authorization cancelled by user", null)
        }
    }

    override fun onDestroy() {
        if (isFinishing && pendingOAuthResult != null) {
            val pending = pendingOAuthResult
            clearPendingOAuth()
            pending?.error("OAUTH_CANCELLED", "Activity destroyed during OAuth authorization", null)
        }
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "ru.vyatsu.ecotrack/permissions"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestActivityRecognition" -> handleActivityRecognitionRequest(result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "ru.vyatsu.ecotrack/oauth"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "authorize" -> handleOAuthAuthorize(call, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun handleOAuthAuthorize(call: MethodCall, result: MethodChannel.Result) {
        val authUrl = call.argument<String>("url")
        val redirectUri = call.argument<String>("redirectUri")
        val expectedState = call.argument<String>("expectedState")
        if (authUrl.isNullOrBlank() || redirectUri.isNullOrBlank() || expectedState.isNullOrBlank()) {
            result.error("OAUTH_INVALID_ARGS", "Missing required OAuth arguments", null)
            return
        }
        if (pendingOAuthResult != null) {
            result.error("OAUTH_IN_PROGRESS", "OAuth authorization flow already active", null)
            return
        }

        val customTabsExtras = Bundle().apply {
            putBinder("android.support.customtabs.extra.SESSION", null)
        }
        val browserIntent = Intent(Intent.ACTION_VIEW, Uri.parse(authUrl)).apply {
            putExtras(customTabsExtras)
        }

        pendingOAuthResult = result
        pendingExpectedRedirectUri = redirectUri
        pendingExpectedState = expectedState
        browserLaunchedAndPaused = false

        try {
            startActivity(browserIntent)
        } catch (ex: ActivityNotFoundException) {
            clearPendingOAuth()
            result.error("OAUTH_NO_BROWSER", "No browser activity available to open OAuth URL", ex.message)
        }
    }

    private fun handleOAuthCallbackIntent(intent: Intent?) {
        val data = intent?.data ?: return
        val pending = pendingOAuthResult ?: return
        val expectedRaw = pendingExpectedRedirectUri ?: return
        val expectedState = pendingExpectedState ?: return

        val expectedUri = Uri.parse(expectedRaw)
        val schemeMatches = data.scheme.equals(expectedUri.scheme, ignoreCase = true)
        val hostMatches = (data.host ?: "").equals(expectedUri.host ?: "", ignoreCase = true)
        val dataPath = (data.path ?: "").trimEnd('/')
        val expectedPath = (expectedUri.path ?: "").trimEnd('/')
        if (!schemeMatches || !hostMatches || dataPath != expectedPath) {
            return
        }

        clearPendingOAuth()

        val errorParam = data.getQueryParameter("error")
        if (!errorParam.isNullOrBlank()) {
            if (errorParam == "access_denied") {
                pending.error("OAUTH_CANCELLED", "OAuth authorization denied by user", null)
            } else {
                pending.error("OAUTH_PROVIDER_ERROR", errorParam, null)
            }
            return
        }

        val returnedState = data.getQueryParameter("state")
        if (returnedState.isNullOrEmpty() || returnedState != expectedState) {
            pending.error("OAUTH_STATE_MISMATCH", "OAuth state mismatch", null)
            return
        }

        val code = data.getQueryParameter("code")
        if (code.isNullOrEmpty()) {
            pending.error("OAUTH_PKCE_VERIFICATION_FAILED", "Missing authorization code", null)
            return
        }

        val deviceId = data.getQueryParameter("device_id")
        pending.success(
            mapOf(
                "code" to code,
                "state" to returnedState,
                "device_id" to (deviceId ?: "")
            )
        )
    }

    private fun clearPendingOAuth() {
        pendingOAuthResult = null
        pendingExpectedRedirectUri = null
        pendingExpectedState = null
        browserLaunchedAndPaused = false
    }

    private fun handleActivityRecognitionRequest(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success(true)
            return
        }
        val alreadyGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACTIVITY_RECOGNITION
        ) == PackageManager.PERMISSION_GRANTED
        if (alreadyGranted) {
            result.success(true)
            return
        }
        if (pendingActivityPermissionResult != null) {
            result.error(
                "PERMISSION_IN_PROGRESS",
                "Activity recognition permission request already active",
                null
            )
            return
        }
        pendingActivityPermissionResult = result
        activityRecognitionLauncher.launch(Manifest.permission.ACTIVITY_RECOGNITION)
    }
}
