//  Tests de la logique pure de l app.
//
//  Pas de XCTest, pas d Xcode : un binaire qui affirme et qui sort non nul si
//  quelque chose casse. Meme principe que le banc, et c est deja ce qui a sauve
//  deux fois le banc lui-meme.
//
//  Ils existent parce que le journal a trouve quatre defauts en une journee que
//  des tests auraient attrapes avant l utilisateur : la fin de titre non
//  branchee, la file non cliquable, le double encodage d uri, les paroles qui
//  mangeaient la liste. Les trois premiers etaient du cablage — intestables
//  sans interface. Le quatrieme etait une machine a etats, et celle-la se
//  teste.

import AppKit
import Foundation
import SwiftUI

var echecs = 0
var passes = 0

func verifier(_ quoi: String, _ condition: @autoclosure () -> Bool) {
  if condition() {
    passes += 1
    print("  ok   \(quoi)")
  } else {
    echecs += 1
    print("  ECHEC \(quoi)")
  }
}

func egal<T: Equatable>(_ quoi: String, _ obtenu: T, _ attendu: T) {
  if obtenu == attendu {
    passes += 1
    print("  ok   \(quoi)")
  } else {
    echecs += 1
    print("  ECHEC \(quoi) — obtenu \(obtenu), attendu \(attendu)")
  }
}

// --- Adresses de pochettes ---------------------------------------------

func titreYouTube(_ id: String, pochette: String?) -> Titre {
  Titre(uri: "youtube:\(id)", title: "T", artists: [Artiste(name: "A", id: "chaine")],
        durationMs: 200_000, artworkUrl: pochette, capabilities: ["stream"],
        requiresVisiblePlayer: true, streamUrl: nil)
}

print("\nAdresses de pochettes")

egal("la vignette demande mqdefault",
     adressePochette(titreYouTube("abc", pochette:
       "https://i.ytimg.com/vi/abc/maxresdefault.jpg"), .vignette)?.absoluteString,
     "https://i.ytimg.com/vi/abc/mqdefault.jpg")

egal("la grande demande hqdefault",
     adressePochette(titreYouTube("abc", pochette:
       "https://i.ytimg.com/vi/abc/maxresdefault.jpg"), .grande)?.absoluteString,
     "https://i.ytimg.com/vi/abc/hqdefault.jpg")

egal("une adresse deja en hqdefault est reecrite quand meme",
     adressePochette(titreYouTube("abc", pochette:
       "https://i.ytimg.com/vi/abc/hqdefault.jpg"), .vignette)?.absoluteString,
     "https://i.ytimg.com/vi/abc/mqdefault.jpg")

egal("une source etrangere garde son adresse",
     adressePochette(titreYouTube("abc", pochette:
       "https://creatornode.audius.co/image/xyz.jpg"), .vignette)?.absoluteString,
     "https://creatornode.audius.co/image/xyz.jpg")

verifier("pas de pochette rend nil",
         adressePochette(titreYouTube("abc", pochette: nil), .vignette) == nil)

// --- Calage des paroles -------------------------------------------------
//
// La recherche binaire est le seul vrai algorithme de l app, et une erreur de
// borne y est invisible a l oeil : la ligne surlignee a juste « l air » en
// retard. D ou les bornes testees une par une.

print("\nCalage des paroles")

MainActor.assumeIsolated {
  let etat = Etat()
  etat.paroles = [
    LigneParole(atMs: 0, text: "zero"),
    LigneParole(atMs: 5_000, text: "cinq"),
    LigneParole(atMs: 10_000, text: "dix"),
    LigneParole(atMs: 20_000, text: "vingt"),
  ]

  egal("au tout debut, la premiere ligne", etat.ligne(a: 0), 0)
  egal("entre deux lignes, la precedente", etat.ligne(a: 7_000), 1)
  egal("pile sur une ligne, celle-la", etat.ligne(a: 10_000), 2)
  egal("une milliseconde avant, la precedente", etat.ligne(a: 9_999), 1)
  egal("apres la derniere, la derniere", etat.ligne(a: 999_000), 3)

  let vide = Etat()
  egal("sans paroles, aucune ligne", vide.ligne(a: 1_000), -1)

  // Un seul horodatage, place plus loin que zero : avant lui, rien n est
  // atteint. C est le cas qui faisait surligner la ligne 0 a tort.
  let tardive = Etat()
  tardive.paroles = [LigneParole(atMs: 8_000, text: "tard")]
  egal("avant le premier horodatage, aucune ligne", tardive.ligne(a: 3_000), -1)
  egal("apres, la ligne", tardive.ligne(a: 8_000), 0)
}

