import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Les reglages du telephone, gardes sur le telephone.
///
/// Meme choix que les listes : pas de compte, pas de serveur. Un reglage ne
/// suit pas d'un appareil a l'autre, et c'est assume.
///
/// Le minuteur de veille n'est pas la : il ne survit pas a la fermeture de
/// l'app, et le retrouver arme au lancement suivant serait une surprise
/// desagreable. Il vit dans [Veille].

/// Ce que le theme suit.
enum TonTheme {
  sombre('Sombre'),
  clair('Clair'),
  systeme('Comme le telephone');

  const TonTheme(this.libelle);
  final String libelle;
}

/// Les accents proposes.
///
/// Une liste fermee et non un selecteur de couleur libre : le schema entier
/// est derive de cette graine, et une graine mal choisie — un gris, un
/// presque-noir — rend des boutons illisibles. Six teintes franches couvrent
/// le gout sans ouvrir cette porte.
const accentsProposes = <String, Color>{
  'Or': Color(0xFFF2C94C),
  'Vert': Color(0xFF7BD88F),
  'Corail': Color(0xFFFF6B6B),
  'Azur': Color(0xFF5AA9E6),
  'Mauve': Color(0xFFB58CF0),
  'Sable': Color(0xFFE0A96D),
};

const accentParDefaut = Color(0xFFF2C94C);

/// Les bornes de la vitesse.
///
/// En dessous de 0,5 la voix devient inintelligible, au-dessus de 2 elle
/// n'est plus qu'un grincement : elargir ne rendrait service a personne.
const vitesseMin = 0.5;
const vitesseMax = 2.0;

double bornerVolume(double v) => v.isNaN ? 1.0 : v.clamp(0.0, 1.0);

double bornerVitesse(double v) =>
    v.isNaN ? 1.0 : v.clamp(vitesseMin, vitesseMax);

/// Arrondit au vingtieme : un curseur rend 1,0399999 et l'afficher tel quel
/// donnerait « 1.04x » la ou on voulait « 1x ».
double arrondirVitesse(double v) =>
    (bornerVitesse(v) * 20).round() / 20;

String vitesseLisible(double v) {
  final arrondie = arrondirVitesse(v);
  final texte = arrondie.toStringAsFixed(2);
  // 1.00 -> 1, 1.50 -> 1.5 : on ne montre que les decimales utiles.
  final propre = texte
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  return '${propre}x';
}

/// Un accent inconnu — une version plus ancienne, un fichier bricole — ne
/// doit pas rendre l'app illisible : on retombe sur l'or du projet.
Color accentValide(int? valeur) {
  if (valeur == null) return accentParDefaut;
  for (final couleur in accentsProposes.values) {
    if (couleur.toARGB32() == valeur) return couleur;
  }
  return accentParDefaut;
}

String nomDeLAccent(Color couleur) {
  for (final e in accentsProposes.entries) {
    if (e.value.toARGB32() == couleur.toARGB32()) return e.key;
  }
  return 'Or';
}

class MagasinReglages extends ChangeNotifier {
  static const _cle = 'radiokoleka.reglages.v1';

  TonTheme _theme = TonTheme.sombre;
  Color _accent = accentParDefaut;
  double _volume = 1.0;
  double _vitesse = 1.0;
  bool _charge = false;

  TonTheme get theme => _theme;
  Color get accent => _accent;
  double get volume => _volume;
  double get vitesse => _vitesse;
  bool get pret => _charge;

  ThemeMode get mode => switch (_theme) {
        TonTheme.sombre => ThemeMode.dark,
        TonTheme.clair => ThemeMode.light,
        TonTheme.systeme => ThemeMode.system,
      };

  /// Appele quand le volume change, pour que le lecteur suive sans que le
  /// magasin ait besoin de le connaitre.
  void Function(double volume)? surVolume;
  void Function(double vitesse)? surVitesse;

  Map<String, dynamic> enJson() => {
        'theme': _theme.name,
        'accent': _accent.toARGB32(),
        'volume': _volume,
        'vitesse': _vitesse,
      };

  /// Relit ce qu'on trouve et ignore le reste : un champ ajoute plus tard
  /// manquera dans un fichier ecrit avant lui, et ce n'est pas une erreur.
  void depuisJson(Map<String, dynamic> json) {
    final nomTheme = json['theme'];
    _theme = TonTheme.values.firstWhere(
      (t) => t.name == nomTheme,
      orElse: () => TonTheme.sombre,
    );
    _accent = accentValide(
      json['accent'] is int ? json['accent'] as int : null,
    );
    final v = json['volume'];
    _volume = bornerVolume(v is num ? v.toDouble() : 1.0);
    final r = json['vitesse'];
    _vitesse = arrondirVitesse(r is num ? r.toDouble() : 1.0);
  }

  Future<void> charger() async {
    final prefs = await SharedPreferences.getInstance();
    final brut = prefs.getString(_cle);
    if (brut != null) {
      try {
        depuisJson(jsonDecode(brut) as Map<String, dynamic>);
      } catch (_) {
        // Des reglages illisibles ne doivent pas empecher l'app de demarrer.
      }
    }
    _charge = true;
    notifyListeners();
    surVolume?.call(_volume);
    surVitesse?.call(_vitesse);
  }

  Future<void> _enregistrer() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cle, jsonEncode(enJson()));
  }

  Future<void> poserTheme(TonTheme t) async {
    if (t == _theme) return;
    _theme = t;
    notifyListeners();
    await _enregistrer();
  }

  Future<void> poserAccent(Color c) async {
    if (c.toARGB32() == _accent.toARGB32()) return;
    _accent = c;
    notifyListeners();
    await _enregistrer();
  }

  Future<void> poserVolume(double v) async {
    final borne = bornerVolume(v);
    if (borne == _volume) return;
    _volume = borne;
    notifyListeners();
    surVolume?.call(borne);
    await _enregistrer();
  }

  Future<void> poserVitesse(double v) async {
    final arrondie = arrondirVitesse(v);
    if (arrondie == _vitesse) return;
    _vitesse = arrondie;
    notifyListeners();
    surVitesse?.call(arrondie);
    await _enregistrer();
  }
}

/// Le magasin unique, comme `magasinListes`.
final magasinReglages = MagasinReglages();
