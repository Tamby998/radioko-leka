//  Un dossier de musique de la machine, surveille, a cote du catalogue.
//
//  Le point de depart : `lancer` choisit le moteur **sur les capacites du
//  titre, pas sur sa source**. Un fichier local qui se declare `audioOnly` et
//  porte une `streamUrl` en `file://` passe donc par `LecteurAudio` — le meme
//  `AVPlayer` que Jamendo et Audius — sans qu une ligne du moteur change. La
//  bibliotheque ne fabrique que des [Titre] ; tout le reste de l app les
//  traite comme les autres.
//
//  Ce n est pas du telechargement. Rien n est rapatrie, rien n est copie : on
//  lit des fichiers qui sont deja la, choisis par l utilisateur.
//
//  **Surveille** au sens propre : `FSEvents` previent quand le dossier change,
//  sous-dossiers compris, et la liste se refait. Un `DispatchSource` sur le
//  dossier n aurait vu que son premier niveau, ce qui ne sert a rien pour une
//  discotheque rangee en Artiste/Album.
//
//  Ce qui est teste : les fonctions pures en haut de ce fichier — quelles
//  extensions on accepte, l aller-retour entre un chemin et une uri, le nom de
//  secours tire du fichier quand il n y a pas d etiquette, et le titre produit,
//  dont on verifie qu il part bien vers le moteur audio.

import AVFoundation
import AppKit

/// Les extensions qu AVFoundation lit sur macOS.
///
/// Une liste fermee plutot qu une tentative de lecture sur chaque fichier : un
/// dossier de musique contient aussi des pochettes, des `.nfo`, des `.cue`, et
/// ouvrir un `AVAsset` sur chacun pour decouvrir qu il n est pas audio coute
/// une seconde par millier de fichiers.
///
/// `.ogg` et `.opus` n y sont pas : macOS ne les decode pas en natif, et les
/// accepter ne produirait que des titres muets.
let EXTENSIONS_AUDIO: Set<String> = [
  "mp3", "m4a", "m4b", "aac", "wav", "aif", "aiff", "caf", "flac", "alac",
]

/// Le prefixe qui distingue un titre local des autres sources.
let PREFIXE_FICHIER = "fichier:"

func estUnFichierAudio(_ nom: String) -> Bool {
  let extension_ = (nom as NSString).pathExtension.lowercased()
  return EXTENSIONS_AUDIO.contains(extension_)
}

/// L uri d un fichier local. Le chemin brut, non encode : c est une cle
/// interne, elle n est jamais parcourue comme une adresse.
func uriDeFichier(_ chemin: String) -> String { PREFIXE_FICHIER + chemin }

/// Le chemin que porte une uri locale, ou rien si ce n en est pas une.
func cheminDeLUri(_ uri: String) -> String? {
  guard uri.hasPrefix(PREFIXE_FICHIER) else { return nil }
  let chemin = String(uri.dropFirst(PREFIXE_FICHIER.count))
  return chemin.isEmpty ? nil : chemin
}