// --- Cycles des options -------------------------------------------------

print("\nCycles des options")

egal("repetition : aucune -> titre", Repetition.aucune.suivante, .titre)
egal("repetition : titre -> liste", Repetition.titre.suivante, .liste)
egal("repetition : liste -> aucune", Repetition.liste.suivante, .aucune)

egal("video : grande -> reduite", TailleVideo.grande.suivante, .reduite)
egal("video : reduite -> masquee", TailleVideo.reduite.suivante, .masquee)
egal("video : masquee -> grande", TailleVideo.masquee.suivante, .grande)

// Le minimum que l API demande ne doit pas se perdre dans un refactor.
egal("la taille reduite reste au minimum", TailleVideo.reduite.cote, COTE_MINIMAL)
egal("le minimum vaut 200", COTE_MINIMAL, 200)

// --- Couleurs -----------------------------------------------------------

print("\nCouleurs")

// On ne compare pas des `Color`, on verifie qu une valeur illisible ne fait
// pas tomber l interface.
verifier("un hexadecimal trop court ne plante pas", {
  _ = Color(hex: "ABC")
  return true
}())
verifier("un hexadecimal invalide ne plante pas", {
  _ = Color(hex: "ZZZZZZ")
  return true
}())
verifier("le diese est tolere", {
  _ = Color(hex: "#F2C94C")
  return true
}())

// --- Memoire des refus --------------------------------------------------

print("\nMemoire des refus")

// Le 5 novembre 2026, une panne d integration YouTube a fait echouer tous les
// clips. L app a condamne 89 titres et banni 20 chaines — presque tous les
// artistes malgaches du catalogue. Ces verifications tiennent le garde-fou
// pose ensuite : un refus n est grave qu une fois qu une lecture a reussi
// derriere, et une serie de refus sans aucune reussite n est pas croyable.

@MainActor
func memoireNeuve() -> MemoireDesRefus {
  let dossier = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("rl-tests-\(UUID().uuidString)", isDirectory: true)
  try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
  return MemoireDesRefus(dossier: dossier)
}

MainActor.assumeIsolated {
  let m = memoireNeuve()
  m.retenir("youtube:a", chaine: "ch1", pourquoi: "erreur:150")
  egal("un refus seul n est pas encore grave", m.uris.count, 0)
  m.succes()
  egal("il l est une fois qu un titre a joue", m.uris.count, 1)
  verifier("et il est bien retenu", m.contient("youtube:a"))

  let panne = memoireNeuve()
  for i in 0..<12 {
    panne.retenir("youtube:p\(i)", chaine: "ch\(i)", pourquoi: "erreur:150")
  }
  egal("douze refus d affilee n en gravent aucun", panne.uris.count, 0)
  egal("et aucune chaine n est comptee", panne.chaines.count, 0)
  // L app lit ce drapeau pour arreter d enchainer et nommer la vraie cause
  // au lieu d afficher « indisponible » sur un titre innocent.
  egal("et la panne se signale a l app", panne.panneSuspectee, true)
  panne.succes()
  egal("une reussite apres la panne ne ressuscite rien", panne.uris.count, 0)

  let isole = memoireNeuve()
  isole.retenir("youtube:seul", chaine: "ch", pourquoi: "erreur:150")
  egal("un refus isole ne crie pas a la panne", isole.panneSuspectee, false)
  egal("et il n impose aucun repos", isole.enRepos, false)

  // Le repos est le correctif du 5 novembre : tant qu il court, l app ne
  // demande plus rien a YouTube, et c est ce qui laisse la porte se rouvrir.
  let repos = memoireNeuve()
  for i in 0..<6 { repos.retenir("youtube:r\(i)", chaine: "ch", pourquoi: "erreur:150") }
  egal("la panne impose un repos", repos.enRepos, true)
  egal("et il se compte en secondes", repos.reposRestant > 0, true)
  repos.succes()
  egal("une lecture reussie leve le repos", repos.enRepos, false)
  egal("et il ne reste rien a attendre", repos.reposRestant, 0)

  let chaine = memoireNeuve()
  chaine.retenir("youtube:x", chaine: "meme", pourquoi: "erreur:150")
  chaine.retenir("youtube:y", chaine: "meme", pourquoi: "erreur:150")
  chaine.succes()
  verifier("deux refus sur une chaine l ecartent",
           chaine.chainesEcartees.contains("meme"))

  let pays = memoireNeuve()
  pays.retenir("radio:1", chaine: "radio:MG", pourquoi: "flux mort")
  pays.retenir("radio:2", chaine: "radio:MG", pourquoi: "flux mort")
  pays.succes()
  verifier("deux flux morts ne bannissent pas un pays",
           !pays.chainesEcartees.contains("radio:MG"))

  let remise = memoireNeuve()
  remise.retenir("youtube:z", chaine: "ch", pourquoi: "erreur:150")
  remise.succes()
  remise.toutOublier()
  egal("tout oublier vide la memoire", remise.uris.count, 0)
}

