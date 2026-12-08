//  La barre de menus du haut, celle qui existe pendant que l app est devant.
//
//  Les reglages vivent ici, a leur place sur macOS : le menu de l application,
//  avec Commande-virgule. Un bouton dans l en-tete faisait double emploi avec
//  une convention que tout le monde connait deja.
//
//  **Une table, et non douze fermetures nommees.** Chaque entree etait un
//  parametre d init, un champ, un `@objc` et une ligne de pose : quatre
//  endroits a tenir d accord pour un seul raccourci. Au-dela de quatre entrees
//  cela ne tient plus, et surtout rien ne disait que deux d entre elles
//  reclamaient la meme touche — on l apprenait en appuyant dessus. Les entrees
//  sont maintenant des donnees, [ActionMenu], que les tests peuvent lire.
//
//  L icone de la barre du systeme est ailleurs, dans [BarreDeMenus] : celle-ci
//  disparait avec le premier plan, celle-la reste.

import AppKit

/// Une entree de menu : ce qu elle dit, par quelle touche, et ce qu elle fait.
struct ActionMenu {
  let titre: String
  let touche: String
  let modificateurs: NSEvent.ModifierFlags
  let faire: () -> Void

  init(_ titre: String, _ touche: String = "",
       _ modificateurs: NSEvent.ModifierFlags = .command,
       faire: @escaping () -> Void) {
    self.titre = titre
    self.touche = touche
    self.modificateurs = modificateurs
    self.faire = faire
  }

  /// Le raccourci tel que le systeme le comprend : la touche et ses
  /// modificateurs. Deux entrees qui rendent la meme chaine se disputent la
  /// meme combinaison, et une seule des deux repondra.
  var raccourci: String? {
    guard !touche.isEmpty else { return nil }
    var rendu = ""
    if modificateurs.contains(.control) { rendu += "ctrl-" }
    if modificateurs.contains(.option) { rendu += "alt-" }
    if modificateurs.contains(.shift) { rendu += "maj-" }
    if modificateurs.contains(.command) { rendu += "cmd-" }
    return rendu + touche
  }
}

/// Un menu de la barre : son nom, et ce qu il contient.
///
/// Une entree sans titre est un separateur, qui n a rien d autre a porter.
struct MenuDeLaBarre {
  let titre: String
  let entrees: [ActionMenu?]

  init(_ titre: String, _ entrees: [ActionMenu?]) {
    self.titre = titre
    self.entrees = entrees
  }
}

/// Les raccourcis reclames par plus d une entree, une fois.
///
/// Rend un tableau trie, pour que deux appels sur les memes menus rendent la
/// meme chose et qu un test puisse l affirmer.
func doublonsDeRaccourcis(_ menus: [MenuDeLaBarre]) -> [String] {
  var vus: Set<String> = []
  var doubles: Set<String> = []
  for menu in menus {
    for entree in menu.entrees.compactMap({ $0 }) {
      guard let raccourci = entree.raccourci else { continue }
      if vus.contains(raccourci) { doubles.insert(raccourci) }
      vus.insert(raccourci)
    }
  }
  return doubles.sorted()
}

/// Ce que les menus savent declencher.
///
/// Toutes les fermetures ont un defaut qui ne fait rien, pour que les tests
/// puissent demander la vraie table sans monter l app : ils verifient alors sa
/// forme — les doublons de raccourcis, les entrees presentes — et non une
/// table de demonstration qui n aurait rien prouve.
@MainActor
struct CommandesDeMenu {
  var reglages: () -> Void = {}
  var basculerLecture: () -> Void = {}
  var precedent: () -> Void = {}
  var suivant: () -> Void = {}
  var deplacerDe: (Int) -> Void = { _ in }
  var basculerAleatoire: () -> Void = {}
  var cyclerRepetition: () -> Void = {}
  var volumeDe: (Double) -> Void = { _ in }
  var vitesseA: (Double) -> Void = { _ in }
  var vitesseDe: (Double) -> Void = { _ in }
  var basculerParoles: () -> Void = {}
  var cyclerVideo: () -> Void = {}
}

