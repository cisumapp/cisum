package aaravgupta.cisum.ui.screens.profile

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.view.Gravity
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.LinearLayout
import android.widget.TextView

/**
 * Spotify's own login page, in a plain window of its own. Inside Compose (the app's glass layer,
 * and a Compose Dialog too) the WebView loaded the page but never drew it: a black screen. Done
 * when Spotify sets the durable `sp_dc` cookie; the cookie header goes back as [EXTRA_COOKIES].
 */
class SpotifyLoginActivity : Activity() {
    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val density = resources.displayMetrics.density
        val cancel = TextView(this).apply {
            text = "Cancel"
            textSize = 17f
            setTextColor(Color.rgb(0x1E, 0xD7, 0x60))
            gravity = Gravity.CENTER_VERTICAL
            setPadding((16 * density).toInt(), 0, (16 * density).toInt(), 0)
            setOnClickListener { finish() }
        }
        val web = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            // Google refuses sign-in from an embedded browser: look like Chrome.
            settings.userAgentString = settings.userAgentString.replace("; wv", "").replace(Regex("Version/\\S+ "), "")
            CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
            webViewClient = object : WebViewClient() {
                override fun onPageFinished(view: WebView, url: String) {
                    val cookies = CookieManager.getInstance().getCookie("https://open.spotify.com") ?: return
                    if (!Regex("(^|; )sp_dc=[^;]+").containsMatchIn(cookies) || isFinishing) return
                    setResult(RESULT_OK, Intent().putExtra(EXTRA_COOKIES, cookies))
                    finish()
                }
            }
            loadUrl(LOGIN_URL)
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.rgb(0x12, 0x12, 0x12))
            fitsSystemWindows = true
            addView(cancel, LinearLayout.LayoutParams(MATCH_PARENT, (54 * density).toInt()))
            addView(web, LinearLayout.LayoutParams(MATCH_PARENT, 0, 1f))
        })
    }

    companion object {
        const val EXTRA_COOKIES = "cookies"
        private const val LOGIN_URL = "https://accounts.spotify.com/en/login?continue=https://open.spotify.com/"
    }
}