// --- Barre de menus -----------------------------------------------------
//
// Poser une icone dans la barre du systeme demande une session graphique, que
// ces tests n ont pas. Ce qui se teste, c est le calcul : quel symbole, quelle
// ligne, quelles entrees actives. `BarreDeMenus` ne fait que l appliquer.

print("\nBarre de menus")

func unTitre(_ nom: String, artiste: String, uri: String = "youtube:x") -> Titre {
  Titre(uri: uri, title: nom, artists: [Artiste(name: artiste, id: "ch")],
        durationMs: 200_000, artworkUrl: nil, capabilities: ["stream"],
        requiresVisiblePlayer: true, streamUrl: nil)
}

let vide = EtatBarre(titre: nil, enLecture: false)
egal("sans titre, la barre le dit", vide.ligneTitre, "Rien ne joue")
verifier("et n offre rien a actionner", !vide.actionsActives)
egal("l action proposee reste Lecture", vide.actionLecture, "Lecture")

let joue = EtatBarre(titre: unTitre("Vazo", artiste: "Rossy"), enLecture: true)
egal("un titre qui joue s annonce avec son artiste", joue.ligneTitre, "Vazo — Rossy")
egal("l action nomme ce qui va arriver, pas l etat present", joue.actionLecture, "Pause")
verifier("et les entrees s activent", joue.actionsActives)

let enPause = EtatBarre(titre: unTitre("Vazo", artiste: "Rossy"), enLecture: false)
egal("en pause, l action redevient Lecture", enPause.actionLecture, "Lecture")
verifier("le symbole distingue les deux etats", joue.symbole != enPause.symbole)

// Une radio n a pas d artiste. Sans ce cas, la ligne se terminait par un tiret
// suivi de rien.
let radio = EtatBarre(titre: unTitre("RDJ", artiste: "", uri: "radio:rdj"),
                      enLecture: true)
egal("une radio s annonce en direct", radio.ligneTitre, "RDJ — En direct")

let sansArtiste = EtatBarre(titre: unTitre("Inconnu", artiste: ""), enLecture: true)
egal("un titre sans artiste n a pas de tiret orphelin",
     sansArtiste.ligneTitre, "Inconnu")

egal("l infobulle dit la meme chose que la ligne", joue.infobulle, joue.ligneTitre)

// Rafraichir est appele cinq fois par seconde : deux etats identiques doivent
// se reconnaitre, sinon on reecrit les memes chaines tout du long.
verifier("deux etats identiques sont egaux",
         EtatBarre(titre: unTitre("Vazo", artiste: "Rossy"), enLecture: true) == joue)

// --- Menus et raccourcis ------------------------------------------------
//
// C est la vraie table de l app qui est examinee, pas une table de
// demonstration : `CommandesDeMenu()` fournit des fermetures qui ne font rien,
// et `menusDeLApp` rend exactement ce que `lancerApplication` posera.

print("\nMenus et raccourcis")

