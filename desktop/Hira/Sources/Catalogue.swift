//  Le catalogue de la derniere session, garde sur le disque.
//
//  Sans lui, Worker eteint, `demarrer()` sortait sur un message et la colonne
//  des rayons restait vide : l app s ouvrait sur rien. Le cache ne promet pas
//  la lecture — un flux reste un flux — mais il rend l app navigable.
//
//  Meme patron que `listes.json` : un seul fichier JSON dans le dossier de
//  donnees, reecrit en entier. Le catalogue d une personne, vingt rayons au
//  plus, tient en quelques centaines de kilo-octets.
//
//  Les radios n y sont pas. Une station est du direct par definition : en
//  garder la liste ferait croire a du contenu la ou il n y a qu une antenne
//  muette. On prefere un rayon vide a une promesse fausse.

import Foundation

/// Combien de rayons on garde.
///
/// Sans plafond, le fichier grossirait a chaque rayon visite et ne
/// retrecirait jamais. Vingt couvre largement ce qu une personne rouvre, et
/// les plus vieux partent en premier.
let RAYONS_GARDES = 20

/// Cle d un rayon dans le cache.
///
/// Deux espaces de noms separes : rien n interdit qu un genre et une playlist
/// portent le meme slug, et ils ne doivent pas s ecraser.
func cleDeGenre(_ slug: String) -> String { "genre:" + slug }
func cleDePlaylist(_ slug: String) -> String { "playlist:" + slug }

struct RayonEnCache: Codable, Equatable {
  var titres: [Titre]
  var vu: Date
}

/// Ne garde que les `garder` rayons vus le plus recemment.
func rayonsElagues(_ rayons: [String: RayonEnCache],
                   garder: Int = RAYONS_GARDES) -> [String: RayonEnCache] {
  guard rayons.count > garder, garder > 0 else {
    return garder > 0 ? rayons : [:]
  }
  let restants = rayons.sorted { $0.value.vu > $1.value.vu }.prefix(garder)
  return Dictionary(uniqueKeysWithValues: restants.map { ($0.key, $0.value) })
}

/// Ce qu un rayon affiche.
///
/// Fonction a part, et non un `if` dans `ouvrir()` : c est la seule decision
/// du cache qui puisse mal tourner, et elle se teste ici au lieu de se
/// verifier a l ecran.
enum Servi: Equatable {
  case frais([Titre])
  case cache([Titre])
  case vide
}

/// Une reponse vide est presque toujours une coupure, jamais un rayon qui
/// s est vide : dans ce cas seulement on sert ce qu on avait garde.
func servir(frais: [Titre], garde: [Titre]?) -> Servi {
  if !frais.isEmpty { return .frais(frais) }
  if let garde, !garde.isEmpty { return .cache(garde) }
  return .vide
}

struct CatalogueEnCache: Codable {
  var genres: [Genre]
  var playlists: [Playlist]
  var rayons: [String: RayonEnCache]
  var ecrit: Date
}

/// Depuis quand le catalogue affiche dort sur le disque, en clair.
///
/// Dit a l utilisateur ce qu il regarde : un catalogue de ce matin se croit
/// sur parole, un catalogue du mois dernier non.
func ageDuCache(_ ecrit: Date, maintenant: Date = Date()) -> String {
  let secondes = maintenant.timeIntervalSince(ecrit)
  switch secondes {
  case ..<0: return "a l instant"
  case ..<3600: return "il y a \(max(1, Int(secondes / 60))) min"
  case ..<86_400: return "il y a \(Int(secondes / 3600)) h"
  case ..<2_592_000: return "il y a \(Int(secondes / 86_400)) j"
  default: return "il y a plus d un mois"
  }
}

/// Agrandit le cache disque d URLSession, celui dont `AsyncImage` se sert
/// pour les pochettes.
///
/// Par defaut il est minuscule et surtout en memoire : les pochettes
/// mouraient avec le processus, et un catalogue restitue hors ligne se
/// serait affiche en carres gris. A appeler une fois au demarrage, avant la
/// premiere image.
func agrandirLeCacheDesImages() {
  URLCache.shared = URLCache(
    memoryCapacity: 32 * 1024 * 1024,
    diskCapacity: 256 * 1024 * 1024,
    directory: dossierDonnees().appendingPathComponent("images", isDirectory: true))
}

