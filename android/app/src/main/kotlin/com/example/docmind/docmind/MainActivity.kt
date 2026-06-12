package com.example.docmind.docmind

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.chaquo.python.Python
import com.chaquo.python.android.AndroidPlatform

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.example.docmind/parser"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "parsePdf" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("INVALID_ARGUMENT", "Path is null", null)
                        return@setMethodCallHandler
                    }
                    try {
                        if (!Python.isStarted()) {
                            Python.start(AndroidPlatform(this))
                        }
                        val py = Python.getInstance()
                        val pyModule = py.getModule("parser")
                        val pyFunc = pyModule.get("parse_pdf_layout")
                        val pyResult = pyFunc?.call(path)
                        val jsonString = pyResult?.toString()
                        
                        if (jsonString != null) {
                            result.success(jsonString)
                        } else {
                            result.error("PARSING_ERROR", "Failed to parse PDF: Python returned null", null)
                        }
                    } catch (e: Exception) {
                        result.error("NATIVE_ERROR", e.message, e.stackTraceToString())
                    }
                }
                "ocrImage" -> {
                    val path = call.argument<String>("path")
                    val language = call.argument<String>("language") ?: "eng"
                    // Placeholder for Tesseract OCR extraction
                    result.success(mapOf(
                        "status" to "success",
                        "text" to "DocMind Sample OCR Text for $path in $language",
                        "confidence" to 95.0
                    ))
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }
}
