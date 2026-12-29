import 'dart:async';

import 'package:flutter/foundation.dart';

/// Le minuteur de veille.
///
/// C'est la fonctionnalite qu'on attend d'une app de radio qu'on ecoute en
/// s'endormant : l'app s'arrete toute seule, pas la personne.
///
/// Il ne survit pas a la fermeture de l'app, et c'est voulu : retrouver un
/// minuteur arme au lancement du lendemain couperait la musique sans raison
/// visible. On l'arme pour la soiree, pas pour toujours.
///
/// Il met en pause et n'arrete pas : la file reste en place, et reprendre se
/// fait d'un bouton.

/// Les durees proposees.
const dureesDeVeille = <Duration>[
  Duration(minutes: 5),
  Duration(minutes: 15),
  Duration(minutes: 30),
  Duration(minutes: 45),
  Duration(hours: 1),
  Duration(hours: 2),
];

/// « 1 h », « 45 min », « 1 h 30 ».
String dureeLisible(Duration d) {
  final heures = d.inHours;
  final minutes = d.inMinutes % 60;
  if (heures == 0) return '$minutes min';
  if (minutes == 0) return '$heures h';
  return '$heures h $minutes';
}

/// Ce qu'affiche le compte a rebours : jamais negatif, et arrondi a la
/// minute superieure pour ne pas montrer « 0 min » pendant cinquante
/// secondes.
String restantLisible(Duration restant) {
  if (restant <= Duration.zero) return 'maintenant';
  final secondes = restant.inSeconds;
  if (secondes < 60) return 'moins d une minute';
  final minutes = (secondes / 60).ceil();
  if (minutes < 60) return '$minutes min';
  final heures = minutes ~/ 60;
  final reste = minutes % 60;
  return reste == 0 ? '$heures h' : '$heures h $reste';
}

class Veille extends ChangeNotifier {
  Timer? _minuteur;
  DateTime? _fin;

  /// Ce qu'on fait quand le temps est ecoule. Pose par l'app sur la mise en
  /// pause du lecteur : la veille ne connait pas le lecteur.
  Future<void> Function()? surEcheance;

  /// Pour les tests, et pour qu'un fuseau ou une horloge changee ne rende pas
  /// la classe intestable.
  DateTime Function() horloge = DateTime.now;

  bool get armee => _fin != null;
  DateTime? get fin => _fin;

  Duration get restant {
    final f = _fin;
    if (f == null) return Duration.zero;
    final reste = f.difference(horloge());
    return reste.isNegative ? Duration.zero : reste;
  }

  void armer(Duration duree) {
    _minuteur?.cancel();
    _fin = horloge().add(duree);
    _minuteur = Timer(duree, _echoir);
    notifyListeners();
  }

  void annuler() {
    _minuteur?.cancel();
    _minuteur = null;
    _fin = null;
    notifyListeners();
  }

  Future<void> _echoir() async {
    _minuteur = null;
    _fin = null;
    notifyListeners();
    await surEcheance?.call();
  }

  /// Pour les tests : declenche l'echeance sans attendre.
  @visibleForTesting
  Future<void> echoirMaintenant() => _echoir();

  @override
  void dispose() {
    _minuteur?.cancel();
    super.dispose();
  }
}

final veille = Veille();
