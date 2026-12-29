import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Demande POST_NOTIFICATIONS, et seulement sur Android.
///
/// La permission etait declaree au manifeste et jamais demandee : sur
/// Android 13 et au-dela — la quasi-totalite des telephones — le service
/// tournait, la musique jouait, et la notification ne s'affichait pas. Plus
/// un bouton pour mettre en pause sans rouvrir l'app.
///
/// Un canal de methode plutot que `permission_handler` : voir le commentaire
/// de `MainActivity.kt`. La permission n'existe que sur Android, et la
/// dependance aurait coute une justification App Store par permission
/// inutilisee.
const _canal = MethodChannel('xyz.radiokoleka.app/permissions');

/// Rend vrai si la notification peut s'afficher maintenant.
///
/// Ne leve jamais : une permission refusee, un canal absent — en test, sur
/// iPhone, sur le web — laissent l'app demarrer. La notification est un
/// confort, pas une condition de lecture.
Future<bool> demanderLesNotifications() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
  try {
    return await _canal.invokeMethod<bool>('demanderNotifications') ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException catch (e) {
    debugPrint('RadiokoLeka — permission notifications refusee : $e');
    return false;
  }
}