// La table est isolee au fil principal, comme tout ce qui touche AppKit. Ces
// tests y sont deja — un binaire de test n a qu un fil — mais le compilateur
// ne le sait pas du code de premier niveau. `assumeIsolated` le lui dit, et
// c est exact ici.
MainActor.assumeIsolated {
let table = menusDeLApp(CommandesDeMenu())

// Le defaut que cette table existe pour empecher. Deux entrees sur la meme
// combinaison : une seule repond, et on ne l apprend qu en appuyant dessus.
egal("aucun raccourci n est reclame deux fois", doublonsDeRaccourcis(table), [])

let noms = table.map(\.titre)
egal("le menu de l app vient en premier, comme macOS l attend", noms.first, "RadiokoLeka")
verifier("le menu Fenetre existe, pour Reduire et Zoom", noms.contains("Fenetre"))

let entrees = table.flatMap { $0.entrees.compactMap { $0 } }
let titres = entrees.map(\.titre)

// Suivant existait sans Precedent : on pouvait avancer dans la file au clavier,
// jamais reculer.
verifier("titre precedent a son entree", titres.contains("Titre precedent"))
verifier("titre suivant aussi", titres.contains("Titre suivant"))

verifier("tout ce qui a un titre a une action a declencher",
         entrees.allSatisfy { !$0.titre.isEmpty })

// L espace seul, sans Commande : la convention des lecteurs. Un ⌘-espace
// serait pris par Spotlight.
let lecture = entrees.first { $0.titre == "Lecture / Pause" }
egal("lecture et pause tiennent sur l espace", lecture?.touche, " ")
verifier("sans aucun modificateur", lecture?.modificateurs == [])

// Les fleches servent deux fois : seules pour le titre, avec Majuscule pour
// se deplacer dedans. C est la distinction qui evite le doublon ci-dessus.
let reculer = entrees.first { $0.titre == "Reculer de 10 s" }
egal("reculer se distingue par Majuscule", reculer?.raccourci, "maj-cmd-\u{2190}")
let precedent = entrees.first { $0.titre == "Titre precedent" }
egal("la fleche seule change de titre", precedent?.raccourci, "cmd-\u{2190}")

// Une entree sans touche n a pas de raccourci a disputer a personne.
egal("sans touche, pas de raccourci",
     ActionMenu("Rien", faire: {}).raccourci, String?.none)
}

// --- Ile dynamique ------------------------------------------------------
//
// Les mesures sont celles relevees le 8 decembre 2026 sur la machine : un
// portable a encoche et un moniteur sans. `geometrieIle` ne touche ni AppKit
// ni l ecran, donc on peut les rejouer telles quelles.

print("\nIle dynamique")

// Built-in Retina Display : 1710 x 1112, encoche de x=751 a x=959.
let portable = MesuresEcran(
  cadre: CGRect(x: 0, y: 0, width: 1710, height: 1112),
  auxGauche: CGRect(x: 0, y: 1074.5, width: 751, height: 37.5),
  auxDroite: CGRect(x: 959, y: 1074.5, width: 751, height: 37.5))

// PRO2217WE-D : 1920 x 1080, pose a droite du portable, sans encoche.
let moniteur = MesuresEcran(cadre: CGRect(x: 1710, y: 69, width: 1920, height: 1080))

egal("l encoche du portable est reconnue", portable.encoche?.width, 208)
egal("et sa hauteur relevee", portable.encoche?.height, 37.5)
verifier("le moniteur n en a pas", moniteur.encoche == nil)

// Deux zones qui se touchent ne laissent aucun creux. macOS les publie quand
// meme sur certains ecrans : les prendre pour une encoche poserait une barre
// de largeur nulle.
let colle = MesuresEcran(
  cadre: CGRect(x: 0, y: 0, width: 1000, height: 1000),
  auxGauche: CGRect(x: 0, y: 960, width: 500, height: 40),
  auxDroite: CGRect(x: 500, y: 960, width: 500, height: 40))
verifier("deux zones qui se touchent ne font pas une encoche", colle.encoche == nil)

let repliee = geometrieIle(portable, ouverte: false)
verifier("repliee, l ile se range autour de l encoche", repliee.autourDeLEncoche)
egal("elle deborde de dix points de chaque cote", repliee.cadre.width, 208 + 20)
egal("elle epouse la hauteur de l encoche", repliee.cadre.height, 37.5)
egal("son haut touche le haut de l ecran", repliee.cadre.maxY, 1112)

