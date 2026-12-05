package com.smart_money_tracker

import android.os.Build
import android.os.Bundle
import android.window.SplashScreenView
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.googlemobileads.GoogleMobileAdsPlugin

class MainActivity : FlutterFragmentActivity() {
    private val DAILY_SUMMARY_CHANNEL = "com.smart_money_tracker/daily_summary"
    private var splashScreenView: SplashScreenView? = null
    private var isFlutterUiDisplayed = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            splashScreen.setOnExitAnimationListener { view ->
                if (isFlutterUiDisplayed) {
                    view.remove()
                } else {
                    splashScreenView = view
                }
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        flutterEngine.renderer.addIsDisplayingFlutterUiListener(object : FlutterUiDisplayListener {
            override fun onFlutterUiDisplayed() {
                isFlutterUiDisplayed = true
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    splashScreenView?.remove()
                    splashScreenView = null
                }
            }

            override fun onFlutterUiNoLongerDisplayed() {}
        })
        
        // Register NativeAdFactory for custom Native Ads display
        GoogleMobileAdsPlugin.registerNativeAdFactory(
            flutterEngine,
            "listTile",
            ListTileNativeAdFactory(this)
        )

        // Initialize exact native AlarmManager daily summary schedule
        DailySummaryReceiver.scheduleNextAlarm(this)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DAILY_SUMMARY_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "scheduleDailySummary" -> {
                    DailySummaryReceiver.scheduleNextAlarm(this)
                    result.success(true)
                }
                "cancelDailySummary" -> {
                    DailySummaryReceiver.cancelAlarm(this)
                    result.success(true)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        super.cleanUpFlutterEngine(flutterEngine)
        GoogleMobileAdsPlugin.unregisterNativeAdFactory(flutterEngine, "listTile")
    }
}
