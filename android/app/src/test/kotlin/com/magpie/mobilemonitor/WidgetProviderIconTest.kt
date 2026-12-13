package com.magpie.mobilemonitor

import org.junit.Assert.assertEquals
import org.junit.Test

class WidgetProviderIconTest {
    @Test fun aliasesAndCaseUseTheExistingProviderBrandMappings() {
        assertEquals(R.drawable.widget_provider_openai, WidgetProviderIcon.resource("plugin:OPENAI/gpt-4o"))
        assertEquals(R.drawable.widget_provider_gemini, WidgetProviderIcon.resource("Google Vertex Gemini"))
        assertEquals(R.drawable.widget_provider_antigravity, WidgetProviderIcon.resource("AGY"))
        assertEquals(R.drawable.widget_provider_claude, WidgetProviderIcon.resource("Claude"))
        assertEquals(R.drawable.widget_provider_anthropic, WidgetProviderIcon.resource("Anthropic"))
    }

    @Test fun unknownAndEmptyProvidersAlwaysHaveAnIconAndReadableFallback() {
        assertEquals(R.drawable.widget_provider_generic, WidgetProviderIcon.resource("  Other Model Hub  "))
        assertEquals("Other Model Hub", WidgetProviderIcon.label("  Other Model Hub  "))
        assertEquals(R.drawable.widget_provider_generic, WidgetProviderIcon.resource("  "))
        assertEquals("等待上游", WidgetProviderIcon.label(null))
    }
}
