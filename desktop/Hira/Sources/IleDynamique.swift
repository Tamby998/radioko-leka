//  Un bandeau autour de l encoche, qui dit ce qui passe.
//
//  L idee vient de l iPhone, ou elle s appelle l ile dynamique et s appuie sur
//  ActivityKit. **Rien de tel n existe ici** : macOS n ouvre aucune API sur
//  l encoche, et ActivityKit cote Mac est annonce pour 27.3, absent du SDK au
//  8 decembre 2026. On fait donc ce que font toutes les apps du genre — une
//  fenetre sans bordure posee par-dessus la barre de menus, placee a la main
//  d apres les mesures de l ecran.
//
//  C est un montage, et il faut le savoir : il repose sur la geometrie que
//  `NSScreen` publie, pas sur un contrat. Une version de macOS qui deplace la
//  barre ou change ces mesures le decalera.
//
//  **Pas sur l ecran verrouille.** Il appartient a `loginwindow`, et aucune app
//  tierce n y dessine. Ce qui s y affiche vient du Now Playing du systeme, que
//  `CentreDeLecture` alimente deja.
//
//  Ce qui est teste : [geometrieIle], qui calcule ou poser la fenetre. Elle ne
//  touche ni AppKit ni l ecran, donc les tests rejouent les mesures reelles des
//  deux ecrans de la machine — celui a encoche et celui sans.

import AppKit
import SwiftUI

/// Les mesures d un ecran dont l ile a besoin.
///
/// Une structure plutot que `NSScreen` : les tests ne peuvent pas en fabriquer
/// un, et tout ce qui sert ici tient en trois champs.
struct MesuresEcran: Equatable {
  /// Le cadre complet, coordonnees AppKit — origine en bas a gauche.
  let cadre: CGRect
  /// Les zones de barre de menus a gauche et a droite de l encoche. Nulles sur
  /// un ecran qui n en a pas.
  let auxGauche: CGRect?
  let auxDroite: CGRect?

  init(cadre: CGRect, auxGauche: CGRect? = nil, auxDroite: CGRect? = nil) {
    self.cadre = cadre
    self.auxGauche = auxGauche
    self.auxDroite = auxDroite
  }

  init(_ ecran: NSScreen) {
    cadre = ecran.frame
    auxGauche = ecran.auxiliaryTopLeftArea
    auxDroite = ecran.auxiliaryTopRightArea
  }

  /// L encoche, quand il y en a une : le creux entre les deux zones.
  ///
  /// Deux zones qui se touchent ne laissent aucun creux : c est un ecran sans
  /// encoche dont macOS publie quand meme les zones.
  var encoche: CGRect? {
    guard let g = auxGauche, let d = auxDroite, d.minX > g.maxX else { return nil }
    return CGRect(x: g.maxX, y: g.minY, width: d.minX - g.maxX, height: g.height)
  }
}

/// Ou poser la fenetre de l ile, et sous quelle forme.
struct GeometrieIle: Equatable {
  /// Le cadre de la fenetre, coordonnees AppKit.
  let cadre: CGRect
  /// Vrai quand l ecran a une encoche et que l ile se range autour d elle.
  /// Faux sur un ecran ordinaire, ou elle pend simplement du haut.
  let autourDeLEncoche: Bool
}

/// Hauteur de l ile une fois ouverte. Assez pour une pochette et deux lignes.
let HAUTEUR_ILE: CGFloat = 148
/// Largeur minimale une fois ouverte.
let LARGEUR_ILE: CGFloat = 420

