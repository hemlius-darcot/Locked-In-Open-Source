package com.dayaura.lock

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.admin.DevicePolicyManager
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.RemoteInput
import io.github.muntashirakon.adb.AbsAdbConnectionManager
import io.github.muntashirakon.adb.AdbStream
import java.io.BufferedReader
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStreamReader
import java.math.BigInteger
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.PrivateKey
import java.security.Signature
import java.security.cert.Certificate
import java.security.cert.CertificateFactory
import java.security.spec.PKCS8EncodedKeySpec
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference

/**
 * Built-in Wireless Debugging (ADB over TLS + SPAKE2+) manager with
 * Shizuku-style Notification inline RemoteInput pairing + software RSA keypair.
 */
object LocalWirelessAdbHelper {
    private const val TAG = "DayAuraWirelessAdb"
    private const val PAIRING_SERVICE = "_adb-tls-pairing._tcp."
    const val CONNECT_SERVICE = "_adb-tls-connect._tcp."

    const val NOTIFICATION_CHANNEL_ID = "dayaura_adb_pairing_v2"
    const val NOTIFICATION_ID = 9091
    const val KEY_PAIRING_CODE = "key_pairing_code"
    const val ACTION_PAIR_FROM_NOTIFICATION = "com.dayaura.lock.ACTION_PAIR_FROM_NOTIFICATION"

    @Volatile
    private var cachedPairingHost: String? = null

    @Volatile
    private var cachedPairingPort: Int = 0

    @Volatile
    private var cachedConnectHost: String? = null

    @Volatile
    private var cachedConnectPort: Int = 0

    @Volatile
    private var isBanglaSession: Boolean = false

    private val isListeningMdns = AtomicBoolean(false)

    private var activeNsdManager: NsdManager? = null
    private var activePairingListener: NsdManager.DiscoveryListener? = null
    private var activeConnectListener: NsdManager.DiscoveryListener? = null
    private var activeMulticastLock: WifiManager.MulticastLock? = null

    @Volatile
    var lastStatusMessage: String? = null

    @Volatile
    var lastStatusIsError: Boolean = false

    @Volatile
    var lastNeedsAccountRemoval: Boolean = false

    @Volatile
    var lastNeedsUserRemoval: Boolean = false

    @Volatile
    var lastPairedSuccess: Boolean = false

    /**
     * Pure-Kotlin DER X.509 v3 self-signed certificate builder so we never touch
     * AndroidKeyStore during Conscrypt TLSv1.3 RSA-PSS handshakes.
     */
    private object DerCertBuilder {
        private val OID_SHA256_WITH_RSA = byteArrayOf(
            0x06, 0x09, 0x2A, 0x86.toByte(), 0x48, 0x86.toByte(),
            0xF7.toByte(), 0x0D, 0x01, 0x01, 0x0B
        )
        private val OID_COMMON_NAME = byteArrayOf(0x06, 0x03, 0x55, 0x04, 0x03)
        private val NULL_TAG = byteArrayOf(0x05, 0x00)

        private fun derTag(tag: Int, content: ByteArray): ByteArray {
            val out = ByteArrayOutputStream()
            out.write(tag)
            val len = content.size
            if (len < 128) {
                out.write(len)
            } else {
                val lenBytes = BigInteger.valueOf(len.toLong()).toByteArray()
                val start = if (lenBytes[0].toInt() == 0) 1 else 0
                val count = lenBytes.size - start
                out.write(0x80 or count)
                out.write(lenBytes, start, count)
            }
            out.write(content)
            return out.toByteArray()
        }

        private fun derSeq(vararg items: ByteArray): ByteArray {
            val out = ByteArrayOutputStream()
            for (item in items) out.write(item)
            return derTag(0x30, out.toByteArray())
        }

        private fun derSet(vararg items: ByteArray): ByteArray {
            val out = ByteArrayOutputStream()
            for (item in items) out.write(item)
            return derTag(0x31, out.toByteArray())
        }

