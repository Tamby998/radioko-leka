import 'dart:async';

import 'package:flutter/material.dart';

import '../player/playback_controller.dart';
import '../reglages/magasin_reglages.dart';
import '../reglages/veille.dart';

/// L'ecran de reglages.
///
/// Le mobile n'en avait aucun quand macOS en portait six. Les quatre que la
/// tache demandait sont la — theme, accent, volume, vitesse — et le minuteur
/// de veille avec eux, parce que c'est le seul endroit ou on le cherche.
class VueReglages extends StatelessWidget {
  const VueReglages({super.key, required this.lecture});

  final PlaybackController lecture;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reglages')),
      body: ListenableBuilder(
        listenable: Listenable.merge([magasinReglages, veille]),
        builder: (context, _) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              const _Titre('Apparence'),
              _Carte(
                child: RadioGroup<TonTheme>(
                  groupValue: magasinReglages.theme,
                  onChanged: (t) =>
                      t == null ? null : magasinReglages.poserTheme(t),
                  child: Column(
                    children: [
                      for (final ton in TonTheme.values)
                        RadioListTile<TonTheme>(
                          value: ton,
                          title: Text(ton.libelle),
                          dense: true,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _Carte(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Couleur d accent — ${nomDeLAccent(magasinReglages.accent)}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final e in accentsProposes.entries)
                            _Pastille(
                              couleur: e.value,
                              nom: e.key,
                              choisie: e.value.toARGB32() ==
                                  magasinReglages.accent.toARGB32(),
                              surChoix: () =>
                                  magasinReglages.poserAccent(e.value),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 22),
              const _Titre('Lecture'),
              _Carte(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Column(
                    children: [
                      _Curseur(
                        icone: Icons.volume_up_rounded,
                        libelle: 'Volume',
                        valeur: magasinReglages.volume,
                        min: 0,
                        max: 1,
                        texte:
                            '${(magasinReglages.volume * 100).round()} %',
                        surChange: magasinReglages.poserVolume,
                      ),
                      const Divider(height: 18),
                      _Curseur(
                        icone: Icons.speed_rounded,
                        libelle: 'Vitesse',
                        valeur: magasinReglages.vitesse,
                        min: vitesseMin,
                        max: vitesseMax,
                        divisions:
                            ((vitesseMax - vitesseMin) * 20).round(),
                        texte: vitesseLisible(magasinReglages.vitesse),
                        surChange: magasinReglages.poserVitesse,
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'La vitesse ne vaut que pour l audio : les clips '
                            'passent par le lecteur officiel, qui garde la '
                            'sienne.',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 22),
              const _Titre('Minuteur de veille'),
              _CarteVeille(lecture: lecture),
            ],
          );
        },
      ),
    );
  }
}

class _CarteVeille extends StatefulWidget {
  const _CarteVeille({required this.lecture});

  final PlaybackController lecture;

  @override
  State<_CarteVeille> createState() => _CarteVeilleState();
}

class _CarteVeilleState extends State<_CarteVeille> {
  Timer? _tic;

  @override
  void initState() {
    super.initState();
    // Le compte a rebours se rafraichit a la seconde tant que l'ecran est
    // ouvert. Il s'arrete avec lui : personne ne regarde un minuteur qu'il
    // ne voit pas.
    _tic = Timer.periodic(const Duration(seconds: 1), (_) {
      if (veille.armee && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tic?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    if (veille.armee) {
      return _Carte(
        child: ListTile(
          leading: Icon(Icons.bedtime_rounded, color: couleurs.primary),
          title: Text('La musique s arrete dans ${restantLisible(veille.restant)}'),
          subtitle: const Text('Elle se met en pause, la file reste en place'),
          trailing: TextButton(
            onPressed: veille.annuler,
            child: const Text('Annuler'),
          ),
        ),
      );
    }

    return _Carte(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Arreter la musique apres…',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final d in dureesDeVeille)
                  ActionChip(
                    label: Text(dureeLisible(d)),
                    onPressed: () => veille.armer(d),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);

  final String texte;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
      child: Text(
        texte.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              letterSpacing: 1.1,
            ),
      ),
    );
  }
}

class _Carte extends StatelessWidget {
  const _Carte({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      margin: EdgeInsets.zero,
      child: child,
    );
  }
}

class _Pastille extends StatelessWidget {
  const _Pastille({
    required this.couleur,
    required this.nom,
    required this.choisie,
    required this.surChoix,
  });

  final Color couleur;
  final String nom;
  final bool choisie;
  final VoidCallback surChoix;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: nom,
      selected: choisie,
      button: true,
      child: InkWell(
        onTap: surChoix,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: couleur,
            shape: BoxShape.circle,
            border: Border.all(
              color: choisie
                  ? Theme.of(context).colorScheme.onSurface
                  : Colors.transparent,
              width: 2.5,
            ),
          ),
          child: choisie
              ? const Icon(Icons.check, size: 20, color: Colors.black87)
              : null,
        ),
      ),
    );
  }
}

class _Curseur extends StatelessWidget {
  const _Curseur({
    required this.icone,
    required this.libelle,
    required this.valeur,
    required this.min,
    required this.max,
    required this.texte,
    required this.surChange,
    this.divisions,
  });

  final IconData icone;
  final String libelle;
  final double valeur;
  final double min;
  final double max;
  final String texte;
  final int? divisions;
  final void Function(double) surChange;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icone, size: 20, color: couleurs.onSurfaceVariant),
        const SizedBox(width: 10),
        SizedBox(width: 64, child: Text(libelle)),
        Expanded(
          child: Slider(
            value: valeur.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: surChange,
          ),
        ),
        SizedBox(
          width: 52,
          child: Text(
            texte,
            textAlign: TextAlign.right,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: couleurs.onSurfaceVariant,
                ),
          ),
        ),
      ],
    );
  }
}