// Centree sur l encoche, et non sur l ecran. Sur cette machine les deux
// coincident — l encoche y est pile au milieu, 855 de part et d autre — donc
// la mesure du portable ne peut rien prouver ici. Il faut une encoche
// decentree pour que la distinction se voie, et rien ne garantit qu un Mac
// n en ait pas une.
egal("elle est centree sur l encoche", repliee.cadre.midX, 855)

let decentre = MesuresEcran(
  cadre: CGRect(x: 0, y: 0, width: 1000, height: 800),
  auxGauche: CGRect(x: 0, y: 760, width: 300, height: 40),
  auxDroite: CGRect(x: 400, y: 760, width: 600, height: 40))
let dessus = geometrieIle(decentre, ouverte: false)
egal("une encoche decentree emmene l ile avec elle", dessus.cadre.midX, 350)
verifier("et non au centre de l ecran", dessus.cadre.midX != decentre.cadre.midX)

let ouverte = geometrieIle(portable, ouverte: true)
egal("ouverte, elle prend sa hauteur", ouverte.cadre.height, HAUTEUR_ILE)
egal("et sa largeur", ouverte.cadre.width, LARGEUR_ILE)
egal("toujours accrochee en haut", ouverte.cadre.maxY, 1112)
egal("et toujours centree sur l encoche", ouverte.cadre.midX, 855)
verifier("elle pend sous la barre de menus", ouverte.cadre.minY < 1074.5)

let surMoniteur = geometrieIle(moniteur, ouverte: true)
verifier("sur un ecran sans encoche, elle ne pretend pas en avoir une",
         !surMoniteur.autourDeLEncoche)
egal("elle s y centre sur l ecran", surMoniteur.cadre.midX, moniteur.cadre.midX)
egal("en haut de cet ecran-la, pas d un autre", surMoniteur.cadre.maxY, 69 + 1080)

// Repliee sur un ecran sans encoche : une pastille, pas une barre pleine
// largeur qui generait la barre de menus.
let pastille = geometrieIle(moniteur, ouverte: false)
verifier("repliee, elle y reste discrete", pastille.cadre.width < 200)
verifier("et basse", pastille.cadre.height < 40)

// --- Raisons d ouvrir l ile ---------------------------------------------
//
// Quatre choses peuvent vouloir l ile ouverte, et elles se chevauchent. Le
// defaut qu elles existent pour empecher : on survole l icone pendant que le
// changement de titre l avait deja ouverte, le minuteur retombe, et elle se
// referme sous le curseur.

print("\nRaisons d ouvrir l ile")

verifier("sans rien, elle reste fermee", !RaisonsDOuverture().ouverte)

var r = RaisonsDOuverture()
r.unTitre = true
verifier("un titre seul ne l ouvre pas", !r.ouverte)

r.survolDeLIcone = true
verifier("le survol de l icone l ouvre", r.ouverte)
r.survolDeLIcone = false
verifier("et la quitter la referme", !r.ouverte)

r.changementRecent = true
verifier("un changement de titre l ouvre", r.ouverte)
r.survolDeLIcone = true
r.changementRecent = false
verifier("le minuteur retombe, mais le curseur la retient", r.ouverte)

// On passe de l icone a l ile sans la perdre entre les deux.
r.survolDeLIcone = false
r.survolDeLIle = true
verifier("elle survit au passage de l icone a l ile", r.ouverte)
r.survolDeLIle = false
verifier("et se ferme quand on a tout quitte", !r.ouverte)

r.epinglee = true
verifier("un clic l epingle ouverte", r.ouverte)
r.epinglee = false
verifier("le clic suivant la relache", !r.ouverte)

// Rien a montrer : aucune raison ne tient. Une ile vide sous l encoche ne
// serait qu une tache.
var muette = RaisonsDOuverture()
muette.epinglee = true
muette.survolDeLIcone = true
muette.changementRecent = true
verifier("sans titre, aucune raison ne tient", !muette.ouverte)

// --- Apparence de l ile -------------------------------------------------

print("\nApparence de l ile")