        private fun derInt(value: BigInteger): ByteArray =
            derTag(0x02, value.toByteArray())

        private fun derBitString(bytes: ByteArray): ByteArray {
            val out = ByteArrayOutputStream()
            out.write(0x00) // unused bits = 0
            out.write(bytes)
            return derTag(0x03, out.toByteArray())
        }

        fun generateSelfSignedCert(privateKey: PrivateKey, publicKeyDer: ByteArray): ByteArray {
            val version = derTag(0xA0, derInt(BigInteger.valueOf(2))) // v3
            val serial = derInt(BigInteger.valueOf(System.currentTimeMillis()))
            val sigAlg = derSeq(OID_SHA256_WITH_RSA, NULL_TAG)
            val cnBytes = "DayAuraLockedIn".toByteArray(Charsets.UTF_8)
            val name = derSeq(
                derSet(derSeq(OID_COMMON_NAME, derTag(0x0C, cnBytes)))
            )
            val notBefore = derTag(0x17, "250101000000Z".toByteArray(Charsets.US_ASCII))
            val notAfter = derTag(0x17, "450101000000Z".toByteArray(Charsets.US_ASCII))
            val validity = derSeq(notBefore, notAfter)

            val tbsCert = derSeq(
                version,
                serial,
                sigAlg,
                name,
                validity,
                name,
                publicKeyDer
            )

            val signer = Signature.getInstance("SHA256withRSA")
            signer.initSign(privateKey)
            signer.update(tbsCert)
            val sigBytes = signer.sign()

            return derSeq(
                tbsCert,
                sigAlg,
                derBitString(sigBytes)
            )
        }
    }

    private class DayAuraAdbManager private constructor(context: Context) : AbsAdbConnectionManager() {
        private val privateKey: PrivateKey
        private val certificate: Certificate

        init {
            setApi(Build.VERSION.SDK_INT)
            val dir = context.applicationContext.filesDir
            val keyFile = File(dir, "dayaura_adb_key.der")
            val certFile = File(dir, "dayaura_adb_cert.der")

            val (priv, cert) = loadOrCreateKeyPair(keyFile, certFile)
            privateKey = priv
            certificate = cert
        }

        private fun loadOrCreateKeyPair(keyFile: File, certFile: File): Pair<PrivateKey, Certificate> {
            if (keyFile.exists() && certFile.exists()) {
                try {
                    val keyBytes = keyFile.readBytes()
                    val certBytes = certFile.readBytes()
                    val priv = KeyFactory.getInstance("RSA")
                        .generatePrivate(PKCS8EncodedKeySpec(keyBytes))
                    val cert = CertificateFactory.getInstance("X.509")
                        .generateCertificate(ByteArrayInputStream(certBytes))
                    return Pair(priv, cert)
                } catch (t: Throwable) {
                    Log.w(TAG, "Failed loading saved ADB key, regenerating: ${t.message}")
                }
            }

            val kpg = KeyPairGenerator.getInstance("RSA")
            kpg.initialize(2048)
            val kp = kpg.generateKeyPair()
            val certDer = DerCertBuilder.generateSelfSignedCert(kp.private, kp.public.encoded)
            val cert = CertificateFactory.getInstance("X.509")
                .generateCertificate(ByteArrayInputStream(certDer))

            try {
                keyFile.writeBytes(kp.private.encoded)
                certFile.writeBytes(certDer)
            } catch (t: Throwable) {
                Log.w(TAG, "Could not persist ADB keypair: ${t.message}")
            }
            return Pair(kp.private, cert)
        }

        override fun getPrivateKey(): PrivateKey = privateKey
        override fun getCertificate(): Certificate = certificate
        override fun getDeviceName(): String = "DayAuraLockedIn"

