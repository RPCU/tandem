# tandem : installer et jouer

tandem est un mod coop pour Cyberpunk 2077 : de deux à quatre joueurs dans
un même Night City, chacun avec son V. Un joueur **héberge** avec une de
ses sauvegardes (ou une nouvelle partie) ; les autres le **rejoignent** avec
leur propre V. Le jeu de l'hôte fait tourner le monde et l'histoire ; chaque
invité garde son V, son inventaire et sa sauvegarde.

English version: [INSTALL.md](INSTALL.md).

**tandem est jeune.** Une bonne partie n'a tourné que dans les tests de
ses développeurs. Gardez une copie de vos
sauvegardes (`Saved Games/CD Projekt Red/Cyberpunk 2077` dans votre dossier
utilisateur) avant votre première session.

Tous les joueurs installent **la même version de tandem** : deux versions
différentes se refusent, avec un message.

- [En bref](#en-bref)
- [Ce qu'il faut](#ce-quil-faut)

- [Installer](#installer), [Mettre à jour](#mettre-à-jour), [Désinstaller](#désinstaller)
- [Premier lancement](#premier-lancement)
- [Héberger](#héberger) et [le relais](#le-relais--jouer-par-internet)
- [Rejoindre](#rejoindre)
- [Ce que votre V ramène chez lui](#ce-que-votre-v-ramène-chez-lui)
- [Les règles de l'hôte](#les-règles-de-lhôte)
- [Jouer ensemble](#jouer-ensemble) et ses [limites connues](#limites-connues)
- [Paramètres](#paramètres)
- [En cas de problème](#en-cas-de-problème)
- [Signaler un bug](#signaler-un-bug)

## En bref

Pour tous ceux qui jouent :

1. Il faut Cyberpunk 2077 au patch 2.51 avec Phantom Liberty et, sous
   Windows, le [Visual C++ Redistributable][vcredist] de Microsoft
   (lancez-le une fois).
2. Jeu fermé, extrayez le zip de tandem dans le dossier du jeu
   ([où le trouver](#installer)). Les mods nécessaires sont dedans.
3. Lancez le jeu : le menu principal a maintenant une entrée **Coop**.

Celui qui héberge : **Coop** → **Héberger une partie**, puis une sauvegarde
ou une nouvelle partie. Une fois dans le monde, un code comme `K7Q-2M9`
s'affiche, déjà copié : collez-le à vos amis.

Ceux qui rejoignent, une fois l'hôte dans son monde : copiez le code,
**Coop** → **Rejoindre une partie** → **Rejoindre avec K7Q-2M9 (copié)**,
puis choisissez votre V. Vous arrivez près de l'hôte. Pour arrêter : menu
pause → **Coop** → **Quitter la session**. Votre propre sauvegarde se
charge, et votre V a ce qu'il a gagné.

## Ce qu'il faut

<!-- prettier-ignore -->
| Quoi | Version | Remarques |
| --- | --- | --- |
| Cyberpunk 2077 (PC) | patch **2.51** | la version de fichier de l'exécutable est `3.0.88.65183` ; un patch 2.x plus récent : plus bas |
| **Phantom Liberty** | possédée, installée et activée | l'extension est obligatoire sur le jeu de **chaque** joueur (voir plus bas) |
| Windows 10/11, ou Linux | Linux : Steam avec Proton | option de lancement Steam `WINEDLLOVERRIDES="winmm,version=n,b" %command%`, comme pour tout mod RED4ext |

Sous Windows, RED4ext et les mods ci-dessous ont besoin du **Visual C++
Redistributable** de Microsoft (x64). Beaucoup de PC l'ont, parfois trop
ancien : lancez une fois [l'installateur de Microsoft][vcredist], il
l'installe ou le met à jour. Sous Linux, rien à faire (Proton a le sien).

**Les mods dont tandem a besoin sont dans son zip**, dans les versions avec
lesquelles il a été fait : [RED4ext][red4ext] (charge `tandem.dll`),
[redscript][redscript] (compile les scripts de tandem),
[Codeware][codeware] (les scripts et les menus de tandem s'en servent) et
[TweakXL][tweakxl] (charge les fiches des corps des autres joueurs).
Les quatre sont les versions publiées par leurs auteurs, telles quelles.
Extraire le zip les installe, ou remplace ceux que vous avez, même plus
récents : si un autre de vos mods demande ensuite un Codeware ou un TweakXL
plus récent, installez celui-là par-dessus. Vos autres mods RED4ext doivent
eux aussi être faits pour le patch 2.51 : un mod fait pour le 2.50 peut
fermer le jeu au lancement. Si vous installez vous-même une autre version
de l'un des quatre, tandem demande au moins RED4ext
**1.32.2**, redscript **0.5.32**, Codeware **1.22.3** et TweakXL
**1.13.1**, faits pour le patch 2.51 : les versions faites pour le patch
2.50 n'y marchent pas. redscript 1.0 (une réécriture, sur GitHub) compile
aussi les scripts de tandem, mais pas ceux de Codeware 1.22 : gardez
0.5.32 tant que la page de Codeware ne dit pas qu'il prend en charge 1.0
(sur Nexus Mods : [RED4ext][red4ext-nexus],
[redscript][redscript-nexus], [Codeware][codeware-nexus],
[TweakXL][tweakxl-nexus]).

**Phantom Liberty est obligatoire, pour l'hôte et pour chaque invité.** Un V
apporte dans les jeux des autres ce qu'il possède : ses armes, ses
vêtements, ses implants, ses véhicules, ses avantages. Avec l'extension, un V
a des objets et des véhicules qui n'existent que dans un jeu qui l'a, et
l'arbre de compétences du Relic. Un jeu sans elle ne pourrait ni montrer ni
appliquer ce que l'autre envoie, et les deux se désynchroniseraient. tandem
n'essaie donc pas : sans Phantom Liberty installée et activée (le menu
principal du jeu la montre), la coop reste désactivée et votre jeu est le
jeu solo ; un joueur qui ne l'a pas ne peut pas rejoindre, et les deux
joueurs sont prévenus.

Pas nécessaires : [ArchiveXL][archivexl] (tandem ne fournit aucune archive ;
il note sa version quand il est là), Cyber Engine Tweaks, Mod Settings
(tandem a sa propre page de paramètres).

tandem vérifie tout cela au lancement du jeu. Si le jeu est à un patch
plus ancien, n'a pas Phantom Liberty, ou si un des mods ci-dessus manque ou
est trop ancien, tandem se désactive (votre jeu tourne comme s'il n'était
pas installé) et l'entrée **Coop** du menu principal dit quoi corriger. Sur
un patch 2.x plus récent, tandem démarre quand même, prévient chaque joueur
que ce patch n'est pas vérifié, et désactive chaque partie de la coop dont
la vérification au lancement échoue, jusqu'à une mise à jour de tandem pour
ce patch.

[vcredist]: https://aka.ms/vs/17/release/vc_redist.x64.exe
[red4ext]: https://github.com/wopss/RED4ext
[redscript]: https://github.com/jac3km4/redscript
[codeware]: https://github.com/psiberx/cp2077-codeware
[tweakxl]: https://github.com/psiberx/cp2077-tweak-xl
[archivexl]: https://github.com/psiberx/cp2077-archive-xl
[red4ext-nexus]: https://www.nexusmods.com/cyberpunk2077/mods/2380
[redscript-nexus]: https://www.nexusmods.com/cyberpunk2077/mods/1511
[codeware-nexus]: https://www.nexusmods.com/cyberpunk2077/mods/7780
[tweakxl-nexus]: https://www.nexusmods.com/cyberpunk2077/mods/4197

## Installer

1. Fermez le jeu. Extrayez le zip de tandem (`tandem-<version>.zip`)
   **dans le dossier du jeu**, celui qui contient `bin`, `engine` et `r6`
   (Steam : clic droit sur le jeu → Gérer → Parcourir les fichiers locaux ;
   GOG Galaxy : le jeu → Gérer l'installation → Afficher le dossier ;
   Epic : ⋯ à côté du jeu → Gérer → l'icône de dossier), et laissez-le
   remplacer les fichiers qu'il signale. **Extraire tout** de Windows
   propose un nouveau dossier au nom du zip : choisissez plutôt le dossier
   du jeu. Vous obtenez tandem et les mods dont il a
   besoin :

   ```
   red4ext/plugins/tandem/   tandem.dll, tandem-report.exe, tandem.default.ini,
                             exceptions.txt, INSTALL.md, INSTALL.fr.md,
                             LICENSE.txt, NOTICE.txt, THIRD-PARTY-LICENSES.txt,
                             scripts/ (*.reds)
   r6/tweaks/tandem/         les fiches (*.tweak)
   bin/x64/winmm.dll         le chargeur de RED4ext
   red4ext/RED4ext.dll       RED4ext
   red4ext/plugins/Codeware/ Codeware
   red4ext/plugins/TweakXL/  TweakXL
   engine/, r6/config/       redscript
   ```

2. Sous Linux, mettez l'option de lancement Steam ci-dessus (le chargeur de
   RED4ext en a besoin).
3. Lancez le jeu. Le menu principal a une entrée **Coop**. Le premier
   lancement crée `red4ext/plugins/tandem/tandem.ini` à partir de
   `tandem.default.ini`.

Rien n'est à modifier pour jouer : tant que vous ne lancez pas de session
depuis le menu Coop, tandem ne change rien à votre jeu.

**Avec un gestionnaire de mods.** Le zip contient les dossiers du jeu à sa
racine, la disposition que la prise en charge de Cyberpunk 2077 de Vortex
installe pour les mods RED4ext et redscript : dans Vortex, glissez le zip
sur la page Mods (ou « Install From File ») puis déployez. Mod Organizer 2
(2.5 ou plus récent) gère aussi les mods RED4ext ; les fichiers que tandem
écrit à côté de `tandem.dll` (`tandem.ini`, la liste des hôtes récents, les
rapports de bug) y vont dans le dossier Overwrite de MO2. Les développeurs
de tandem n'ont essayé ni l'un ni l'autre : si l'entrée Coop n'apparaît
pas, installez à la main comme ci-dessus.

## Mettre à jour

Supprimez `red4ext/plugins/tandem/scripts` et `r6/tweaks/tandem` (un fichier
oublié d'une ancienne version peut empêcher tous les mods de scripts de se
charger), puis extrayez le nouveau zip par-dessus l'ancien. (Jusqu'à 0.4.0,
les scripts étaient dans `r6/scripts/tandem` : tandem les écarte lui-même.)
Votre
`tandem.ini` est conservé : une version ne contient jamais ce fichier.
**Tous les joueurs passent à la même version.** Un gestionnaire de mods
fait les deux étapes lui-même quand vous installez la nouvelle version
par-dessus l'ancienne.

Après une mise à jour du jeu, attendez la version de tandem faite pour
elle, qui apporte les mods mis à jour eux aussi : d'ici là, tandem reste
désactivé.

## Désinstaller

Supprimez ces deux dossiers (ou retirez le mod dans votre gestionnaire) :

```
red4ext/plugins/tandem
r6/tweaks/tandem
```

Les mods venus avec tandem (RED4ext, redscript, Codeware, TweakXL) servent
peut-être à vos autres mods : gardez-les, ou retirez-les comme leurs pages
l'expliquent.

Le premier contient aussi ce que tandem a écrit pour vous : `tandem.ini`,
les hôtes rejoints (`recent.txt`, `campaigns.txt`), votre clé d'hôte
(`host.key`, et `session.key` tant que vous hébergez), le résumé de la dernière session et vos rapports de bug. En
dehors, tandem n'écrit rien d'autre que de petites notes dans les
sauvegardes faites avec lui (si une sauvegarde est une campagne coop, les
récompenses déjà payées à un invité). Une telle sauvegarde se charge sans
tandem, avec le même V, les mêmes objets et les mêmes statistiques (essayé
une fois, le 25 décembre 2026, avec la mise à jour 2.51) ; gardez quand même
une copie de vos sauvegardes d'avant.

## Premier lancement

Le menu principal du jeu et son menu pause ont chacun une entrée **Coop**.

La première fois que vous hébergez ou rejoignez, une fenêtre demande
**votre nom en coop** : le nom que les autres joueurs voient au-dessus de
votre V et dans leur liste d'équipe, de 1 à 16 caractères (sans `;` ni
`#`). Annuler garde `V` pour l'instant et redemande la fois suivante. Vous
pouvez le changer ensuite dans **Paramètres coop** → **Nom** (à partir de la
session suivante).

La page Coop du menu principal :

<!-- prettier-ignore -->
| Entrée | Quoi |
| --- | --- |
| **Continuer la campagne coop** | la dernière sauvegarde d'un monde que vous avez hébergé en coop, hébergée au chargement |
| **Héberger une partie** | **Continuer** ou **Charger une partie** du jeu, ou **Commencer une nouvelle partie coop** (parcours, création du personnage), hébergée |
| **Rejoindre une partie** | les hôtes déjà rejoints, ou **Saisir un code d'invitation** |
| **Jouer en solo** | annule un choix fait plus haut |
| **Paramètres coop** | [Paramètres](#paramètres) |
| **Autres options** | **Rejoindre par adresse** (un hôte sur votre réseau ou votre VPN, sans le relais), **Sessions publiques**, **Écrire un rapport de bug** ([Signaler un bug](#signaler-un-bug)) |

La page Coop du menu pause propose **Héberger cette partie** et **Rejoindre
une partie** hors session ; en session, **Copier le code
d'invitation** (hôte ; **Inviter** tant qu'il n'y a pas de code) et **Quitter la
session** ; puis **Paramètres coop** et **Autres options** : ce qu'a le menu
principal, et en session **Nouveau code d'invitation** (hôte) et **Mods des
partenaires**.

Les deux pages affichent un **panneau d'état** : le code d'invitation de
l'hôte en grandes lettres, qui est dans la session et son ping, l'état de la
campagne, les règles de l'hôte, ce qui diffère entre votre jeu et ceux des
autres, et ce sans quoi votre jeu fonctionne (voir [En cas de
problème](#le-panneau-détat)). L'état de la connexion (le port, directe ou
par le relais) est dans **Autres options**.

## Héberger

Une session a un hôte et jusqu'à trois invités. Le jeu de l'hôte fait
tourner le monde : l'histoire, les ennemis, l'heure, la météo. Pour
héberger :

- **Commencer une nouvelle partie coop** (menu principal, Coop, Héberger
  une partie) : deux amis qui commencent une campagne ensemble. La Nouvelle partie du jeu suit ; la
  session démarre quand le monde du nouveau V se charge.
- **Héberger une partie** (menu principal, Coop) : votre
  Continuer, ou n'importe quelle sauvegarde.
- **Continuer la campagne coop** (menu principal, Coop) : la dernière
  sauvegarde d'un monde déjà hébergé.
- **Héberger cette partie** (menu pause, Coop) : le monde où vous jouez,
  tout de suite.

Un monde hébergé depuis le menu Coop devient une **campagne coop** : chaque
sauvegarde suivante s'en souvient. Quand vous le rechargez, de n'importe
quelle façon (le Continuer du jeu, un chargement rapide, après une mort),
tandem fait ce que dit son paramètre **Vos amis entrent** (Paramètres coop,
propre à l'hôte) :

- **librement** (par défaut) : elle est hébergée dès le chargement ;
  les amis qui vous ont déjà rejoint reviennent en un clic (plus bas), les
  autres avec votre code d'invitation. « Campagne coop ouverte : vos amis
  peuvent vous rejoindre. »
- **avec un nouveau code** : elle est hébergée avec un nouveau code à chaque
  session, pour les amis à qui vous l'envoyez ; le retour en un clic est
  refusé.
- **si j'héberge** : vous jouez seul ; menu pause → Coop → Héberger cette partie
  l'ouvre.

**Le code d'invitation.** Avec un relais (par défaut), dès que le relais
donne un code à votre session, votre ATH l'affiche quelques secondes,
« Code d'invitation coop : K7Q-2M9, copié : collez-le à vos amis » : il est
dans votre presse-papiers. Il reste sur le panneau d'état du menu pause en
grandes lettres, et **Copier le code d'invitation** le copie de nouveau.
Envoyez-le à vos amis. Avec **Vos amis entrent : librement** (par défaut),
c'est **le même à chaque session** : ils peuvent le garder, il marche tant
que vous hébergez. Avec les deux autres réglages, c'est un nouveau code à
chaque session, qui dure 10 minutes puis est remplacé : le panneau montre
celui du moment. **Nouveau code d'invitation** (Autres options) en donne un
nouveau tout de suite, ce qui ferme la porte à
qui ne connaissait que l'ancien. Une fois un invité entré, son jeu
retrouve la session tout seul après une déconnexion.

### Le relais : jouer par internet

Un relais est un petit serveur qui fait passer le trafic entre des joueurs
qui ne peuvent pas se joindre directement (la plupart des connexions
domestiques). tandem est réglé sur le **relais public `relay.rpcu.io`**,
tenu par le projet tandem et ouvert à tous : il n'y a rien à configurer.
Bon à savoir :

- C'est un service gratuit, sans garantie. Un hôte sans jeton d'hôte ne
  peut ouvrir que quelques sessions à la fois depuis une même adresse, et
  le trafic de chaque invité est plafonné (au-dessus de ce dont tandem a
  besoin).
- Le trafic du jeu **n'est pas chiffré** : qui fait tourner un relais peut
  le lire (positions, noms, état de l'histoire) et voit les adresses IP des
  joueurs. Jouez par un relais tenu par des gens de confiance.
- Avec un relais, tandem essaie aussi de relier les joueurs directement
  (moins de latence, le relais en secours) ; `direct = off` dans
  `tandem.ini` garde tout sur le relais.

**Votre propre relais.** N'importe quel groupe peut en faire tourner un :
un petit VPS ou un serveur à la maison avec un port UDP redirigé suffit.
Comment (en anglais) : [Running a
tandem-relay](https://github.com/RPCU/tandem/blob/main/docs/relay.md).
Chaque joueur écrit ensuite son adresse dans
`red4ext/plugins/tandem/tandem.ini` et relance le jeu :

```ini
relay = relay.example.org:27460
; hôtes seulement, si celui qui tient le relais vous en a donné un :
relay_token = 64 chiffres hexadécimaux
```

Un **jeton d'hôte** lève les limites d'un relais ouvert sur vos sessions. Un relais réservé aux
détenteurs de jeton l'exige. Gardez-le pour vous. Un `relay =` vide
désactive les relais.

### Sans relais : même réseau, VPN ou redirection de port

- **Même réseau, ou un VPN** (Tailscale, NetBird, ZeroTier) : l'hôte ouvre
  menu pause → Coop → **Inviter**, qui montre ses adresses et son port
  quand il n'y a pas de relais. L'invité choisit **Rejoindre par adresse**
  et tape cette adresse (ou un nom d'hôte, comme le nom d'une machine
  Tailscale). Le port peut être omis quand c'est celui par défaut (27450).
  tandem ne se connecte qu'en IPv4 : avec un VPN, utilisez l'adresse IPv4
  de l'hôte (Tailscale et NetBird en donnent une à chaque machine,
  `100.x.y.z`). La première fois, Windows peut demander à l'hôte si le jeu
  peut accepter des connexions : autorisez-le (réseaux privés).
- **Par internet, avec une redirection de port** : l'hôte redirige le
  **port UDP 27450** de sa box vers son PC (UDP, pas TCP) et donne à
  l'invité son adresse publique ; l'invité tape `cette.adresse:27450` dans
  **Rejoindre par adresse**. Un autre port : `port = …` dans le
  `tandem.ini` de l'hôte, et l'invité tape `adresse:port`. Certaines
  connexions ne peuvent pas rediriger de port (CGNAT, mobile) : utilisez un
  relais.

## Rejoindre

Menu principal → Coop → **Rejoindre une partie** (ou celui du menu pause,
qui rejoint depuis le monde où vous êtes) :

1. **Choisissez l'hôte.** La première fois, copiez le code que votre ami
   vous a envoyé : **Rejoindre avec K7Q-2M9 (copié)** est la première ligne.
   Ou **Saisir un code d'invitation** et tapez celui qu'affiche son jeu (le
   tiret est facultatif). Ensuite, les hôtes rejoints sont listés. Un hôte qui
   héberge sur un relais a un badge : **NOM (en ligne : rejoindre)**
   rejoint en un choix, sans code ; **NOM (en ligne, pas ouvert pour
   vous)** est sur invitation ou complet : demandez-lui un code ; **NOM
   (hors ligne)**.
2. **Choisissez votre V** (menu principal seulement) : **Votre V de la
   dernière fois (niveau N, lieu)** quand vous avez déjà rejoint cet hôte,
   **Créer un nouveau V** (la Nouvelle partie du jeu, pour une campagne
   commencée ensemble), ou Continuer et Charger une partie pour un autre V.
3. **Vous arrivez à côté de l'hôte**, derrière un écran de chargement, où
   qu'il soit : « Vous avez rejoint la session de NOM ». (Quand votre V est
   occupé, dans une scène ou une voiture, l'arrivée l'attend ; assis, vous
   vous levez d'abord. Un nouveau V joue d'abord l'ouverture de son
   parcours, et arrive dès qu'elle le laisse partir.)

**Rejoindre par adresse** fait de même sans code, pour un hôte sur votre
réseau ou votre VPN.

Un code qu'aucune partie n'a est signalé tout de suite, dans le menu, avant
tout chargement : demandez à votre ami celui de son menu pause, il a pu
changer. Pendant la connexion, les problèmes sont dits en clair : « NOM pas
encore joignable (leur jeu n'a pas répondu) : nouvel essai ». Un refus qu'aucun nouvel
essai ne change (une autre version, la session complète, pas de Phantom
Liberty, un code qu'aucune session n'a) arrête tout de suite ; le reste
arrête au bout d'une minute : « Impossible de rejoindre NOM : RAISON. Vous
continuez dans votre propre monde ». Vous n'êtes jamais bloqué : vous
continuez à jouer dans votre monde.

**Partir** : menu pause → Coop → **Quitter la session**, ou le Quitter du
menu pause. Quand l'hôte part ou quitte le jeu, la session se termine pour
tout le monde et chaque invité revient dans son propre monde.

## Ce que votre V ramène chez lui

Le monde et l'histoire sont la sauvegarde de l'hôte. En tant qu'invité :

- **Sauvegarder pendant une session ne sauvegarde que votre V**
  (sauvegarde rapide, ou Sauvegarder du menu pause) : son niveau, ses
  compétences, ses avantages, ses objets et son argent, jamais le monde de
  l'hôte. Votre propre sauvegarde reste le monde que vous avez quitté en
  rejoignant ; votre V y revient avec ce qu'il a gagné, à la fin de la
  session ou au chargement suivant après un plantage. (Avec `host_world =
off`, sauvegarder quitte la session un instant, sauvegarde votre propre
  monde, puis la rejoint.)
- **Votre V garde tout ce qu'il a gagné** : XP, niveau, réputation,
  progression des compétences, points d'avantage, argent, butin, composants
  d'artisanat, munitions, récompenses de quêtes (armes iconiques
  comprises), objets échangés avec les autres joueurs, succès.
- **Les contrats et missions NCPD faits loin de l'hôte sont à vous.** Ceux
  de votre propre monde s'y jouent (à quelque 200 m de l'hôte), et ils sont
  marqués terminés dans votre partie à votre retour. Près de l'hôte, ce
  sont les siens qui se jouent : un contrat en cours s'arrête, et reprend où
  vous en étiez dès que vous êtes à 200 m l'un de l'autre. Un contrat que
  l'hôte a déjà fait continue avec l'hôte à vos côtés. Vous êtes prévenus
  tous les deux quand vous vous rapprochez.
- **Votre propre histoire n'est pas touchée.** Pendant que vous jouez dans
  l'histoire de l'hôte, la vôtre attend, et votre journal montre celui de
  l'hôte ; en partant, votre journal et vos quêtes reviennent comme ils
  étaient. Les quêtes faites avec l'hôte sont notées dans votre sauvegarde,
  pour que leurs récompenses ne soient pas payées deux fois quand votre
  propre histoire y arrivera.
- **Votre planque et vos coffres de voiture** servent dans la partie d'un
  ami pour ce que vous y rangez : reprenez-le quand vous voulez ; chez vous,
  il est dans votre sac. Ce qu'ils contenaient avant de rejoindre vous
  attend chez vous.
- **Aider un ami dans une quête que vous avez déjà faite** vous rapporte
  son XP et ses eddies une fois, pas ses objets.
- **Vous rendez les objets de quête de l'hôte** (cartes d'accès, fragments
  et objets de quête) en partant, pour qu'ils ne débloquent pas vos propres
  quêtes dans le désordre.
- **Un véhicule** qu'une quête de l'hôte donne pendant que vous y
  participiez est noté comme gagné (`vehicle_rewards = keep` dans
  `tandem.ini` le met aussi dans votre garage).

**Quand la connexion lâche**, vous restez sur place, à l'abri, pendant que
votre jeu réessaie, jusqu'à deux minutes ; au retour, vous continuez là où
vous êtes. Si vous êtes à terre, il attend environ 25 secondes.

Quand la session se termine, quelle qu'en soit la raison, votre propre
sauvegarde se charge : vous revenez là où vous étiez en rejoignant.
Quelques secondes plus tard votre V a ce qu'il a gagné, le jeu sauvegarde,
et tandem dit « De retour dans votre monde. Votre V garde ce qu'il a gagné
en coop : sauvegardé ». S'il dit plutôt « sauvegardez pour le garder pour
de bon » (votre monde n'a pas pu être sauvegardé avant de rejoindre),
sauvegardez vous-même. Pour y retourner : menu pause → Coop → **Rejoindre
une partie** ; si votre propre connexion a lâché, votre place est gardée 3
minutes. Le Quitter du menu pause (vers
le menu principal, ou fermer le jeu) sauvegarde d'abord votre V ; quand
aucune sauvegarde n'est possible (en combat, dans une scène), il demande
s'il faut quitter sans sauvegarder.

## Les règles de l'hôte

L'hôte décide, pour tous ceux de sa session (Paramètres coop, sur le jeu de
l'hôte ; la page d'un invité montre celles de l'hôte en une ligne,
« Règles de l'hôte : santé ennemie x1.6, dégâts ennemis x1.0, détection x1.2, écart de niveau 8,
tirs alliés : oui ») :

<!-- prettier-ignore -->
| Ligne | Recommandé | Quoi |
| --- | --- | --- |
| **Santé ennemie** | x1.6 | la santé d'un ennemi avec deux d'entre vous près de lui, de x1.0 (comme en solo) à x2.5 ; la page la dit aussi pour trois (x2.2) |
| **Dégâts ennemis** | x1.0 | ce que font les tirs, lames et explosifs des ennemis, le même pour chacun, de x0.5 à x3.0 ; pas une chute, un baril ni le tir d'un partenaire |
| **Détection** | x1.2 | la vitesse à laquelle ennemis, caméras et tourelles vous repèrent, à deux : de x1.0 (comme en solo) à x2.0 ; la page la dit aussi pour trois (x1.4) |
| **Écart de niveau** | 8 | les ennemis suivent le niveau moyen des joueurs, au plus à ce nombre de niveaux au-dessus du joueur le plus bas : 5, 8, 12, sans limite |
| **Tirs alliés** | oui | vos tirs, lames et grenades blessent les autres joueurs : visez bien ; sur non, jamais |

Santé ennemie et détection multiplient la difficulté du jeu, que la page
nomme. Un coup ne prend jamais plus de votre santé que ce que permet la
difficulté, le tir d'un partenaire aussi (tous les plombs d'un fusil à pompe ensemble). Seul, rien de tout cela ne s'applique. Choisissez une ligne
pour l'augmenter, ou utilisez les flèches gauche et droite (sur un clavier QWERTY, A et D aussi). La difficulté du jeu de l'hôte s'applique aussi à tout le monde. Les
règles d'un invité comptent de nouveau quand c'est lui qui héberge.

## Jouer ensemble

Ce qui est partagé, en bref :

- **L'histoire** : les quêtes, le journal, les appels, les messages et les
  sous-titres de l'hôte arrivent chez chaque invité. Près d'une scène de
  l'hôte, un invité voit ses acteurs et entend leurs répliques ; dans une
  cinématique, une danse sensorielle ou le cyberespace, l'invité regarde
  par les yeux de l'hôte (« Arrêter de regarder » en sort). Seul l'hôte
  choisit les répliques des dialogues ; les invités voient les choix et le
  curseur de leurs partenaires et peuvent en suggérer un. Les scènes de
  romance et les tête-à-tête restent privés : les autres vous voient
  occupé.
- **Les ennemis et la ville** : tout le monde combat les mêmes ennemis et
  voit la même foule quand il est près des autres, avec les mêmes
  vêtements et les mêmes voitures ; la recherche par la
  police est propre à chaque V, et le niveau de recherche d'un partenaire
  s'affiche sur son marqueur. Portes, ascenseurs, caméras, tourelles,
  barils, vitres et écrans suivent le jeu de l'hôte. L'heure et la météo
  sont celles de l'hôte.
- **Les autres** : leur nom au-dessus de leur V, une liste d'équipe sous
  votre jauge de santé, des marqueurs sur l'ATH, la mini-carte et la
  carte. Les marques du scanner arrivent chez vos partenaires.
  Vos partenaires sont dans les contacts de votre téléphone : appelez-les.
  Pour ne plus partager vos analyses avec l'un d'eux, choisissez son nom
  puis **Raccrocher** ; **Appeler** les partage de nouveau. Avec une
  cyberconsole, analysez le V d'un partenaire : le panneau de piratage propose
  la même chose que le téléphone (échanger, rejoindre, faire venir, voir à
  travers ses optiques, appeler), sans coût et sans lui faire de mal. Les yeux
  d'un partenaire brillent en doré pendant un appel, en bleu quand il scanne, en rouge quand il pirate. Le jeu
  ferme le téléphone en combat et pendant les scènes ; le panneau propose
  encore l'appel en combat. Le lien avec un partenaire qui part s'arrête de lui-même.
- **À terre, pas mort** : un V qui mourrait pendant qu'un partenaire est
  debout tombe à terre ; un partenaire le réanime en maintenant la touche
  d'interaction sur lui pendant 10 secondes. Si personne ne vient en
  2 minutes (décomptées à l'écran), il est hors combat : il se relève à
  côté d'un partenaire une fois le combat fini. Au bout de 20 secondes,
  maintenir la touche du téléphone fait la même chose sans attendre. À
  terre de nouveau dans les 5 minutes après une réanimation, il est hors
  combat tout de suite. C'est seulement
  quand tous les V sont à terre en même temps que le jeu de l'hôte affiche
  l'écran de mort.
- **Les déplacements** : quand un joueur fait un voyage rapide, les autres
  se voient proposer de le suivre. **Rejoindre NOM** (son nom dans votre
  téléphone, son repère sur la carte) vous mène à ses côtés, une fois toutes les
  3 minutes, sauf si l'un de vous est en plein combat ou recherché ; dans un
  lieu gardé, vous arrivez dehors, à votre point de voyage rapide le plus
  proche ; vous pouvez monter dans la voiture d'un
  partenaire quand une place est libre. Vos partenaires peuvent conduire
  vos voitures (`lend` dans `tandem.ini`).
- **Montrer** est désactivé : avec `pings = on` dans `tandem.ini`, la touche
  de marquage du scanner (le bouton du milieu de la souris par défaut)
  signale à tous ce que vous regardez. Un ennemi marqué dans le scanner
  l'est toujours pour vos partenaires.
- **Le butin est partagé** : un conteneur, un corps, un sac ou une arme
  lâchée contient la même chose pour tous, et le premier qui prend un objet
  l'a. Les objets de quête, les cartes d'accès et les objets iconiques
  arrivent chez chaque V.
- **Propre à chaque joueur** : les vendeurs et leur stock, l'argent, votre appartement et votre coffre,
  votre garage.

### Limites connues

Franchement et en bref ; ce que tandem fait de chacune est sur le panneau
d'état.

- **Jeune** : certaines fonctions n'ont tourné que face à un second joueur
  simulé, ou que dans les tests des développeurs. Quand quelque chose a l'air faux, un rapport de bug
  aide ([plus bas](#signaler-un-bug)).
- **De deux à quatre joueurs**, IPv4 seulement, et le trafic du jeu n'est
  pas chiffré.
- **Seule l'histoire de l'hôte avance.** Les quêtes d'un invité attendent
  pendant une session et n'y avancent pas ; seul l'hôte choisit dans les
  dialogues.
- **Ce que chaque jeu dessine à sa façon** : le sang, les impacts de balle
  et les brûlures ; les flammes et la fumée ; les petits débris et la
  plupart des objets physiques (poubelles, cônes, morceaux de voiture)
  peuvent s'arrêter à des endroits différents ; les oiseaux et les trains
  d'ambiance ; les éclairs ; le moment d'une chanson à la radio d'une
  voiture (la station est celle du conducteur) ; les publicités sur les
  écrans.
- **Voulu, propre à chaque joueur** : un conteneur vidé brille encore pour
  un partenaire qui ne l'a pas fouillé ; le stock des vendeurs ; la
  décoration des appartements.
- **Le contrat d'un invité ne se joue avec l'hôte que si l'hôte l'a déjà
  fait**, et ne récompense que l'invité ; tout autre attend tant que l'hôte
  est proche. Ceux de l'hôte se jouent ensemble et récompensent tout le
  monde.
- **Les autres mods** : un objet, un véhicule ou un personnage d'un mod
  absent de l'autre jeu s'y affiche comme un équivalent du jeu de base, et
  vous êtes tous deux prévenus ; les mods qui ajoutent des quêtes doivent
  être les mêmes sur chaque jeu.
- **Quand votre jeu ne peut pas faire tourner une partie de la coop** comme
  prévu, il le dit (« La coop fonctionne sans : … ») et garde une ligne sur
  le panneau d'état ; les autres joueurs sont prévenus aussi. Quand c'est
  une partie dont la coop ne peut pas se passer, la coop reste désactivée
  et la page Coop dit pourquoi.

## Paramètres

**Paramètres coop** (la page Coop des deux menus) commence par [les règles
de l'hôte](#les-règles-de-lhôte), les vôtres quand vous hébergez (un invité
en session n'a pas ces lignes), et **Vos amis entrent** : librement, avec un
nouveau code, si j'héberge ([Héberger](#héberger)). **Nom et affichage**,
derrière, est propre à chaque joueur (la seule page d'un invité) :

<!-- prettier-ignore -->
| Ligne | Quoi |
| --- | --- |
| **Nom** | votre nom en coop |
| **Alertes** | toutes ; importantes (pas les nouvelles : trajets, appels, pauses…) ; minimales (seulement ce qui demande une réponse ou a mal tourné) |
| **Marqueurs** | les marqueurs des autres joueurs sur l'ATH, la mini-carte et la carte |
| **Noms** | le nom au-dessus des autres joueurs : de près (jusqu'à 12 m), toujours, non |
| **Liste du groupe** | la liste sous votre jauge de santé |

Chaque changement est enregistré tout de suite. Le reste est dans
`red4ext/plugins/tandem/tandem.ini`, lu au lancement du jeu, avec un
commentaire (en anglais) au-dessus de chaque clé ; les clés inconnues et
les valeurs fausses sont notées dans le journal de tandem et ignorées. Les
clés qui peuvent servir à la plupart des joueurs : `relay` et
`relay_token` (votre propre relais), `port`, `direct`, `lend`, `link`,
`pings`, `spectate`, `leave` (ce que devient le monde d'un invité en
partant), `vehicle_rewards`, `trade`. Toutes les clés, une par une (en
anglais) : [Every setting](INSTALL.md#every-setting).

## En cas de problème

### Où sont les journaux

Tous sous le dossier du jeu :

<!-- prettier-ignore -->
| Fichier | Ce qu'il dit |
| --- | --- |
| `red4ext/logs/tandem-<date>.log` | le journal de tandem : ce qu'il a trouvé au lancement, la session, les erreurs |
| `red4ext/logs/red4ext-<date>.log` | celui de RED4ext : si `tandem.dll` a été chargé, et sinon pourquoi |
| `r6/logs/redscript_rCURRENT.log` | celui de redscript : si les scripts ont compilé |

Les premières lignes du journal de tandem disent ce qu'il a trouvé :

```
tandem <version>+<commit> loaded (protocol 57)
game 3.0.88.65183 (built for patch 2.51, 3.0.88.65183)
RED4ext: 1.32.3
Codeware: 1.22.3.1604
TweakXL: 1.13.1.8134
ArchiveXL: not installed
```

puis, une fois le menu principal affiché, `Phantom Liberty: enabled`.

### Le panneau d'état

Le panneau d'état des pages Coop (menu pause et menu principal) dit en
clair ce qui se passe :

- la session : qui est là, le ping de chacun, le code d'invitation, l'état
  de la campagne (ouverte aux amis, sur invitation, fermée), les règles de
  l'hôte (pour un invité) ;
- les **différences** avec les autres jeux : une autre version de tandem,
  une autre version du jeu, les fichiers de tandem, les autres mods ;
- **Fonctionne sans : …** une partie de la coop que votre jeu ne peut pas
  faire tourner comme prévu (avec « (votre réglage) » quand une clé de
  `tandem.ini` l'a désactivée), **Raté, N fois : …** une chose faite moins bien que prévu, et **Le jeu de NOM fonctionne sans : …** la
  même chose pour le jeu d'un partenaire.

Ces lignes ne sont pas des erreurs en soi : la coop continue. Un rapport de
bug qui les contient est bienvenu.

### Il n'y a pas d'entrée Coop dans le menu principal

- **Une fenêtre au lancement dit « REDScript compilation has failed »** :
  les scripts n'ont pas compilé, et le jeu tourne alors _sans aucun_ mod de
  scripts (pas seulement tandem). `r6/logs/redscript_rCURRENT.log` dit où :

  ```
  [ERROR - Thu, 19 Nov 2026 12:14:43 +0100] [UNRESOLVED_REF] At …\red4ext\plugins\tandem\scripts\tandem\Coop.reds:71:13:
      let x = Missing.Thing();
              ^^^^^^^
  unresolved reference 'Missing'

  [ERROR - Thu, 19 Nov 2026 12:14:44 +0100] REDScript compilation has failed.
  This error has been caused by mods listed below:
  - tandem
  ```

  Quand le mod nommé est tandem : des fichiers d'une ancienne version de
  tandem restent dans `red4ext/plugins/tandem/scripts` (supprimez ce dossier
  et extrayez la version de nouveau). Quand un autre mod est nommé,
  c'est lui qu'il faut mettre à jour ou retirer : tandem ne peut pas se
  charger tant que tous les mods de scripts ne compilent pas.

- **Windows dit que `MSVCP140.dll` ou `VCRUNTIME140_1.dll` est introuvable,
  ou le jeu se ferme aussitôt** : installez ou mettez à jour le
  [Visual C++ Redistributable][vcredist] de Microsoft, puis relancez le jeu.
- **Pas de fenêtre, et pas de `red4ext/logs/tandem-*.log` non plus** :
  RED4ext n'est pas installé ou ne se charge pas (sous Linux : l'option de
  lancement ci-dessus manque), ou `tandem.dll` n'est pas à
  `red4ext/plugins/tandem/tandem.dll` (le zip a été extrait ailleurs, ou
  dans un dossier à lui).
- **Une fenêtre de tandem dit que Codeware ou TweakXL n'est pas installé ou
  est trop ancien** : extrayez de nouveau tout le zip de tandem, ils sont
  dedans. D'ici là tandem reste à l'écart, et le jeu et vos autres mods
  tournent.
- **`tandem.dll` a disparu** : [un antivirus l'a peut-être
  retiré](#votre-antivirus-a-retiré-un-fichier). Le jeu tourne sans tandem
  jusqu'à son retour.
- **Pas de fenêtre, le journal de tandem existe** : redscript n'est pas
  installé (`engine/tools/scc.exe` manque), ou
  `red4ext/plugins/tandem/scripts` est vide.

### Votre antivirus a retiré un fichier

`tandem.dll` et `tandem-report.exe` ne sont pas signés, et `tandem.dll`
s'accroche au jeu en marche comme tout mod RED4ext : un antivirus peut en
retirer un, et Windows peut avertir d'un « éditeur inconnu ». tandem ne lit
et n'écrit que dans le dossier du jeu, ses sauvegardes et, pour un code, le
presse-papiers ; il ne parle qu'aux joueurs avec qui vous jouez ou avez joué
et au relais de `tandem.ini`.

1. Vérifiez que votre zip vient de
   <https://github.com/RPCU/tandem/releases>, et que son SHA-256 est celui de
   `SHA256SUMS` au même endroit (PowerShell : `Get-FileHash tandem-….zip`).
   Sinon, supprimez-le.
2. Si c'est le cas, restaurez le fichier depuis la quarantaine et autorisez
   ce seul fichier ; inutile de couper l'antivirus.
3. Si vous préférez ne pas le faire, le jeu tourne tel quel, sans tandem ;
   [désinstallez](#désinstaller) le reste quand vous voulez.

### La page Coop dit « Coop désactivée »

La vérification au lancement a trouvé un problème et le dit dans une
fenêtre, par exemple :

- _Ce tandem est fait pour le patch 2.51 de Cyberpunk 2077 ; votre jeu est en
  version 3.0.80.51928._ Mettez le jeu à jour, ou installez la version de
  tandem faite pour votre patch. Après une mise à jour du jeu, attendez que
  RED4ext, redscript, Codeware, TweakXL **et** tandem soient mis à jour.
- _Codeware est trop ancien : tandem a besoin de la version 1.22.3.1604 ou
  plus récente._ (Les premières 1.22.3, des 19 et 20 décembre 2026,
  bloquaient le jeu.) Extrayez de nouveau tout le zip de tandem : le bon est
  dedans.
- _TweakXL n'est pas installé : tandem en a besoin, en version 1.13.1 ou
  plus récente._ Extrayez de nouveau tout le zip de tandem : il est dedans.
- _Ce jeu n'a pas l'extension Phantom Liberty._ tandem en a besoin sur le
  jeu de chaque joueur ; aucun réglage ne permet de jouer sans.
- _Phantom Liberty est possédé mais pas installé ou pas activé dans ce
  jeu._ Installez-la depuis la bibliothèque de votre boutique (Steam : les
  propriétés du jeu → DLC ; GOG et Epic : les extensions du jeu), lancez le
  jeu et vérifiez que le menu principal la montre.
- _Des fichiers de tandem sont absents (r6/tweaks/tandem)._ Extrayez de
  nouveau le zip en entier.
- « Ce jeu ne peut pas faire fonctionner la coop sans … : tandem ne
  correspond pas à cette version du jeu » : une partie dont la coop ne peut
  pas se passer ne marche pas sur ce jeu. Mettez à jour tandem, ou le jeu,
  et envoyez un rapport de bug.

Tant qu'il est désactivé, tandem n'installe rien dans le jeu : le jeu solo
n'est pas touché.

### Un invité n'arrive pas à se connecter

- « leur jeu n'a pas répondu » : le code ou l'adresse est faux, l'hôte n'a pas
  encore chargé de sauvegarde en tant qu'hôte, son jeu est fermé ou ne vous
  est pas ouvert, son pare-feu bloque le jeu (autorisez `Cyberpunk2077.exe`
  en UDP sur les réseaux privés), ou (sans relais) sa box ne redirige pas
  l'UDP 27450. Essayez d'abord sur le même réseau.
- « la session est complète » : une session tient quatre joueurs.
- « Aucune partie n'a le code … », « aucune partie ne répond à ce code
  d'invitation » : demandez à l'hôte le code
  que son panneau montre maintenant.
- « sa partie ne vous est pas ouverte pour le moment (sur invitation, ou
  complète) : demandez-lui un code » : la campagne de l'hôte est sur
  invitation.
- « trop de tentatives : réessayez dans une minute » : le relais limite les
  mauvais codes ; patientez.
- « Rejoindre par code demande un relais » : votre `tandem.ini` a un
  `relay =` vide. Écrivez le même `relay = …` que l'hôte et relancez le
  jeu.
- « le serveur qui trouve les parties ne répond pas » : vous êtes hors
  ligne, le relais est arrêté ou votre réseau
  bloque l'UDP ; réessayez plus tard, ou jouez par adresse.

### Versions différentes entre joueurs

- **Des versions de tandem différentes** : l'invité est refusé et lit
  _Impossible de rejoindre NOM : votre tandem et celui de l'hôte sont deux
  versions différentes : les deux joueurs doivent installer la même_ ;
  l'hôte lit _NOM n'a pas pu rejoindre : son tandem (…) et le vôtre sont
  deux versions différentes_. Installez la même version sur chaque jeu :
  la 0.5.0 ne joue pas avec la 0.4.0.
- **Un joueur n'a pas Phantom Liberty** : il est refusé. Il lit _Impossible
  de rejoindre NOM : votre jeu n'a pas Phantom Liberty_ et l'hôte _NOM n'a
  pas pu rejoindre : son jeu n'a pas Phantom Liberty_. (Normalement on n'en arrive pas là : un jeu sans elle
  garde la coop désactivée dès son propre menu.)
- **La même version, autre chose diffère** : la session continue, et chaque
  joueur est prévenu une fois de ce qui diffère (le panneau d'état le garde) : la version de tandem,
  celle du jeu, les scripts ou les fiches de tandem (extrayez de nouveau
  toute la version, sur les deux jeux), ou la liste des autres mods.

### Les autres mods

tandem joue à côté des autres mods, et ne refuse jamais une session à
cause d'eux. Il range les mods de chaque jeu selon ce qu'ils ajoutent
(seulement à votre écran, de nouveaux objets, véhicules, personnages ou
apparences, des changements de jeu), vous dit en rejoignant s'ils diffèrent, et
en donne la liste, par exemple
« Judy a des mods que vous n'avez pas (3) : 2 avec de nouveaux objets
(montrés comme des objets d'origine proches), 1 qui changent le jeu ». Seuls
un numéro pour chaque mod et ce qu'il ajoute quittent votre PC ; son nom ne
va qu'à un partenaire qui ouvre **Coop → Autres options → Mods des partenaires** dans le
menu pause, et seulement pour les mods qu'il n'a pas.

- Les mods qui ne changent que l'apparence, le son ou l'interface sont sans
  risque.
- Une arme, un vêtement, une voiture ou un personnage d'un mod absent de
  l'autre jeu s'y affiche comme un équivalent du jeu de base (ou pas du
  tout), et qui le voit ainsi est prévenu. Un objet d'un tel mod ne peut
  être ni échangé, ni lâché, ni donné à un joueur qui ne l'a pas : il reste
  chez vous.
- Les mods qui changent le jeu (statistiques des armes, santé des ennemis,
  IA, piratages, temps) devraient être les mêmes sur chaque jeu, sinon
  chaque joueur voit un combat un peu différent : les règles de l'hôte
  s'appliquent aux ennemis partagés. Un mod qui change la météo est
  remplacé par la météo de l'hôte ; le ralenti d'un mod est partagé comme
  une bulle de temps.
- **Ne faites pas tourner un autre mod multijoueur** à côté de tandem. Les
  mods qui changent les quêtes, le système de sauvegarde, l'apparition des
  PNJ, la circulation ou la foule touchent à ce que tandem partage : quand
  quelque chose semble désynchronisé, réessayez sans eux avant de signaler
  un bug.
- Coop → Autres options → Mods des partenaires liste chaque comparaison et tout ce qui est
  montré autrement.

## Signaler un bug

Faites un rapport juste après le problème, sur le jeu de **chaque**
joueur :

- en jeu ou dans le menu principal : **Coop** → **Autres options** →
  **Écrire un rapport de bug** ;
- ou, quand le jeu ne démarre pas : lancez
  `red4ext/plugins/tandem/tandem-report.exe` (sous Linux, l'entrée du menu
  coop est le plus simple ; les fichiers qu'il rassemble sont listés
  ci-dessous si vous voulez les réunir à la main).

Les deux écrivent `red4ext/plugins/tandem/reports/tandem-report-<date>.zip`
et n'envoient rien nulle part. Ouvrez un ticket sur
<https://github.com/RPCU/tandem/issues> avec le zip de chaque joueur, et
dites ce que vous avez fait, ce que vous attendiez, ce qui s'est passé, et
à peu près quand (les journaux ont l'heure). Pour un problème qui revient,
`observer = on` dans `tandem.ini` garde davantage pour le rapport suivant.

Le zip contient exactement :

<!-- prettier-ignore -->
| Fichier | Quoi |
| --- | --- |
| `versions.txt` | la version de tandem ; celles du jeu, de RED4ext, Codeware, TweakXL, ArchiveXL ; les empreintes des fichiers de tandem ; le résultat de la vérification au lancement |
| `tandem.log` | le dernier `red4ext/logs/tandem-*.log` (ses 2 derniers Mo) |
| `tandem.previous.log` | celui d'avant (la partie qui a planté, quand vous avez relancé pour faire le rapport) |
| `red4ext.log` | les 200 dernières lignes du dernier `red4ext/logs/red4ext-*.log` |
| `redscript.log` | les 200 dernières lignes de `r6/logs/redscript_rCURRENT.log` |
| `tandem.ini` | vos réglages, sans `relay_token` ni `join` |
| `last-session.txt` | la dernière session en quelques lignes : rôle, durée, nombre de joueurs, pourquoi elle s'est terminée, ping, resynchronisations |
| `stall.log`, `stall.previous.log` | après un blocage : depuis combien de temps chaque fil du jeu se taisait et où il en était ; pour cette partie et pour celle d'avant |

Avant d'y entrer, chaque fichier est nettoyé : le dossier du jeu devient
`<game>`, le nom d'utilisateur dans un chemin devient `<user>`, les
adresses IPv4 ne gardent que leur première moitié (`203.0.x.x`), un nom
d'hôte rejoint par adresse devient `<address>`, et un code est coupé ou
retiré. Ce qui
reste et que vous voudrez peut-être savoir : les noms des joueurs, le vôtre
et ceux de vos partenaires, le nom d'hôte du relais et, dans les deux fins
de journaux de RED4ext et redscript, les noms de fichiers de vos autres
mods. Le nombre de vos autres mods et une empreinte de leurs noms sont
inclus ; leur liste ne l'est pas. Les sauvegardes, captures d'écran,
enregistrements et la liste des hôtes récents ne sont jamais inclus.
