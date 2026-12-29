import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import 'player/permission_notifications.dart';
import 'player/playback_controller.dart';
import 'player/service_arriere_plan.dart';
import 'reglages/magasin_reglages.dart';
import 'reglages/veille.dart';
import 'services/api_client.dart';
import 'ui/reglages.dart';
import 'ui/barre_flottante.dart';
import 'ui/image_pochette.dart';
import 'ui/ouverture.dart';
import 'ui/rayons.dart';
import 'ui/lecteur.dart';
import 'ui/listes.dart';
import 'ui/radios.dart';
import 'ui/recherche.dart';

/// Le Worker deploye, et non `127.0.0.1` : un telephone ne joint pas la boucle
/// locale d'un portable. Surchargeable au build pour pointer un Worker de test.
///
///   flutter run --dart-define=RADIOKOLEKA_API_URL=http://192.168.1.12:8787
const apiBaseUrl = String.fromEnvironment(
  'RADIOKOLEKA_API_URL',
  defaultValue: 'https://radiokoleka-api.radiokoleka.workers.dev',
);

/// Les deux couleurs du projet, celles que porte le nom : « radio » pour la
/// premiere, « leka » pour la seconde. Memes valeurs que l'app macOS.
const couleurRadio = Color(0xFFF2C94C);
const couleurLeka = Color(0xFF7BD88F);

/// Les surfaces sont neutres, et c'est voulu.
///
/// `ColorScheme.fromSeed` teinte tout avec la graine : le fond sortait a
/// (22, 19, 11), un brun que personne n'avait choisi et qui tirait l'app vers
/// le sale. Une seule couleur doit chanter — l'or de « radio » — et elle ne
/// chante que sur du neutre.
const _fond = Color(0xFF0E0E11);
const _surface = Color(0xFF17171B);
const _surfaceHaute = Color(0xFF212127);

/// On part de la graine et on neutralise les surfaces, plutot que d'ecrire
/// le schema a la main.
///
/// Ecrit a la main, il laissait `primaryContainer`, `secondaryContainer` et
/// les autres jetons aux valeurs d'usine de Flutter : le bouton « Reessayer »
/// sortait en turquoise, une couleur qui n'existe nulle part dans ce projet.
/// Un schema incomplet ne se voit pas a la compilation, seulement a l'ecran,
/// et seulement sur l'ecran qu'on n'a pas regarde.
/// Les memes neutres, cote clair.
///
/// Du blanc pur donnait un ecran qui brule a cote des pochettes : les
/// surfaces sont a peine teintees, et c'est l'accent qui porte la couleur,
/// exactement comme en sombre.
const _fondClair = Color(0xFFFBFBFD);
const _surfaceClaire = Color(0xFFF2F2F6);
const _surfaceClaireHaute = Color(0xFFE8E8EE);

/// Le schema, construit a partir de l'accent choisi.
///
/// Ce n'est plus une constante depuis que l'accent se regle : la graine
/// change, les surfaces non.
ColorScheme schemaDe(Color graine, Brightness luminosite) {
  final base = ColorScheme.fromSeed(
    seedColor: graine,
    brightness: luminosite,
  );
  // Noir ou blanc sur l'accent, selon ce qui se lit. Un or clair portait du
  // texte blanc illisible des qu'on a quitte la seule couleur du depart.
  final surAccent = graine.computeLuminance() > 0.45
      ? const Color(0xFF14130D)
      : const Color(0xFFFFFFFF);

  if (luminosite == Brightness.dark) {
    return base.copyWith(
      primary: graine,
      onPrimary: surAccent,
      secondary: couleurLeka,
      onSecondary: const Color(0xFF05140A),
      surface: _fond,
      onSurface: const Color(0xFFF4F4F6),
      surfaceContainerLow: _surface,
      surfaceContainer: _surface,
      surfaceContainerHigh: _surfaceHaute,
      surfaceContainerHighest: _surfaceHaute,
      onSurfaceVariant: const Color(0xFF9A9AA4),
      outline: const Color(0xFF34343C),
      outlineVariant: const Color(0xFF26262D),
    );
  }

  return base.copyWith(
    primary: graine,
    onPrimary: surAccent,
    secondary: couleurLeka,
    onSecondary: const Color(0xFF05140A),
    surface: _fondClair,
    onSurface: const Color(0xFF14141A),
    surfaceContainerLow: _surfaceClaire,
    surfaceContainer: _surfaceClaire,
    surfaceContainerHigh: _surfaceClaireHaute,
    surfaceContainerHighest: _surfaceClaireHaute,
    onSurfaceVariant: const Color(0xFF5B5B66),
    outline: const Color(0xFFC9C9D2),
    outlineVariant: const Color(0xFFDFDFE6),
  );
}