@MainActor
final class Catalogue: ObservableObject {
  @Published private(set) var genres: [Genre] = []
  @Published private(set) var playlists: [Playlist] = []
  /// Vrai tant que le Worker n a pas repondu et qu on sert la derniere
  /// session. C est ce qui fait apparaitre la mention dans la colonne : sans
  /// elle, on promettrait une lecture qui echouera.
  @Published private(set) var depuisLeCache = false
  @Published private(set) var ecrit: Date?

  private var rayons: [String: RayonEnCache] = [:]
  private let fichier: URL
  private let journal: (String) -> Void

  init(journal: @escaping (String) -> Void = { _ in }) {
    self.journal = journal
    fichier = dossierDonnees().appendingPathComponent("catalogue.json")
    charger()
  }

  var chemin: String { fichier.path }

  /// Ce que la colonne des rayons affiche sous son titre, ou rien.
  var mention: String? {
    guard depuisLeCache, let ecrit else { return nil }
    return "hors ligne — catalogue \(ageDuCache(ecrit))"
  }

  private func charger() {
    guard let donnees = try? Data(contentsOf: fichier) else {
      journal("catalogue : aucun cache (\(fichier.path))")
      return
    }
    let decodeur = JSONDecoder()
    decodeur.dateDecodingStrategy = .iso8601
    // Un cache illisible ne doit jamais empecher l app de demarrer : il est un
    // confort, pas une dependance. On repart a vide et le Worker remplira.
    guard let lu = try? decodeur.decode(CatalogueEnCache.self, from: donnees) else {
      journal("catalogue : cache illisible, ignore")
      return
    }
    genres = lu.genres
    playlists = lu.playlists
    rayons = lu.rayons
    ecrit = lu.ecrit
    depuisLeCache = !(genres.isEmpty && playlists.isEmpty)
    journal("catalogue : \(genres.count) genres, \(playlists.count) playlists, "
            + "\(rayons.count) rayons gardes (\(ageDuCache(lu.ecrit)))")
  }

  private func enregistrer() {
    let encodeur = JSONEncoder()
    encodeur.dateEncodingStrategy = .iso8601
    encodeur.outputFormatting = [.sortedKeys]
    let instant = Date()
    let aEcrire = CatalogueEnCache(genres: genres, playlists: playlists,
                                   rayons: rayons, ecrit: instant)
    do {
      try encodeur.encode(aEcrire).write(to: fichier, options: .atomic)
      ecrit = instant
    } catch {
      journal("echec d ecriture du catalogue : \(error)")
    }
  }

  // MARK: ce que le Worker ramene

  /// Le Worker a repondu : le frais remplace le cache, et la mention tombe.
  func frais(genres: [Genre], playlists: [Playlist]) {
    self.genres = genres
    self.playlists = playlists
    depuisLeCache = false
    enregistrer()
  }

  /// Garde les titres d un rayon. Une reponse vide n ecrase rien : c est le
  /// plus souvent une coupure, et elle effacerait ce qu on avait de bon.
  func retenir(_ titres: [Titre], pour cle: String) {
    guard !titres.isEmpty else { return }
    rayons[cle] = RayonEnCache(titres: titres, vu: Date())
    rayons = rayonsElagues(rayons)
    enregistrer()
  }

  func titres(_ cle: String) -> [Titre]? {
    guard let rayon = rayons[cle], !rayon.titres.isEmpty else { return nil }
    return rayon.titres
  }

  /// Pour le journal et les tests : combien de rayons dorment la.
  var rayonsGardes: Int { rayons.count }

  func oublier() {
    genres = []
    playlists = []
    rayons = [:]
    depuisLeCache = false
    ecrit = nil
    try? FileManager.default.removeItem(at: fichier)
    journal("catalogue : cache efface")
  }
}
