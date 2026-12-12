package com.magpie.mobilemonitor

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class NativeWidgetRefresherTest {
    @Test fun resolvesGatewayBaseAndEndpointsLikeDartClient() {
        assertEquals(
            "http://127.0.0.1:8317/v1",
            NativeWidgetRefresher.gatewayBaseUri("127.0.0.1:8317").toString(),
        )
        assertEquals(
            "http://192.168.1.10:8317/v1",
            NativeWidgetRefresher.gatewayBaseUri("192.168.1.10:8317").toString(),
        )
        assertEquals(
            "http://magpie.local:8317/v1",
            NativeWidgetRefresher.gatewayBaseUri("magpie.local:8317").toString(),
        )
        assertEquals(
            "https://magpie.example/proxy/v1",
            NativeWidgetRefresher.gatewayBaseUri("magpie.example/proxy").toString(),
        )
        assertEquals(
            "http://magpie.example/v1",
            NativeWidgetRefresher.gatewayBaseUri("http://magpie.example/v1").toString(),
        )

        val base = NativeWidgetRefresher.gatewayBaseUri("https://magpie.example/proxy")
        assertEquals(
            "https://magpie.example/proxy/v1/magpie/usage?period=today",
            NativeWidgetRefresher.endpointUri(base, "/v1/magpie/usage?period=today").toString(),
        )
        assertEquals(
            "https://magpie.example/proxy/v1/magpie/route-events?after=boot%3A1",
            NativeWidgetRefresher.endpointUri(base, "/v1/magpie/route-events?after=boot%3A1").toString(),
        )

        assertThrows(IllegalArgumentException::class.java) {
            NativeWidgetRefresher.gatewayBaseUri("https://user:pass@magpie.example")
        }
        assertThrows(IllegalArgumentException::class.java) {
            NativeWidgetRefresher.gatewayBaseUri("https://magpie.example?token=1")
        }
    }

    @Test fun windowKeyAndSupplierIdentityMatchDartSha256ByteForByte() {
        assertEquals(
            """["gw-1","plugin/agy","subscription","subscription","acct/1","5 hours",""]""",
            NativeWidgetRefresher.canonicalJsonStringArray(
                listOf("gw-1", "plugin/agy", "subscription", "subscription", "acct/1", "5 hours", ""),
            ),
        )
        assertEquals(
            "865a4c428a406c79aef2f279a1db04b8bbe9fa2d4b4e9a9f1e369996089ec5ac",
            NativeWidgetRefresher.windowKey(
                gatewayId = "gw-1",
                provider = "plugin/agy",
                kind = "subscription",
                from = "subscription",
                account = "acct/1",
                windowName = "5 hours",
                lane = "",
            ),
        )
        assertEquals(
            "0182621e931f6a3a8205a235c98875f8adf5451540896390a9a7223c91ec66e4",
            NativeWidgetRefresher.supplierIdentity(
                gatewayId = " gw-1 ",
                provider = "plugin/agy",
                kind = "subscription",
                from = "subscription",
                account = "acct/1",
            ),
        )
    }
}
