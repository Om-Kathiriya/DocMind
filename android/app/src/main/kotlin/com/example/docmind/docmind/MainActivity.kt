package com.example.docmind.docmind

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.example.docmind/parser"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "parsePdf" -> {
                    val path = call.argument<String>("path")
                    // Placeholder for PDF extraction (PyMuPDF / OpenDataLoader in subsequent phases)
                    result.success(mapOf(
                        "status" to "success",
                        "path" to path,
                        "pages" to listOf(
                            mapOf("page" to 1, "text" to "DocMind Sample Digital Page Content")
                        )
                    ))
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