/// Le sombre d'origine, garde pour tout ce qui lisait `schemaSombre`.
final schemaSombre = schemaDe(couleurRadio, Brightness.dark);

/// Le service d'arriere-plan se monte avant l'ecran.
///
/// Sans lui, Android coupe le son des que l'app n'est plus affichee : il faut
/// un service au premier plan pour qu'une lecture survive au passage en
/// arriere-plan. Il ne s'allume que pour ce qui a le droit de jouer sans
/// etre regarde — voir [ServiceArrierePlan].
///
/// Si l'initialisation echoue, l'app demarre quand meme : mieux vaut une
/// lecture qui s'arrete quand on masque l'ecran qu'une app qui ne s'ouvre
/// pas.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  ServiceArrierePlan? service;
  try {
    service = await AudioService.init(
      builder: ServiceArrierePlan.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'xyz.radiokoleka.app.lecture',
        androidNotificationChannelName: 'Lecture',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      ),
    );
  } catch (_) {
    service = null;
  }

  // Juste apres le service, et avant le premier ecran : sans cette demande,
  // la notification de lecture ne s'affiche pas sur Android 13 et au-dela.
  // On n'attend pas de reponse pour demarrer — l'app s'ouvre pendant que la
  // boite de dialogue est posee.
  unawaited(demanderLesNotifications());

  runApp(RadiokoLekaApp(service: service));
}

class RadiokoLekaApp extends StatefulWidget {
  const RadiokoLekaApp({super.key, this.service});

  final ServiceArrierePlan? service;

  @override
  State<RadiokoLekaApp> createState() => _RadiokoLekaAppState();
}

class _RadiokoLekaAppState extends State<RadiokoLekaApp> {
  final RadiokoLekaApi _api = RadiokoLekaApi(baseUrl: apiBaseUrl);
  late final PlaybackController _lecture =
      PlaybackController(service: widget.service);

  @override
  void initState() {
    super.initState();
    // Les listes sont sur le disque : on les relit avant que l'onglet ne
    // s'ouvre, sinon il s'affiche vide une fraction de seconde.
    magasinListes.charger();

    // Le volume et la vitesse gardes rejoignent le lecteur des leur lecture,
    // et a chaque changement ensuite. Le magasin ne connait pas le lecteur :
    // c'est l'app qui les presente l'un a l'autre.
    magasinReglages
      ..surVolume = _lecture.poserVolume
      ..surVitesse = _lecture.poserVitesse
      ..charger();
    magasinReglages.addListener(_redessiner);

    // La veille met en pause, elle n'arrete pas : la file reste en place.
    veille.surEcheance = _lecture.mettreEnPause;
  }

  void _redessiner() => setState(() {});

  @override
  void dispose() {
    magasinReglages.removeListener(_redessiner);
    _lecture.dispose();
    _api.close();
    super.dispose();
  }

  ThemeData _theme(Brightness luminosite) {
    final schema = schemaDe(magasinReglages.accent, luminosite);
    return ThemeData(
      useMaterial3: true,
      colorScheme: schema,
      scaffoldBackgroundColor: schema.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: schema.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: true,
      ),
      // Des coins francs et larges : c'est ce qui donne aux ecrans leur
      // parente, plus que n'importe quelle couleur.
      cardTheme: const CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(20)),
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: schema.primary,
        inactiveTrackColor: schema.outlineVariant,
        thumbColor: schema.primary,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        overlayColor: schema.primary.withValues(alpha: 0.12),
      ),
      listTileTheme: const ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RadiokoLeka',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: magasinReglages.mode,
      // L'ouverture se pose par-dessus l'accueil, qui est construit dessous
      // des la premiere frame : les appels reseau partent pendant qu'elle
      // joue, et la liste est la quand le voile se leve.
      home: Ouverture(enfant: Accueil(api: _api, lecture: _lecture)),
    );
  }
}

/// La coque : trois onglets et, sous eux, la barre du titre en cours.
class Accueil extends StatefulWidget {
  const Accueil({super.key, required this.api, required this.lecture});

  final RadiokoLekaApi api;
  final PlaybackController lecture;

  @override
  State<Accueil> createState() => _AccueilState();
}