/// Calcule ou poser l ile.
///
/// Elle est centree sur l encoche quand il y en a une, et sur l ecran sinon.
/// Centrer sur l ecran dans les deux cas serait faux : rien ne garantit que
/// l encoche soit au milieu, et la mesure dit qu elle ne l est pas exactement.
///
/// Repliee, elle epouse l encoche — un peu plus large, pour que les deux se
/// confondent. Sur un ecran sans encoche elle se reduit a une pastille, parce
/// qu une barre noire pleine largeur sous la barre de menus serait une gene et
/// non une information.
func geometrieIle(_ mesures: MesuresEcran, ouverte: Bool) -> GeometrieIle {
  let ecran = mesures.cadre
  let haut = ecran.maxY

  guard let encoche = mesures.encoche else {
    let largeur = ouverte ? LARGEUR_ILE : 180
    let hauteur = ouverte ? HAUTEUR_ILE : 28
    return GeometrieIle(
      cadre: CGRect(x: ecran.midX - largeur / 2, y: haut - hauteur,
                    width: largeur, height: hauteur),
      autourDeLEncoche: false)
  }

  // Debordement de chaque cote quand elle est repliee : sans lui, l ile
  // s alignerait au pixel sur l encoche et on ne la verrait jamais.
  let marge: CGFloat = 10
  let largeur = ouverte ? max(LARGEUR_ILE, encoche.width + 2 * marge)
                        : encoche.width + 2 * marge
  let hauteur = ouverte ? HAUTEUR_ILE : encoche.height

  return GeometrieIle(
    cadre: CGRect(x: encoche.midX - largeur / 2, y: haut - hauteur,
                  width: largeur, height: hauteur),
    autourDeLEncoche: true)
}

/// Pourquoi l ile serait ouverte, a un instant donne.
///
/// Quatre choses peuvent la vouloir ouverte, et elles se chevauchent : on
/// survole l icone **puis** l ile, on epingle pendant qu un changement de
/// titre l avait deja ouverte. Chacune qui fermerait en partant refermerait
/// sous les autres. Elles sont donc rassemblees ici, et une seule question est
/// posee : y a-t-il encore une raison ?
struct RaisonsDOuverture: Equatable {
  /// Un clic sur l icone l a epinglee. Elle le reste jusqu au clic suivant.
  var epinglee = false
  /// La souris est sur l icone de la barre.
  var survolDeLIcone = false
  /// La souris est sur l ile elle-meme.
  var survolDeLIle = false
  /// Le titre vient de changer : elle s annonce quelques secondes.
  var changementRecent = false
  /// Il y a quelque chose a montrer. Sans titre, aucune raison ne tient : une
  /// ile vide sous l encoche ne serait qu une tache noire.
  var unTitre = false

  var ouverte: Bool {
    guard unTitre else { return false }
    return epinglee || survolDeLIcone || survolDeLIle || changementRecent
  }
}

/// Ce que l ile montre.
@MainActor
final class EtatIle: ObservableObject {
  @Published var titre: Titre?
  @Published var enLecture = false
  @Published var ouverte = false
  @Published var pochette: NSImage?
  @Published var apparence: ApparenceIle = .verre
}

/// La fenetre de l ile, et sa vie.
@MainActor
final class IleDynamique {
  private let etatIle = EtatIle()
  private var fenetre: NSWindow?
  private var repli: Timer?
  private var dernierTitre: String?
  private var raisons = RaisonsDOuverture()

  private let basculerLecture: () -> Void
  private let suivant: () -> Void
  private let precedent: () -> Void

  /// Combien de temps elle reste ouverte apres un changement de titre.
  private let delaiDeRepli: TimeInterval = 4

  init(basculerLecture: @escaping () -> Void,
       suivant: @escaping () -> Void,
       precedent: @escaping () -> Void) {
    self.basculerLecture = basculerLecture
    self.suivant = suivant
    self.precedent = precedent
  }

  var posee: Bool { fenetre != nil }

