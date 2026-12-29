import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radiokoleka/reglages/magasin_reglages.dart';
import 'package:radiokoleka/reglages/veille.dart';

void main() {
  group('Les bornes', () {
    test('le volume reste entre zero et un', () {
      expect(bornerVolume(-3), 0.0);
      expect(bornerVolume(42), 1.0);
      expect(bornerVolume(0.4), 0.4);
      // Un curseur en cours de pose peut rendre NaN : il ne doit pas couper
      // le son pour toujours.
      expect(bornerVolume(double.nan), 1.0);
    });

    test('la vitesse reste jouable', () {
      expect(bornerVitesse(0.1), vitesseMin);
      expect(bornerVitesse(9), vitesseMax);
      expect(bornerVitesse(double.nan), 1.0);
    });

    test('la vitesse est arrondie au vingtieme', () {
      expect(arrondirVitesse(1.0399999), 1.05);
      expect(arrondirVitesse(1.001), 1.0);
    });

    test('et affichee sans decimale inutile', () {
      expect(vitesseLisible(1.0), '1x');
      expect(vitesseLisible(1.5), '1.5x');
      expect(vitesseLisible(1.25), '1.25x');
      expect(vitesseLisible(0.5), '0.5x');
    });
  });

  group('L accent', () {
    test('une couleur proposee est gardee', () {
      final vert = accentsProposes['Vert']!;
      expect(accentValide(vert.toARGB32()), vert);
    });

    test('une couleur inconnue retombe sur l or', () {
      expect(accentValide(0xFF123456), accentParDefaut);
      expect(accentValide(null), accentParDefaut);
    });

    test('et porte son nom', () {
      expect(nomDeLAccent(accentsProposes['Mauve']!), 'Mauve');
      expect(nomDeLAccent(const Color(0xFF000000)), 'Or');
    });
  });

  group('Les reglages se relisent', () {
    test('un aller-retour complet', () {
      final avant = MagasinReglages();
      avant.depuisJson({
        'theme': 'clair',
        'accent': accentsProposes['Azur']!.toARGB32(),
        'volume': 0.3,
        'vitesse': 1.25,
      });

      final apres = MagasinReglages()..depuisJson(avant.enJson());
      expect(apres.theme, TonTheme.clair);
      expect(apres.accent, accentsProposes['Azur']);
      expect(apres.volume, 0.3);
      expect(apres.vitesse, 1.25);
      expect(apres.mode, ThemeMode.light);
    });

    test('des reglages ecrits avant ces champs ne cassent rien', () {
      final m = MagasinReglages()..depuisJson({'theme': 'sombre'});
      expect(m.volume, 1.0);
      expect(m.vitesse, 1.0);
      expect(m.accent, accentParDefaut);
    });

    test('un theme inconnu retombe sur sombre', () {
      final m = MagasinReglages()..depuisJson({'theme': 'neon'});
      expect(m.theme, TonTheme.sombre);
      expect(m.mode, ThemeMode.dark);
    });

    test('une valeur du mauvais type ne fait pas tomber la lecture', () {
      final m = MagasinReglages()
        ..depuisJson({'volume': 'fort', 'vitesse': null, 'accent': 'or'});
      expect(m.volume, 1.0);
      expect(m.vitesse, 1.0);
      expect(m.accent, accentParDefaut);
    });
  });

  group('Le minuteur de veille', () {
    test('les durees se lisent en clair', () {
      expect(dureeLisible(const Duration(minutes: 45)), '45 min');
      expect(dureeLisible(const Duration(hours: 1)), '1 h');
      expect(dureeLisible(const Duration(hours: 1, minutes: 30)), '1 h 30');
    });

    test('le compte a rebours ne montre jamais zero', () {
      expect(restantLisible(Duration.zero), 'maintenant');
      expect(restantLisible(const Duration(seconds: 40)),
          'moins d une minute');
      // 90 s restantes, c'est « 2 min » et non « 1 min » : on arrondit vers
      // le haut pour ne pas annoncer une minute deja passee.
      expect(restantLisible(const Duration(seconds: 90)), '2 min');
      expect(restantLisible(const Duration(minutes: 60)), '1 h');
      expect(restantLisible(const Duration(minutes: 95)), '1 h 35');
    });

    test('armer pose une fin, annuler la retire', () {
      var maintenant = DateTime(2026, 12, 29, 22, 0);
      final v = Veille()..horloge = () => maintenant;

      expect(v.armee, isFalse);
      v.armer(const Duration(minutes: 30));
      expect(v.armee, isTrue);
      expect(v.restant, const Duration(minutes: 30));

      maintenant = maintenant.add(const Duration(minutes: 10));
      expect(v.restant, const Duration(minutes: 20));

      v.annuler();
      expect(v.armee, isFalse);
      expect(v.restant, Duration.zero);
      v.dispose();
    });

    test('le restant ne devient pas negatif', () {
      var maintenant = DateTime(2026, 12, 29, 22, 0);
      final v = Veille()..horloge = () => maintenant;
      v.armer(const Duration(minutes: 1));
      maintenant = maintenant.add(const Duration(minutes: 5));
      expect(v.restant, Duration.zero);
      v.annuler();
      v.dispose();
    });

    test('l echeance met en pause et desarme', () async {
      final v = Veille();
      var pauses = 0;
      v.surEcheance = () async => pauses++;
      v.armer(const Duration(hours: 1));

      await v.echoirMaintenant();
      expect(pauses, 1);
      expect(v.armee, isFalse, reason: 'un minuteur echu ne reste pas arme');
      v.dispose();
    });
  });
}
