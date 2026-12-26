package com.budget.tracker_app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONObject
import java.io.File
import java.security.KeyFactory
import java.security.KeyStore
import java.security.PrivateKey
import java.security.Signature
import java.security.spec.PKCS8EncodedKeySpec
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * The person's own Enable Banking key (.pem). Kept encrypted by a key that never leaves Android's Keystore, in the
 * folder Android leaves out of backups. The Flutter side can only ask for a signed one-hour token, never for the key.
 */
object BankKey {
    private const val ALIAS = "psBankKey"
    private fun file(c: Context) = File(c.noBackupFilesDir, "bank.key")
    private fun store() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun secret(): SecretKey = (store().getKey(ALIAS, null) as SecretKey?)
        ?: KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).build())
            generateKey()
        }

    fun has(c: Context) = file(c).exists()

    /** False when the text isn't a private key of the kind Enable Banking makes in the browser (PKCS#8, RSA). */
    fun save(c: Context, pem: String): Boolean {
        val der = runCatching { pkcs8(pem).also { rsa(it) } }.getOrNull() ?: return false
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, secret()) }
        file(c).writeBytes(cipher.iv + cipher.doFinal(der)) // the iv is always 12 bytes
        return true
    }

    fun clear(c: Context) { file(c).delete(); runCatching { store().deleteEntry(ALIAS) } }

    /** The token every request carries; null when there is no key (or it can't be read any more). */
    fun token(c: Context, appId: String): String? = runCatching {
        val saved = file(c).readBytes()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            .apply { init(Cipher.DECRYPT_MODE, secret(), GCMParameterSpec(128, saved, 0, 12)) }
        jwt(rsa(cipher.doFinal(saved, 12, saved.size - 12)), appId, System.currentTimeMillis() / 1000)
    }.getOrNull()

    private fun pkcs8(pem: String): ByteArray {
        val body = Regex("-----BEGIN PRIVATE KEY-----(.*?)-----END PRIVATE KEY-----", RegexOption.DOT_MATCHES_ALL).find(pem)!!
        return Base64.decode(body.groupValues[1], Base64.DEFAULT)
    }

    private fun rsa(der: ByteArray): PrivateKey = KeyFactory.getInstance("RSA").generatePrivate(PKCS8EncodedKeySpec(der))

    private fun jwt(key: PrivateKey, appId: String, now: Long): String {
        fun b64(b: ByteArray) = Base64.encodeToString(b, Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP)
        val head = JSONObject().put("typ", "JWT").put("alg", "RS256").put("kid", appId)
        // a minute back: the phone's clock may be a little ahead
        val body = JSONObject().put("iss", "enablebanking.com").put("aud", "api.enablebanking.com").put("iat", now - 60).put("exp", now + 3600)
        val text = b64(head.toString().toByteArray()) + "." + b64(body.toString().toByteArray())
        val sign = Signature.getInstance("SHA256withRSA").apply { initSign(key); update(text.toByteArray()) }.sign()
        return text + "." + b64(sign)
    }
}
