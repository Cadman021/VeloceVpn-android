package com.cadman.veloce

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.util.Log
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Stores credentials in SharedPreferences encrypted with a key held by the
 * Android Keystore. Two independent entries are kept:
 * - the last Xray config, so the tile/boot receiver can reconnect;
 * - the user's custom servers (share links contain passwords).
 *
 * Nothing is ever written in plaintext. The legacy plaintext config key is
 * only read once for migration and removed as soon as it is rewritten.
 */
object SecureConfigStore {
    private const val TAG = "VeloceSecurePrefs"
    private const val PREFS = "veloce_vpn_prefs"
    private const val KEY_ENCRYPTED = "last_xray_config_enc"
    private const val KEY_LEGACY = "last_xray_config"
    private const val KEY_CUSTOM_SERVERS = "custom_servers_enc"
    private const val KEYSTORE = "AndroidKeyStore"
    private const val KEY_ALIAS = "veloce_config_key"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val IV_LENGTH = 12

    fun save(context: Context, config: String) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        try {
            prefs
                .edit()
                .putString(KEY_ENCRYPTED, Base64.encodeToString(encrypt(config), Base64.NO_WRAP))
                .remove(KEY_LEGACY)
                .apply()
        } catch (e: Exception) {
            // Do not silently write credentials in plaintext. The current
            // connection still works; only tile reconnects lose the cache.
            Log.w(TAG, "saving encrypted config failed: ${e.javaClass.simpleName}")
        }
    }

    fun read(context: Context): String? {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        val encoded = prefs.getString(KEY_ENCRYPTED, null)
        if (encoded != null) {
            try {
                return decrypt(encoded)
            } catch (e: Exception) {
                Log.w(TAG, "reading encrypted config failed: ${e.javaClass.simpleName}")
                prefs.edit().remove(KEY_ENCRYPTED).apply()
            }
        }

        // Migration path for builds that stored the config as plaintext.
        val legacy = prefs.getString(KEY_LEGACY, null) ?: return null
        save(context, legacy)
        prefs.edit().remove(KEY_LEGACY).apply()
        return legacy
    }

    /** Returns false when the Keystore rejected the write. */
    fun saveCustomServers(context: Context, payload: String): Boolean =
        try {
            val encoded = Base64.encodeToString(encrypt(payload), Base64.NO_WRAP)
            // commit() is intentional: the caller reports success to Dart and
            // the list must survive a process kill right after the import.
            context
                .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_CUSTOM_SERVERS, encoded)
                .commit()
        } catch (e: Exception) {
            Log.w(TAG, "saving custom servers failed: ${e.javaClass.simpleName}")
            false
        }

    fun readCustomServers(context: Context): String? {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val encoded = prefs.getString(KEY_CUSTOM_SERVERS, null) ?: return null
        return try {
            decrypt(encoded)
        } catch (e: Exception) {
            // A rotated/invalidated Keystore key makes this entry permanently
            // unreadable; drop it instead of logging on every launch.
            Log.w(TAG, "reading custom servers failed: ${e.javaClass.simpleName}")
            prefs.edit().remove(KEY_CUSTOM_SERVERS).apply()
            null
        }
    }

    /** Drops the cached last config so the tile cannot reconnect to it. */
    fun clearLastConfig(context: Context) {
        context
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .remove(KEY_ENCRYPTED)
            .remove(KEY_LEGACY)
            .apply()
    }

    fun clearCustomServers(context: Context) {
        context
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .remove(KEY_CUSTOM_SERVERS)
            .apply()
    }

    fun clear(context: Context) {
        context
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .remove(KEY_ENCRYPTED)
            .remove(KEY_LEGACY)
            .remove(KEY_CUSTOM_SERVERS)
            .apply()
    }

    private fun encrypt(plaintext: String): ByteArray {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
        val iv = cipher.iv
        val encrypted = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
        val packed = ByteArray(iv.size + encrypted.size)
        System.arraycopy(iv, 0, packed, 0, iv.size)
        System.arraycopy(encrypted, 0, packed, iv.size, encrypted.size)
        return packed
    }

    private fun decrypt(encoded: String): String {
        val packed = Base64.decode(encoded, Base64.NO_WRAP)
        require(packed.size > IV_LENGTH) { "ciphertext too short" }
        val iv = packed.copyOfRange(0, IV_LENGTH)
        val encrypted = packed.copyOfRange(IV_LENGTH, packed.size)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(128, iv))
        return String(cipher.doFinal(encrypted), Charsets.UTF_8)
    }

    private fun getOrCreateKey(): SecretKey {
        val keyStore = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        (keyStore.getEntry(KEY_ALIAS, null) as? KeyStore.SecretKeyEntry)
            ?.let { return it.secretKey }

        val generator =
            KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
        generator.init(
            KeyGenParameterSpec
                .Builder(
                    KEY_ALIAS,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return generator.generateKey()
    }
}