egal("le verre est la matiere par defaut", Reglages().ile, ApparenceIle.verre)
verifier("et l ile est montree par defaut", Reglages().ileAffichee)

// Les reglages deja ecrits sur la machine n ont pas ces cles. Un `Codable`
// bute sur une cle absente : sans valeurs optionnelles, la premiere ouverture
// apres mise a jour repartirait des defauts, couleurs et listes comprises.
let ancien = Data("""
{"theme":"clair","accent":"FF0000","second":"00FF00","volume":0.5,
 "vitesse":1.0,"api":"","demarrerEnLecture":false,"tailleVideo":"reduite"}
""".utf8)
if let relus = try? JSONDecoder().decode(Reglages.self, from: ancien) {
  egal("d anciens reglages se relisent encore", relus.accent, "FF0000")
  egal("et prennent le verre par defaut", relus.ile, ApparenceIle.verre)
  verifier("sans perdre le theme choisi", relus.theme == .clair)
} else {
  echecs += 1
  print("  ECHEC d anciens reglages se relisent encore — decodage refuse")
}

egal("une matiere inconnue retombe sur le verre",
     Reglages(apparenceIle: "hologramme").ile, ApparenceIle.verre)

// --- La bibliotheque locale ---------------------------------------------

print("\nLa bibliotheque locale")

verifier("un mp3 est de la musique", estUnFichierAudio("Vazo.mp3"))
verifier("une extension en majuscules aussi", estUnFichierAudio("VAZO.M4A"))
verifier("un flac aussi", estUnFichierAudio("/a/b/Vazo.flac"))
verifier("une pochette n en est pas", !estUnFichierAudio("cover.jpg"))
verifier("un fichier de notes non plus", !estUnFichierAudio("album.nfo"))
verifier("un fichier sans extension non plus", !estUnFichierAudio("Vazo"))
// macOS ne decode pas ogg : l accepter ne produirait que des titres muets.
verifier("ni un ogg, que macOS ne lit pas", !estUnFichierAudio("Vazo.ogg"))

egal("une uri locale porte son chemin",
     uriDeFichier("/Users/x/Musique/Vazo.mp3"), "fichier:/Users/x/Musique/Vazo.mp3")
egal("et se relit", cheminDeLUri("fichier:/Users/x/Musique/Vazo.mp3"),
     "/Users/x/Musique/Vazo.mp3")
verifier("une uri YouTube n est pas un fichier",
         cheminDeLUri("youtube:abc123") == nil)
verifier("ni un prefixe sans chemin", cheminDeLUri("fichier:") == nil)

// --- Le nom tire du fichier ---------------------------------------------

print("\nLe nom tire du fichier")

egal("l extension tombe", nomDeSecours("/a/Vazo.mp3"), "Vazo")
egal("le numero de piste aussi", nomDeSecours("/a/03 - Vazo.mp3"), "Vazo")
egal("avec un point", nomDeSecours("/a/01. Nalainao.m4a"), "Nalainao")
egal("sans separateur", nomDeSecours("/a/07 Tsy mitovy.flac"), "Tsy mitovy")
egal("les tirets bas deviennent des espaces",
     nomDeSecours("/a/mon_morceau.wav"), "mon morceau")
// Un fichier qui n est qu un numero garde son nom : « 03 » vaut mieux que rien.
egal("un nom qui n est qu un numero survit", nomDeSecours("/a/03.mp3"), "03")
// Une annee n est pas un numero de piste : rien ne la suit.
egal("une annee seule n est pas une piste", nomDeSecours("/a/1979.mp3"), "1979")

// --- Le titre produit ---------------------------------------------------

print("\nLe titre produit")

let local = titreLocal(chemin: "/Users/x/Musique/Vazo.mp3", titre: "Vazo",
                       artiste: "Rossy", dureeMs: 200_000, pochette: nil)
egal("il prend l etiquette du fichier", local.title, "Vazo")
egal("et son artiste", local.artiste, "Rossy")
// Ce qui decide du moteur : sans cela, `lancer` enverrait le fichier a la
// WebView de YouTube, qui n en ferait rien.
verifier("il ne veut pas de lecteur video", !local.videoObligatoire)
verifier("ce n est pas un clip", local.video == nil)
verifier("ni une radio", !local.estRadio)

