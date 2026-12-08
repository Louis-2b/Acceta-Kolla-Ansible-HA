# Fabriquer ses propres images (Kolla) pour la production

Ce guide s'adresse à un débutant. Il explique comment remplacer les images « de test » de `quay.io` par **vos propres images**, rangées dans **votre registre privé**. C'est le point « Images de production » de [`Production.md`](Production.md) (§5).

> **À savoir avant de commencer.**
> - Rien n'est exécuté sur le lab : cette procédure vient de la **lecture du code de Kolla `stable/2026.1`** (étiquette `22.2.0`). Je n'ai pas pu installer ni lancer `kolla-build` ici. Essayez-la d'abord sur **une seule image** (étape 5).
> - Le lab fonctionne très bien avec les images de `quay.io` et `--use-test-images`. Ne faites ceci qu'une fois le cloud de base validé.
> - Les durées et tailles disque ne sont pas mesurées : prévoyez de la marge (plusieurs dizaines de Go) et du temps.

## 1. L'idée en simple

| Projet | Rôle |
|--------|------|
| **Kolla** (`openstack/kolla`) | **Fabrique** les images conteneur (une par service) avec la commande `kolla-build` |
| **Kolla-Ansible** (`openstack/kolla-ansible`) | **Installe** ces images sur vos serveurs |

Aujourd'hui Kolla-Ansible télécharge des images déjà fabriquées sur `quay.io`. En production, vous les fabriquez vous-même et vous les rangez dans un **registre** (un entrepôt d'images à vous). Les serveurs vont ensuite les chercher chez vous.

Avantages : vous savez exactement ce qui tourne, vous pouvez analyser et corriger les images, et vous ne dépendez plus de la disponibilité de `quay.io`.

## 2. Ce que le code de Kolla confirme

Vérifié dans `stable/2026.1` :

- **Rocky Linux 10 est supporté** et c'est la distribution de base par défaut (`quay.io/rockylinux/rockylinux:10`).
- La série construite par défaut est `2026.1`.
- Le nom d'une image est `<registre>/<namespace>/<service>:<étiquette>`.
- Kolla-Ansible cherche l'étiquette `openstack_tag` = `<release>-<distro>-<version>` : **`2026.1-rocky-10`**. Or `kolla-build` met par défaut une autre étiquette (le numéro de version de Kolla). **Il faut donc lui imposer `--tag 2026.1-rocky-10`**, sinon Kolla-Ansible ne trouvera pas vos images. C'est déjà fait dans [`Config/kolla-build.conf`](../Config/kolla-build.conf).
- `kolla-build` accepte `--registry`, `--namespace`, `--tag`, `--push` et une liste d'expressions pour ne construire que certains services.
- Kolla construit tout seul les images « parentes » nécessaires. Il télécharge le code source d'OpenStack sur `tarballs.opendev.org` : la machine de construction doit avoir accès à Internet.

## 3. Préparer la machine de construction

Utilisez une machine à part (pas un contrôleur) avec Docker, beaucoup d'espace disque et Internet. Rocky Linux 10 convient.

```bash
python3 -m venv ~/kolla-build-venv
source ~/kolla-build-venv/bin/activate
pip install "kolla==22.2.0"
kolla-build --help | head -5
```

Les noms de paquets `pip` n'ont pas été testés ici (PyPI était inaccessible). Si l'installation échoue, installez depuis le dépôt : `pip install git+https://opendev.org/openstack/kolla@22.2.0`.

## 4. Créer le registre privé

Le plus simple, d'après la documentation de Kolla-Ansible (registre sur le port 4000 pour ne pas gêner Keystone) :

```bash
docker run -d \
  --network host \
  --name registry \
  --restart=always \
  -e REGISTRY_HTTP_ADDR=0.0.0.0:4000 \
  -v registry:/var/lib/registry \
  registry:2
```

> ⚠️ Ce registre est en HTTP, sans mot de passe, sans sauvegarde : **suffisant pour un lab, pas pour la production**. En production, mettez-le en HTTPS avec un certificat de confiance et une authentification, et sauvegardez-le (ou gardez de quoi reconstruire les images à l'identique).

Contrôle : `curl http://172.20.10.3:4000/v2/_catalog` doit répondre `{"repositories":[]}` (adaptez l'adresse).

## 5. Fabriquer les images

1. **Adapter** [`Config/kolla-build.conf`](../Config/kolla-build.conf) : l'adresse du registre (`registry`) et le nom (`namespace`).
2. **Voir ce qui sera construit**, sans rien lancer :
   ```bash
   DRY_RUN=1 Scripts/build-images.sh
   ```
3. **Essayer sur une seule image**, sans l'envoyer :
   ```bash
   ONLY='^keystone$' Scripts/build-images.sh
   ```
4. **Tout construire et envoyer** au registre :
   ```bash
   PUSH=1 Scripts/build-images.sh
   ```
5. **Contrôler** :
   ```bash
   curl http://172.20.10.3:4000/v2/_catalog
   curl http://172.20.10.3:4000/v2/kolla/keystone/tags/list     # doit lister 2026.1-rocky-10
   ```

Si une image échoue, relancez : Kolla réessaie (`retries`) et le journal est dans `build-logs/`.

## 6. Dire à Kolla-Ansible d'utiliser votre registre

Dans `globals.yml` (valeurs d'exemple, à adapter) :

```yaml
docker_registry: "172.20.10.3:4000"
docker_namespace: "kolla"
# Obligatoire avec un registre en HTTP (lab). À retirer avec un registre HTTPS.
docker_registry_insecure: true
```

Ces variables existent dans Kolla-Ansible `stable/2026.1` (`docker_registry`, `docker_namespace`, `docker_registry_insecure`). Le commentaire du code demande de **lire la documentation avant d'activer `docker_registry_insecure`**. Ensuite :

```bash
kolla-ansible pull -i ~/multinode          # sans --use-test-images
kolla-ansible prechecks -i ~/multinode     # sans --use-test-images
```

Le contrôle `--use-test-images` ne se déclenche que si le registre est `quay.io` et le namespace `openstack.kolla` : avec votre registre, il disparaît.

## 7. Garder les images à jour

- Reconstruisez régulièrement (au moins pour les correctifs de sécurité), avec une étiquette qui change quand le contenu change, et déployez par étapes.
- Analysez les images avec un outil de vulnérabilités (par exemple Trivy) avant de les déployer.
- Notez dans Git (`requirements.txt`, `kolla-build.conf`) les versions utilisées, pour pouvoir reconstruire à l'identique.

## 8. Problèmes courants

| Symptôme | Cause probable |
|----------|----------------|
| `manifest unknown` au `pull` | L'étiquette de vos images n'est pas `2026.1-rocky-10` : relire le §2 |
| Erreur de certificat / `http: server gave HTTP response to HTTPS client` | Registre en HTTP sans `docker_registry_insecure: true` (ou l'inverse) |
| La construction échoue au téléchargement des sources | La machine de construction n'atteint pas `tarballs.opendev.org` |
| `no space left on device` | Disque trop petit pour les images et le cache Docker |
