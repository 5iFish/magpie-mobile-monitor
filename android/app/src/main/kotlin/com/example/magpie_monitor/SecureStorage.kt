package com.magpie.mobilemonitor

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal class SecureStorage(private val context: Context) {
    private val channelName = "magpie.mobile/secure-storage"
    private val keyAlias = "magpie_mobile_gateway_key"
    private val preferencesName = "magpie_mobile_secrets"

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, channelName)
            .setMethodCallHandler { call, result ->
                try {
                    val reference = call.argument<String>("reference")
                    if (reference.isNullOrBlank()) {
                        result.error("invalid_reference", "网关密钥引用无效", null)
                        return@setMethodCallHandler
                    }
                    when (call.method) {
                        "read" -> result.success(readSecret(reference))
                        "write" -> {
                            val value = call.argument<String>("value")
                            if (value.isNullOrEmpty()) {
                                result.error("invalid_secret", "网关密钥不能为空", null)
                            } else {
                                writeSecret(reference, value)
                                result.success(null)
                            }
                        }
                        "delete" -> {
                            deleteSecret(reference)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("secure_storage_error", "无法访问 Android Keystore", null)
                }
            }
    }

    private fun readSecret(reference: String): String? {
        val encoded = context.getSharedPreferences(preferencesName, Context.MODE_PRIVATE)
            .getString(reference, null) ?: return null
        val payload = Base64.decode(encoded, Base64.NO_WRAP)
        val ivSize = 12
        if (payload.size <= ivSize) {
            throw IllegalStateException("Encrypted value is incomplete")
        }
        val iv = payload.copyOfRange(0, ivSize)
        val encrypted = payload.copyOfRange(ivSize, payload.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, secretKey(), GCMParameterSpec(128, iv))
        return String(cipher.doFinal(encrypted), StandardCharsets.UTF_8)
    }

    private fun writeSecret(reference: String, value: String) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, secretKey())
        val encrypted = cipher.doFinal(value.toByteArray(StandardCharsets.UTF_8))
        val payload = cipher.iv + encrypted
        val stored = Base64.encodeToString(payload, Base64.NO_WRAP)
        val saved = context.getSharedPreferences(preferencesName, Context.MODE_PRIVATE)
            .edit()
            .putString(reference, stored)
            .commit()
        if (!saved) {
            throw IllegalStateException("Unable to persist encrypted value")
        }
    }

    private fun deleteSecret(reference: String) {
        val saved = context.getSharedPreferences(preferencesName, Context.MODE_PRIVATE)
            .edit()
            .remove(reference)
            .commit()
        if (!saved) {
            throw IllegalStateException("Unable to remove encrypted value")
        }
    }

    private fun secretKey(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = keyStore.getKey(keyAlias, null) as? SecretKey
        if (existing != null) {
            return existing
        }

        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            "AndroidKeyStore",
        )
        generator.init(
            KeyGenParameterSpec.Builder(
                keyAlias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
                .build(),
        )
        return generator.generateKey()
    }
}
