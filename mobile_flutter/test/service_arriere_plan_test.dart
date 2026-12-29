import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radiokoleka/models/track.dart';
import 'package:radiokoleka/player/playback_controller.dart' show Repetition;
import 'package:radiokoleka/player/service_arriere_plan.dart';

Track _titre({
  required bool lecteurVisible,
  required Set<Capability> capacites,
  String source = 'youtube',
}) =>
    Track(
      uri: 'test:1',
      source: source,
      externalId: 'abc',
      title: 'Un titre',
      artists: const [Artist(id: 'a', source: 'test', name: 'Un artiste')],
      duration: const Duration(minutes: 3),
      capabilities: capacites,
      requiresVisiblePlayer: lecteurVisible,
    );

void main() {
  group('ServiceArrierePlan', () {
    test('publie une radio : elle a le droit de jouer sans etre regardee', () {
      final service = ServiceArrierePlan();
      service.publier(
        titre: _titre(
          lecteurVisible: false,
          capacites: {Capability.stream, Capability.audioOnly, Capability.background},
          source: 'radio',
        ),
        enLecture: true,
        position: Duration.zero,
      );

      expect(service.mediaItem.value, isNotNull);
      expect(service.playbackState.value.playing, isTrue);
      // Une radio n'a pas de duree : pas de barre qui n'avance jamais.
      expect(service.mediaItem.value!.duration, isNull);
    });

    // Ces trois tests affirmaient l'inverse jusqu'au 26 novembre 2026 : un clip
    // devait disparaitre de la notification, parce qu'il passait par le lecteur
    // IFrame et que celui-ci doit rester affiche. Il n'est plus sur le chemin —
    // un clip est resolu en flux audio et joue comme une radio — donc la regle
    // a change, et ces tests disent la nouvelle.

    test('publie un clip : il passe par son flux audio, comme une radio', () {
      final service = ServiceArrierePlan();
      service.publier(
        titre: _titre(
          lecteurVisible: true,
          capacites: {Capability.stream, Capability.background},
        ),
        enLecture: true,
        position: Duration.zero,
      );

      expect(service.mediaItem.value, isNotNull);
      expect(service.playbackState.value.playing, isTrue);
      // Un clip a une duree, lui : la barre doit avancer.
      expect(service.mediaItem.value!.duration, const Duration(minutes: 3));
    });

    test('publie aussi un titre sans la capacite background', () {
      final service = ServiceArrierePlan();
      service.publier(
        titre: _titre(
          lecteurVisible: false,
          capacites: {Capability.stream, Capability.audioOnly},
        ),
        enLecture: true,
        position: Duration.zero,
      );

      expect(service.mediaItem.value, isNotNull);
    });

    test('la notification suit le titre courant', () {
      final service = ServiceArrierePlan();
      service.publier(
        titre: _titre(
          lecteurVisible: false,
          capacites: {Capability.audioOnly, Capability.background},
          source: 'radio',
        ),
        enLecture: true,
        position: Duration.zero,
      );
      expect(service.mediaItem.value!.artist, 'En direct');

      service.publier(
        titre: _titre(
          lecteurVisible: true,
          capacites: {Capability.stream},
        ),
        enLecture: true,
        position: Duration.zero,
      );

      expect(service.mediaItem.value!.artist, 'Un artiste');
      expect(service.playbackState.value.playing, isTrue);
    });

    test('retirer efface la notification et repose l etat', () {
      final service = ServiceArrierePlan();
      service.publier(
        titre: _titre(
          lecteurVisible: false,
          capacites: {Capability.audioOnly, Capability.background},
          source: 'radio',
        ),
        enLecture: true,
        position: Duration.zero,
      );
      expect(service.mediaItem.value, isNotNull);

      service.retirer();

      expect(service.mediaItem.value, isNull);
      expect(service.playbackState.value.playing, isFalse);
      expect(service.playbackState.value.processingState,
          AudioProcessingState.idle);
    });

    test('les boutons du systeme sont relayes, pas joues ici', () async {
      final service = ServiceArrierePlan();
      final appels = <String>[];
      service.surLecture = () async => appels.add('lecture');
      service.surPause = () async => appels.add('pause');
      service.surSuivant = () async => appels.add('suivant');
      service.surPrecedent = () async => appels.add('precedent');
      service.surDeplacement = (ou) async => appels.add('aller ${ou.inSeconds}');

      await service.play();
      await service.pause();
      await service.skipToNext();
      await service.skipToPrevious();
      await service.seek(const Duration(seconds: 42));

      expect(appels,
          ['lecture', 'pause', 'suivant', 'precedent', 'aller 42']);
    });

    test('l aleatoire et la repetition sont relayes aussi', () async {
      final service = ServiceArrierePlan();
      final appels = <String>[];
      service.surAleatoire = () async => appels.add('aleatoire');
      service.surRepetition = () async => appels.add('repetition');

      // Le mode envoye par le systeme est ignore : la file n'a que ses
      // propres etats, et c'est le controleur qui les tient.
      await service.setShuffleMode(AudioServiceShuffleMode.all);
      await service.setRepeatMode(AudioServiceRepeatMode.one);

      expect(appels, ['aleatoire', 'repetition']);
    });

    test('l etat de la file est publie au systeme', () {
      final service = ServiceArrierePlan();
      service.publier(
        titre: _titre(
          lecteurVisible: false,
          capacites: {Capability.stream, Capability.audioOnly},
        ),
        enLecture: true,
        position: Duration.zero,
        aleatoire: true,
        repetition: Repetition.titre,
      );

      final etat = service.playbackState.value;
      expect(etat.shuffleMode, AudioServiceShuffleMode.all);
      expect(etat.repeatMode, AudioServiceRepeatMode.one);
      expect(etat.systemActions, contains(MediaAction.setShuffleMode));
      expect(etat.systemActions, contains(MediaAction.setRepeatMode));
    });

    test('une radio ne propose ni battage ni boucle', () {
      final service = ServiceArrierePlan();
      service.publier(
        titre: _titre(
          lecteurVisible: false,
          capacites: {Capability.stream, Capability.audioOnly},
          source: 'radio',
        ),
        enLecture: true,
        position: Duration.zero,
      );

      // On ne boucle pas du direct, et on ne le parcourt pas.
      expect(service.playbackState.value.systemActions, isEmpty);
    });

    test('le chargement se voit dans la notification', () {
      final service = ServiceArrierePlan();
      final titre = _titre(
        lecteurVisible: false,
        capacites: {Capability.stream, Capability.audioOnly},
      );

      service.publier(
        titre: titre,
        enLecture: false,
        position: Duration.zero,
        chargement: true,
      );
      expect(service.playbackState.value.processingState,
          AudioProcessingState.loading);

      service.publier(titre: titre, enLecture: true, position: Duration.zero);
      expect(service.playbackState.value.processingState,
          AudioProcessingState.ready);
    });
  });
}
