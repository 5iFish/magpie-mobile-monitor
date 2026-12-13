package com.magpie.mobilemonitor

import java.util.Locale

internal object WidgetProviderIcon {
    private val resources = mapOf(
        "agy" to R.drawable.widget_provider_antigravity,
        "anthropic" to R.drawable.widget_provider_anthropic,
        "antigravity" to R.drawable.widget_provider_antigravity,
        "ark" to R.drawable.widget_provider_volcengine,
        "aws" to R.drawable.widget_provider_bedrock,
        "azure" to R.drawable.widget_provider_azure,
        "azureai" to R.drawable.widget_provider_azure,
        "bailian" to R.drawable.widget_provider_qwen,
        "bedrock" to R.drawable.widget_provider_bedrock,
        "chatgpt" to R.drawable.widget_provider_openai,
        "claude" to R.drawable.widget_provider_claude,
        "cloudflare" to R.drawable.widget_provider_cloudflare,
        "codex" to R.drawable.widget_provider_codex,
        "cohere" to R.drawable.widget_provider_cohere,
        "copilot" to R.drawable.widget_provider_githubcopilot,
        "deepseek" to R.drawable.widget_provider_deepseek,
        "dashscope" to R.drawable.widget_provider_qwen,
        "doubao" to R.drawable.widget_provider_volcengine,
        "fireworks" to R.drawable.widget_provider_fireworks,
        "gemini" to R.drawable.widget_provider_gemini,
        "github" to R.drawable.widget_provider_githubcopilot,
        "glm" to R.drawable.widget_provider_zhipu,
        "google" to R.drawable.widget_provider_gemini,
        "grok" to R.drawable.widget_provider_xai,
        "groq" to R.drawable.widget_provider_groq,
        "kimi" to R.drawable.widget_provider_kimi,
        "minimax" to R.drawable.widget_provider_minimax,
        "mistral" to R.drawable.widget_provider_mistral,
        "moonshot" to R.drawable.widget_provider_moonshot,
        "ollama" to R.drawable.widget_provider_ollama,
        "openai" to R.drawable.widget_provider_openai,
        "openrouter" to R.drawable.widget_provider_openrouter,
        "perplexity" to R.drawable.widget_provider_perplexity,
        "qwen" to R.drawable.widget_provider_qwen,
        "siliconcloud" to R.drawable.widget_provider_siliconcloud,
        "siliconflow" to R.drawable.widget_provider_siliconcloud,
        "stepfun" to R.drawable.widget_provider_stepfun,
        "together" to R.drawable.widget_provider_together,
        "vertex" to R.drawable.widget_provider_vertexai,
        "vertexai" to R.drawable.widget_provider_vertexai,
        "volcengine" to R.drawable.widget_provider_volcengine,
        "xai" to R.drawable.widget_provider_xai,
        "zhipu" to R.drawable.widget_provider_zhipu,
    )

    fun resource(provider: String?): Int {
        val normalized = provider.orEmpty().trim().lowercase(Locale.ROOT)
            .removePrefix("plugin:").removePrefix("plugin/")
        if (normalized.isEmpty()) return R.drawable.widget_provider_generic
        val tokens = normalized.split(Regex("[^a-z0-9]+"))
        return (listOf(normalized) + tokens).firstNotNullOfOrNull(resources::get)
            ?: R.drawable.widget_provider_generic
    }

    fun monochrome(resource: Int): Boolean = resource in setOf(
        R.drawable.widget_provider_generic, R.drawable.widget_provider_anthropic,
        R.drawable.widget_provider_openai, R.drawable.widget_provider_openrouter,
        R.drawable.widget_provider_ollama, R.drawable.widget_provider_groq,
        R.drawable.widget_provider_kimi, R.drawable.widget_provider_moonshot, R.drawable.widget_provider_xai,
        R.drawable.widget_provider_githubcopilot, R.drawable.widget_provider_stepfun,
    )

    fun label(provider: String?): String = provider?.trim()?.takeIf(String::isNotEmpty) ?: "等待上游"
}
