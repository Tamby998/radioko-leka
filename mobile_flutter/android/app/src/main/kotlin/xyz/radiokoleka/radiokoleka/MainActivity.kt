package xyz.radiokoleka.app

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// `AudioServiceActivity` et non `FlutterActivity` : c'est elle qui rattache
// l'app au service de lecture, pour qu'un appui sur la notification revienne
// ici au lieu d'ouvrir une seconde instance.
class MainActivity : AudioServiceActivity() {

    // Une vingtaine de lignes ici plutot qu'une dependance.
    //
    // `permission_handler` ferait le travail, mais il compile sur iOS le code
    // de toutes les permissions qu'il connait — camera, micro, position — et
    // la revue de l'App Store reclame alors une justification pour chacune.
    // Le besoin est Android et seulement Android : POST_NOTIFICATIONS
    // n'existe pas ailleurs.
    private val CANAL = "xyz.radiokoleka.app/permissions"
    private val CODE = 4071

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CANAL)
            .setMethodCallHandler { appel, reponse ->
                when (appel.method) {
                    "demanderNotifications" -> {
                        reponse.success(demanderNotifications())
                    }
                    else -> reponse.notImplemented()
                }
            }
    }

    /// Rend vrai si la permission est deja la. Faux veut dire « demandee » ou
    /// « refusee » : dans les deux cas l'app continue, sans notification.
    private fun demanderNotifications(): Boolean {
        // Avant Android 13 la notification ne demande rien : elle s'affiche.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true

        val accordee = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
        if (accordee) return true

        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            CODE,
        )
        return false
    }
}