  /// Installe la fenetre. Sans ecran, il n y a rien a poser.
  func poser() {
    guard let ecran = NSScreen.main else { return }

    let geometrie = geometrieIle(MesuresEcran(ecran), ouverte: false)
    let fenetre = NSWindow(contentRect: geometrie.cadre, styleMask: .borderless,
                           backing: .buffered, defer: false)

    // Au-dessus de la barre de menus, sinon elle passe dessous et l encoche
    // reste nue. Un cran seulement : plus haut, on couvrirait les alertes du
    // systeme, qui doivent rester visibles.
    fenetre.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1)
    fenetre.isOpaque = false
    fenetre.backgroundColor = .clear
    fenetre.hasShadow = false
    // Elle suit l utilisateur d un bureau a l autre et ne bouge pas avec eux ;
    // `fullScreenAuxiliary` la garde visible par-dessus une app plein ecran.
    fenetre.collectionBehavior = [.canJoinAllSpaces, .stationary,
                                  .fullScreenAuxiliary, .ignoresCycle]
    // Elle ne prend jamais le focus : cliquer dedans ne doit pas sortir
    // l utilisateur de ce qu il faisait.
    fenetre.ignoresMouseEvents = false
    fenetre.isMovable = false

    let vue = NSHostingView(rootView: VueIle(
      etat: etatIle,
      surBasculer: { [weak self] in self?.basculerLecture() },
      surSuivant: { [weak self] in self?.suivant() },
      surPrecedent: { [weak self] in self?.precedent() },
      surSurvol: { [weak self] dedans in self?.survolDeLIle(dedans) }))
    fenetre.contentView = vue
    fenetre.orderFrontRegardless()

    self.fenetre = fenetre
  }

  /// Met l ile d accord avec ce qui joue. Elle s ouvre au changement de titre,
  /// pas a chaque battement de position — sinon elle ne se refermerait jamais.
  func rafraichir(titre: Titre?, enLecture: Bool, pochette: NSImage?) {
    etatIle.titre = titre
    etatIle.enLecture = enLecture
    etatIle.pochette = pochette
    raisons.unTitre = titre != nil

    let identifiant = titre?.uri
    if identifiant != dernierTitre {
      dernierTitre = identifiant
      if titre == nil {
        // Plus rien ne joue : meme un epinglage ne survit pas a cela.
        raisons = RaisonsDOuverture()
        repli?.invalidate()
        repli = nil
      } else {
        raisons.changementRecent = true
        armerLeRepli()
      }
    }
    appliquer()
  }

  func retirer() {
    repli?.invalidate()
    repli = nil
    fenetre?.orderOut(nil)
    fenetre = nil
  }

  /// Applique les reglages : de quoi l ile est faite, et si on la veut.
  func reglerApparence(_ apparence: ApparenceIle, visible: Bool) {
    etatIle.apparence = apparence
    if visible {
      if fenetre == nil { poser() }
    } else {
      retirer()
    }
  }

  /// La souris entre sur l icone de la barre de menus, ou en sort.
  func survolDeLIcone(_ dedans: Bool) {
    raisons.survolDeLIcone = dedans
    appliquer()
  }

  /// Un clic sur l icone epingle l ile ouverte, ou la relache.
  func basculerEpinglage() {
    raisons.epinglee.toggle()
    appliquer()
  }

  private func survolDeLIle(_ dedans: Bool) {
    raisons.survolDeLIle = dedans
    appliquer()
  }

  /// Rend l affichage conforme aux raisons du moment.
  private func appliquer() {
    let ouverte = raisons.ouverte
    guard etatIle.ouverte != ouverte else { return }
    etatIle.ouverte = ouverte
    placer()
  }

  private func armerLeRepli() {
    repli?.invalidate()
    // `[weak self]` sur la fermeture du minuteur, et non sur la tache qu elle
    // lance : la portee du dehors capturait alors `self` fortement malgre
    // tout, et le minuteur retenait l ile jusqu a son echeance.
    repli = Timer.scheduledTimer(withTimeInterval: delaiDeRepli, repeats: false) { [weak self] _ in
      Task { @MainActor in
        guard let self else { return }
        // Seul l elan du changement de titre retombe. Si la souris est encore
        // dessus, ou si l ile est epinglee, elle reste ouverte.
        self.raisons.changementRecent = false
        self.appliquer()
      }
    }
  }

  /// Repose la fenetre a sa place. L ecran peut avoir change — un portable
  /// qu on branche sur un moniteur, une resolution qu on modifie.
  private func placer() {
    guard let fenetre, let ecran = NSScreen.main else { return }
    let geometrie = geometrieIle(MesuresEcran(ecran), ouverte: etatIle.ouverte)
    guard fenetre.frame != geometrie.cadre else { return }
    fenetre.setFrame(geometrie.cadre, display: true, animate: false)
  }
}

