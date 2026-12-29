# RadiokoLeka — mobile

L'app mobile, Android d'abord. Elle reunit les deux moities du projet : les
radios en direct, et le catalogue de titres avec ses paroles synchronisees.

Avant cette fusion il y avait deux applications Flutter dans le depot :
celle-ci, qui etait une maquette — six stations ecrites en dur, aucun son — et
`app/`, qui portait la logique mais n'avait aucun dossier de plateforme et
n'avait jamais ete compilee. L'une avait les dossiers `android/` et `ios/`,
l'autre le code ; elles sont maintenant une seule.

## Ce qu'elle fait

- **Radios** — stations en direct, Madagascar par defaut, le reste du monde
  au menu deroulant ;
- **Rayons** — les genres du catalogue, chacun avec une mosaique de quatre
  pochettes prises parmi ses titres les plus vus ;
- **Recherche** — titres, artistes et radios, avec autocompletion ;
- **Lecteur** — lecteur YouTube officiel pour les clips, audio natif pour les
  radios et le catalogue sous licence, paroles synchronisees quand elles
  existent.

Aucune cle d'API ne vit dans l'app : tout passe par le Worker.

## Lancer

Flutter stable et le SDK Android suffisent — **pas besoin d'Android Studio**,
les outils en ligne de commande font tout.

```sh
cd mobile_flutter
flutter pub get
flutter devices
flutter run -d <appareil>
```

L'app vise le Worker deploye. Pour pointer un Worker local, il faut une adresse
que le telephone peut joindre — `127.0.0.1` designe le telephone lui-meme :

```sh
flutter run --dart-define=RADIOKOLEKA_API_URL=http://192.168.1.12:8787
```

## Verifier

```sh
flutter analyze
flutter test
```

Les tests portent sur ce qui se verifie sans reseau ni ecran : le decodage du
JSON du Worker et le garde-fou des capacites, celui qui empeche un clip du
catalogue mondial de finir en fichier local.

## Les reglages

Une roue dentee dans le bandeau du haut, pas un cinquieme onglet : les quatre
onglets sont des destinations ou l'on revient, les reglages un detour dont on
ressort.

| Reglage | Portee |
|---|---|
| theme | sombre, clair, ou celui du telephone |
| couleur d accent | six teintes fermees — le schema entier est derive de cette graine, et un gris rendrait des boutons illisibles |
| volume | les **deux** moteurs : `just_audio` et le lecteur officiel |
| vitesse | l audio **seulement** — c est dit a l ecran |
| minuteur de veille | met en pause, n arrete pas : la file reste en place |

**La vitesse ne touche pas les clips**, et l'ecran le dit plutot que de
laisser croire a un reglage sans effet. Le lecteur officiel est une page
servie par le Worker : lui donner une vitesse demanderait d'y ajouter une
fonction et de redeployer.

**Le minuteur ne survit pas a la fermeture de l'app.** Le retrouver arme au
lancement du lendemain couperait la musique sans raison visible. On l'arme
pour la soiree, pas pour toujours.

Le volume et la vitesse sont reposes a chaque nouveau titre : un lecteur
fraichement charge repart aux valeurs d'usine, et sans cela le reglage n'aurait
dure qu'un morceau.

## POST_NOTIFICATIONS, sans dependance

La permission etait declaree au manifeste et jamais demandee : sur Android 13
et au-dela, le service tournait, la musique jouait, et la notification ne
s'affichait pas — plus un bouton pour mettre en pause sans rouvrir l'app.

Une vingtaine de lignes de Kotlin dans `MainActivity` plutot que
`permission_handler` : celui-ci compile sur iOS le code de toutes les
permissions qu'il connait — camera, micro, position — et la revue de l'App
Store reclame alors une justification pour chacune. Le besoin est Android et
seulement Android.

L'app ne l'attend pas pour demarrer, et un refus ne l'empeche pas de jouer :
la notification est un confort, pas une condition de lecture.

## Deux pieges deja rencontres

**Le manifeste n'avait pas la permission `INTERNET`.** Elle n'etait declaree
que dans les variants debug et profile. En developpement tout marchait ; la
premiere version release aurait montre des listes vides, sans qu'aucune erreur
n'explique pourquoi.

**Android bloque le trafic en clair.** Beaucoup de radios diffusent encore en
http : 4 stations malgaches sur 18, 25 francaises sur 51. Sans
`usesCleartextTraffic`, elles sont refusees en silence — la station se
« lance » et rien ne sort. C'est la meme cause que
`NSAllowsArbitraryLoadsForMedia` cote macOS.

## On ne telecharge pas

`lib/offline/download_manager.dart` existait, complet — `download`, `remove`,
`isAvailableOffline` — et **n'etait appele de nulle part**. Il a ete retire,
avec `resolveDownloadUrl` cote client d'API et la dependance `path_provider`
qui ne servait qu'a lui.

Le choix n'etait pas entre le brancher et le retirer : on diffuse, comme
Spotify, et rien ne s'ecrit sur le telephone. Un fichier mort qui porte le nom
d'une fonctionnalite absente est pire qu'un manque, parce qu'il se lit comme
une promesse.

`Capability.offline` reste dans l'enumeration : le Worker l'annonce, le JSON
doit la decoder, et la retirer ferait tomber chaque titre qui la porte.

## Ce qui manque

**Le hors connexion, autrement.** Rien ne se telecharge, mais le catalogue
pourrait etre garde pour que l'app s'ouvre sans reseau — c'est ce que fait
deja l'app macOS, voir `desktop/README.md`, « Le cache du catalogue ».
