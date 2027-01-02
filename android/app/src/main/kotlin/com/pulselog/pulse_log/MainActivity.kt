package com.pulselog.pulse_log

import android.content.Intent
import android.content.pm.ApplicationInfo
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val privacyChannel = "com.pulselog/privacy"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Release 构建默认开启防截屏与多任务后台缩略图遮盖，避免病历隐私泄露；
        // Debug 调试阶段允许截屏预览与 UI 检查（仍可通过设置开关手动启用）。
        val isDebuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        if (!isDebuggable) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.pulselog/support")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "buildInfo" -> {
                        @Suppress("DEPRECATION")
                        val info = packageManager.getPackageInfo(packageName, 0)
                        @Suppress("DEPRECATION")
                        val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
                        result.success(mapOf(
                            "version" to info.versionName,
                            "build" to code,
                            "sdk" to Build.VERSION.SDK_INT,
                            "abi" to Build.SUPPORTED_ABIS.firstOrNull()
                        ))
                    }
                    "openProject" -> {
                        val link = call.arguments as? String ?: ""
                        val root = "https://github.com/520jiyue/PulseLog/"
                        val path = link.removePrefix(root)
                        if (!link.startsWith(root) || !path.matches(Regex(
                            """releases|issues/new|releases/tag/v?\d+\.\d+\.\d+|releases/download/v?\d+\.\d+\.\d+/PulseLog-v?\d+\.\d+\.\d+-android\.apk"""
                        ))) {
                            result.error("invalid", "Unsupported project link", null)
                        } else {
                            try {
                                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(link)))
                                result.success(null)
                            } catch (_: android.content.ActivityNotFoundException) {
                                result.error("no_browser", "No handler", null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, privacyChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecureScreen" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
