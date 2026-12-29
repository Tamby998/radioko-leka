import 'package:audio_service/audio_service.dart';

import '../models/track.dart';
import 'playback_controller.dart' show Repetition;

/// Le service qui tient la lecture quand l'app n'est plus a l'ecran.
///
/// Il ne joue rien lui-meme : il relaie. La lecture reste dans
/// [PlaybackController] ; ce service lui donne une existence pour Android —
/// une notification, les boutons du casque, l'ecran verrouille — et surtout
/// un service au premier plan, sans lequel le systeme coupe le son des qu'on
/// masque l'app.
///
/// Il s'allume pour tout ce qui joue. La distinction d'avant — radios en
/// arriere-plan, clips seulement a l'ecran — venait du lecteur IFrame, qui
/// devait rester affiche pour jouer. Il n'est plus sur le chemin : un clip
/// passe maintenant par son flux audio, et un flux audio s'ecoute sans etre
/// regarde. Voir `fluxAudioYoutube` dans [PlaybackController].
class ServiceArrierePlan extends BaseAudioHandler with SeekHandler {
  /// Branches par [PlaybackController] : le service ne connait pas la file,
  /// il ne fait que transmettre ce qu'on lui demande.
  Future<void> Function()? surLecture;
  Future<void> Function()? surPause;
  Future<void> Function()? surSuivant;
  Future<void> Function()? surPrecedent;
  Future<void> Function(Duration ou)? surDeplacement;
  Future<void> Function()? surArret;
  Future<void> Function()? surAleatoire;
  Future<void> Function()? surRepetition;

  @override
  Future<void> play() async => surLecture?.call();

  @override
  Future<void> pause() async => surPause?.call();

  @override
  Future<void> skipToNext() async => surSuivant?.call();

  @override
  Future<void> skipToPrevious() async => surPrecedent?.call();

  @override
  Future<void> seek(Duration position) async => surDeplacement?.call(position);

  @override
  Future<void> stop() async {
    await surArret?.call();
    retirer();
  }

  /// Le systeme envoie l'etat qu'il veut ; la file n'a que deux etats, donc
  /// on bascule et on republie le vrai. Reproduire ici la machine a etats du
  /// controleur serait la dupliquer, et les deux divergeraient.
  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode mode) async =>
      surAleatoire?.call();

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async =>
      surRepetition?.call();

  /// Annonce au systeme ce qui passe. Sans titre, rien n'est publie.
  void publier({
    required Track titre,
    required bool enLecture,
    required Duration position,
    /// La duree du fichier, quand le lecteur la connait. Celle du catalogue
    /// n'est qu'une annonce, et elle est parfois plus courte que le morceau :
    /// la barre de la notification se remplissait alors avant la fin.
    Duration? duree,
    /// Vrai entre la demande et le premier son. Sans lui, la notification
    /// affichait « en lecture » pendant une resolution d'adresse qui peut
    /// prendre une seconde en 4G : le bouton pause ne repondait pas, et rien
    /// ne disait pourquoi.
    bool chargement = false,
    bool aleatoire = false,
    Repetition repetition = Repetition.aucune,
  }) {
    final totale = duree ?? titre.duration;
    mediaItem.add(MediaItem(
      id: titre.uri,
      title: titre.title,
      artist: titre.estRadio ? 'En direct' : titre.artistNames,
      // Une radio n'a pas de duree : la donner afficherait une barre qui
      // n'avance jamais.
      duration: titre.estRadio || totale == Duration.zero ? null : totale,
      artUri: titre.artworkUrl == null ? null : Uri.parse(titre.artworkUrl!),
    ));

    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (enLecture) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      // Une radio ne se parcourt pas, et on ne boucle pas du direct : seule
      // la file d'un catalogue accepte d'etre battue ou repetee.
      systemActions: titre.estRadio
          ? const {}
          : const {
              MediaAction.seek,
              MediaAction.setShuffleMode,
              MediaAction.setRepeatMode,
            },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: chargement
          ? AudioProcessingState.loading
          : AudioProcessingState.ready,
      playing: enLecture,
      updatePosition: position,
      shuffleMode: aleatoire
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
      repeatMode: switch (repetition) {
        Repetition.aucune => AudioServiceRepeatMode.none,
        Repetition.titre => AudioServiceRepeatMode.one,
        Repetition.liste => AudioServiceRepeatMode.all,
      },
    ));
  }

  /// Efface la notification et laisse tomber le service au premier plan.
  void retirer() {
    if (playbackState.value.processingState == AudioProcessingState.idle &&
        !playbackState.value.playing) {
      return;
    }
    mediaItem.add(null);
    playbackState.add(PlaybackState(
      processingState: AudioProcessingState.idle,
      playing: false,
    ));
  }
}