let sansEtiquette = titreLocal(chemin: "/a/05 - Sans etiquette.mp3", titre: nil,
                               artiste: nil, dureeMs: 0, pochette: nil)
egal("sans etiquette, le nom vient du fichier",
     sansEtiquette.title, "Sans etiquette")
egal("et l artiste est dit franchement",
     sansEtiquette.artiste, "Ma bibliotheque")
// Une etiquette vide est une etiquette absente : sans cela, la ligne
// s afficherait vide au lieu de retomber sur le nom du fichier.
egal("une etiquette vide retombe sur le fichier",
     titreLocal(chemin: "/a/Vazo.mp3", titre: "  ", artiste: "",
                dureeMs: 0, pochette: nil).title, "Vazo")

// L adresse doit survivre a `URL(string:)`, c est ce que `lancer` lui fait.
// Un chemin avec un espace ou un accent ne survit pas sans encodage.
let accentue = titreLocal(chemin: "/a/Mes Musiques/Été à Tana.mp3", titre: nil,
                          artiste: nil, dureeMs: 0, pochette: nil)
if let flux = accentue.streamUrl, let url = URL(string: flux) {
  egal("un chemin accentue se relit entier", url.path, "/a/Mes Musiques/Été à Tana.mp3")
  verifier("et reste un fichier", url.isFileURL)
} else {
  echecs += 1
  print("  ECHEC un chemin accentue se relit entier — adresse illisible")
}

let range = trierTitresLocaux([
  titreLocal(chemin: "/a/c.mp3", titre: "Zebu", artiste: "Rossy",
             dureeMs: 0, pochette: nil),
  titreLocal(chemin: "/a/a.mp3", titre: "Anio", artiste: "Rossy",
             dureeMs: 0, pochette: nil),
  titreLocal(chemin: "/a/b.mp3", titre: "Tsiky", artiste: "Lowis",
             dureeMs: 0, pochette: nil),
])
egal("l artiste range d abord", range.map(\.artiste), ["Lowis", "Rossy", "Rossy"])
egal("puis le titre", range.map(\.title), ["Tsiky", "Anio", "Zebu"])

// Les reglages deja sur la machine n ont pas la cle du dossier.
let avantBibliotheque = Data("""
{"theme":"sombre","accent":"F2C94C","second":"7BD88F","volume":1.0,
 "vitesse":1.0,"api":"","demarrerEnLecture":true,"tailleVideo":"grande"}
""".utf8)
if let relus = try? JSONDecoder().decode(Reglages.self, from: avantBibliotheque) {
  verifier("d anciens reglages se relisent sans dossier",
           relus.dossierBibliotheque == nil)
} else {
  echecs += 1
  print("  ECHEC d anciens reglages se relisent sans dossier — decodage refuse")
}

// --- Le cache du catalogue ----------------------------------------------

print("\nLe cache du catalogue")

egal("un genre a son espace de noms", cleDeGenre("gasy"), "genre:gasy")
egal("une playlist a le sien", cleDePlaylist("gasy"), "playlist:gasy")
verifier("et les deux ne se confondent pas",
         cleDeGenre("gasy") != cleDePlaylist("gasy"))

func rayonTest(_ titres: Int, _ vu: Date) -> RayonEnCache {
  RayonEnCache(
    titres: (0..<titres).map {
      Titre(uri: "test:\($0)", title: "T\($0)", artists: [], durationMs: 0,
            artworkUrl: nil, capabilities: ["stream"], requiresVisiblePlayer: false,
            streamUrl: nil)
    },
    vu: vu)
}

let maintenant = Date(timeIntervalSince1970: 1_800_000_000)
var beaucoup: [String: RayonEnCache] = [:]
for i in 0..<30 {
  // Le rayon 0 est le plus vieux, le 29 le plus frais.
  beaucoup["genre:r\(i)"] = rayonTest(1, maintenant.addingTimeInterval(Double(i)))
}
let elagues = rayonsElagues(beaucoup, garder: 20)
egal("on ne garde que le plafond", elagues.count, 20)
verifier("le plus frais reste", elagues["genre:r29"] != nil)
verifier("le plus vieux part", elagues["genre:r0"] == nil)
verifier("la coupure tombe au bon endroit",
         elagues["genre:r10"] != nil && elagues["genre:r9"] == nil)