/// Les menus de l app, decrits une fois et a un seul endroit.
@MainActor
func menusDeLApp(_ c: CommandesDeMenu) -> [MenuDeLaBarre] {
  [
    MenuDeLaBarre("RadiokoLeka", [
      ActionMenu("Reglages…", ",", faire: c.reglages),
    ]),

    MenuDeLaBarre("Lecture", [
      // L espace seul, sans Commande : c est la convention de tous les
      // lecteurs, et elle ne gene pas tant qu aucun champ n a le focus.
      ActionMenu("Lecture / Pause", " ", [], faire: c.basculerLecture),
      nil,
      ActionMenu("Titre precedent", "\u{2190}", faire: c.precedent),
      ActionMenu("Titre suivant", "\u{2192}", faire: c.suivant),
      ActionMenu("Reculer de 10 s", "\u{2190}", [.command, .shift]) { c.deplacerDe(-10_000) },
      ActionMenu("Avancer de 10 s", "\u{2192}", [.command, .shift]) { c.deplacerDe(10_000) },
      nil,
      ActionMenu("Aleatoire", "s", faire: c.basculerAleatoire),
      ActionMenu("Repetition", "r", faire: c.cyclerRepetition),
    ]),

    MenuDeLaBarre("Son", [
      ActionMenu("Plus fort", "\u{2191}") { c.volumeDe(0.1) },
      ActionMenu("Moins fort", "\u{2193}") { c.volumeDe(-0.1) },
      nil,
      ActionMenu("Plus vite", "\u{2191}", [.command, .shift]) { c.vitesseDe(0.25) },
      ActionMenu("Moins vite", "\u{2193}", [.command, .shift]) { c.vitesseDe(-0.25) },
      ActionMenu("Vitesse normale", "0") { c.vitesseA(1) },
    ]),

    MenuDeLaBarre("Affichage", [
      ActionMenu("Paroles", "l", faire: c.basculerParoles),
      ActionMenu("Video", "j", faire: c.cyclerVideo),
    ]),

    // macOS greffe Reduire et Zoom ici. Vide de notre cote, donc.
    MenuDeLaBarre("Fenetre", []),
  ]
}

@MainActor
final class Menus: NSObject {
  /// Une cible par entree. `NSMenuItem.target` ne retient pas la sienne : sans
  /// ce tableau, elles seraient liberees aussitot posees et les entrees ne
  /// repondraient plus.
  private var cibles: [Cible] = []

  @MainActor
  private final class Cible: NSObject {
    private let faire: () -> Void
    init(_ faire: @escaping () -> Void) {
      self.faire = faire
      super.init()
    }
    @objc func declencher() { faire() }
  }

  /// Pose la barre. `nom` sert au menu de l application, que macOS attend en
  /// premier et nomme d apres l app.
  func poser(nom: String, menus: [MenuDeLaBarre]) {
    cibles = []
    let barre = NSMenu()

    for menu in menus {
      let entree = NSMenuItem()
      let sous = NSMenu(title: menu.titre)
      for action in menu.entrees {
        guard let action else {
          sous.addItem(.separator())
          continue
        }
        let item = NSMenuItem(title: action.titre, action: #selector(Cible.declencher),
                              keyEquivalent: action.touche)
        item.keyEquivalentModifierMask = action.modificateurs
        let cible = Cible(action.faire)
        cibles.append(cible)
        item.target = cible
        sous.addItem(item)
      }
      entree.submenu = sous
      barre.addItem(entree)

      // macOS place Reduire, Zoom et la liste des fenetres ouvertes dans ce
      // menu-la ; encore faut-il lui dire lequel c est.
      if menu.titre == "Fenetre" { NSApplication.shared.windowsMenu = sous }
    }

    NSApplication.shared.mainMenu = barre

    // Rendues ici, et non dans la table : elles visent le premier repondant du
    // moment — l application, la fenetre — et non une fermeture a nous.
    ajouterStandards(barre, nom: nom)
  }

  /// Les entrees que macOS traite lui-meme, greffees sur les menus deja poses.
  private func ajouterStandards(_ barre: NSMenu, nom: String) {
    guard let menuApp = barre.item(at: 0)?.submenu else { return }
    menuApp.insertItem(withTitle: "A propos de \(nom)",
                       action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                       keyEquivalent: "", at: 0)
    menuApp.insertItem(.separator(), at: 1)
    menuApp.addItem(.separator())
    menuApp.addItem(withTitle: "Masquer \(nom)",
                    action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    menuApp.addItem(withTitle: "Quitter \(nom)",
                    action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

    guard let menuFenetre = barre.items.first(where: { $0.submenu?.title == "Fenetre" })?.submenu
    else { return }
    menuFenetre.addItem(withTitle: "Reduire",
                        action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    menuFenetre.addItem(withTitle: "Zoom",
                        action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
  }
}