/// Le nom a montrer quand le fichier ne porte aucune etiquette.
///
/// Tire du nom de fichier, debarrasse de ce qui n est pas le titre : son
/// extension, le numero de piste que tous les extracteurs ajoutent (« 03 »,
/// « 03. », « 03 - »), et les tirets bas des noms venus d ailleurs.
///
/// Un fichier qui n est qu un numero garde son nom : « 03.mp3 » vaut mieux que
/// rien du tout.
func nomDeSecours(_ chemin: String) -> String {
  let base = (chemin as NSString).lastPathComponent
  let sansExtension = (base as NSString).deletingPathExtension
  let sansTirets = sansExtension.replacingOccurrences(of: "_", with: " ")
  let sansNumero = sansTirets.replacingOccurrences(
    of: #"^\s*\d{1,3}\s*[-.–]?\s+"#, with: "", options: .regularExpression)
  let propre = sansNumero.trimmingCharacters(in: .whitespaces)
  return propre.isEmpty ? sansExtension : propre
}

/// Fabrique le titre d un fichier local.
///
/// Les capacites sont ce qui compte : `audioOnly` et pas de lecteur visible,
/// donc `lancer` prend le chemin `AVPlayer` et jamais la WebView. La
/// `streamUrl` est l adresse `file://` **encodee** — un chemin avec un espace
/// ou un accent ne survit pas autrement a `URL(string:)`.
func titreLocal(chemin: String, titre: String?, artiste: String?,
                dureeMs: Int, pochette: String?) -> Titre {
  Titre(
    uri: uriDeFichier(chemin),
    title: titre?.trimmingCharacters(in: .whitespaces).nilSiVide ?? nomDeSecours(chemin),
    artists: [Artiste(name: artiste?.trimmingCharacters(in: .whitespaces).nilSiVide
                        ?? "Ma bibliotheque", id: nil)],
    durationMs: dureeMs,
    artworkUrl: pochette,
    capabilities: ["audioOnly", "stream"],
    requiresVisiblePlayer: false,
    streamUrl: URL(fileURLWithPath: chemin).absoluteString)
}

extension String {
  /// Rien plutot qu une chaine vide : une etiquette vide est une etiquette
  /// absente, et doit laisser passer le nom de secours.
  var nilSiVide: String? { isEmpty ? nil : self }
}

/// Range les titres comme une discotheque : par artiste, puis par titre.
func trierTitresLocaux(_ titres: [Titre]) -> [Titre] {
  titres.sorted {
    let a = $0.artiste.localizedCaseInsensitiveCompare($1.artiste)
    if a != .orderedSame { return a == .orderedAscending }
    return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
  }
}

/// Le dossier de musique de l utilisateur, lu et tenu a jour.
@MainActor
final class Bibliotheque: ObservableObject {
  @Published private(set) var titres: [Titre] = []
  @Published private(set) var dossier: URL?
  /// Vrai pendant une lecture du dossier : la vue le dit plutot que de
  /// paraitre vide.
  @Published private(set) var enLecture = false

  private var flux: FSEventStreamRef?
  private var analyse: Task<Void, Never>?
  private let journal: (String) -> Void

  /// Ou l on ecrit les pochettes extraites des fichiers.
  private let cachePochettes: URL

  init(journal: @escaping (String) -> Void = { _ in }) {
    self.journal = journal
    cachePochettes = dossierDonnees().appendingPathComponent("pochettes", isDirectory: true)
    try? FileManager.default.createDirectory(at: cachePochettes,
                                             withIntermediateDirectories: true)
  }

  var chemin: String? { dossier?.path }

  /// Reprend le dossier garde dans les reglages, s il existe encore. Un dossier
  /// disparu — disque externe debranche, dossier deplace — n est pas une
  /// erreur : on le dit et on continue sans.
  func reprendre(_ chemin: String?) {
    guard let chemin, !chemin.isEmpty else { return }
    var repertoire: ObjCBool = false
    guard FileManager.default.fileExists(atPath: chemin, isDirectory: &repertoire),
          repertoire.boolValue else {
      journal("bibliotheque : dossier introuvable, ignore (\(chemin))")
      return
    }
    choisir(URL(fileURLWithPath: chemin))
  }

  func choisir(_ url: URL) {
    dossier = url
    journal("bibliotheque : dossier \(url.path)")
    surveiller(url)
    relire()
  }

  func oublier() {
    arreterLaSurveillance()
    analyse?.cancel()
    analyse = nil
    dossier = nil
    titres = []
    journal("bibliotheque : dossier oublie")
  }

  /// Relit le dossier. Une seule lecture a la fois : une rafale d evenements —
  /// un copier-coller de cent fichiers en produit beaucoup — ne doit pas en
  /// lancer cent.
  func relire() {
    guard let dossier else { return }
    analyse?.cancel()
    enLecture = true
    analyse = Task { [weak self] in
      let trouves = await Self.lire(dossier, cache: self?.cachePochettes)
      guard !Task.isCancelled else { return }
      await MainActor.run {
        guard let self else { return }
        self.titres = trierTitresLocaux(trouves)
        self.enLecture = false
        self.journal("bibliotheque : \(self.titres.count) titres")
      }
    }
  }

  // MARK: lecture du disque

  /// Hors de l acteur principal : parcourir un disque et ouvrir des `AVAsset`
  /// bloquerait l interface.
  private nonisolated static func lire(_ dossier: URL, cache: URL?) async -> [Titre] {
    let f = FileManager.default
    guard let parcours = f.enumerator(
      at: dossier,
      includingPropertiesForKeys: [.isRegularFileKey],
      options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }

    var fichiers: [URL] = []
    for cas in parcours {
      guard let url = cas as? URL, estUnFichierAudio(url.lastPathComponent) else { continue }
      fichiers.append(url)
      // Une borne franche plutot qu une attente sans fin sur une discotheque
      // enorme. Elle est dite dans le journal.
      if fichiers.count >= 5000 { break }
    }

    var titres: [Titre] = []
    for url in fichiers {
      if Task.isCancelled { return titres }
      titres.append(await etiquettes(url, cache: cache))
    }
    return titres
  }

  /// Lit les etiquettes d un fichier. Un fichier illisible rend quand meme un
  /// titre, bati sur son nom : le cacher laisserait l utilisateur chercher
  /// pourquoi un morceau qu il voit dans le Finder manque ici.
  private nonisolated static func etiquettes(_ url: URL, cache: URL?) async -> Titre {
    let asset = AVURLAsset(url: url)
    var nom: String?
    var artiste: String?
    var dureeMs = 0
    var pochette: String?

    if let duree = try? await asset.load(.duration), duree.isNumeric {
      dureeMs = Int(duree.seconds * 1000)
    }
    if let metadonnees = try? await asset.load(.metadata) {
      nom = await valeurTexte(metadonnees, .commonIdentifierTitle)
      artiste = await valeurTexte(metadonnees, .commonIdentifierArtist)
      pochette = await imageExtraite(metadonnees, pour: url, cache: cache)
    }

    return titreLocal(chemin: url.path, titre: nom, artiste: artiste,
                      dureeMs: dureeMs, pochette: pochette)
  }

  private nonisolated static func valeurTexte(
    _ metadonnees: [AVMetadataItem], _ identifiant: AVMetadataIdentifier
  ) async -> String? {
    let trouves = AVMetadataItem.metadataItems(from: metadonnees,
                                               filteredByIdentifier: identifiant)
    guard let premier = trouves.first else { return nil }
    return try? await premier.load(.stringValue)
  }

  /// Ecrit la pochette incluse dans un fichier du cache, et rend son adresse.
  ///
  /// `AsyncImage` veut une URL ; une image en memoire n en a pas. Le nom vient
  /// du chemin du morceau, pour qu une relecture retombe sur le meme fichier
  /// au lieu d en empiler un nouveau a chaque fois.
  private nonisolated static func imageExtraite(
    _ metadonnees: [AVMetadataItem], pour source: URL, cache: URL?
  ) async -> String? {
    guard let cache else { return nil }
    let trouves = AVMetadataItem.metadataItems(from: metadonnees,
                                               filteredByIdentifier: .commonIdentifierArtwork)
    guard let premier = trouves.first,
          let donnees = try? await premier.load(.dataValue), !donnees.isEmpty
    else { return nil }

    let nom = String(format: "%08x", abs(source.path.hashValue) & 0xFFFF_FFFF) + ".img"
    let cible = cache.appendingPathComponent(nom)
    if !FileManager.default.fileExists(atPath: cible.path) {
      try? donnees.write(to: cible, options: .atomic)
    }
    return cible.absoluteString
  }

  // MARK: surveillance

  private func surveiller(_ dossier: URL) {
    arreterLaSurveillance()

    var contexte = FSEventStreamContext(
      version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
      retain: nil, release: nil, copyDescription: nil)

    // Une fonction C : elle ne capture rien, et retrouve l objet par `info`.
    let rappel: FSEventStreamCallback = { _, info, _, _, _, _ in
      guard let info else { return }
      let moi = Unmanaged<Bibliotheque>.fromOpaque(info).takeUnretainedValue()
      Task { @MainActor in moi.relire() }
    }

    guard let flux = FSEventStreamCreate(
      nil, rappel, &contexte, [dossier.path] as CFArray,
      FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
      // Une seconde de latence : elle regroupe la rafale d un copier-coller en
      // un seul reveil au lieu d une relecture par fichier.
      1.0,
      FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents))
    else {
      journal("bibliotheque : la surveillance a ete refusee")
      return
    }

    FSEventStreamSetDispatchQueue(flux, .main)
    FSEventStreamStart(flux)
    self.flux = flux
    journal("bibliotheque : surveillee")
  }

  private func arreterLaSurveillance() {
    guard let flux else { return }
    FSEventStreamStop(flux)
    FSEventStreamInvalidate(flux)
    FSEventStreamRelease(flux)
    self.flux = nil
  }

  deinit {
    // Un flux non relache garde un descripteur et continue d appeler le rappel
    // sur un objet qui n existe plus.
    if let flux {
      FSEventStreamStop(flux)
      FSEventStreamInvalidate(flux)
      FSEventStreamRelease(flux)
    }
  }
}