class _AccueilState extends State<Accueil> {
  int _onglet = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack et non un simple switch : changer d'onglet ne doit pas
      // relancer les appels reseau de celui qu'on quitte.
      body: SafeArea(
        child: Column(
          children: [
            EnTete(lecture: widget.lecture),
            Expanded(
              child: IndexedStack(
                index: _onglet,
                children: [
                  VueRadios(api: widget.api, lecture: widget.lecture),
                  VueRayons(api: widget.api, lecture: widget.lecture),
                  VueRecherche(api: widget.api, lecture: widget.lecture),
                  VueListes(api: widget.api, lecture: widget.lecture),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BarreDuTitre(api: widget.api, lecture: widget.lecture),
          BarreFlottante(
            onglets: const [
              Onglet(Icons.radio_rounded, 'Radios'),
              Onglet(Icons.library_music_rounded, 'Rayons'),
              Onglet(Icons.search_rounded, 'Recherche'),
              Onglet(Icons.queue_music_rounded, 'Listes'),
            ],
            choisi: _onglet,
            surChoix: (i) => setState(() => _onglet = i),
          ),
        ],
      ),
    );
  }
}

/// Le bandeau du haut : le logo, le nom qu'il porte, et l'acces aux reglages.
///
/// Une roue dentee ici plutot qu'un cinquieme onglet : les quatre onglets
/// sont des destinations ou l'on revient, les reglages un detour dont on
/// ressort.
class EnTete extends StatelessWidget {
  const EnTete({super.key, required this.lecture});

  final PlaybackController lecture;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        children: [
          Image.asset('assets/logo.png', width: 28, height: 28),
          const SizedBox(width: 8),
          Text(
            'RadiokoLeka',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                ),
          ),
          const Spacer(),
          // Le minuteur arme se voit depuis n'importe quel onglet : sinon on
          // ne sait plus si la musique va s'arreter, ni quand.
          ListenableBuilder(
            listenable: veille,
            builder: (context, _) => veille.armee
                ? Padding(
                    padding: const EdgeInsets.only(right: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.bedtime_rounded,
                          size: 15,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          restantLisible(veille.restant),
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          IconButton(
            tooltip: 'Reglages',
            icon: const Icon(Icons.tune_rounded, size: 21),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => VueReglages(lecture: lecture),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// La barre toujours visible quand quelque chose joue.
///
/// Elle ne porte pas le lecteur : elle y mene. Un clip YouTube exige que son
/// lecteur reste a l'ecran, ce qu'une barre de 64 pixels ne peut pas offrir.
class BarreDuTitre extends StatelessWidget {
  const BarreDuTitre({super.key, required this.api, required this.lecture});

  final RadiokoLekaApi api;
  final PlaybackController lecture;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: lecture,
      builder: (context, _) {
        final titre = lecture.current;
        if (titre == null) return const SizedBox.shrink();

        final couleurs = Theme.of(context).colorScheme;
        // Une carte posee, de la meme famille que la barre juste en dessous :
        // deux bandes pleine largeur empilees fermaient le bas de l'ecran.
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Material(
            color: couleurs.surfaceContainerHigh,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => VueLecteur(
                    api: api,
                    lecture: lecture,
                    titre: titre,
                  ),
                ),
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    Pochette(url: titre.artworkUrl, taille: 44),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            titre.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          Text(
                            titre.estRadio ? 'En direct' : titre.artistNames,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: couleurs.onSurfaceVariant,
                                    ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: lecture.togglePlayPause,
                      icon: Icon(
                        lecture.enLecture ? Icons.pause : Icons.play_arrow,
                      ),
                    ),
                    IconButton(
                      onPressed: lecture.suivant,
                      icon: const Icon(Icons.skip_next),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Pochette carree, avec le repli qui va avec : beaucoup de radios n'en ont
/// pas, et une URL morte ne doit pas casser une liste.
class Pochette extends StatelessWidget {
  const Pochette({super.key, required this.url, this.taille = 56});

  final String? url;
  final double taille;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final repli = Container(
      width: taille,
      height: taille,
      color: couleurs.surfaceContainerHigh,
      child: Icon(
        Icons.music_note_rounded,
        size: taille * 0.42,
        color: couleurs.onSurfaceVariant,
      ),
    );

    // Le SizedBox n est pas decoratif : sur le web, une image refusee par
    // CORS ne declenche pas toujours `errorBuilder`, et la case se reduisait
    // a rien — quatre stations sur dix affichaient un titre decale, sans
    // vignette ni trou. Le cadre est reserve d abord, rempli ensuite.
    return SizedBox(
      width: taille,
      height: taille,
      child: ClipRRect(
        // Le rayon suit la taille : 6 sur une vignette de liste faisait un
        // carre a peine adouci a cote d'une pochette de lecture a 28.
        borderRadius: BorderRadius.circular(taille * 0.26),
        // Le fond est peint d'abord, l'image par-dessus. Sans lui, une
        // vignette encore en train de charger ne dessinait rien du tout :
        // dans une liste, une ligne sur trois n'avait pas de case, juste un
        // trou, et la liste semblait cassee le temps du chargement.
        child: Stack(
          fit: StackFit.expand,
          children: [
            repli,
            if (url != null)
              ImagePochette(
                url: url!,
                width: taille,
                height: taille,
                repli: const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }
}