/// Le contenu de l ile.
private struct VueIle: View {
  @ObservedObject var etat: EtatIle
  var surBasculer: () -> Void
  var surSuivant: () -> Void
  var surPrecedent: () -> Void
  var surSurvol: (Bool) -> Void

  var body: some View {
    ZStack {
      fond

      if etat.ouverte, let titre = etat.titre {
        contenu(titre)
          .padding(.horizontal, 16)
          .padding(.top, 38)   // sous l encoche, pas derriere
          .padding(.bottom, 12)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .onHover { surSurvol($0) }
  }

  private var forme: RoundedRectangle {
    RoundedRectangle(cornerRadius: etat.ouverte ? 22 : 14, style: .continuous)
  }

  /// Le fond de l ile.
  ///
  /// Repliee, elle est toujours noire, quel que soit le reglage : elle doit se
  /// confondre avec l encoche, et du verre a cet endroit laisserait voir une
  /// bande claire la ou l ecran est physiquement noir.
  ///
  /// Ouverte, elle pend sous l encoche, sur l ecran : c est la que le verre a
  /// un sens, et c est le defaut.
  @ViewBuilder private var fond: some View {
    if etat.ouverte && etat.apparence == .verre {
      // `glassEffect` est la matiere de macOS 26. On compile pour 13, donc le
      // materiau de SwiftUI prend le relais ailleurs — plus plat, mais
      // translucide lui aussi.
      if #available(macOS 26.0, *) {
        forme.fill(.clear).glassEffect(in: forme)
      } else {
        forme.fill(.ultraThinMaterial)
      }
    } else {
      forme.fill(.black)
    }
  }

  /// Du blanc sur le fond opaque, la couleur du systeme sur le verre : sur du
  /// verre clair, du blanc dur ne se lit pas.
  private var encre: HierarchicalShapeStyle { .primary }
  private var encreSurFond: AnyShapeStyle {
    etat.apparence == .verre ? AnyShapeStyle(encre) : AnyShapeStyle(Color.white)
  }
  private var encreDiscrete: AnyShapeStyle {
    etat.apparence == .verre ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.white.opacity(0.6))
  }

  private func contenu(_ titre: Titre) -> some View {
    HStack(spacing: 12) {
      Group {
        if let image = etat.pochette {
          Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
          Color.primary.opacity(0.1)
            .overlay(Image(systemName: titre.estRadio ? "radio" : "music.note")
              .foregroundStyle(encreDiscrete))
        }
      }
      .frame(width: 64, height: 64)
      .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

      VStack(alignment: .leading, spacing: 2) {
        Text(titre.title)
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(encreSurFond)
          .lineLimit(1)
        Text(titre.estRadio ? "En direct" : titre.artiste)
          .font(.system(size: 11))
          .foregroundStyle(encreDiscrete)
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      HStack(spacing: 14) {
        bouton("backward.fill", surPrecedent)
        bouton(etat.enLecture ? "pause.fill" : "play.fill", surBasculer)
        bouton("forward.fill", surSuivant)
      }
    }
  }

  private func bouton(_ symbole: String, _ faire: @escaping () -> Void) -> some View {
    Button(action: faire) {
      Image(systemName: symbole)
        .font(.system(size: 14))
        .foregroundStyle(encreSurFond)
        .frame(width: 24, height: 24)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}
