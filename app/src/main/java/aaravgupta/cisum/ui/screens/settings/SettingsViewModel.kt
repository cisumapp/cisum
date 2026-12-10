package aaravgupta.cisum.ui.screens.settings

import aaravgupta.cisum.data.settings.AppSettings
import aaravgupta.cisum.data.settings.Settings
import aaravgupta.cisum.domain.repository.MusicRepository
import aaravgupta.cisum.service.PlaybackController
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import androidx.lifecycle.ViewModel
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject

/** NetworkPathMonitor's four readouts. */
data class NetworkInfo(val interfaceName: String, val isExpensive: Boolean, val isConstrained: Boolean) {
    val profileName get() = "$interfaceName-${if (isConstrained) "constrained" else "normal"}-${if (isExpensive) "expensive" else "standard"}"
}

@HiltViewModel
class SettingsViewModel @Inject constructor(
    private val appSettings: AppSettings,
    val playback: PlaybackController,
    val music: MusicRepository,
    @ApplicationContext private val context: Context,
) : ViewModel() {
    val settings = appSettings.settings
    fun update(change: (Settings) -> Settings) { appSettings.update(change) }

    fun network(): NetworkInfo {
        val cm = context.getSystemService(ConnectivityManager::class.java)
        val caps = cm.getNetworkCapabilities(cm.activeNetwork)
        val name = when {
            caps == null -> "unknown"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "wiredEthernet"
            else -> "other"
        }
        return NetworkInfo(
            name,
            isExpensive = cm.isActiveNetworkMetered,
            // Data Saver is Android's "Low Data Mode".
            isConstrained = cm.restrictBackgroundStatus == ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED,
        )
    }
}