        companion object {
            @Volatile
            private var instance: DayAuraAdbManager? = null

            @Synchronized
            fun getInstance(context: Context): DayAuraAdbManager {
                val existing = instance
                if (existing != null) return existing
                return DayAuraAdbManager(context).also { instance = it }
            }
        }
    }

    fun getPreCheckStatus(context: Context): Map<String, Any?> {
        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
        val isOwner = dpm.isDeviceOwnerApp(context.packageName)
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val activeNet = cm.activeNetwork
        val caps = if (activeNet != null) cm.getNetworkCapabilities(activeNet) else null
        val isWifiConnected = caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
        return mapOf(
            "isDeviceOwner" to isOwner,
            "isWifiConnected" to isWifiConnected,
            "supportsWirelessDebugging" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R),
            "androidSdk" to Build.VERSION.SDK_INT,
            "lastPairedSuccess" to lastPairedSuccess,
            "lastStatusMessage" to lastStatusMessage,
            "lastStatusIsError" to lastStatusIsError,
            "lastNeedsAccountRemoval" to lastNeedsAccountRemoval,
            "lastNeedsUserRemoval" to lastNeedsUserRemoval,
            "pairingPortDetected" to (cachedPairingPort > 0),
        )
    }

    /**
     * Starts mDNS discovery quietly; the Heads-Up inline pairing notification
     * pops up the instant the user taps "Pair device with pairing code" in Settings.
     */
    fun startPairingNotificationAndDiscovery(context: Context, isBangla: Boolean = false) {
        isBanglaSession = isBangla
        cachedPairingPort = 0
        cachedPairingHost = null
        startContinuousMdnsDiscovery(context.applicationContext)
    }

    private fun ensureNotificationChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val existing = nm.getNotificationChannel(NOTIFICATION_CHANNEL_ID)
            if (existing == null) {
                val channel = NotificationChannel(
                    NOTIFICATION_CHANNEL_ID,
                    "Wireless Debugging Pairing",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Inline pairing code input for Locked In Hardcore Mode"
                    enableVibration(true)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                }
                nm.createNotificationChannel(channel)
            }
        }
    }

    fun showPairingInputNotification(
        context: Context,
        title: String,
        body: String,
        hint: String
    ) {
        ensureNotificationChannel(context)
        val remoteInput = RemoteInput.Builder(KEY_PAIRING_CODE)
            .setLabel(hint)
            .build()

        val replyIntent = Intent(context, WirelessAdbPairingReceiver::class.java).apply {
            action = ACTION_PAIR_FROM_NOTIFICATION
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val replyPendingIntent = PendingIntent.getBroadcast(
            context,
            NOTIFICATION_ID,
            replyIntent,
            flags
        )

        val action = NotificationCompat.Action.Builder(
            android.R.drawable.ic_menu_send,
            hint,
            replyPendingIntent
        )
            .addRemoteInput(remoteInput)
            .setAllowGeneratedReplies(false)
            .build()

        val notification = NotificationCompat.Builder(context, NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setDefaults(NotificationCompat.DEFAULT_SOUND or NotificationCompat.DEFAULT_VIBRATE)
            .setOngoing(true)
            .setAutoCancel(false)
            .addAction(action)
            .build().apply {
                this.flags = this.flags or Notification.FLAG_NO_CLEAR or Notification.FLAG_ONGOING_EVENT
            }

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(NOTIFICATION_ID, notification)
    }

    fun showStatusNotification(
        context: Context,
        title: String,
        body: String,
        ongoing: Boolean = false
    ) {
        ensureNotificationChannel(context)
        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val contentIntent = if (launchIntent != null) {
            PendingIntent.getActivity(
                context,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        } else null

        val builder = NotificationCompat.Builder(context, NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setOngoing(ongoing)
            .setAutoCancel(!ongoing)
        if (contentIntent != null) builder.setContentIntent(contentIntent)

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(NOTIFICATION_ID, builder.build())
    }

    fun cancelPairingNotification(context: Context) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(NOTIFICATION_ID)
        stopContinuousMdnsDiscovery()
    }

    @Synchronized
    fun startContinuousMdnsDiscovery(context: Context) {
        stopContinuousMdnsDiscovery()
        val appCtx = context.applicationContext
        val nsd = appCtx.getSystemService(Context.NSD_SERVICE) as? NsdManager ?: return
        activeNsdManager = nsd
        val wifiMgr = appCtx.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        try {
            activeMulticastLock = wifiMgr?.createMulticastLock("dayaura_adb_mdns")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Throwable) {}

        isListeningMdns.set(true)

        activePairingListener = createContinuousListener(nsd) { host, port ->
            cachedPairingHost = host
            cachedPairingPort = port
            Log.i(TAG, "mDNS pairing service resolved: $host:$port")
            showPairingInputNotification(
                appCtx,
                title = if (isBanglaSession) {
                    "Pairing service found"
                } else {
                    "Pairing service found"
                },
                body = if (isBanglaSession) {
                    "নিচের বক্সে ৬-সংখ্যার পেয়ারিং কোডটি লিখে পাঠান"
                } else {
                    "Enter the 6-digit pairing code here"
                },
                hint = if (isBanglaSession) "৬-সংখ্যার কোড লিখুন" else "Enter pairing code"
            )
        }
        activeConnectListener = createContinuousListener(nsd) { host, port ->
            cachedConnectHost = host
            cachedConnectPort = port
            Log.i(TAG, "mDNS connect service resolved: $host:$port")
        }

        try {
            nsd.discoverServices(PAIRING_SERVICE, NsdManager.PROTOCOL_DNS_SD, activePairingListener)
        } catch (t: Throwable) {
            Log.w(TAG, "Failed pairing mDNS start: ${t.message}")
        }
        try {
            nsd.discoverServices(CONNECT_SERVICE, NsdManager.PROTOCOL_DNS_SD, activeConnectListener)
        } catch (t: Throwable) {
            Log.w(TAG, "Failed connect mDNS start: ${t.message}")
        }
    }

    @Synchronized
    fun stopContinuousMdnsDiscovery() {
        isListeningMdns.set(false)
        val nsd = activeNsdManager
        try {
            activePairingListener?.let { nsd?.stopServiceDiscovery(it) }
        } catch (_: Throwable) {}
        try {
            activeConnectListener?.let { nsd?.stopServiceDiscovery(it) }
        } catch (_: Throwable) {}
        activePairingListener = null
        activeConnectListener = null
        try {
            if (activeMulticastLock?.isHeld == true) activeMulticastLock?.release()
        } catch (_: Throwable) {}
        activeMulticastLock = null
    }

    private fun createContinuousListener(
        nsd: NsdManager,
        onResolved: (String, Int) -> Unit
    ): NsdManager.DiscoveryListener {
        return object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(regType: String) {}
            override fun onDiscoveryStopped(serviceType: String) {}
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {}
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}
            override fun onServiceLost(serviceInfo: NsdServiceInfo) {}
            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                try {
                    @Suppress("DEPRECATION")
                    nsd.resolveService(serviceInfo, object : NsdManager.ResolveListener {
                        override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) {}
                        override fun onServiceResolved(info: NsdServiceInfo) {
                            @Suppress("DEPRECATION")
                            val host = info.host?.hostAddress ?: "127.0.0.1"
                            if (info.port > 0) {
                                onResolved(host, info.port)
                            }
                        }
                    })
                } catch (_: Throwable) {}
            }
        }
    }

    fun handleInlineNotificationPairing(context: Context, rawCode: String) {
        val code = rawCode.filter { it.isDigit() }
        if (code.length < 6) {
            showPairingInputNotification(
                context,
                title = "Pairing service found",
                body = "Please enter the full 6-digit pairing code shown on screen.",
                hint = "Enter pairing code"
            )
            return
        }

        showStatusNotification(
            context,
            title = "Locked In • Pairing...",
            body = "Connecting to Wireless Debugging...",
            ongoing = true
        )

        var host = cachedPairingHost ?: "127.0.0.1"
        var port = cachedPairingPort
        if (port <= 0) {
            val discovered = discoverSingleService(context, PAIRING_SERVICE, 3000L)
            if (discovered.second > 0) {
                host = discovered.first ?: host
                port = discovered.second
                cachedPairingHost = host
                cachedPairingPort = port
            }
        }

        if (port <= 0) {
            val msg = "Pairing port not found. Make sure 'Pair device with pairing code' popup is open on screen and Wi-Fi is connected."
            lastStatusMessage = msg
            lastStatusIsError = true
            showPairingInputNotification(
                context,
                title = "Pairing service not found",
                body = msg,
                hint = "Enter pairing code"
            )
            return
        }

        val res = pairAndActivateDeviceOwner(
            context = context,
            pairingHost = host,
            pairingPort = port,
            pairingCode = code,
            connectPort = cachedConnectPort,
            autoRemoveSecondaryUsers = false
        )

        val isOwner = res["isDeviceOwner"] == true
        val paired = res["paired"] == true
        val msg = res["message"]?.toString() ?: ""

        lastPairedSuccess = paired || isOwner
        lastStatusMessage = msg
        lastStatusIsError = !isOwner
        lastNeedsAccountRemoval = res["needsAccountRemoval"] == true
        lastNeedsUserRemoval = res["needsUserRemoval"] == true

        if (isOwner) {
            stopContinuousMdnsDiscovery()
            showStatusNotification(
                context,
                title = "Locked In • Hardcore Mode Active! 🛡️",
                body = "Device Owner activated! You can now log back into your accounts.",
                ongoing = false
            )
        } else if (paired) {
            showStatusNotification(
                context,
                title = "Locked In • Paired! Tap 'Start & Activate'",
                body = if (lastNeedsAccountRemoval) {
                    "Paired! Please remove remaining accounts in Settings -> Accounts, then tap 'Start & Activate' in Locked In."
                } else {
                    "Paired! Return to Locked In and tap 'Start & Activate'."
                },
                ongoing = false
            )
        } else {
            showPairingInputNotification(
                context,
                title = "Locked In • Pairing Failed",
                body = "$msg\nRe-open 'Pair device with pairing code' and enter the new 6-digit code.",
                hint = "Enter pairing code"
            )
        }
    }

    fun startAndActivateDeviceOwner(
        context: Context,
        autoRemoveSecondaryUsers: Boolean = false
    ): Map<String, Any?> {
        val fresh = discoverSingleService(context, CONNECT_SERVICE, 4500L)
        if (fresh.second > 0) {
            cachedConnectHost = fresh.first ?: cachedConnectHost
            cachedConnectPort = fresh.second
        }
        return pairAndActivateDeviceOwner(
            context = context,
            pairingHost = cachedConnectHost ?: "127.0.0.1",
            pairingPort = 0,
            pairingCode = "",
            connectPort = if (fresh.second > 0) fresh.second else cachedConnectPort,
            autoRemoveSecondaryUsers = autoRemoveSecondaryUsers
        )
    }

    fun discoverPorts(context: Context, timeoutMs: Long = 2500L): Map<String, Any?> {
        val wifiMgr = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        val multicastLock = try {
            wifiMgr?.createMulticastLock("dayaura_adb_mdns")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Throwable) {
            null
        }
        try {
            val pairing = discoverSingleService(context, PAIRING_SERVICE, timeoutMs)
            val connect = discoverSingleService(context, CONNECT_SERVICE, timeoutMs)
            if (pairing.second > 0) {
                cachedPairingHost = pairing.first
                cachedPairingPort = pairing.second
            }
            if (connect.second > 0) {
                cachedConnectHost = connect.first
                cachedConnectPort = connect.second
            }
            return mapOf(
                "pairingHost" to pairing.first,
                "pairingPort" to pairing.second,
                "connectHost" to connect.first,
                "connectPort" to connect.second,
            )
        } finally {
            try {
                if (multicastLock?.isHeld == true) multicastLock.release()
            } catch (_: Throwable) {}
        }
    }

    private fun discoverSingleService(
        context: Context,
        serviceType: String,
        timeoutMs: Long
    ): Pair<String?, Int> {
        val nsdManager = context.getSystemService(Context.NSD_SERVICE) as? NsdManager
            ?: return Pair(null, 0)
        val latch = CountDownLatch(1)
        val foundHost = AtomicReference<String?>(null)
        val foundPort = AtomicInteger(0)

        val discoveryListener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(regType: String) {}
            override fun onDiscoveryStopped(serviceType: String) {}
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                latch.countDown()
            }
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}
            override fun onServiceLost(serviceInfo: NsdServiceInfo) {}
            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                try {
                    @Suppress("DEPRECATION")
                    nsdManager.resolveService(serviceInfo, object : NsdManager.ResolveListener {
                        override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) {}
                        override fun onServiceResolved(info: NsdServiceInfo) {
                            @Suppress("DEPRECATION")
                            val host = info.host?.hostAddress
                            if (info.port > 0) {
                                foundHost.set(host ?: "127.0.0.1")
                                foundPort.set(info.port)
                                latch.countDown()
                            }
                        }
                    })
                } catch (_: Throwable) {}
            }
        }

        try {
            nsdManager.discoverServices(serviceType, NsdManager.PROTOCOL_DNS_SD, discoveryListener)
            latch.await(timeoutMs, TimeUnit.MILLISECONDS)
        } catch (t: Throwable) {
            Log.w(TAG, "mDNS discovery error for $serviceType: ${t.message}")
        } finally {
            try {
                nsdManager.stopServiceDiscovery(discoveryListener)
            } catch (_: Throwable) {}
        }
        return Pair(foundHost.get(), foundPort.get())
    }

    fun pairAndActivateDeviceOwner(
        context: Context,
        pairingHost: String?,
        pairingPort: Int,
        pairingCode: String,
        connectPort: Int,
        autoRemoveSecondaryUsers: Boolean = false
    ): Map<String, Any?> {
        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
        val pkg = context.packageName
        if (dpm.isDeviceOwnerApp(pkg)) {
            return mapOf(
                "success" to true,
                "paired" to true,
                "isDeviceOwner" to true,
                "message" to "Already Device Owner"
            )
        }

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            return mapOf(
                "success" to false,
                "paired" to false,
                "isDeviceOwner" to false,
                "message" to "Built-in Wireless Debugging requires Android 11+. Please use the Shizuku fallback."
            )
        }

        var didPair = false
        return try {
            val adb = DayAuraAdbManager.getInstance(context)
            val cleanCode = pairingCode.trim()
            val host = (pairingHost?.takeIf { it.isNotBlank() } ?: "127.0.0.1").trim()

            if (pairingPort > 0 && cleanCode.isNotEmpty()) {
                val paired = adb.pair(host, pairingPort, cleanCode)
                if (!paired) {
                    return mapOf(
                        "success" to false,
                        "paired" to false,
                        "isDeviceOwner" to false,
                        "message" to "Pairing failed. Ensure the 6-digit code matches and Wireless Debugging popup is open."
                    )
                }
                didPair = true
                lastPairedSuccess = true
            }

            var resolvedConnectHost = cachedConnectHost ?: host
            var resolvedConnectPort = if (connectPort > 0) connectPort else cachedConnectPort
            if (resolvedConnectPort <= 0) {
                val discovered = discoverSingleService(context, CONNECT_SERVICE, 4500L)
                if (discovered.second > 0) {
                    resolvedConnectHost = discovered.first ?: resolvedConnectHost
                    resolvedConnectPort = discovered.second
                    cachedConnectHost = resolvedConnectHost
                    cachedConnectPort = resolvedConnectPort
                }
            }

            if (resolvedConnectPort <= 0) {
                return mapOf(
                    "success" to false,
                    "paired" to (didPair || lastPairedSuccess),
                    "isDeviceOwner" to false,
                    "message" to "Wireless Debugging is not active. Turn ON 'Wireless debugging' in Developer Options, then tap 'Start & Activate'."
                )
            }

            if (adb.isConnected) {
                try {
                    adb.disconnect()
                } catch (_: Throwable) {}
            }
            val connected = adb.connect(resolvedConnectHost, resolvedConnectPort)
            if (!connected && !adb.isConnected) {
                return mapOf(
                    "success" to false,
                    "paired" to (didPair || lastPairedSuccess),
                    "isDeviceOwner" to false,
                    "message" to "Could not connect to Wireless Debugging ($resolvedConnectHost:$resolvedConnectPort). Turn Wireless Debugging OFF and ON, then tap 'Start & Activate'."
                )
            }

            if (autoRemoveSecondaryUsers) {
                val usersOut = runShellCommand(adb, "pm list users")
                val regex = Regex("""UserInfo\{(\d+):""")
                for (match in regex.findAll(usersOut)) {
                    val uid = match.groupValues[1].toIntOrNull() ?: continue
                    if (uid != 0) {
                        runShellCommand(adb, "pm remove-user $uid")
                    }
                }
            }

            var output = ""
            var isOwnerNow = false
            for (attempt in 1..6) {
                output = runShellCommand(
                    adb,
                    "dpm set-device-owner $pkg/.DayAuraDeviceAdminReceiver"
                )
                isOwnerNow = dpm.isDeviceOwnerApp(pkg)
                if (isOwnerNow) break

                val out2 = runShellCommand(
                    adb,
                    "dpm set-device-owner --user 0 $pkg/.DayAuraDeviceAdminReceiver"
                )
                if (out2.isNotBlank()) output = "$output\n$out2".trim()
                isOwnerNow = dpm.isDeviceOwnerApp(pkg)
                if (isOwnerNow) break

                if (output.contains("admin which is being removed", ignoreCase = true) && attempt < 6) {
                    try {
                        Thread.sleep(1500L)
                    } catch (_: InterruptedException) {
                        break
                    }
                    continue
                }
                break
            }

            if (isOwnerNow) {
                lastStatusMessage = "Hardcore Device Owner activated!"
                lastStatusIsError = false
                lastNeedsAccountRemoval = false
                lastNeedsUserRemoval = false
                return mapOf(
                    "success" to true,
                    "paired" to true,
                    "isDeviceOwner" to true,
                    "output" to output,
                    "message" to "Hardcore Device Owner activated!"
                )
            }

            val lower = output.lowercase()
            var needsUserRemoval = lower.contains("already several users") ||
                lower.contains("multiple users") ||
                lower.contains("secondary user")
            var needsAccountRemoval = lower.contains("account") ||
                lower.contains("accounts on the device")

            val cleanError = if (lower.contains("admin which is being removed")) {
                "Device Owner was just disabled and Android is still finishing cleanup. Please restart your phone once, then tap 'Start & Activate'."
            } else {
                output.lines()
                    .filter { line ->
                        val t = line.trim()
                        t.isNotEmpty() &&
                            !t.startsWith("usage: dpm") &&
                            !t.startsWith("dpm ") &&
                            !t.startsWith("<COMPONENT>") &&
                            !t.startsWith("*EXPERIMENTAL*") &&
                            !t.startsWith("name <NAME>") &&
                            !t.startsWith("for an existing user") &&
                            !t.startsWith("and its package") &&
                            !t.startsWith("and profile owner") &&
                            !t.startsWith("must have declared") &&
                            !t.startsWith("manifest.") &&
                            !t.startsWith("record of past") &&
                            !t.startsWith("during feature") &&
                            !t.startsWith("setting freeze") &&
                            !t.startsWith("DPC and triggers") &&
                            !t.startsWith("if needed.") &&
                            !t.startsWith("user <USER_ID>")
                    }
                    .distinct()
                    .joinToString("\n")
            }

            val blockerDetails = StringBuilder()
            if (cleanError.isNotBlank()) blockerDetails.append(cleanError)

            // Inspect accounts & secondary users via ADB so the user sees exact blockers
            try {
                val accOut = runShellCommand(adb, "dumpsys account")
                val accRegex = Regex("""Account \{name=(.*?), type=(.*?)\}""")
                val accounts = accRegex.findAll(accOut)
                    .map { "${it.groupValues[1]} (${it.groupValues[2]})" }
                    .distinct()
                    .toList()
                if (accounts.isNotEmpty()) {
                    needsAccountRemoval = true
                    if (blockerDetails.isNotEmpty()) blockerDetails.append("\n\n")
                    blockerDetails.append("Accounts blocking Device Owner (${accounts.size}):\n")
                    accounts.take(8).forEach { blockerDetails.append("• $it\n") }
                }
            } catch (_: Throwable) {}

            try {
                val usersOut = runShellCommand(adb, "pm list users")
                val userRegex = Regex("""UserInfo\{(\d+):(.*?):""")
                val extraUsers = userRegex.findAll(usersOut)
                    .filter { (it.groupValues[1].toIntOrNull() ?: 0) != 0 }
                    .map { "User ${it.groupValues[1]}: ${it.groupValues[2]}" }
                    .toList()
                if (extraUsers.isNotEmpty()) {
                    needsUserRemoval = true
                    if (blockerDetails.isNotEmpty()) blockerDetails.append("\n")
                    blockerDetails.append("Secondary users / Dual Apps:\n")
                    extraUsers.forEach { blockerDetails.append("• $it\n") }
                }
            } catch (_: Throwable) {}

            val finalMsg = blockerDetails.toString().trim()
                .ifEmpty { "dpm set-device-owner failed. Check Accounts & Dual Apps." }

            lastStatusMessage = finalMsg
            lastStatusIsError = true
            lastNeedsAccountRemoval = needsAccountRemoval
            lastNeedsUserRemoval = needsUserRemoval

            mapOf(
                "success" to false,
                "paired" to (didPair || lastPairedSuccess),
                "isDeviceOwner" to false,
                "needsUserRemoval" to needsUserRemoval,
                "needsAccountRemoval" to needsAccountRemoval,
                "output" to output,
                "message" to finalMsg
            )
        } catch (t: Throwable) {
            Log.e(TAG, "pairAndActivateDeviceOwner failed", t)
            mapOf(
                "success" to false,
                "paired" to (didPair || lastPairedSuccess),
                "isDeviceOwner" to dpm.isDeviceOwnerApp(pkg),
                "message" to (t.message ?: "Built-in Wireless ADB failed")
            )
        }
    }

    private fun runShellCommand(adb: AbsAdbConnectionManager, command: String): String {
        var stream: AdbStream? = null
        val sb = StringBuilder()
        try {
            stream = adb.openStream("shell:$command 2>&1")
            val reader = BufferedReader(InputStreamReader(stream.openInputStream()))
            var line: String?
            while (reader.readLine().also { line = it } != null) {
                val cur = line ?: break
                sb.append(cur).append('\n')
            }
            return sb.toString().trim()
        } catch (t: Throwable) {
            Log.w(TAG, "Shell command '$command' error: ${t.message}")
            val captured = sb.toString().trim()
            return if (captured.isNotEmpty()) captured else ""
        } finally {
            try {
                stream?.close()
            } catch (_: Throwable) {}
        }
    }
}
