package com.magpie.mobilemonitor

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.net.Uri
import android.os.Bundle

// An older launcher can retain the old configure component across an upgrade.
// Open the same in-app editor; don't create a second form or overwrite the binding.
class MagpieWidgetConfigureActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        if (WidgetStore(this).widgets().contains(id)) {
            val link = Uri.Builder().scheme("magpie-monitor").authority("widget")
                .appendQueryParameter("edit", id.toString()).build()
            startActivity(Intent(this, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(link)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP))
            setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id))
        }
        finish()
    }
}
