//  L icone dans la barre de menus, en haut a droite de l ecran.
//
//  Elle sert a ce que la fenetre ne sert pas : savoir ce qui passe, et changer
//  de titre, sans rien ouvrir. On ecoute en travaillant ailleurs ; aller
//  chercher la fenetre pour une pause est un detour que personne ne fait, donc
//  on laissait plutot jouer.
//
//  Elle ne remplace pas `Menus`, qui tient la barre du haut quand l app est au
//  premier plan — celle-la n existe que pendant ce temps-la. Celle-ci reste.
//
//  **Ce qui est teste, et ce qui ne peut pas l etre.** Dessiner dans la barre
//  du systeme demande une session graphique, que les tests n ont pas. On
//  separe donc le quoi du comment : [EtatBarre] calcule ce qui doit s afficher,
//  sans AppKit et sans ecran, et c est lui que les tests tiennent.
//  [BarreDeMenus] ne fait que poser ce resultat sur des objets AppKit.

import AppKit

/// Ce que la barre de menus doit montrer, pour un titre et un etat de lecture.
///
/// Une structure, et non des lignes eparpillees dans la pose du menu : c est
/// la seule facon d affirmer quoi que ce soit la-dessus sans ecran.
struct EtatBarre: Equatable {
  /// Le symbole de l icone. Plein quand ca joue, creux quand c est en pause :
  /// la barre dit l etat d un coup d oeil, sans ouvrir le menu.
  let symbole: String

  /// L infobulle, au survol de l icone.
  let infobulle: String

  /// La premiere ligne du menu, qui ne se clique pas : elle informe.
  let ligneTitre: String

  /// Le libelle de l action de lecture. Il nomme ce qui va arriver, pas l etat
  /// present : « Pause » quand ca joue.
  let actionLecture: String

  /// Precedent, suivant et la lecture n ont aucun sens sans titre courant.
  let actionsActives: Bool

  init(titre: Titre?, enLecture: Bool) {
    guard let titre else {
      symbole = "music.note"
      infobulle = "RadiokoLeka"
      ligneTitre = "Rien ne joue"
      actionLecture = "Lecture"
      actionsActives = false
      return
    }

    symbole = enLecture ? "speaker.wave.2.fill" : "speaker.fill"
    actionLecture = enLecture ? "Pause" : "Lecture"
    actionsActives = true

    // Une radio n a pas d artiste : afficher « — » suivi de rien donnerait une
    // ligne qui se termine par un tiret. On dit ce qu elle est.
    let artiste = titre.artiste.trimmingCharacters(in: .whitespaces)
    let complement = titre.estRadio ? "En direct" : artiste
    ligneTitre = complement.isEmpty ? titre.title : "\(titre.title) — \(complement)"
    infobulle = ligneTitre
  }
}

/// L icone, son menu, et ce qu ils declenchent.
///
/// Les actions passent par des fermetures gardees ici, comme dans [Menus] : une
/// cible de menu doit etre un `NSObject` a selecteurs, et la coordination n a
/// pas a se couvrir de `@objc` pour cela.
@MainActor
final class BarreDeMenus: NSObject {
  private let basculerLecture: () -> Void
  private let titreSuivant: () -> Void
  private let titrePrecedent: () -> Void
  private let afficherFenetre: () -> Void

  /// Reference forte obligatoire : relache, l element disparait de la barre.
  private var element: NSStatusItem?
  private var itemTitre: NSMenuItem?
  private var itemLecture: NSMenuItem?
  private var itemPrecedent: NSMenuItem?
  private var itemSuivant: NSMenuItem?

  /// Le dernier etat pose. Rafraichir est appele a chaque battement de
  /// position, cinq fois par seconde : sans cette comparaison, on reecrirait
  /// les memes chaines dans les memes menus tout du long.
  private var dernier: EtatBarre?

  init(
    basculerLecture: @escaping () -> Void,
    titreSuivant: @escaping () -> Void,
    titrePrecedent: @escaping () -> Void,
    afficherFenetre: @escaping () -> Void
  ) {
    self.basculerLecture = basculerLecture
    self.titreSuivant = titreSuivant
    self.titrePrecedent = titrePrecedent
    self.afficherFenetre = afficherFenetre
    super.init()
  }

  @objc private func surLecture() { basculerLecture() }
  @objc private func surSuivant() { titreSuivant() }
  @objc private func surPrecedent() { titrePrecedent() }
  @objc private func surAfficher() { afficherFenetre() }

  /// Vraie une fois l icone en place. Sans session graphique — en
  /// verification, sous `ssh` — la barre du systeme n existe pas, et le reste
  /// de l app doit continuer sans elle plutot que de s arreter la.
  var posee: Bool { element?.button != nil }

  /// Installe l icone. A appeler une fois, au demarrage.
  func poser() {
    let element = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    let menu = NSMenu()

    // Ce qui joue. Desactive : c est une information, pas un bouton.
    let titre = NSMenuItem(title: "Rien ne joue", action: nil, keyEquivalent: "")
    titre.isEnabled = false
    menu.addItem(titre)
    menu.addItem(.separator())

    let lecture = NSMenuItem(title: "Lecture", action: #selector(surLecture), keyEquivalent: "")
    lecture.target = self
    menu.addItem(lecture)

    let precedent = NSMenuItem(title: "Titre precedent", action: #selector(surPrecedent),
                               keyEquivalent: "")
    precedent.target = self
    menu.addItem(precedent)

    let suivant = NSMenuItem(title: "Titre suivant", action: #selector(surSuivant),
                             keyEquivalent: "")
    suivant.target = self
    menu.addItem(suivant)

    menu.addItem(.separator())

    let fenetre = NSMenuItem(title: "Afficher RadiokoLeka", action: #selector(surAfficher),
                             keyEquivalent: "")
    fenetre.target = self
    menu.addItem(fenetre)

    menu.addItem(withTitle: "Quitter RadiokoLeka",
                 action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")

    // Sans cela, AppKit grise les entrees des qu une fenetre modale ou un
    // champ de saisie a le focus : le menu de la barre repond toujours.
    menu.autoenablesItems = false

    element.menu = menu
    self.element = element
    itemTitre = titre
    itemLecture = lecture
    itemPrecedent = precedent
    itemSuivant = suivant

    appliquer(EtatBarre(titre: nil, enLecture: false))
  }

  /// Met l icone et le menu d accord avec ce qui joue.
  func rafraichir(titre: Titre?, enLecture: Bool) {
    appliquer(EtatBarre(titre: titre, enLecture: enLecture))
  }

  /// Retire l icone de la barre.
  func retirer() {
    guard let element else { return }
    NSStatusBar.system.removeStatusItem(element)
    self.element = nil
    dernier = nil
  }

  private func appliquer(_ etat: EtatBarre) {
    guard etat != dernier else { return }
    dernier = etat

    if let bouton = element?.button {
      bouton.image = NSImage(systemSymbolName: etat.symbole,
                             accessibilityDescription: etat.infobulle)
      // Un modele suit le theme du systeme : noir sur barre claire, blanc sur
      // barre sombre, sans qu on ait a surveiller le changement.
      bouton.image?.isTemplate = true
      bouton.toolTip = etat.infobulle
    }

    itemTitre?.title = etat.ligneTitre
    itemLecture?.title = etat.actionLecture
    itemLecture?.isEnabled = etat.actionsActives
    itemPrecedent?.isEnabled = etat.actionsActives
    itemSuivant?.isEnabled = etat.actionsActives
  }
}