let peu = ["genre:a": rayonTest(1, maintenant)]
egal("sous le plafond, rien ne bouge", rayonsElagues(peu, garder: 20), peu)
egal("un plafond nul vide tout", rayonsElagues(peu, garder: 0), [:])

// --- Frais ou cache -----------------------------------------------------

print("\nFrais ou cache")

let troisFrais = rayonTest(3, maintenant).titres
let deuxGardes = rayonTest(2, maintenant).titres

egal("le frais passe devant le cache",
     servir(frais: troisFrais, garde: deuxGardes), .frais(troisFrais))
egal("le frais passe meme sans cache",
     servir(frais: troisFrais, garde: nil), .frais(troisFrais))
egal("sans frais, le cache sert",
     servir(frais: [], garde: deuxGardes), .cache(deuxGardes))
egal("sans rien, rien", servir(frais: [], garde: nil), .vide)
// Un cache vide n est pas un cache : il ne doit pas donner le ton « cache,
// lecture impossible » sur un rayon qui n affiche rien.
egal("un cache vide ne compte pas", servir(frais: [], garde: []), .vide)

// --- L age du cache -----------------------------------------------------

print("\nL age du cache")

egal("quelques minutes", ageDuCache(maintenant.addingTimeInterval(-300),
                                   maintenant: maintenant), "il y a 5 min")
egal("jamais zero minute", ageDuCache(maintenant.addingTimeInterval(-10),
                                     maintenant: maintenant), "il y a 1 min")
egal("des heures", ageDuCache(maintenant.addingTimeInterval(-7200),
                              maintenant: maintenant), "il y a 2 h")
egal("des jours", ageDuCache(maintenant.addingTimeInterval(-3 * 86_400),
                             maintenant: maintenant), "il y a 3 j")
egal("au dela, on arrondit", ageDuCache(maintenant.addingTimeInterval(-90 * 86_400),
                                        maintenant: maintenant), "il y a plus d un mois")
// Une horloge qui recule ne doit pas produire « il y a -4 min ».
egal("une horloge qui recule", ageDuCache(maintenant.addingTimeInterval(240),
                                          maintenant: maintenant), "a l instant")

// --- Le catalogue se relit ----------------------------------------------

print("\nLe catalogue se relit")

let aEcrire = CatalogueEnCache(
  genres: [Genre(slug: "gasy", label: "Musique malgache", tagline: "De Mahaleo…",
                 count: 75, pochettes: ["https://x/1.jpg"])],
  playlists: [Playlist(slug: "hira", title: "Decouverte Hira", kind: "editoriale",
                       description: "Catalogue de depart", count: 5, pochettes: nil)],
  rayons: ["genre:gasy": rayonTest(2, maintenant)],
  ecrit: maintenant)

let encodeur = JSONEncoder()
encodeur.dateEncodingStrategy = .iso8601
let decodeur = JSONDecoder()
decodeur.dateDecodingStrategy = .iso8601

if let octets = try? encodeur.encode(aEcrire),
   let relu = try? decodeur.decode(CatalogueEnCache.self, from: octets) {
  egal("les genres reviennent", relu.genres.map(\.slug), ["gasy"])
  egal("avec leur mosaique", relu.genres.first?.pochettes ?? [], ["https://x/1.jpg"])
  egal("les playlists aussi", relu.playlists.map(\.slug), ["hira"])
  egal("et les titres gardes", relu.rayons["genre:gasy"]?.titres.count, 2)
  egal("la date survit a l aller-retour", relu.ecrit, maintenant)
} else {
  echecs += 1
  print("  ECHEC le catalogue se relit — encodage ou decodage refuse")
}

// Un cache illisible ne doit jamais faire tomber le demarrage.
verifier("un cache corrompu se refuse proprement",
         (try? decodeur.decode(CatalogueEnCache.self,
                               from: Data("{\"genres\":".utf8))) == nil)

// --- Bilan --------------------------------------------------------------

print("\n\(passes) verifications passent, \(echecs) echouent\n")
exit(echecs == 0 ? 0 : 1)
