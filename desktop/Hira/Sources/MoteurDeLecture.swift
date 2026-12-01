//  Ce que les deux moteurs ont en commun.
//
//  `Lecteur` joue un clip dans la WebView, `LecteurAudio` joue un flux avec
//  AVFoundation. Le titre courant decide lequel sert, par `Etat.enVideo`, et
//  personne d autre : la vue et la coordination lisaient chacune leur propre
//  copie de ce choix, a l identique, puis repetaient le ternaire
//  `enVideo ? lecteur.x : audio.x` a six endroits. Elles passent maintenant
//  par un seul `moteur`.
//
//  Hors du protocole, et pour de bonnes raisons :
//
//  - `jouer` ne prend pas la meme entree de chaque cote — un identifiant de
//    clip d un cote, une URL de flux de l autre. Les unifier demanderait
//    d inventer un type commun qui ne dirait rien de plus.
//  - `surEchec` n existe que cote audio. La video a sa propre voie de refus,
//    par codes (100, 101, 150, 153), que `MemoireDesRefus` traite a part.
//  - `pret`, `refus` et `vue` n ont de sens que pour la WebView.

import Foundation

@MainActor
protocol MoteurDeLecture: AnyObject {
  var enLecture: Bool { get }
  var positionMs: Int { get }

  /// Reserve aux verifications, qui y posent des crochets a usage unique.
  /// L app ne s en sert pas : elle prend `surLectureSysteme`.
  var surLecture: (() -> Void)? { get set }
  /// Crochet de l app : volume et vitesse a reposer, lecture a publier.
  var surLectureSysteme: (() -> Void)? { get set }
  /// Appelee quand le titre va au bout, pour que la file enchaine.
  var surFin: (() -> Void)? { get set }

  func basculer()
  func aller(_ ms: Int)
  /// Volume de 0 a 1, des deux cotes. Chaque moteur convertit s il le faut.
  func volume(_ niveau: Double)
  func vitesse(_ facteur: Double)
  func arreter()
}
